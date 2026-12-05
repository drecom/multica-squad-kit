#!/usr/bin/env python3
import ast
import bisect
import fnmatch
import io
import re
import subprocess
import sys
import tokenize
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent

USAGE = 'usage: check-comments.py [<パス>…]'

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
LICENSE_NOTICE = re.compile(r'(?:#|<!--)\s*(?:SPDX-License-Identifier:|Copyright)')

TRIPLE_QUOTES = ('"""', "'''")


@dataclass(frozen=True)
class Comment:
    path: str
    line: int
    column: int
    text: str
    source: str


def is_shebang(comment):
    return comment.line == 1 and comment.column == 0 and comment.text.startswith('#!')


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


def is_license_notice(comment):
    return LICENSE_NOTICE.match(comment.text) is not None


EXCEPTIONS = (
    ('シバン', is_shebang),
    ('lint の抑止', is_lint_suppression),
    ('ひな形の条件の行', is_template_condition),
    ('管理のマーク', is_managed_mark),
    ('Actions のピンの版', is_actions_pin_version),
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
            found.append(Comment(path, row, column, token.string, lines[row - 1]))
    for node in ast.walk(ast.parse(text)):
        if not isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        first = node.body[0] if node.body else None
        if isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant) and isinstance(first.value.value, str):
            source = lines[first.lineno - 1]
            column = len(source.encode('utf-8')[:first.col_offset].decode('utf-8'))
            found.append(Comment(path, first.lineno, column, source[column:], source))
    return found


def trailing_comment(line, kind, triple):
    quote = triple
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
        if char in '"\'' and (kind == 'toml' or index == 0 or line[index - 1] in ' \t[{,'):
            quote = char
            index += 1
            continue
        if char == '#' and (kind == 'toml' or index == 0 or line[index - 1] in ' \t'):
            return index, None
        index += 1
    return None, quote if quote in TRIPLE_QUOTES else None


def config_comments(path, kind, text):
    found = []
    triple = None
    for number, line in enumerate(text.split('\n'), 1):
        stripped = line.lstrip()
        if triple is None and stripped.startswith('#'):
            column = len(line) - len(stripped)
            found.append(Comment(path, number, column, line[column:], line))
            continue
        if kind in ('yaml', 'toml'):
            column, triple = trailing_comment(line, kind, triple)
            if column is not None:
                found.append(Comment(path, number, column, line[column:], line))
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


def read_head(file):
    with file.open('rb') as handle:
        return handle.read(256).split(b'\n', 1)[0].decode('utf-8', errors='replace')


def classify(path, file):
    if path.startswith(SKIPPED_PREFIXES):
        return None
    pure = PurePosixPath(path)
    if path.startswith(FIXTURES_PREFIX) and pure.suffix not in CODE_EXTENSIONS:
        return None
    if pure.suffix == '.py':
        return 'python'
    if pure.suffix == '.md':
        return 'markdown'
    if pure.suffix in CONFIG_KINDS:
        return CONFIG_KINDS[pure.suffix]
    if pure.name in DATA_NAMES or path in DATA_PATHS:
        return 'data'
    if pure.suffix == '' and PYTHON_SHEBANG.match(read_head(file)):
        return 'python'
    return None


def collect(path, kind, text):
    if kind == 'python':
        return python_comments(path, text)
    if kind == 'markdown':
        return markdown_comments(path, text)
    return config_comments(path, kind, text)


def check_file(path, file):
    kind = classify(path, file)
    if kind is None:
        return []
    try:
        text = file.read_text(encoding='utf-8')
        comments = collect(path, kind, text)
    except (UnicodeDecodeError, SyntaxError, tokenize.TokenError):
        return [(1, 0, '読めないファイル')]
    return [(c.line, c.column, c.text.split('\n')[0]) for c in comments if not is_exception(c)]


def tracked_files(pathspecs):
    result = subprocess.run(['git', 'ls-files', '-z', '--', *pathspecs], cwd=ROOT, capture_output=True, check=True)
    return [name for name in result.stdout.decode('utf-8').split('\0') if name]


def resolve_targets(arguments):
    if not arguments:
        return tracked_files(['.']), None
    targets = []
    for argument in arguments:
        file = Path(argument).resolve()
        try:
            relative = file.relative_to(ROOT).as_posix()
        except ValueError:
            return None, f'{argument}: リポジトリの外のパス'
        if file.is_file():
            targets.append(relative)
        elif file.is_dir():
            targets.extend(tracked_files([relative]))
        else:
            return None, f'{argument}: パスがない'
    return targets, None


def main(arguments):
    if any(argument.startswith('-') for argument in arguments):
        print(USAGE, file=sys.stderr)
        return 2
    try:
        targets, error = resolve_targets(arguments)
    except (OSError, subprocess.CalledProcessError, UnicodeDecodeError) as failure:
        print(f'FAIL comments: ファイルの一覧を読めない: {failure}', file=sys.stderr)
        return 2
    if error:
        print(error, file=sys.stderr)
        return 2
    failures = []
    for path in sorted(set(targets)):
        file = ROOT / path
        if not file.is_file():
            continue
        for line, _, text in sorted(check_file(path, file)):
            failures.append(f'FAIL comments: {path}:{line}: {text}')
    if failures:
        print('\n'.join(failures), file=sys.stderr)
        return 1
    print('PASS comments')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
