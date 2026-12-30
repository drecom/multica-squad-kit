#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/flow.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

fail() {
	echo "FAIL flow: $1" >&2
	[ ! -s "$test_dir/err" ] || cat "$test_dir/err" >&2
	exit 1
}
reset() {
	rm -rf -- "${test_dir:?}/repo"
	mkdir -p "$test_dir/repo/scripts" "$test_dir/repo/common"
	cp "$root/scripts/flow.py" "$test_dir/repo/scripts/flow.py"
	cp "$root/common/flow.json" "$test_dir/repo/common/flow.json"
	cp "$root/manual.md" "$test_dir/repo/manual.md"
}
flow() { python3 "$test_dir/repo/scripts/flow.py" "$@"; }
edit() {
	python3 -I -c '
import pathlib, sys
path, old, new = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
text = path.read_text(encoding="utf-8")
if text.count(old) != 1:
    sys.exit(f"置き換える所が 1 つでない: {old}")
path.write_text(text.replace(old, new), encoding="utf-8")
' "$test_dir/repo/$1" "$2" "$3"
}
passes() {
	local out
	out=$(flow check 2>"$test_dir/err") || fail "通らない: $1"
	[ "$out" = 'PASS flow' ] || fail "PASS の出力でない: $1"
}
denies() {
	local rc=0
	flow check >/dev/null 2>"$test_dir/err" || rc=$?
	[ "$rc" -eq 1 ] || fail "終了コードが 1 でない（${rc}）: $1"
	grep -qF -- "$2" "$test_dir/err" || fail "理由が違う: $1"
}

fix_line='  fix --> review'
extra_line='  fix --> human_merge'

reset
passes '原本の定義と図'
echo 'PASS flow: 原本の図は定義と合う'

edit manual.md "$fix_line"$'\n' "$fix_line"$'\n'"$extra_line"$'\n'
denies '図に遷移を足す' "定義にない行: ${extra_line#  }"
reset
edit manual.md "$fix_line"$'\n' ''
denies '図から定義の遷移を消す' "図にない行: ${fix_line#  }"
reset
edit manual.md 'ci -- 失敗 --> fix' 'ci -- 失敗 --> review'
denies '図の行き先を変える' '定義にない行: ci -- 失敗 --> review'
reset
edit manual.md "$fix_line"$'\n' "$fix_line"$'\n'"$fix_line"$'\n'
denies '図に同じ矢印を重ねる' "定義にない行: ${fix_line#  }"
echo 'PASS flow: 図に足した遷移、図から消した遷移、行き先の違い、重複は失敗する'

added='{"id": "merge_after_fix", "from": "fix", "to": "human_merge", "when": "", "by": "leader", "diagram": '
anchor='{"id": "fix_after_ci",'
reset
edit common/flow.json "$anchor" "${added}true},$anchor"
denies '定義に遷移を足す' "図にない行: ${extra_line#  }"
reset
edit common/flow.json "$anchor" "${added}false},$anchor"
passes '図に描かない遷移を定義に足す'
reset
edit common/flow.json '"by": "leader", "diagram": true},
    {"id": "ci_after_short_review",' '"by": "leader", "diagram": false},
    {"id": "ci_after_short_review",'
denies '定義の遷移を図に描かないことにする' "定義にない行: ${fix_line#  }"
echo 'PASS flow: 定義の側の違いは失敗し、図に描かない遷移は図を変えない'

reset
start='  assigned['
line=$(grep -F "$start" "$test_dir/repo/manual.md")
edit manual.md "$line"$'\n' ''
edit manual.md "$fix_line"$'\n' "$fix_line"$'\n'"$line"$'\n'
denies '図の行の順を変える' '行の順が定義と違います'
reset
edit manual.md '## タスクが進む流れ' '## 別の見出し'
denies '見出しがない' 'セクションを 1 つ置き'
reset
rendered=$(flow render)
printf '\n%s\n' "$rendered" >>"$test_dir/repo/manual.md"
passes '別のセクションの図は見ない'
edit manual.md '図の流れは、次のとおりである。' "$rendered"$'\n\n''図の流れは、次のとおりである。'
denies 'セクションの図が 2 つ' 'mermaid の図を 1 つにしてください'
echo 'PASS flow: 行の順の違い、見出しの欠け、2 つ目の図は失敗し、別のセクションは見ない'

broken() {
	reset
	edit common/flow.json "$2" "$3"
	denies "$1" "$4"
}
broken '知らない工程' '"from": "fix", "to": "review"' '"from": "fix", "to": "none"' 'review_after_fix の to が工程にありません: none'
broken '知らない by の値' '"to": "dispatch", "when": "", "by": "human"' '"to": "dispatch", "when": "", "by": "robot"' 'task_assigned の by は'
broken '知らない形' '"label": "CI が終わっている", "shape": "decision"' '"label": "CI が終わっている", "shape": "round"' 'ci の shape は'
broken '重なる ID' '"id": "review_after_fix"' '"id": "fix_after_review"' 'id が重なっています: fix_after_review'
broken '欄の不足' '"by": "human", "diagram": true}' '"by": "human"}' '欄は by・diagram・from・id・to・when にしてください'
broken 'データ型の違い' '"by": "human", "diagram": true}' '"by": "human", "diagram": "true"}' 'diagram のデータ型が違います'
broken 'JSON でない' '"stages": [' '"stages": ' 'common/flow.json を読めません'
reset
edit common/flow.json '"by": "human", "diagram": true}' '"by": "human"}'
rc=0
out=$(flow render 2>"$test_dir/err") || rc=$?
[ "$rc" -eq 1 ] && [ -z "$out" ] || fail '壊れた定義で render が図を出した'
echo 'PASS flow: 壊れた定義は、図を作らず理由を出して失敗する'
