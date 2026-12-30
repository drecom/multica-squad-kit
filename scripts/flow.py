#!/usr/bin/env python3
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
DEFINITION = 'common/flow.json'
MANUAL = 'manual.md'
HEADING = '## タスクが進む流れ'
SHAPES = {'step': '[{}]', 'decision': '{{{}}}'}
ACTORS = ('decide', 'leader', 'human')
STAGE_KEYS = {'id', 'label', 'shape'}
TRANSITION_KEYS = {'id', 'from', 'to', 'when', 'by', 'diagram'}
ID_RE = re.compile(r'[a-z][a-z0-9_]*')
FENCE_RE = re.compile(r'\s*(`{3,}|~{3,})(.*)')


class FlowError(Exception):
    pass


def entries(definition, name, keys):
    items = definition.get(name) if isinstance(definition, dict) else None
    if not isinstance(items, list) or not items:
        raise FlowError(f'{DEFINITION}: {name} は 1 件以上の配列にしてください')
    seen = set()
    for number, item in enumerate(items, 1):
        where = f'{DEFINITION}: {name} の {number} 件目'
        if not isinstance(item, dict) or set(item) != keys:
            raise FlowError(f'{where}: 欄は {"・".join(sorted(keys))} にしてください')
        for key, value in item.items():
            expected = bool if key == 'diagram' else str
            if not isinstance(value, expected):
                raise FlowError(f'{where}: {key} のデータ型が違います')
        if not ID_RE.fullmatch(item['id']):
            raise FlowError(f'{where}: id は小文字の英数字と _ にしてください: {item["id"]}')
        if item['id'] in seen:
            raise FlowError(f'{where}: id が重なっています: {item["id"]}')
        seen.add(item['id'])
    return items


def load():
    try:
        definition = json.loads((ROOT / DEFINITION).read_text(encoding='utf-8'))
    except (OSError, ValueError) as error:
        raise FlowError(f'{DEFINITION} を読めません: {error}') from None
    stages = entries(definition, 'stages', STAGE_KEYS)
    transitions = entries(definition, 'transitions', TRANSITION_KEYS)
    for stage in stages:
        if stage['shape'] not in SHAPES:
            raise FlowError(f'{DEFINITION}: {stage["id"]} の shape は {"・".join(SHAPES)} のどれかにしてください')
    known = {stage['id'] for stage in stages}
    for transition in transitions:
        for key in ('from', 'to'):
            if transition[key] not in known:
                raise FlowError(f'{DEFINITION}: {transition["id"]} の {key} が工程にありません: {transition[key]}')
        if transition['by'] not in ACTORS:
            raise FlowError(f'{DEFINITION}: {transition["id"]} の by は {"・".join(ACTORS)} のどれかにしてください')
    return stages, transitions


def diagram(stages, transitions):
    shapes = {stage['id']: SHAPES[stage['shape']].format(stage['label']) for stage in stages}

    def node(name):
        return name + shapes.pop(name, '')

    lines = ['flowchart TD']
    for transition in transitions:
        if not transition['diagram']:
            continue
        source = node(transition['from'])
        arrow = f'-- {transition["when"]} -->' if transition['when'] else '-->'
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


def check():
    expected = diagram(*load())
    actual = manual_diagram()
    if actual == expected:
        return
    report = [f'{MANUAL} の「{HEADING}」の図が {DEFINITION} と合いません']
    report += [f'定義にない行: {line.strip()}' for line in (Counter(actual) - Counter(expected)).elements()]
    report += [f'図にない行: {line.strip()}' for line in (Counter(expected) - Counter(actual)).elements()]
    if len(report) == 1:
        report.append('行の順が定義と違います')
    report.append('python3 scripts/flow.py render の出力で、図を置き換えてください')
    raise FlowError('\n'.join(report))


def render():
    print('\n'.join(['```mermaid', *diagram(*load()), '```']))


def main():
    parser = argparse.ArgumentParser(prog='flow.py', description='遷移の定義から図を作り、照合する')
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('render', help=f'{DEFINITION} から {MANUAL} の図を作って出力する')
    commands.add_parser('check', help=f'{MANUAL} の図が {DEFINITION} と合うかを照合する')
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
