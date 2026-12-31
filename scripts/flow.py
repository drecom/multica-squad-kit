#!/usr/bin/env python3
import argparse
import ast
from collections import Counter
from itertools import zip_longest
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
DEFINITION = 'common/flow.json'
MANUAL = 'manual.md'
DECIDE = 'common/monitor/squad-review-next'
TABLE = 'common/skills/squad-handoff/references/leader-review-stuck.md'
HEADING = '## タスクが進む流れ'
TABLE_HEADING = '## `decide` が決められないときの理由'
TABLE_HEADER = '| 理由の行 | すること |'
CATCH_ALL = '上のどれでもない'
ORCHESTRATOR = 'common/agents/orchestrator.md'
REFERENCES = 'common/skills/squad-handoff/references'
NOT_A_TRANSITION = 'なし（説明）'
TRIGGERS = {
    'squad-task-state stage': 'stage',
    'squad-usage-wait pick': 'pick',
    'squad-review-next request': 'request',
    'squad-review-next diagnose': 'diagnose',
    'squad-review-next failure': 'failure',
}
SUBCOMMANDS = {
    'multica issue': ('cancel-task', 'get', 'rerun', 'run-messages', 'runs'),
    'multica issue comment': ('list',),
    'multica issue label': ('add',),
    'multica issue metadata': ('delete', 'set'),
    'multica issue wakeup': ('create',),
    'squad-card': ('choice', 'count', 'merge'),
    'squad-pr-watch': (
        'base-only', 'ci', 'ci-held', 'ci-now', 'ci-wait', 'ci-wait-clear', 'condition-check', 'condition-version',
        'conflicts', 'conflicts-check', 'design-version', 'link-check', 'unlinked', 'update-branch',
    ),
    'squad-review-next': ('check', 'decide', 'verify'),
    'squad-review-wait': ('notice', 'proceed', 'recover', 'report', 'retry', 'status', 'watch'),
    'squad-run-cut': ('request-state', 'state'),
    'squad-task-state': ('decision', 'forks', 'now', 'show'),
    'squad-usage-wait': ('answer',),
}
WHOLE_COMMANDS = (
    'squad-dispatch-pick', 'squad-handoff', 'squad-pr-link', 'squad-preflight', 'squad-task-post', 'squad-task-read',
)
STAGE_MARKS = ('▶', '✅', '⏭')
SHAPES = {'step': '[{}]', 'decision': '{{{}}}'}
ACTORS = ('decide', 'leader', 'human')
REASON_ACTORS = ('decide', 'script')
STAGE_KEYS = {'id', 'label', 'shape'}
TRANSITION_KEYS = {'id', 'from', 'to', 'when', 'by', 'action', 'diagram'}
REASON_KEYS = {'text', 'by', 'table'}
BOOL_KEYS = ('diagram', 'table')
OUTPUTS = {'out': ('emit', 'link_failure'), 'emit': ('stop', 'advance')}
UNREAD = ('Unread', 'Unrecognized')
ID_RE = re.compile(r'[a-z][a-z0-9_]*')
DECIDE_RE = re.compile(r"""^read -r -d '' DECIDE_PY <<'DECIDEPY' \|\| true\n(.*?)\n^DECIDEPY$""", re.M | re.S)
FENCE_RE = re.compile(r'\s*(`{3,}|~{3,})(.*)')
ITEM_RE = re.compile(r'\s*(?:[-*+]|\d+\.) ')
MARK_RE = re.compile(r'\s*遷移: (.+?)\s*')
COMMAND_RE = re.compile(
    r'(?<![\w/.-])(squad-[a-z0-9]+(?:-[a-z0-9]+)*|multica issue(?: (?:comment|label|metadata|wakeup))?)'
    r'(?: +([a-z][a-z0-9-]*))?(?![\w-])',
    re.ASCII,
)
ARGUMENT_RE = re.compile(r"<[^<>]*>|'[^']*'|[^\s'<>]+")


class FlowError(Exception):
    pass


def strings(value):
    return isinstance(value, list) and all(isinstance(item, str) and item for item in value)


def typed(key, value):
    if key in BOOL_KEYS:
        return isinstance(value, bool)
    if key == 'action':
        return strings(value)
    if key == 'from' and isinstance(value, list):
        return bool(value) and strings(value)
    return isinstance(value, str)


def sources(transition):
    return transition['from'] if isinstance(transition['from'], list) else [transition['from']]


def entries(definition, name, keys, unique='id'):
    items = definition.get(name) if isinstance(definition, dict) else None
    if not isinstance(items, list) or not items:
        raise FlowError(f'{DEFINITION}: {name} は 1 件以上の配列にしてください')
    seen = set()
    for number, item in enumerate(items, 1):
        where = f'{DEFINITION}: {name} の {number} 件目'
        if not isinstance(item, dict) or set(item) != keys:
            raise FlowError(f'{where}: 欄は {"・".join(sorted(keys))} にしてください')
        for key, value in item.items():
            if not typed(key, value):
                raise FlowError(f'{where}: {key} のデータ型が違います')
        value = item[unique]
        if unique == 'id' and not ID_RE.fullmatch(value):
            raise FlowError(f'{where}: id は小文字の英数字と _ にしてください: {value}')
        if value in seen:
            raise FlowError(f'{where}: {unique} が重なっています: {value}')
        seen.add(value)
    return items


def load():
    try:
        definition = json.loads((ROOT / DEFINITION).read_text(encoding='utf-8'))
    except (OSError, ValueError) as error:
        raise FlowError(f'{DEFINITION} を読めません: {error}') from None
    stages = entries(definition, 'stages', STAGE_KEYS)
    transitions = entries(definition, 'transitions', TRANSITION_KEYS)
    reasons = entries(definition, 'reasons', REASON_KEYS, 'text')
    for stage in stages:
        if stage['shape'] not in SHAPES:
            raise FlowError(f'{DEFINITION}: {stage["id"]} の shape は {"・".join(SHAPES)} のどれかにしてください')
    known = {stage['id'] for stage in stages}
    for transition in transitions:
        for key, names in (('from', sources(transition)), ('to', [transition['to']])):
            for name in names:
                if name not in known:
                    raise FlowError(f'{DEFINITION}: {transition["id"]} の {key} が工程にありません: {name}')
        if transition['by'] not in ACTORS:
            raise FlowError(f'{DEFINITION}: {transition["id"]} の by は {"・".join(ACTORS)} のどれかにしてください')
    for reason in reasons:
        if reason['by'] not in REASON_ACTORS:
            raise FlowError(f'{DEFINITION}: {reason["text"]} の by は {"・".join(REASON_ACTORS)} のどれかにしてください')
        if reason['by'] == 'script' and not reason['table']:
            raise FlowError(f'{DEFINITION}: {reason["text"]} は by が script なので、table を true にしてください')
    return stages, transitions, reasons


def diagram(stages, transitions):
    shapes = {stage['id']: SHAPES[stage['shape']].format(stage['label']) for stage in stages}

    def node(name):
        return name + shapes.pop(name, '')

    lines = ['flowchart TD']
    for transition in transitions:
        if not transition['diagram']:
            continue
        arrow = f'-- {transition["when"]} -->' if transition['when'] else '-->'
        for name in sources(transition):
            source = node(name)
            lines.append(f'  {source} {arrow} {node(transition["to"])}')
    return lines


def manual_diagram():
    try:
        text = (ROOT / MANUAL).read_text(encoding='utf-8')
    except (OSError, ValueError) as error:
        raise FlowError(f'{MANUAL} を読めません: {error}') from None
    blocks, sections, inside, fence, block = [], 0, False, '', None
    for line in text.splitlines():
        found = FENCE_RE.fullmatch(line)
        if fence:
            if found and found[1].startswith(fence) and not found[2].strip():
                fence, block = '', None
            elif block is not None:
                block.append(line)
        elif found:
            fence = found[1]
            if inside and found[2].strip() == 'mermaid':
                block = []
                blocks.append(block)
        elif line.startswith('## '):
            inside = line.rstrip() == HEADING
            sections += inside
    if sections != 1 or len(blocks) != 1:
        raise FlowError(f'{MANUAL}: 「{HEADING}」のセクションを 1 つ置き、その中の mermaid の図を 1 つにしてください')
    return blocks[0]


def read(name):
    try:
        return (ROOT / name).read_text(encoding='utf-8')
    except (OSError, ValueError) as error:
        raise FlowError(f'{name} を読めません: {error}') from None


def literal(node):
    return node.value if isinstance(node, ast.Constant) and isinstance(node.value, str) and node.value else None


def decide_outputs():
    text = read(DECIDE)
    found = list(DECIDE_RE.finditer(text))
    if len(found) != 1:
        raise FlowError(f'{DECIDE}: DECIDE_PY の埋め込みを 1 つにしてください')
    offset = text.count('\n', 0, found[0].start(1))
    try:
        tree = ast.parse(found[0][1])
    except SyntaxError as error:
        raise FlowError(f'{DECIDE}:{offset + error.lineno}: DECIDE_PY を読めません: {error.msg}') from None
    ids, reasons, problems, called = set(), set(), [], set()

    def problem(node, message):
        problems.append(f'{DECIDE}:{offset + node.lineno}: {message}')

    def visit(node, function, caught):
        if isinstance(node, ast.FunctionDef):
            function = node.name
        if isinstance(node, ast.ExceptHandler) and node.name:
            kinds = node.type.elts if isinstance(node.type, ast.Tuple) else [node.type]
            if all(isinstance(kind, ast.Name) and kind.id in UNREAD for kind in kinds):
                caught = caught | {node.name}
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
            name = node.func.id
            called.add(node.func)
            first = node.args[0] if node.args else None
            if name in OUTPUTS and function not in OUTPUTS[name]:
                problem(node, f'関数を通さない出力です: {name}')
            elif name == 'advance':
                passed = [literal(argument) for argument in node.args[1:]]
                if not passed or None in passed or node.keywords:
                    problem(node, '遷移の ID が文字列ではありません')
                ids.update(value for value in passed if value)
            elif name == 'stop' or name in UNREAD:
                if literal(first):
                    reasons.add(first.value)
                elif not (name == 'stop' and isinstance(first, ast.Attribute) and first.attr == 'reason'
                          and isinstance(first.value, ast.Name) and first.value.id in caught):
                    problem(node, '理由が文字列ではありません')
        if isinstance(node, ast.Name) and isinstance(node.ctx, ast.Load) and node not in called:
            if node.id in (*OUTPUTS, 'stop', 'advance'):
                problem(node, f'関数を通さない出力です: {node.id} を呼ばずに使っています')
        if function != 'out':
            if isinstance(node, ast.Attribute) and node.attr in ('stdout', '__stdout__'):
                problem(node, f'関数を通さない出力です: {node.attr}')
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == 'print':
                if not any(keyword.arg == 'file' and ast.unparse(keyword.value) == 'sys.stderr' for keyword in node.keywords):
                    problem(node, '関数を通さない出力です: print')
        for child in ast.iter_child_nodes(node):
            visit(child, function, caught)

    visit(tree, None, frozenset())
    return ids, reasons, problems


def table_reasons():
    found, sections, inside, table = [], 0, False, False
    for line in read(TABLE).splitlines():
        if line.startswith('## '):
            inside = line.rstrip() == TABLE_HEADING
            sections += inside
            table = False
        elif inside and line.rstrip() == TABLE_HEADER:
            table = True
        elif table and not line.startswith('|'):
            table = False
        elif table and not line.startswith('| ---'):
            found.append(line.split('|')[1].strip())
    if sections != 1 or not found:
        raise FlowError(f'{TABLE}: 「{TABLE_HEADING}」のセクションを 1 つ置き、その中に理由の表を置いてください')
    listed = [text.split('（<')[0] for cell in found if cell != CATCH_ALL for text in re.findall(r'`([^`]+)`', cell)]
    return listed, found.count(CATCH_ALL)


def differences(found, defined, extra, missing):
    report = [f'{extra}: {value}' for value in sorted((Counter(found) - Counter(defined)).elements())]
    return report + [f'{missing}: {value}' for value in sorted((Counter(defined) - Counter(found)).elements())]


def check_diagram(stages, transitions):
    expected = diagram(stages, transitions)
    actual = manual_diagram()
    if actual == expected:
        return []
    report = [f'{MANUAL} の「{HEADING}」の図が {DEFINITION} と合いません']
    report += [f'定義にない行: {line.strip()}' for line in (Counter(actual) - Counter(expected)).elements()]
    report += [f'図にない行: {line.strip()}' for line in (Counter(expected) - Counter(actual)).elements()]
    if len(report) == 1:
        report.append('行の順が定義と違います')
    report.append('python3 scripts/flow.py render の出力で、図を置き換えてください')
    return report


def check_decide(transitions, reasons):
    ids, passed, report = decide_outputs()
    wanted = [transition['id'] for transition in transitions if transition['by'] == 'decide']
    report += differences(ids, wanted, '定義にない遷移', 'decide が渡していない遷移')
    wanted = [reason['text'] for reason in reasons if reason['by'] == 'decide']
    return report + differences(passed, wanted, '定義にない理由', 'decide が渡していない理由')


def check_table(reasons):
    listed, catch_all = table_reasons()
    wanted = [reason['text'] for reason in reasons if reason['table']]
    report = differences(listed, wanted, f'{TABLE} の表にあって定義にない理由', f'定義にあって {TABLE} の表にない理由')
    if catch_all != 1:
        report.append(f'{TABLE} の表の「{CATCH_ALL}」の行を 1 つにしてください')
    return report


def operation(kind, rest):
    words = ARGUMENT_RE.findall(rest.split('`')[0])
    if kind == 'stage':
        return f'stage {words[1]} {words[2]}' if len(words) > 2 and words[2] in STAGE_MARKS else kind
    if kind == 'pick' and len(words) > 1:
        return f'pick {words[1]}'
    return kind


def commands(line):
    for found in COMMAND_RE.finditer(line):
        command, subcommand = found[1], found[2]
        if command.startswith('multica ') or command in SUBCOMMANDS:
            if not subcommand:
                continue
            name = f'{command} {subcommand}'
            known = subcommand in SUBCOMMANDS.get(command, ())
        else:
            name = command
            known = command in WHOLE_COMMANDS
        yield name, known, line[found.end():]


def blocks(text):
    lines, fence, blank, marked = [], '', False, False
    for number, line in enumerate(text.splitlines(), 1):
        mark = None if fence else MARK_RE.fullmatch(line)
        if mark:
            lines.append((number, None, mark[1]))
            marked = True
            continue
        if not line.strip():
            blank = blank or not fence
            continue
        found = FENCE_RE.fullmatch(line)
        starts = not fence and (blank or found or line.startswith('#') or ITEM_RE.match(line))
        if lines and (starts or marked):
            yield lines
            lines, marked = [], False
        blank = False
        if fence:
            if found and found[1].startswith(fence) and not found[2].strip():
                fence = ''
                continue
        elif found:
            fence = found[1]
            continue
        lines.append((number, line, None))
    if lines:
        yield lines


def check_procedures(transitions):
    actions = {transition['id']: transition['action'] for transition in transitions}
    files = [ORCHESTRATOR] + sorted(f'{REFERENCES}/{path.name}' for path in (ROOT / REFERENCES).glob('leader-*.md'))
    seen, report = set(), []
    for file in files:
        for block in blocks(read(file)):
            operations, marks = [], []
            for number, line, mark in block:
                if mark:
                    marks.append((number, mark))
                    continue
                for name, known, rest in commands(line):
                    if name in TRIGGERS:
                        operations.append((number, operation(TRIGGERS[name], rest)))
                    elif not known:
                        report.append(f'{file}:{number}: 遷移を起こす・起こさないの一覧にないコマンドです: {name}')
            for found, marked in zip_longest(operations, marks):
                if marked is None:
                    report.append(f'{file}:{found[0]}: 遷移: の行がありません: {found[1]}')
                elif found is None:
                    report.append(f'{file}:{marked[0]}: 遷移: の行に当たる操作がありません: {marked[1]}')
                elif marked[1] == NOT_A_TRANSITION:
                    continue
                elif marked[1] not in actions:
                    report.append(f'{file}:{marked[0]}: 定義にない遷移: {marked[1]}')
                elif found[1] not in actions[marked[1]]:
                    report.append(f'{file}:{found[0]}: {marked[1]} の action にない操作です: {found[1]}')
                else:
                    seen.add((marked[1], found[1]))
    return report + [
        f'{DEFINITION}: {name} の action の操作が手順にありません: {value}'
        for name, values in actions.items() for value in values if (name, value) not in seen
    ]


def check():
    stages, transitions, reasons = load()
    report = check_diagram(stages, transitions) + check_decide(transitions, reasons) + check_table(reasons)
    report += check_procedures(transitions)
    if report:
        raise FlowError('\n'.join(report))


def render():
    stages, transitions, _ = load()
    print('\n'.join(['```mermaid', *diagram(stages, transitions), '```']))


def main():
    parser = argparse.ArgumentParser(prog='flow.py', description='遷移の定義から図を作り、図と decide と理由の表とリーダーの手順を照合する')
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('render', help=f'{DEFINITION} から {MANUAL} の図を作って出力する')
    commands.add_parser('check', help=f'{MANUAL} の図、decide の出力、理由の表、リーダーの手順が {DEFINITION} と合うかを照合する')
    command = parser.parse_args().command
    try:
        check() if command == 'check' else render()
    except FlowError as error:
        for line in str(error).split('\n'):
            print(f'FAIL flow: {line}', file=sys.stderr)
        return 1
    if command == 'check':
        print('PASS flow')
    return 0


if __name__ == '__main__':
    sys.exit(main())
