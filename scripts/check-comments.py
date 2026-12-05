#!/usr/bin/env python3
import ast
import bisect
import difflib
import fnmatch
import io
import os
import re
import stat
import subprocess
import sys
import tokenize
import dataclasses
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent

USAGE = 'usage: check-comments.py [<パス>…] | check-comments.py same <BASE> [<パス>…]'

CODE_EXTENSIONS = frozenset({'.sh', '.py', '.ps1'})
SKIPPED_PREFIXES = ('skeleton/',)
FIXTURES_PREFIX = 'tests/fixtures/'

CONFIG_KINDS = {'.yml': 'yaml', '.yaml': 'yaml', '.toml': 'toml', '.tsv': 'data', '.service': 'data'}
DATA_NAMES = frozenset({'.gitignore', '.gitattributes'})
DATA_PATHS = frozenset({
    'common/labels',
    'common/monitor/squad-run-cut-values',
    'tests/test-weights',
    'tests/pre-release-tests',
    '.agents/review-paths',
})

PYTHON_SHEBANG = re.compile(r'#!\s*\S*/(?:env\s+(?:-\S+\s+)*)?python[0-9.]*(?:\s|$)')
SHELL_SHEBANG = re.compile(r'#!\s*\S*/(?:env\s+(?:-\S+\s+)*)?(?:ba|z|da|k)?sh(?:\s|$)')
POWERSHELL_SHEBANG = re.compile(r'#!\s*\S*/(?:env\s+(?:-\S+\s+)*)?pwsh(?:\s|$)')
SHELL_STARTUP_PREFIX = 'common/shell/'

SHELL_WORD_BOUNDARY = ' \t\n;&|()<>'
SHELL_SPECIAL_PARAMETERS = '#?$!-@*0123456789'
HEREDOC_COMMAND_LANGUAGES = {
    'python3': 'python', 'python': 'python',
    'bash': 'shell', 'sh': 'shell', 'zsh': 'shell', 'source': 'shell', '.': 'shell',
    'pwsh': 'powershell',
}
HEREDOC_EXTENSION_LANGUAGES = {
    '.py': 'python', '.sh': 'shell', '.bash': 'shell', '.zsh': 'shell', '.ps1': 'powershell',
    '.md': 'data', '.json': 'data', '.txt': 'data', '.tsv': 'data', '.yml': 'data', '.yaml': 'data', '.toml': 'data',
}
HEREDOC_DELIMITER_SUFFIXES = (
    ('PY', 'python'), ('SH', 'shell'), ('BASH', 'shell'), ('ZSH', 'shell'), ('PS1', 'powershell'),
    ('MD', 'data'), ('DATA', 'data'), ('TEXT', 'data'), ('TXT', 'data'),
)
ASSIGNMENT_WORD = re.compile(r'[A-Za-z_][A-Za-z0-9_]*=')
SHELL_OPERATOR = re.compile(r'[0-9]*(?:>>?|<<<|<<-?|<)&?|&>>?')
SHELL_TOKEN = re.compile(r'''[0-9]*(?:>>?|<<<|<<-?|<)&?|&>>?|(?:[^\s'"\\<>]|\\.|'[^']*'|"(?:[^"\\]|\\.)*")+''', re.DOTALL)
SHELL_COMMAND_WRAPPERS = frozenset({'command', 'env', 'exec', 'nohup'})
SHELL_COMMAND_PREFIXES = frozenset({'if', 'then', 'elif', 'else', 'while', 'until', 'do', '{', '!', 'time'})
UNREADABLE_BODY = '読めない本文'
UNREADABLE_FILE = '読めないファイル'
UNSAFE_PATH = '安全に読めないパス'
YAML_BLOCK_HEADER = re.compile(r'(?P<sequence>(?:- +)*)(?:(?P<key>.+?):[ \t]+)?(?:[!&]\S+[ \t]+)*[|>](?P<indent>[1-9][-+]?|[-+][1-9]?|)[ \t]*')
YAML_NODE_PROPERTIES = re.compile(r'(?:^|(?<=\s))(?:[!&]\S+[ \t]+)*[!&]\S+$')
FENCE_OPEN = re.compile(r'^[ \t>]*(`{3,}|~{3,})(.*)$')
BACKTICK_RUN = re.compile(r'`+')
BLANK_LINE = re.compile(r'\n[ \t>]*\n')

TEMPLATE_PATHS = ('common/squad.md', 'common/autopilots.md')
TEMPLATE_GLOB = 'common/agents/*.md'
TEMPLATE_LINE = re.compile(r'<!-- (?:IF .* -->|ELSE -->|ENDIF -->)')
SHELLCHECK_DIRECTIVE = re.compile(r'#\s*shellcheck\s+[a-z-]+=[^\s#]+(?:\s+[a-z-]+=[^\s#]+)*')
NOQA_DIRECTIVE = re.compile(r'#\s*noqa(?::\s*[A-Za-z]+[0-9]+(?:\s*,\s*[A-Za-z]+[0-9]+)*)?')
TYPE_IGNORE_DIRECTIVE = re.compile(r'#\s*type:\s*ignore(?:\[[A-Za-z0-9_,\s-]+\])?')
MARKDOWNLINT_DIRECTIVE = re.compile(r'<!--\s*markdownlint-[a-z-]+(?:\s+[A-Za-z0-9_-]+)*\s*-->')
MANAGED_MARK = '# multica-squad-kit-managed'
ACTIONS_PIN_PREFIX = re.compile(r'\s*(?:-\s+)?uses:\s*[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_./-]+)?@[0-9a-fA-F]{40} ')
ACTIONS_PIN_VERSION = re.compile(r'# v[0-9]+\.[0-9]+\.[0-9]+')
CREDENTIALS_REASON = re.compile(r'# 認証情報を残す理由:\s*\S.*')
CREDENTIALS_KEPT = re.compile(r'\s*persist-credentials:\s*true\s*')
LICENSE_NOTICE = re.compile(r'(?:#|<!--)\s*(?:SPDX-License-Identifier:|Copyright)')

TRIPLE_QUOTES = ('"""', "'''")


@dataclass(frozen=True)
class Comment:
    path: str
    line: int
    column: int
    text: str
    source: str
    first: bool = False
    docstring: bool = False
    following: str = ''


class Unreadable(Exception):
    def __init__(self, line):
        super().__init__(line)
        self.line = line


def is_shebang(comment):
    return comment.first and comment.column == 0 and comment.text.startswith('#!')


def is_lint_suppression(comment):
    text = comment.text
    return any(
        pattern.fullmatch(text)
        for pattern in (SHELLCHECK_DIRECTIVE, NOQA_DIRECTIVE, TYPE_IGNORE_DIRECTIVE, MARKDOWNLINT_DIRECTIVE)
    )


def is_template_condition(comment):
    in_templates = comment.path in TEMPLATE_PATHS or fnmatch.fnmatchcase(comment.path, TEMPLATE_GLOB) and comment.path.count('/') == 2
    return in_templates and comment.text == comment.source and TEMPLATE_LINE.fullmatch(comment.text) is not None


def is_managed_mark(comment):
    return comment.source == MANAGED_MARK


def is_actions_pin_version(comment):
    if not comment.path.startswith('.github/') or PurePosixPath(comment.path).suffix not in ('.yml', '.yaml'):
        return False
    return ACTIONS_PIN_VERSION.fullmatch(comment.text) is not None and ACTIONS_PIN_PREFIX.fullmatch(comment.source[:comment.column]) is not None


def is_credentials_reason(comment):
    path = PurePosixPath(comment.path)
    if not comment.path.startswith('.github/workflows/') or path.suffix not in ('.yml', '.yaml') or path.name == 'release-assets.yml':
        return False
    return (comment.source.strip() == comment.text.rstrip() and CREDENTIALS_REASON.fullmatch(comment.text.rstrip()) is not None
            and CREDENTIALS_KEPT.fullmatch(comment.following) is not None)


def is_license_notice(comment):
    return LICENSE_NOTICE.match(comment.text) is not None


EXCEPTIONS = (
    ('シバン', is_shebang),
    ('lint の抑止', is_lint_suppression),
    ('ひな形の条件の行', is_template_condition),
    ('管理のマーク', is_managed_mark),
    ('Actions のピンのバージョン', is_actions_pin_version),
    ('認証情報を残す理由', is_credentials_reason),
    ('ライセンスの表記', is_license_notice),
)


def is_exception(comment):
    return any(rule(comment) for _, rule in EXCEPTIONS)


def python_comments(path, text):
    lines = text.split('\n')
    found = []
    for token in tokenize.generate_tokens(io.StringIO(text).readline):
        if token.type == tokenize.COMMENT:
            row, column = token.start
            found.append(Comment(path, row, column, token.string, lines[row - 1], first=row == 1))
    for node in ast.walk(ast.parse(text)):
        if not isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        first = node.body[0] if node.body else None
        if isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant) and isinstance(first.value.value, str):
            source = lines[first.lineno - 1]
            column = len(source.encode('utf-8')[:first.col_offset].decode('utf-8'))
            found.append(Comment(path, first.lineno, column, source[column:], source, docstring=True))
    return found


def trailing_comment(line, kind, quote):
    index = 0
    length = len(line)
    while index < length:
        char = line[index]
        if quote in TRIPLE_QUOTES:
            if line.startswith(quote, index):
                quote = None
                index += 3
            elif quote[0] == '"' and char == '\\':
                index += 2
            else:
                index += 1
            continue
        if quote:
            if quote == '"' and char == '\\':
                index += 2
                continue
            if char == quote:
                if quote == "'" and kind == 'yaml' and line.startswith("''", index):
                    index += 2
                    continue
                quote = None
            index += 1
            continue
        if kind == 'toml' and line.startswith(TRIPLE_QUOTES, index):
            quote = line[index:index + 3]
            index += 3
            continue
        if char in '"\'':
            prefix = line[:index].rstrip()
            separated = len(prefix) < index
            if kind == 'yaml' and separated:
                prefix = YAML_NODE_PROPERTIES.sub('', prefix).rstrip()
            after_indicator = prefix.endswith(('-', '?')) and separated and (len(prefix) == 1 or prefix[-2].isspace())
            value_start = bool(prefix) and (prefix[-1] in '[{,' or (prefix[-1] == ':' and (separated or kind == 'toml' or prefix[-2:-1] in ('"', "'"))))
            if kind == 'toml' or not prefix or value_start or after_indicator:
                quote = char
                index += 1
                continue
        if char == '#' and (kind == 'toml' or index == 0 or line[index - 1] in ' \t'):
            return index, None
        index += 1
    return None, quote if kind == 'yaml' or quote in TRIPLE_QUOTES else None


def config_comments(path, kind, text):
    found = []
    quote = None
    block_parent = None
    block_indent = None
    lines = text.split('\n')
    for number, line in enumerate(lines, 1):
        stripped = line.lstrip(' ')
        indent = len(line) - len(stripped)
        if block_parent is not None:
            if not stripped:
                continue
            if block_indent is None and indent > block_parent:
                block_indent = indent
            if block_indent is not None and indent >= block_indent:
                continue
            block_parent = block_indent = None
        if kind in ('yaml', 'toml'):
            was_quoted = quote is not None
            column, quote = trailing_comment(line, kind, quote)
            if kind == 'yaml' and not was_quoted and quote is None:
                header = YAML_BLOCK_HEADER.fullmatch(line[indent:column])
                if header:
                    sequence = header['sequence']
                    block_parent = indent + (len(sequence) if header['key'] else sequence.rfind('-') if sequence else 0)
                    indicator = header['indent'].strip('-+')
                    block_indent = block_parent + int(indicator) if indicator else None
        else:
            stripped = line.lstrip()
            column = len(line) - len(stripped) if stripped.startswith('#') else None
        if column is not None:
            following = lines[number] if kind == 'yaml' and number < len(lines) else ''
            found.append(Comment(path, number, column, line[column:], line, first=number == 1, following=following))
    return found


def blank_fenced_lines(lines):
    kept = []
    fence = None
    for line in lines:
        match = FENCE_OPEN.match(line)
        if fence is None:
            if match and not (match[1][0] == '`' and '`' in match[2]):
                fence = (match[1][0], len(match[1]))
                kept.append('')
            else:
                kept.append(line)
            continue
        kept.append('')
        if match and match[1][0] == fence[0] and len(match[1]) >= fence[1] and not match[2].strip():
            fence = None
    return kept


def closing_backticks(text, start, length):
    paragraph_end = BLANK_LINE.search(text, start)
    limit = paragraph_end.start() if paragraph_end else len(text)
    for run in BACKTICK_RUN.finditer(text, start, limit):
        if len(run.group()) == length:
            return run.end()
    return None


def markdown_comments(path, text):
    lines = text.split('\n')
    kept = blank_fenced_lines(lines)
    body = '\n'.join(kept)
    starts = [0]
    for line in kept[:-1]:
        starts.append(starts[-1] + len(line) + 1)
    found = []
    index = 0
    while index < len(body):
        char = body[index]
        if char == '`':
            end = index
            while end < len(body) and body[end] == '`':
                end += 1
            closing = closing_backticks(body, end, end - index)
            index = closing if closing is not None else end
            continue
        if body.startswith('<!--', index):
            close = body.find('-->', index + 4)
            end = len(body) if close == -1 else close + 3
            row = bisect.bisect_right(starts, index) - 1
            found.append(Comment(path, row + 1, index - starts[row], body[index:end], lines[row]))
            index = end
            continue
        index += 1
    return found


def line_starts(text):
    starts = [0]
    for match in re.finditer('\n', text):
        starts.append(match.end())
    return starts


def line_text(text, starts, row):
    end = text.find('\n', starts[row - 1])
    return text[starts[row - 1]:len(text) if end == -1 else end]


@dataclass
class Heredoc:
    operator_line: int
    body_line: int
    end_line: int
    strip_tabs: bool
    language: str
    text: str


@dataclass
class Lexed:
    comments: list
    literal_lines: set
    heredocs: list


class PendingHeredoc:
    def __init__(self, index, delimiter, strip_tabs, command_start, depth):
        self.index = index
        self.delimiter = delimiter
        self.strip_tabs = strip_tabs
        self.command_start = command_start
        self.command_end = None
        self.depth = depth


def command_words(raw):
    command = None
    output = None
    tokens = SHELL_TOKEN.findall(raw)
    index = 0
    wrapped = False
    while index < len(tokens):
        token = tokens[index]
        index += 1
        if SHELL_OPERATOR.fullmatch(token):
            if index >= len(tokens):
                break
            target = tokens[index]
            index += 1
            descriptor = token.rstrip('>&<-')
            if token.endswith('>') or token.endswith('>>'):
                if descriptor in ('', '1', '&') and not target.startswith('&'):
                    output = target
            continue
        if command is not None:
            continue
        if wrapped and token.startswith('-'):
            continue
        if token in SHELL_COMMAND_PREFIXES or ASSIGNMENT_WORD.match(token):
            continue
        if token in SHELL_COMMAND_WRAPPERS:
            wrapped = True
            continue
        command = token
    return command, output


def unquote(word):
    return re.sub(r'''['"\\]''', '', word)


def heredoc_language(delimiter, body, raw_command):
    command, output = command_words(raw_command)
    if command is not None:
        name = unquote(command).rsplit('/', 1)[-1]
        if name in HEREDOC_COMMAND_LANGUAGES:
            return HEREDOC_COMMAND_LANGUAGES[name]
    first = body.split('\n', 1)[0]
    for shebang, language in ((PYTHON_SHEBANG, 'python'), (SHELL_SHEBANG, 'shell'), (POWERSHELL_SHEBANG, 'powershell')):
        if shebang.match(first):
            return language
    if output is not None:
        target = unquote(output)
        for extension, language in HEREDOC_EXTENSION_LANGUAGES.items():
            if target.endswith(extension):
                return language
    for suffix, language in HEREDOC_DELIMITER_SUFFIXES:
        if delimiter.endswith(suffix):
            return language
    return 'shell'


def lex_shell(path, text):
    length = len(text)
    starts = line_starts(text)
    comments = []
    literal_lines = set()
    heredocs = []
    pending = []
    stack = [['code', 0, 0, 0]]

    def line_of(index):
        return bisect.bisect_right(starts, index)

    def mark_literal(begin, end):
        position = text.find('\n', begin, end)
        while position != -1:
            literal_lines.add(line_of(position) + 1)
            position = text.find('\n', position + 1, end)

    def push(kind, index, depth=0, width=1):
        stack.append([kind, index + width, index, depth])

    def end_command(index):
        stack[-1][1] = index + 1
        for item in pending:
            if item.command_end is None and item.depth == len(stack):
                item.command_end = index

    def read_bodies(newline):
        position = newline + 1
        for item in pending:
            if item.command_end is None:
                item.command_end = newline
            body_start = position
            while position < length:
                end = text.find('\n', position)
                end = length if end == -1 else end
                candidate = text[position:end]
                if (candidate.lstrip('\t') if item.strip_tabs else candidate) == item.delimiter:
                    break
                position = end + 1
            body = text[body_start:position]
            if item.strip_tabs:
                body = ''.join(row.lstrip('\t') for row in body.splitlines(keepends=True))
            raw_command = text[item.command_start:item.command_end]
            language = heredoc_language(item.delimiter, body, raw_command)
            body_line = line_of(body_start)
            end_line = body_line + body.count('\n')
            literal_lines.update(range(body_line, end_line))
            heredocs.append(Heredoc(line_of(item.index), body_line, end_line, item.strip_tabs, language, body))
            end = text.find('\n', position)
            position = length if end == -1 else end + 1
        del pending[:]
        return position

    def skip_pattern(index):
        while index < length and text[index] in ' \t':
            index += 1
        depth = 0
        while index < length:
            char = text[index]
            if char in '\'"':
                close = text.find(char, index + 1)
                if close == -1:
                    raise Unreadable(line_of(index))
                mark_literal(index, close)
                index = close + 1
                continue
            if char == '\\':
                index += 2
                continue
            if char in ' \t\n' and depth == 0:
                break
            if char == '(':
                depth += 1
            elif char == ')':
                if depth == 0:
                    break
                depth -= 1
            index += 1
        return index

    def read_delimiter(index):
        quoted = False
        chars = []
        while index < length and text[index] not in SHELL_WORD_BOUNDARY:
            char = text[index]
            if char in '\'"':
                close = text.find(char, index + 1)
                if close == -1:
                    raise Unreadable(line_of(index))
                chars.append(text[index + 1:close])
                index = close + 1
            elif char == '\\':
                chars.append(text[index + 1:index + 2])
                index += 2
            else:
                chars.append(char)
                index += 1
        return ''.join(chars), index

    index = 0
    previous = '\n'
    while index < length:
        kind = stack[-1][0]
        char = text[index]
        if kind == 'dq':
            if char == '\\':
                if text[index + 1:index + 2] == '\n':
                    literal_lines.add(line_of(index) + 1)
                index += 2
            elif char == '"':
                stack.pop()
                previous = 'x'
                index += 1
            elif text.startswith('$(', index):
                push('paren', index, width=2)
                index += 2
                previous = '('
            elif text.startswith('${', index):
                push('brace', index, width=2)
                index += 2
                previous = 'x'
            elif char == '`':
                push('backtick', index)
                index += 1
                previous = '('
            else:
                if char == '\n':
                    literal_lines.add(line_of(index) + 1)
                index += 1
            continue
        if char == '\\':
            previous = ' ' if text[index + 1:index + 2] == '\n' else 'x'
            index += 2
            continue
        if char == "'":
            close = text.find("'", index + 1)
            if close == -1:
                raise Unreadable(line_of(index))
            mark_literal(index, close)
            index = close + 1
            previous = 'x'
            continue
        if char == '"':
            push('dq', index)
            index += 1
            continue
        if char == '$':
            following = text[index + 1:index + 2]
            if following == "'":
                position = index + 2
                while position < length and text[position] != "'":
                    position += 2 if text[position] == '\\' else 1
                if position >= length:
                    raise Unreadable(line_of(index))
                mark_literal(index, position)
                index = position + 1
            elif text.startswith('$((', index):
                push('arith', index, 2, 3)
                index += 3
            elif following == '(':
                push('paren', index, width=2)
                index += 2
                previous = '('
                continue
            elif following == '{':
                push('brace', index, width=2)
                index += 2
            elif following and following in SHELL_SPECIAL_PARAMETERS:
                index += 2
            else:
                index += 1
            previous = 'x'
            continue
        if char == '`':
            if kind == 'backtick':
                stack.pop()
                previous = 'x'
            else:
                push('backtick', index)
                previous = '('
            index += 1
            continue
        if kind == 'brace':
            if char == '}':
                stack.pop()
                previous = 'x'
            index += 1
            continue
        if kind == 'arith':
            if char == '(':
                stack[-1][3] += 1
            elif char == ')':
                stack[-1][3] -= 1
                if stack[-1][3] == 0:
                    stack.pop()
                    previous = 'x'
            index += 1
            continue
        if char == '=' and text.startswith('=~', index) and previous in SHELL_WORD_BOUNDARY:
            index = skip_pattern(index + 2)
            previous = 'x'
            continue
        if char == '#' and previous in SHELL_WORD_BOUNDARY:
            end = text.find('\n', index)
            end = length if end == -1 else end
            row = line_of(index)
            column = index - starts[row - 1]
            comments.append(Comment(path, row, column, text[index:end], line_text(text, starts, row), first=row == 1))
            index = end
            continue
        if char == '\n':
            if pending:
                index = read_bodies(index)
            else:
                index += 1
            end_command(index - 1)
            previous = '\n'
            continue
        if char == '<':
            if text.startswith('<<<', index):
                index += 3
            elif text.startswith('<<', index):
                position = index + 2
                strip_tabs = text[position:position + 1] == '-'
                if strip_tabs:
                    position += 1
                while text[position:position + 1] in (' ', '\t'):
                    position += 1
                delimiter, position = read_delimiter(position)
                if not delimiter:
                    raise Unreadable(line_of(index))
                pending.append(PendingHeredoc(index, delimiter, strip_tabs, stack[-1][1], len(stack)))
                index = position
            else:
                index += 1
            previous = 'x'
            continue
        if char == '(':
            if text.startswith('((', index) and previous in SHELL_WORD_BOUNDARY:
                push('arith', index, 2)
                index += 2
            else:
                push('paren', index)
                end_command(index)
                index += 1
            previous = '('
            continue
        if char == ')':
            if kind == 'paren':
                end_command(index)
                stack.pop()
                previous = 'x'
            else:
                end_command(index)
                previous = ')'
            index += 1
            continue
        if char in ';|' or (char == '&' and previous not in '<>' and text[index + 1:index + 2] != '>'):
            end_command(index)
        previous = char
        index += 1
    if len(stack) > 1:
        raise Unreadable(line_of(stack[-1][2]))
    return Lexed(comments, literal_lines, heredocs)


def lex_powershell(path, text):
    length = len(text)
    starts = line_starts(text)
    comments = []
    literal_lines = set()

    def line_of(index):
        return bisect.bisect_right(starts, index)

    def mark_literal(begin, end):
        position = text.find('\n', begin, end)
        while position != -1:
            literal_lines.add(line_of(position) + 1)
            position = text.find('\n', position + 1, end)

    def add_comment(begin, end):
        row = line_of(begin)
        comments.append(Comment(path, row, begin - starts[row - 1], text[begin:end], line_text(text, starts, row), first=row == 1))

    def scan_double(index):
        begin = index
        index += 1
        while index < length:
            char = text[index]
            if char == '`':
                index += 2
            elif char == '"':
                if text[index + 1:index + 2] == '"':
                    index += 2
                    continue
                mark_literal(begin, index)
                return index + 1
            elif text.startswith('$(', index):
                index = scan_code(index + 2, True)
            else:
                index += 1
        raise Unreadable(line_of(begin))

    def scan_code(index, nested):
        depth = 0
        while index < length:
            char = text[index]
            if text.startswith('<#', index):
                close = text.find('#>', index + 2)
                if close == -1:
                    raise Unreadable(line_of(index))
                add_comment(index, close + 2)
                index = close + 2
            elif char == '#':
                end = text.find('\n', index)
                end = length if end == -1 else end
                add_comment(index, end)
                index = end
            elif text.startswith(("@'", '@"'), index) and re.match(r'[ \t]*\r?\n', text[index + 2:]):
                close = text.find('\n' + text[index + 1] + '@', index + 2)
                if close == -1:
                    raise Unreadable(line_of(index))
                mark_literal(index, close + 1)
                index = close + 3
            elif char == "'":
                begin = index
                index += 1
                while True:
                    close = text.find("'", index)
                    if close == -1:
                        raise Unreadable(line_of(begin))
                    if text[close + 1:close + 2] == "'":
                        index = close + 2
                        continue
                    mark_literal(begin, close)
                    index = close + 1
                    break
            elif char == '"':
                index = scan_double(index)
            elif char == '`':
                index += 2
            elif char == '(':
                depth += 1
                index += 1
            elif char == ')':
                if nested and depth == 0:
                    return index + 1
                depth -= 1
                index += 1
            else:
                index += 1
        if nested:
            raise Unreadable(line_of(length - 1))
        return index

    scan_code(0, False)
    return Lexed(comments, literal_lines, [])


@contextmanager
def checkout_entry(name):
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    parts = PurePosixPath(name).parts
    if '..' in parts or PurePosixPath(name).is_absolute():
        raise ValueError(name)
    descriptor = os.open(ROOT, flags | os.O_DIRECTORY)
    try:
        for index, part in enumerate(parts):
            entry_flags = flags | os.O_DIRECTORY if index < len(parts) - 1 else flags
            child = os.open(part, entry_flags, dir_fd=descriptor)
            os.close(descriptor)
            descriptor = child
        yield descriptor
    finally:
        os.close(descriptor)


def read_checkout(name, scan_all=False):
    with checkout_entry(name) as descriptor:
        if not stat.S_ISREG(os.fstat(descriptor).st_mode):
            raise ValueError(name)
        with os.fdopen(os.dup(descriptor), 'rb') as handle:
            head = handle.read(256)
            kind = classify(name, lambda: first_line(head))
            return kind, head + handle.read() if kind is not None or scan_all else None


def first_line(data):
    return data.split(b'\n', 1)[0].decode('utf-8', errors='replace')


def classify(path, head):
    if path.startswith(SKIPPED_PREFIXES):
        return None
    pure = PurePosixPath(path)
    if path.startswith(FIXTURES_PREFIX) and pure.suffix not in CODE_EXTENSIONS:
        return None
    if pure.suffix == '.py':
        return 'python'
    if pure.suffix == '.sh' or path.startswith(SHELL_STARTUP_PREFIX):
        return 'shell'
    if pure.suffix == '.ps1':
        return 'powershell'
    if pure.suffix == '.md':
        return 'markdown'
    if pure.suffix in CONFIG_KINDS:
        return CONFIG_KINDS[pure.suffix]
    if pure.name in DATA_NAMES or path in DATA_PATHS:
        return 'data'
    line = head()
    for shebang, kind in ((PYTHON_SHEBANG, 'python'), (SHELL_SHEBANG, 'shell'), (POWERSHELL_SHEBANG, 'powershell')):
        if shebang.match(line):
            return kind
    return None


def shifted(comments, offset):
    return [dataclasses.replace(comment, line=comment.line + offset) for comment in comments]


def shell_comments(path, text):
    lexed = lex_shell(path, text)
    found = list(lexed.comments)
    for heredoc in lexed.heredocs:
        if heredoc.language == 'data':
            continue
        try:
            inner = code_comments(heredoc.language, path, heredoc.text)
        except (Unreadable, SyntaxError, tokenize.TokenError):
            found.append(Comment(path, heredoc.operator_line, 0, UNREADABLE_BODY, ''))
            continue
        found.extend(shifted(inner, heredoc.body_line - 1))
    return found


def code_comments(language, path, text):
    if language == 'python':
        return python_comments(path, text)
    if language == 'shell':
        return shell_comments(path, text)
    return lex_powershell(path, text).comments


def collect(path, kind, text):
    if kind in ('python', 'shell', 'powershell'):
        return code_comments(kind, path, text)
    if kind == 'markdown':
        return markdown_comments(path, text)
    return config_comments(path, kind, text)


def check_file(path, kind, data):
    try:
        text = data.decode('utf-8').replace('\r\n', '\n').replace('\r', '\n')
        comments = collect(path, kind, text)
    except Unreadable as failure:
        return [(failure.line, 0, UNREADABLE_FILE)]
    except Exception:
        return [(1, 0, UNREADABLE_FILE)]
    return [
        (c.line, c.column, UNREADABLE_BODY if c.text == UNREADABLE_BODY else
         'docstring' if c.docstring else '例外に当たらないコメント')
        for c in comments if not is_exception(c)
    ]


def comment_span(starts, comment):
    begin = starts[comment.line - 1] + comment.column
    return begin, begin + len(comment.text)


def render_lines(text, deletions, literal_lines, replacements):
    lines = text.split('\n')
    starts = line_starts(text)
    keep = [True] * len(text)
    for begin, end in deletions:
        keep[begin:end] = [False] * (end - begin)
    out = []
    carried = None
    number = 1
    while number <= len(lines):
        if carried is None and number in replacements:
            end_line, body = replacements[number]
            out.extend(body)
            number = end_line
            continue
        begin = starts[number - 1]
        stop = begin + len(lines[number - 1])
        piece = ''.join(text[index] for index in range(begin, stop) if keep[index])
        edited = len(piece) != stop - begin
        if carried is None:
            literal = number in literal_lines
        else:
            piece = carried[0] + piece
            literal = carried[1]
            edited = True
        if stop < len(text) and not keep[stop]:
            carried = (piece, literal)
            number += 1
            continue
        carried = None
        number += 1
        if not literal:
            if edited:
                piece = piece.rstrip()
            if not piece.strip():
                continue
        out.append(piece)
    return out


def normalize_lexed(path, text, lexed):
    starts = line_starts(text)
    deletions = [comment_span(starts, comment) for comment in lexed.comments if not is_exception(comment)]
    replacements = {}
    for heredoc in lexed.heredocs:
        if heredoc.language == 'data' or heredoc.body_line == heredoc.end_line:
            continue
        try:
            body = normalize_code(heredoc.language, path, heredoc.text)
        except (SyntaxError, tokenize.TokenError):
            raise Unreadable(heredoc.operator_line)
        replacements[heredoc.body_line] = (heredoc.end_line, body.split('\n')[:-1])
    return render_lines(text, deletions, lexed.literal_lines, replacements)


def normalize_python(path, text):
    comments = python_comments(path, text)
    removable = {(c.line, c.column) for c in comments if not c.docstring and not is_exception(c)}
    docstrings = {(c.line, c.column) for c in comments if c.docstring}
    out = []
    current = []
    only_comments = True
    docstring = False
    depth = 0
    for token in tokenize.generate_tokens(io.StringIO(text).readline):
        kind = token.type
        if kind == tokenize.COMMENT:
            if token.start not in removable:
                current.append(token.string)
        elif kind == tokenize.NL:
            if current and only_comments:
                out.append('  ' * depth + ' '.join(current))
                current = []
        elif kind == tokenize.INDENT:
            depth += 1
        elif kind == tokenize.DEDENT:
            depth -= 1
        elif kind in (tokenize.NEWLINE, tokenize.ENDMARKER):
            if current and not docstring:
                out.append('  ' * depth + ' '.join(current))
            current = []
            only_comments = True
            docstring = False
        else:
            if only_comments and token.start in docstrings:
                docstring = True
            only_comments = False
            current.append(token.string)
    return ''.join(line + '\n' for line in out)


def normalize_config(path, kind, text):
    whole = set()
    trailing = {}
    for comment in config_comments(path, kind, text):
        if is_exception(comment):
            continue
        if comment.source[:comment.column].strip():
            trailing[comment.line] = comment.column
        else:
            whole.add(comment.line)
    out = []
    for number, line in enumerate(text.split('\n'), 1):
        if number in whole:
            continue
        if number in trailing:
            line = line[:trailing[number]].rstrip()
        out.append(line)
    return '\n'.join(out)


def normalize_code(language, path, text):
    if language == 'python':
        return normalize_python(path, text)
    if language == 'shell':
        lexed = lex_shell(path, text)
    else:
        lexed = lex_powershell(path, text)
    return ''.join(line + '\n' for line in normalize_lexed(path, text, lexed))


def normalize(path, kind, text):
    if kind in ('python', 'shell', 'powershell'):
        return normalize_code(kind, path, text)
    return normalize_config(path, kind, text)


def tracked_files(pathspecs):
    result = subprocess.run(['git', 'ls-files', '-z', '--', *pathspecs], cwd=ROOT, capture_output=True, check=True)
    return [name for name in result.stdout.decode('utf-8').split('\0') if name]


def resolve_targets(arguments):
    if not arguments:
        return tracked_files(['.']), None
    targets = []
    for argument in arguments:
        try:
            relative = relative_path(argument)
        except ValueError:
            return None, f'{argument}: リポジトリの外のパス'
        try:
            with checkout_entry(relative) as descriptor:
                mode = os.fstat(descriptor).st_mode
        except FileNotFoundError:
            return None, f'{argument}: パスがない'
        except OSError:
            return None, f'{relative}: {UNSAFE_PATH}'
        if stat.S_ISREG(mode):
            targets.append(relative)
        elif stat.S_ISDIR(mode):
            targets.extend(tracked_files([relative]))
        else:
            return None, f'{relative}: {UNSAFE_PATH}'
    return targets, None


def run_git(arguments):
    return subprocess.run(['git', *arguments], cwd=ROOT, capture_output=True)


def relative_path(argument):
    return Path(os.path.abspath(argument)).relative_to(ROOT).as_posix()


def same_pathspecs(arguments):
    specs = []
    for argument in arguments:
        try:
            name = relative_path(argument)
        except ValueError:
            return None, f'{argument}: リポジトリの外のパス'
        try:
            with checkout_entry(name) as descriptor:
                mode = os.fstat(descriptor).st_mode
                if not (stat.S_ISREG(mode) or stat.S_ISDIR(mode)):
                    return None, f'{name}: {UNSAFE_PATH}'
        except FileNotFoundError:
            pass
        except OSError:
            return None, f'{name}: {UNSAFE_PATH}'
        specs.append(name)
    return specs, None


def lines_of(text):
    if not text:
        return []
    lines = text.split('\n')
    return lines[:-1] if text.endswith('\n') else lines


def side_text(name, kind, data):
    if data is None:
        return ''
    text = data.decode('utf-8')
    return text if kind is None else normalize(name, kind, text)


def same(arguments):
    if not arguments or arguments[0].startswith('-'):
        print(USAGE, file=sys.stderr)
        return 2
    base = arguments[0]
    if run_git(['rev-parse', '--verify', '--quiet', f'{base}^{{commit}}']).returncode != 0:
        print(f'{base}: 比べる元のコミットがない', file=sys.stderr)
        return 2
    specs, error = same_pathspecs(arguments[1:])
    if error:
        print(error, file=sys.stderr)
        return 2
    listed = run_git(['ls-tree', '-r', '-z', '--name-only', base, '--', *(specs or ['.'])])
    names = set(tracked_files(specs or ['.']))
    names.update(name for name in listed.stdout.decode('utf-8').split('\0') if name)
    differing = False
    for name in sorted(names):
        shown = run_git(['show', f'{base}:{name}'])
        old = shown.stdout if shown.returncode == 0 else None
        old_kind = classify(name, lambda: first_line(old[:256])) if old is not None else None
        try:
            new_kind, new = read_checkout(name, scan_all=old_kind is not None)
        except FileNotFoundError:
            new_kind, new = None, None
        except (OSError, ValueError):
            print(f'FAIL comments: {name}:1: {UNSAFE_PATH}', file=sys.stderr)
            differing = True
            continue
        if (old_kind is None and new_kind is None) or 'markdown' in (old_kind, new_kind):
            continue
        try:
            before = side_text(name, old_kind, old)
            after = side_text(name, new_kind, new)
        except Exception:
            print(f'FAIL comments: {name}: {UNREADABLE_FILE}', file=sys.stderr)
            differing = True
            continue
        diff = list(difflib.unified_diff(lines_of(before), lines_of(after), f'a/{name}', f'b/{name}', lineterm=''))
        if diff:
            differing = True
            print('\n'.join(diff))
    return 1 if differing else 0


def main(arguments):
    if arguments and arguments[0] == 'same':
        return same(arguments[1:])
    if any(argument.startswith('-') for argument in arguments):
        print(USAGE, file=sys.stderr)
        return 2
    try:
        targets, error = resolve_targets(arguments)
    except (OSError, subprocess.CalledProcessError, UnicodeDecodeError):
        print('FAIL comments: ファイルの一覧を読めない', file=sys.stderr)
        return 2
    if error:
        print(error, file=sys.stderr)
        return 2
    failures = []
    for path in sorted(set(targets)):
        try:
            kind, data = read_checkout(path)
        except FileNotFoundError:
            continue
        except (OSError, ValueError):
            failures.append(f'FAIL comments: {path}:1: {UNSAFE_PATH}')
            continue
        if kind is not None:
            for line, _, diagnostic in sorted(check_file(path, kind, data)):
                failures.append(f'FAIL comments: {path}:{line}: {diagnostic}')
    if failures:
        print('\n'.join(failures), file=sys.stderr)
        return 1
    print('PASS comments')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
