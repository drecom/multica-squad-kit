#!/usr/bin/env python3
import collections
import re
import sys
from pathlib import Path


DESCRIPTION = """毎回読む文の大きさと、分ける前の本文の行が残っていることを確認する。

使い方: base-size-check.py (size|lines|roles|report|normalize) <原本の根> <フィクスチャのディレクトリ>

size: tests/fixtures/base-size/limits.tsv（列は 種類・名前・上限・扱い・理由）の上限を見る。
  skill 行は common/skills/squad-handoff/SKILL.md のバイト数、role 行は
  common/agents/<ロール>.md と SKILL.md のバイト数の和、scene 行（名前は * の 1 行）は、すべての索引
  （orchestrator.md の「場面と手順」、各ロールの「場面と読む所」、SKILL.md の「場面と参照の索引」）の
  表の 1 行が読む参照のバイト数の和である。表の前の文が名指す参照は、表のすべての行の和に足す。
  扱いが対象外の行は大きさを見ない。索引の読む所のファイルかセクションがなければ落ちる。
roles: role-lines.tsv（列は ロール・行）の分ける前の行が、そのロールの指示、SKILL.md、そのロールの索引が
  読む参照のどれかに残っているかを見る。字句を変えた行は role-lines-changed.tsv に理由を添えて載せる。
report: 種類・名前・大きさ・上限を 1 行ずつ、タブ区切りで出す。
lines: rule-lines.txt の行（分ける前の本文）が、SKILL.md と references/*.md に同じ数だけ
  残っているかを見る。減った行と増えた行は rule-lines-changed.tsv に理由を添えて載せる。
normalize: 根の SKILL.md と references/*.md を整えた行を 1 行ずつ出す（フィクスチャを作り直すとき用）。

失敗は標準エラーに FAIL の行で出し、終了コード 1 で終わる。
"""

SKILL = Path('common/skills/squad-handoff/SKILL.md')
REFS = Path('common/skills/squad-handoff/references')
AGENTS = Path('common/agents')
TREATMENTS = ('適用', '対象外')
KINDS = ('skill', 'role', 'scene')
INDEX_HEADINGS = ('場面と手順', '場面と読む所', '場面と参照の索引')
CONDITION = re.compile(r'<!-- (IF .*|ELSE|ENDIF.*) -->')
LIMIT_NOTE = '上限は上げない'
FAIL_TEXT = {
    'skill': '共通スキルの本体が {size} バイトで、上限 {limit} を超えた。'
             '上限は、どのロールも実行のたびに読む SKILL.md を小さく保つための値である。'
             '場面でだけ使う本文を references/ の参照へ移し、SKILL.md の「場面と参照の索引」に 1 行を足して直す。',
    'role': '毎回読む文が {size} バイトで、上限 {limit} を超えた。'
            '上限は、ロールが実行のたびに読む文（ロールの指示と SKILL.md）を小さく保つための値である。'
            '場面でだけ使う本文を references/ の参照へ移し、ロールの指示の索引（リーダーは「場面と手順」、ほかのロールは「場面と読む所」）に 1 行を足して直す。',
    'scene': '1 つの場面で読む量が {size} バイトで、上限 {limit} を超えた。'
             '上限は、1 つの場面で読む参照の量を小さく保つための値である。'
             '場面を分けるか、使わない本文を別の参照へ分けて直す。',
}


def normalize(text, roles=False):
    out = []
    fenced = False
    for raw in text.split('\n'):
        line = raw.rstrip()
        stripped = line.lstrip()
        if not stripped:
            continue
        if stripped.startswith('```'):
            fenced = not fenced
            continue
        if re.fullmatch(r'\|?[\s:|-]+\|?', stripped) and '-' in stripped and '|' in stripped:
            continue
        if roles:
            if CONDITION.fullmatch(stripped):
                continue
            if not fenced and re.match(r'#+ ', line):
                continue
        line = re.sub(r'^#+ ', '', line)
        out.append(line)
    return out


def after_lines(root):
    files = [root / SKILL] + sorted((root / REFS).glob('*.md'))
    lines = []
    for f in files:
        lines.extend(normalize(f.read_text()))
    return lines


def unescape(cell):
    return re.sub(r'\\u([0-9a-f]{4})', lambda m: chr(int(m.group(1), 16)), cell)


def read_tsv(path):
    rows = []
    for no, line in enumerate(path.read_text().split('\n'), 1):
        if not line or line.startswith('#'):
            continue
        rows.append((no, [unescape(c) for c in line.split('\t')]))
    return rows


def split_row(line):
    return [c.strip() for c in line.strip().strip('|').split('|')]


def parse_reads(cell):
    reads = []
    for m in re.finditer(r'`([^`]+\.md)`|「([^」]+)」', cell):
        if m.group(1):
            reads.append((m.group(1), []))
        elif reads:
            reads[-1][1].append(m.group(2))
    return [(name, sections) for name, sections in reads if '*' not in name]


def index_tables(path):
    lines = path.read_text().split('\n')
    tables = []
    for i, line in enumerate(lines):
        if not (line.startswith('## ') and line[3:].strip() in INDEX_HEADINGS):
            continue
        preface, rows, seen_table = [], [], False
        for body in lines[i + 1:]:
            if body.startswith('## '):
                break
            if body.startswith('|'):
                seen_table = True
                cells = split_row(body)
                if cells[0] in ('場面', '---') or len(cells) < 2:
                    continue
                rows.append((cells[0], parse_reads(cells[-1])))
            elif not seen_table:
                preface.extend(parse_reads(body))
        tables.append((preface, rows))
    return tables


def owners(root):
    found = [('SKILL.md', root / SKILL)]
    for path in sorted((root / AGENTS).glob('*.md')):
        found.append((path.stem, path))
    return found


def scenes(root):
    out = []
    for owner, path in owners(root):
        for preface, rows in index_tables(path):
            for scene, reads in rows:
                out.append((owner, scene, preface + reads))
    return out


def headings(path):
    return {re.sub(r'^#+ ', '', l).strip() for l in path.read_text().split('\n') if re.match(r'#+ ', l)}


def reads_files(root, reads):
    files = []
    for name, _ in reads:
        if name not in files:
            files.append(name)
    return files


def scene_size(root, owner, scene, reads, fails):
    size = 0
    ok = True
    for name, sections in reads:
        path = root / REFS / name
        if not path.is_file():
            fails.append(f'FAIL 場面 {owner} {scene}: 読む所 {name} がない')
            ok = False
            continue
        have = headings(path)
        for section in sections:
            if section not in have:
                fails.append(f'FAIL 場面 {owner} {scene}: 読む所 {name} の「{section}」がない')
                ok = False
    if ok:
        size = sum((root / REFS / n).stat().st_size for n in reads_files(root, reads))
    return size if ok else None


def read_limits(fixture, fails):
    limits = {'skill': None, 'role': {}, 'scene': None}
    for no, c in read_tsv(fixture / 'limits.tsv'):
        where = f'FAIL フィクスチャ limits.tsv:{no}'
        if len(c) != 5:
            fails.append(f'{where}: 列が 5 つでない（種類・名前・上限・扱い・理由）')
            continue
        kind, name, limit, treat, reason = c
        if kind not in KINDS:
            fails.append(f'{where}: 種類が {"、".join(KINDS)} のどれでもない')
        elif treat not in TREATMENTS:
            fails.append(f'{where}: 扱いが {"、".join(TREATMENTS)} のどれでもない')
        elif not limit.isdigit():
            fails.append(f'{where}: 上限が整数でない')
        elif treat != '適用' and not reason:
            fails.append(f'{where}: 扱いが {treat} の行に理由がない')
        elif kind == 'scene' and name != '*':
            fails.append(f'{where}: 場面の行の名前が * でない')
        elif kind == 'role':
            limits['role'][name] = (int(limit), treat)
        else:
            limits[kind] = (name, int(limit), treat)
    return limits


def measure(root, fixture, fails):
    limits = read_limits(fixture, fails)
    skill_size = (root / SKILL).stat().st_size
    rows = []
    if limits['skill']:
        name, limit, treat = limits['skill']
        rows.append(('skill', name, skill_size, limit, treat))
    for name, (limit, treat) in limits['role'].items():
        path = root / AGENTS / f'{name}.md'
        if not path.is_file():
            fails.append(f'FAIL ロール {name}: ロールの指示がない')
            continue
        reads_skill = re.search(r'^skills: squad-handoff', path.read_text(), re.M)
        rows.append(('role', name, path.stat().st_size + (skill_size if reads_skill else 0), limit, treat))
    for owner, scene, reads in scenes(root):
        if limits['scene']:
            _, limit, treat = limits['scene']
        else:
            limit, treat = None, '適用'
        size = scene_size(root, owner, scene, reads, fails)
        if size is not None and limit is not None:
            rows.append(('scene', f'{owner} {scene}', size, limit, treat))
    return rows


def check_size(root, fixture):
    fails = []
    for kind, name, size, limit, treat in measure(root, fixture, fails):
        if treat == '適用' and size > limit:
            text = FAIL_TEXT[kind].format(size=size, limit=limit)
            fails.append(f'FAIL {kind} {name}: {text}{LIMIT_NOTE}')
    return fails


def report(root, fixture):
    fails = []
    rows = measure(root, fixture, fails)
    for kind, name, size, limit, _ in rows:
        print(f'{kind}\t{name}\t{size}\t{limit}')
    return fails


def role_reads(root, name):
    path = root / AGENTS / f'{name}.md'
    files = []
    for preface, rows in index_tables(path):
        for reads in [preface] + [r for _, r in rows]:
            for ref in reads_files(root, reads):
                if ref not in files:
                    files.append(ref)
    return files


def role_available(root, name):
    texts = [(root / AGENTS / f'{name}.md').read_text(), (root / SKILL).read_text()]
    for ref in role_reads(root, name):
        path = root / REFS / ref
        if path.is_file():
            texts.append(path.read_text())
    return {l for t in texts for l in normalize(t)}


def check_roles(root, fixture):
    fails = []
    before = {}
    for no, c in read_tsv(fixture / 'role-lines.tsv'):
        if len(c) != 2 or not c[0] or not c[1]:
            fails.append(f'FAIL フィクスチャ role-lines.tsv:{no}: 列が 2 つでない（ロール・行）')
            continue
        before.setdefault(c[0], []).append(c[1])
    available = {}
    for name in before:
        if not (root / AGENTS / f'{name}.md').is_file():
            fails.append(f'FAIL ロール {name}: ロールの指示がない')
            continue
        available[name] = role_available(root, name)
    changed = {}
    for no, c in read_tsv(fixture / 'role-lines-changed.tsv'):
        where = f'変えた行の一覧 role-lines-changed.tsv:{no}'
        if len(c) != 4:
            fails.append(f'FAIL {where}: 列が 4 つでない（ロール・前の行・後の行・理由）')
            continue
        name, old, new, reason = c
        if not reason:
            fails.append(f'FAIL {where}: 理由がない')
        elif old not in before.get(name, []):
            fails.append(f'FAIL {where}: 前の行がロール {name} の分ける前にない: {old}')
        elif name in available and new not in available[name]:
            fails.append(f'FAIL {where}: 後の行がロール {name} の指示にも読む所にない: {new}')
        else:
            changed[(name, old)] = new
    for name, lines in before.items():
        if name not in available:
            continue
        for line in lines:
            if line not in available[name] and (name, line) not in changed:
                fails.append(f'FAIL ロール {name}: 分ける前の行が、ロールの指示にも読む所にもない: {line}')
    return fails


def check_lines(root, fixture):
    fails = []
    before = collections.Counter(
        l for l in (fixture / 'rule-lines.txt').read_text().split('\n') if l)
    after = collections.Counter(after_lines(root))
    rows = []
    for no, c in read_tsv(fixture / 'rule-lines-changed.tsv'):
        where = f'変えた行の一覧 rule-lines-changed.tsv:{no}'
        if len(c) != 3:
            fails.append(f'FAIL {where}: 列が 3 つでない（前の行・後の行・理由）')
            continue
        old, new, reason = c
        if not reason:
            fails.append(f'FAIL {where}: 理由がない')
        elif not old and not new:
            fails.append(f'FAIL {where}: 前の行も後の行も空である')
        elif new and new not in after:
            fails.append(f'FAIL {where}: 後の行が分けたあとにない: {new}')
        elif old and old not in before:
            fails.append(f'FAIL {where}: 前の行が分ける前にない: {old}')
        elif not old and new not in before:
            fails.append(f'FAIL {where}: 写した行が分ける前にない: {new}')
        else:
            rows.append((no, old, new))
    deleted = {old for _, old, _ in rows if old}
    copied = {new for _, old, new in rows if not old}
    for line, count in before.items():
        now = after[line]
        if now < count and line not in deleted:
            fails.append(f'FAIL 本文の行: 分ける前 {count} 回、分けたあと {now} 回に減ったが、変えた行の一覧にない: {line}')
        elif now > count and line not in copied:
            fails.append(f'FAIL 本文の行: 分ける前 {count} 回、分けたあと {now} 回に増えたが、変えた行の一覧にない: {line}')
    for no, old, new in rows:
        key = old or new
        moved = after[key] < before[key] if old else after[key] > before[key]
        if not moved:
            fails.append(f'FAIL 変えた行の一覧 rule-lines-changed.tsv:{no}: 数が変わっていない行を載せている: {key}')
    return fails


def main(argv):
    modes = ('size', 'lines', 'roles', 'report', 'normalize')
    if len(argv) != 4 or argv[1] not in modes:
        print(DESCRIPTION, file=sys.stderr)
        return 2
    mode, root, fixture = argv[1], Path(argv[2]), Path(argv[3])
    if mode == 'normalize':
        sys.stdout.write('\n'.join(after_lines(root)) + '\n')
        return 0
    checks = {'size': check_size, 'lines': check_lines, 'roles': check_roles, 'report': report}
    fails = checks[mode](root, fixture)
    for f in fails:
        print(f, file=sys.stderr)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
