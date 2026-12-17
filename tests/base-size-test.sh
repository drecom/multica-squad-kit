#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/base-size.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
fixture="$root/tests/fixtures/base-size"
check() { python3 "$root/tests/base-size-check.py" "$@"; }


check size "$root" "$fixture"
echo 'PASS base-size: 共通スキルの本体とロールごとの大きさ、場面の大きさは、上限以下である'
check roles "$root" "$fixture"
echo 'PASS base-size: 分ける前のロールの指示の行は、ロールの指示か読む所に残っている'
check lines "$root" "$fixture"
echo 'PASS base-size: 分ける前の本文の行は、同じ数だけ残っているか、変えた行の一覧にある'

check report "$root" "$fixture" >"$test_dir/report"
[[ $(head -n 1 "$test_dir/report" | awk -F'\t' '{print NF}') == 4 ]] || { echo 'FAIL base-size: report の列が 4 つでない' >&2; exit 1; }
grep -qE '^scene	orchestrator 実行の停止	[0-9]+	50000$' "$test_dir/report" || { echo 'FAIL base-size: report が場面の大きさと上限を出していない' >&2; exit 1; }
grep -qE '^role	claude-planner	[0-9]+	20000$' "$test_dir/report" || { echo 'FAIL base-size: report がロールの大きさと上限を出していない' >&2; exit 1; }
grep -qE '^skill	SKILL.md	[0-9]+	8000$' "$test_dir/report" || { echo 'FAIL base-size: report が共通スキルの本体の大きさと上限を出していない' >&2; exit 1; }
test ! -e "$fixture/baseline.tsv"
! grep -nE '//\s*2|半分' "$root/tests/base-size-check.py" || { echo 'FAIL base-size: 基準から上限を割り出す式が残っている' >&2; exit 1; }
echo 'PASS base-size: report が種類・名前・大きさ・上限を出し、基準から上限を割り出す計算はない'

copy_root() {
	local dst=$1
	mkdir -p "$dst/common/skills/squad-handoff" "$dst/tests"
	cp -R "$root/common/agents" "$dst/common/agents"
	cp "$root/common/skills/squad-handoff/SKILL.md" "$dst/common/skills/squad-handoff/"
	cp -R "$root/common/skills/squad-handoff/references" "$dst/common/skills/squad-handoff/references"
	cp -R "$fixture" "$dst/fixture"
}
expect_fail() {
	local label=$1 mode=$2 dir=$3 needle=$4
	if check "$mode" "$dir" "$dir/fixture" >"$test_dir/out" 2>"$test_dir/err"; then
		echo "FAIL base-size: 通ってしまった: $label" >&2
		exit 1
	fi
	grep -qF -- "$needle" "$test_dir/err" || { echo "FAIL base-size: 出力に「$needle」がない: $label" >&2; cat "$test_dir/err" >&2; exit 1; }
}
apply_limit() {
	local dst=$1 kind=$2 name=$3
	python3 - "$dst/fixture/limits.tsv" "$kind" "$name" <<'PY'
import sys
p, kind, name = sys.argv[1:4]
out = []
for l in open(p).read().split('\n'):
    c = l.split('\t')
    if c[:2] == [kind, name]:
        c[3] = '適用'
    out.append('\t'.join(c))
open(p, 'w').write('\n'.join(out))
PY
}
add_index() {
	local file=$1 preface=$2 row=$3
	python3 - "$file" "$preface" "$row" <<'PY'
import sys
p, preface, row = sys.argv[1:4]
with open(p, 'a') as f:
    f.write('\n## 場面と読む所\n\n')
    if preface:
        f.write(preface + '\n\n')
    f.write('| 場面 | 読む所 |\n| --- | --- |\n| テスト場面 | ' + row + ' |\n')
PY
}
refs_dir=common/skills/squad-handoff/references
grow() { python3 -c 'import sys; open(sys.argv[1], "a").write("あ" * int(sys.argv[2]))' "$1" "$2"; }

d="$test_dir/skill-over"
copy_root "$d"
check size "$d" "$d/fixture"
grow "$d/common/skills/squad-handoff/SKILL.md" 1000
expect_fail '共通スキルの本体が上限を超える' size "$d" 'FAIL skill SKILL.md: 共通スキルの本体が'
grep -qF '上限 8000 を超えた。上限は、' "$test_dir/err" || { echo 'FAIL base-size: 上限と守る値を出していない' >&2; cat "$test_dir/err" >&2; exit 1; }
grep -qF '直す。上限は上げない' "$test_dir/err" || { echo 'FAIL base-size: 直し方を出していない' >&2; exit 1; }

d="$test_dir/role-over"
copy_root "$d"
apply_limit "$d" role claude-planner
grow "$d/common/agents/claude-planner.md" 4000
expect_fail 'ロールの指示が上限を超える' size "$d" 'FAIL role claude-planner: 毎回読む文が'
grep -qE 'FAIL role claude-planner: 毎回読む文が [0-9]+ バイトで、上限 20000 を超えた。上限は、' "$test_dir/err" || { echo 'FAIL base-size: ロールの上限の値が違う' >&2; cat "$test_dir/err" >&2; exit 1; }
grep -qF '「場面と読む所」）に 1 行を足して直す。上限は上げない' "$test_dir/err" || { echo 'FAIL base-size: ロールの直し方を出していない' >&2; exit 1; }

d="$test_dir/monitor-over"
copy_root "$d"
grow "$d/common/agents/ci-monitor.md" 30000
check size "$d" "$d/fixture"

d="$test_dir/scene-over"
copy_root "$d"
grow "$d/$refs_dir/leader-run-stop.md" 20000
expect_fail 'リーダーの場面の大きさが上限を超える' size "$d" 'FAIL scene orchestrator 実行の停止: 1 つの場面で読む量が'
grep -qE 'FAIL scene orchestrator 実行の停止: 1 つの場面で読む量が [0-9]+ バイトで、上限 50000 を超えた。上限は、' "$test_dir/err" || { echo 'FAIL base-size: 場面の上限の値が違う' >&2; cat "$test_dir/err" >&2; exit 1; }
grep -qF '場面を分けるか、使わない本文を別の参照へ分けて直す。上限は上げない' "$test_dir/err" || { echo 'FAIL base-size: 場面の直し方を出していない' >&2; exit 1; }

d="$test_dir/scene-sum"
copy_root "$d"
grow "$d/$refs_dir/leader-principal-pick.md" 12000
expect_fail '場面の参照の和が上限を超える' size "$d" 'FAIL scene orchestrator 最上位のロールに診断を頼む: 1 つの場面で読む量が'

d="$test_dir/scene-skill"
copy_root "$d"
grow "$d/$refs_dir/pr.md" 20000
expect_fail 'SKILL.md の索引の場面が上限を超える' size "$d" 'FAIL scene SKILL.md PR を作る・積む: 1 つの場面で読む量が'

d="$test_dir/scene-role"
copy_root "$d"
add_index "$d/common/agents/claude-planner.md" '' '`fatal.md`'
grow "$d/$refs_dir/fatal.md" 20000
expect_fail 'ロールの索引の場面が上限を超える' size "$d" 'FAIL scene claude-planner テスト場面: 1 つの場面で読む量が'

d="$test_dir/scene-preface"
copy_root "$d"
cp "$d/$refs_dir/leader-run-stop.md" "$d/$refs_dir/preface-only.md"
add_index "$d/common/agents/claude-planner.md" 'どの場面でも `preface-only.md` を読む。' '`fatal.md`'
check size "$d" "$d/fixture"
grow "$d/$refs_dir/preface-only.md" 20000
expect_fail '表の前の文が名指す参照が、表の行の和に足される' size "$d" 'FAIL scene claude-planner テスト場面: 1 つの場面で読む量が'
copy_root "$d.2"
add_index "$d.2/common/agents/claude-planner.md" '' '`fatal.md`'
cp "$d.2/$refs_dir/leader-run-stop.md" "$d.2/$refs_dir/preface-only.md"
grow "$d.2/$refs_dir/preface-only.md" 20000
if ! check size "$d.2" "$d.2/fixture" >"$test_dir/out" 2>"$test_dir/err"; then
	cat "$test_dir/err" >&2
	exit 1
fi
if grep -qF 'claude-planner テスト場面' "$test_dir/out" "$test_dir/err"; then
	echo 'FAIL base-size: 表の前の文がないのに、ほかの参照が足されている' >&2
	exit 1
fi

d="$test_dir/scene-ref-missing"
copy_root "$d"
rm "${d:?}/${refs_dir:?}/leader-review-stuck.md"
expect_fail '読む参照がない' size "$d" 'FAIL 場面 orchestrator `decide` が決められない: 読む所 leader-review-stuck.md がない'

d="$test_dir/scene-role-ref-missing"
copy_root "$d"
add_index "$d/common/agents/claude-planner.md" '' '`no-such-reference.md`'
expect_fail 'ロールの索引の読む所のファイルがない' size "$d" 'FAIL 場面 claude-planner テスト場面: 読む所 no-such-reference.md がない'

d="$test_dir/scene-section-missing"
copy_root "$d"
add_index "$d/common/agents/claude-planner.md" '' '`fatal.md` の「ないセクション」'
expect_fail 'ロールの索引の読む所のセクションがない' size "$d" 'FAIL 場面 claude-planner テスト場面: 読む所 fatal.md の「ないセクション」がない'

d="$test_dir/limit-bad"
copy_root "$d"
sed -i.bak 's/^\(role\tclaude-planner\t\)20000\t/\1多い\t/' "$d/fixture/limits.tsv"
rm -f "$d/fixture/limits.tsv.bak"
expect_fail '上限が整数でない' size "$d" '上限が整数でない'

d="$test_dir/treat-unknown"
copy_root "$d"
sed -i.bak 's/^\(scene\t\*\t50000\t\)適用\t/\1未適用\t/' "$d/fixture/limits.tsv"
rm -f "$d/fixture/limits.tsv.bak"
expect_fail '扱いが 適用 でも 対象外 でもない行' size "$d" '扱いが 適用、対象外 のどれでもない'

d="$test_dir/scene-name"
copy_root "$d"
sed -i.bak 's/^scene\t\*\t/scene\t実行の停止\t/' "$d/fixture/limits.tsv"
rm -f "$d/fixture/limits.tsv.bak"
expect_fail '場面の行の名前が * でない' size "$d" '場面の行の名前が * でない'

d="$test_dir/no-reason"
copy_root "$d"
python3 - "$d/fixture/limits.tsv" <<'PY'
import sys
p = sys.argv[1]
out = []
for l in open(p).read().split('\n'):
    if l.startswith('role\tci-monitor\t'):
        l = '\t'.join(l.split('\t')[:4] + [''])
    out.append(l)
open(p, 'w').write('\n'.join(out))
PY
expect_fail '理由のない対象外の行' size "$d" 'FAIL フィクスチャ limits.tsv'
echo 'PASS base-size: 上限を超える共通スキルの本体・ロール・場面は、守る値と直し方を添えて落ち、読む所のない索引の行と理由のない行も落ち、監視のロールは対象外になる'

d="$test_dir/role-line-lost"
copy_root "$d"
role_line=$(python3 - "$d" <<'PY'
import sys, pathlib
root = pathlib.Path(sys.argv[1])
rows = [l.split('\t', 1) for l in (root / 'fixture/role-lines.tsv').read_text().split('\n') if l.startswith('claude-planner\t')]
others = ''.join(p.read_text() for p in [root / 'common/skills/squad-handoff/SKILL.md', *sorted((root / 'common/skills/squad-handoff/references').glob('*.md'))])
for _, line in rows:
    if line.startswith('- ') and others.count(line) == 0:
        print(line)
        break
PY
)
test -n "$role_line"
grep -vxF -- "$role_line" "$d/common/agents/claude-planner.md" >"$d/claude-planner.new"
mv "$d/claude-planner.new" "$d/common/agents/claude-planner.md"
expect_fail 'ロールの指示から行が消える' roles "$d" 'FAIL ロール claude-planner: 分ける前の行が、ロールの指示にも読む所にもない'
grep -qF -- "$role_line" "$test_dir/err" || { echo 'FAIL base-size: 消えたロールの行を出していない' >&2; exit 1; }

d="$test_dir/role-line-moved"
copy_root "$d"
grep -vxF -- "$role_line" "$d/common/agents/claude-planner.md" >"$d/claude-planner.new"
mv "$d/claude-planner.new" "$d/common/agents/claude-planner.md"
printf '\n%s\n' "$role_line" >>"$d/$refs_dir/new-task.md"
expect_fail 'ロールの索引が指さない参照へ行が移る' roles "$d" 'FAIL ロール claude-planner: 分ける前の行が、ロールの指示にも読む所にもない'
add_index "$d/common/agents/claude-planner.md" '' '`new-task.md`'
check roles "$d" "$d/fixture"

d="$test_dir/role-line-reworded"
copy_root "$d"
grep -vxF -- "$role_line" "$d/common/agents/claude-planner.md" >"$d/claude-planner.new"
mv "$d/claude-planner.new" "$d/common/agents/claude-planner.md"
add_index "$d/common/agents/claude-planner.md" '' '`new-task.md`'
printf '\n%s\n' "${role_line}（言い換え）" >>"$d/$refs_dir/new-task.md"
expect_fail '字句を変えた行が、変えた行の一覧にない' roles "$d" 'FAIL ロール claude-planner: 分ける前の行が、ロールの指示にも読む所にもない'
printf 'claude-planner\t%s\t%s\t字句を変えた\n' "$role_line" "${role_line}（言い換え）" >>"$d/fixture/role-lines-changed.tsv"
check roles "$d" "$d/fixture"
copy_root "$d.2"
printf 'claude-planner\t%s\t後の行がない\t字句を変えた\n' "$role_line" >>"$d.2/fixture/role-lines-changed.tsv"
expect_fail '後の行がロールの指示にも読む所にない' roles "$d.2" '後の行がロール claude-planner の指示にも読む所にない'
copy_root "$d.3"
printf 'claude-planner\t%s\t%s\t\n' "$role_line" "$role_line" >>"$d.3/fixture/role-lines-changed.tsv"
expect_fail '理由のない変えた行' roles "$d.3" '理由がない'
copy_root "$d.4"
printf 'claude-planner\t分ける前にない行\t%s\t理由\n' "$role_line" >>"$d.4/fixture/role-lines-changed.tsv"
expect_fail '前の行が分ける前にない' roles "$d.4" '前の行がロール claude-planner の分ける前にない'
echo 'PASS base-size: ロールの指示から行が消えるとロールと行を添えて落ち、ロールの索引が指す参照へ移した行と、変えた行の一覧にある行は通る'


d="$test_dir/line-lost"
copy_root "$d"
lost=$(sed -n '/^- 事実: /p' "$d/$refs_dir/comment.md" | head -n 1)
test -n "$lost"
grep -vxF -- "$lost" "$d/$refs_dir/comment.md" >"$d/skill.new"
mv "$d/skill.new" "$d/$refs_dir/comment.md"
expect_fail '本文の行が消える' lines "$d" '減ったが、変えた行の一覧にない'
grep -qF -- "$lost" "$test_dir/err" || { echo 'FAIL base-size: 消えた行を出していない' >&2; exit 1; }

d="$test_dir/body-lost"
copy_root "$d"
python3 - "$d/common/skills/squad-handoff/references/pr.md" <<'PY'
import sys
p = sys.argv[1]
lines = open(p).read().split('\n')
i = lines.index('## PR の状態を書く')
j = next(k for k in range(i + 1, len(lines)) if lines[k].startswith('- ') and '未確認' in lines[k])
del lines[j]
open(p, 'w').write('\n'.join(lines))
PY
expect_fail '見出しを残してセクションの中の文が消える' lines "$d" '減ったが、変えた行の一覧にない'

d="$test_dir/count-lost"
copy_root "$d"
dup=$(python3 - "$fixture" <<'PY'
import collections, re, sys, pathlib
fx = pathlib.Path(sys.argv[1])
listed = {re.sub(r'\\u([0-9a-f]{4})', lambda m: chr(int(m.group(1), 16)), l.split('\t')[0]) for l in (fx / 'rule-lines-changed.tsv').read_text().split('\n') if l and not l.startswith('#')}
count = collections.Counter(l for l in (fx / 'rule-lines.txt').read_text().split('\n') if l)
print(next(l for l, n in sorted(count.items()) if n > 1 and l not in listed))
PY
)
test -n "$dup"
python3 - "$d" "$dup" <<'PY'
import sys, pathlib
root, dup = pathlib.Path(sys.argv[1]), sys.argv[2]
files = [root / 'common/skills/squad-handoff/SKILL.md'] + sorted((root / 'common/skills/squad-handoff/references').glob('*.md'))
for f in files:
    lines = f.read_text().split('\n')
    for i, l in enumerate(lines):
        if l.rstrip().lstrip('#').lstrip() == dup.lstrip() or l.rstrip() == dup:
            del lines[i]
            f.write_text('\n'.join(lines))
            raise SystemExit(0)
raise SystemExit(1)
PY
expect_fail '同じ行の数が減る' lines "$d" '減ったが、変えた行の一覧にない'

d="$test_dir/line-copied"
copy_root "$d"
printf '\n%s\n' "$lost" >>"$d/common/skills/squad-handoff/references/pr.md"
expect_fail '本文の行が増える' lines "$d" '増えたが、変えた行の一覧にない'

d="$test_dir/changed-bad"
copy_root "$d"
printf '%s\t\t\n' "$lost" >>"$d/fixture/rule-lines-changed.tsv"
expect_fail '理由のない行' lines "$d" '理由がない'
copy_root "$d.2"
printf '%s\t\t理由\n' "$lost" >>"$d.2/fixture/rule-lines-changed.tsv"
expect_fail '数が変わっていない行を載せる' lines "$d.2" '数が変わっていない行を載せている'
copy_root "$d.3"
printf '%s\t存在しない後の行\t理由\n' "$lost" >>"$d.3/fixture/rule-lines-changed.tsv"
expect_fail '後の行が見つからない' lines "$d.3" '後の行が分けたあとにない'
echo 'PASS base-size: 消えた行、数が減った行と増えた行、理由のない行、後の行のない行は、行を添えて落ちる'

skill="$root/common/skills/squad-handoff/references/comment.md"
for rule in '約 300 行を超えるファイルは' '同じファイルを、1 回の実行の中で読み直さない' '`multica` の出力は、`--compact`、`--summary`、`jq` で絞る'; do
	n=$(cat "$root"/common/skills/squad-handoff/SKILL.md "$root"/common/skills/squad-handoff/references/*.md "$root"/common/agents/*.md | grep -cF -- "$rule" || true)
	[[ $n == 1 ]] || { echo "FAIL base-size: 読み方の決まりが ${n} か所にある（1 か所だけのはず）: $rule" >&2; exit 1; }
	grep -qF -- "$rule" "$skill" || { echo "FAIL base-size: 読み方の決まりが共通スキルの comment.md にない: $rule" >&2; exit 1; }
done
[[ $(grep -c '^## 読み方$' "$skill") == 1 ]] || { echo 'FAIL base-size: 共通スキルの comment.md の「読み方」のセクションが 1 つでない' >&2; exit 1; }
for f in "$root"/common/agents/*.md; do
	name=$(basename "$f" .md)
	case $name in
	ci-monitor | dependabot-merger | usage-monitor)
		! grep -q '^skills: squad-handoff' "$f" || { echo "FAIL base-size: 監視のロール ${name} が共通スキルを読んでいる" >&2; exit 1; } ;;
	*)
		grep -q '^skills: squad-handoff' "$f" || { echo "FAIL base-size: ロール ${name} が共通スキルを読んでいない" >&2; exit 1; } ;;
	esac
done
echo 'PASS base-size: 読み方の 3 つの決まりは共通スキルの本体に 1 か所だけあり、監視の 3 ロールを除くすべてのロールが共通スキルを読む'
