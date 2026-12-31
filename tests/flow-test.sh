#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/flow.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

decide=common/monitor/squad-review-next
table=common/skills/squad-handoff/references/leader-review-stuck.md
references=common/skills/squad-handoff/references
steps=$references/leader-request.md

fail() {
	echo "FAIL flow: $1" >&2
	[ ! -s "$test_dir/err" ] || cat "$test_dir/err" >&2
	exit 1
}
reset() {
	rm -rf -- "${test_dir:?}/repo"
	mkdir -p "$test_dir/repo/scripts" "$test_dir/repo/common/monitor" "$test_dir/repo/common/agents" "$test_dir/repo/$references"
	cp "$root/scripts/flow.py" "$test_dir/repo/scripts/flow.py"
	cp "$root/common/flow.json" "$test_dir/repo/common/flow.json"
	cp "$root/manual.md" "$test_dir/repo/manual.md"
	cp "$root/$decide" "$test_dir/repo/$decide"
	cp "$root/$table" "$test_dir/repo/$table"
	cp "$root/common/agents/orchestrator.md" "$test_dir/repo/common/agents/orchestrator.md"
	cp "$root/$references"/leader-*.md "$test_dir/repo/$references/"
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

added='{"id": "merge_after_fix", "from": "fix", "to": "human_merge", "when": "", "by": "leader", "action": [], "diagram": '
anchor='{"id": "fix_after_ci",'
reset
edit common/flow.json "$anchor" "${added}true},$anchor"
denies '定義に遷移を足す' "図にない行: ${extra_line#  }"
reset
edit common/flow.json "$anchor" "${added}false},$anchor"
passes '図に描かない遷移を定義に足す'
reset
edit common/flow.json '"action": ["stage 実装 ✅", "request"], "diagram": true},' '"action": ["stage 実装 ✅", "request"], "diagram": false},'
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
broken '欄の不足' '"by": "human", "action": [], "diagram": true}' '"by": "human", "action": []}' '欄は action・by・diagram・from・id・to・when にしてください'
broken 'データ型の違い' '"by": "human", "action": [], "diagram": true}' '"by": "human", "action": [], "diagram": "true"}' 'diagram のデータ型が違います'
broken '操作が配列でない' '"by": "human", "action": [], "diagram": true}' '"by": "human", "action": "pick", "diagram": true}' 'action のデータ型が違います'
broken '起点の一方が工程にない' '"design_check_principal", "design_check_planner"]' '"design_check_principal", "none"]' 'implement_after_design_check の from が工程にありません: none'
broken 'JSON でない' '"stages": [' '"stages": ' 'common/flow.json を読めません'
reset
edit common/flow.json '"by": "human", "action": [], "diagram": true}' '"by": "human"}'
rc=0
out=$(flow render 2>"$test_dir/err") || rc=$?
[ "$rc" -eq 1 ] && [ -z "$out" ] || fail '壊れた定義で render が図を出した'
echo 'PASS flow: 壊れた定義は、図を作らず理由を出して失敗する'

sample() {
	reset
	edit "$2" "$3" "$4"
	denies "$1" "$5"
}
fix_call='advance(request, "fix_after_review", "diagnose_after_review")'
final_fix_call='advance(request, "fix_after_final_review", "diagnose_after_review")'
retry_row='    {"id": "retry_review", "from": "review", "to": "review", "when": "確認したコミットが合わない", "by": "decide", "action": [], "diagram": false},'
sample 'decide に遷移を足す' "$decide" "$fix_call" 'advance(request, "fix_after_review", "merge_after_fix")' '定義にない遷移: merge_after_fix'
sample '定義に decide の遷移を足す' common/flow.json "$anchor" '{"id": "merge_after_fix", "from": "fix", "to": "human_merge", "when": "", "by": "decide", "action": [], "diagram": false},'"$anchor" 'decide が渡していない遷移: merge_after_fix'
sample '定義から decide の遷移を消す' common/flow.json "$retry_row"$'\n' '' '定義にない遷移: retry_review'
sample 'decide から遷移を消す' "$decide" "$final_fix_call" "$fix_call" 'decide が渡していない遷移: fix_after_final_review'
echo 'PASS flow: decide と定義の遷移を、どちらに足しても消しても失敗する'

sample '出力の関数を直接呼ぶ' "$decide" "$fix_call" 'out({"action": "fix"})' '関数を通さない出力です: out'
sample 'まとめの関数を直接呼ぶ' "$decide" "$fix_call" 'emit(request)' '関数を通さない出力です: emit'
sample 'print で出力する' "$decide" "$fix_call" 'print(json.dumps(request))' '関数を通さない出力です: print'
sample '標準出力へ直接書く' "$decide" "$fix_call" 'sys.stdout.write("{}")' '関数を通さない出力です: stdout'
sample '出力の関数を別の名前で使う' "$decide" "$fix_call" 'send = emit' '関数を通さない出力です: emit を呼ばずに使っています'
sample '遷移の ID がない' "$decide" "$fix_call" 'advance(request)' '遷移の ID が文字列ではありません'
sample '遷移の ID が文字列でない' "$decide" "$fix_call" 'advance(request, kind)' '遷移の ID が文字列ではありません'
sample '理由が文字列でない' "$decide" 'stop("診断の回はリーダーが扱う", early=True)' 'stop(f"{kind}の回はリーダーが扱う", early=True)' '理由が文字列ではありません'
echo 'PASS flow: 関数を通さない出力と、文字列でない遷移の ID と理由は失敗する'

sample 'decide に理由を足す' "$decide" 'stop("診断の回はリーダーが扱う", early=True)' 'stop("知らない回", early=True)' '定義にない理由: 知らない回'
grep -qF 'decide が渡していない理由: 診断の回はリーダーが扱う' "$test_dir/err" || fail 'decide から消した理由が出ない'
reason_row='    {"text": "回の種類が分からない", "by": "decide", "table": false},'
sample '定義から理由を消す' common/flow.json "$reason_row"$'\n' '' '定義にない理由: 回の種類が分からない'
sample '定義に理由を足す' common/flow.json "$reason_row" "$reason_row"$'\n''    {"text": "知らない理由", "by": "decide", "table": false},' 'decide が渡していない理由: 知らない理由'
table_row='| `診断の回はリーダーが扱う` |'
sample '表から理由を消す' "$table" "$table_row" '| 診断の回 |' 'の表にない理由: 診断の回はリーダーが扱う'
sample '表に理由を足す' "$table" "$table_row" '| `知らない理由（<回>）` | 何もしない |'$'\n'"$table_row" '定義にない理由: 知らない理由'
sample '表の残りの行を消す' "$table" '| 上のどれでもない |' '| ほか |' '「上のどれでもない」の行を 1 つにしてください'
sample '表の見出しがない' "$table" '## `decide` が決められないときの理由' '## 理由' 'セクションを 1 つ置き'
sample 'スクリプトの理由を表に載せない' common/flow.json '{"text": "返信先:", "by": "script", "table": true}' '{"text": "返信先:", "by": "script", "table": false}' 'table を true にしてください'
echo 'PASS flow: 定義の理由、decide の理由、理由の表の違いは失敗する'

back_line='設計を頼むときは、`squad-task-state stage <タスク> 設計 ▶ 通常フローへ戻した <きっかけのコメントの ID>` を実行する。'
back_mark='遷移: return_normal_flow'
back_block=$back_line$'\n'$back_mark
more='続けて `squad-task-state stage <タスク> 実装 ▶` を実行する。'
sample 'ID のあるセクションに操作だけを足す' "$steps" "$back_line" "$back_line$more" '遷移: の行がありません: stage 実装 ▶'
sample 'ID のあるセクションから操作だけを消す' "$steps" "$back_line" '設計を頼むときは、状態を書き換える。' '遷移: の行に当たる操作がありません: return_normal_flow'
grep -qF 'return_normal_flow の action の操作が手順にありません: stage 設計 ▶' "$test_dir/err" || fail '手順から消した操作が出ない'
sample '操作の行き先だけを変える' "$steps" "$back_line" "${back_line/設計 ▶/実装 ▶}" 'return_normal_flow の action にない操作です: stage 実装 ▶'
sample '依頼するロールだけを変える' "$steps" '`squad-usage-wait pick <タスク> planner` か' '`squad-usage-wait pick <タスク> principal` か' 'request_requirements の action にない操作です: pick principal'
sample 'ID の行だけを足す' "$steps" "$back_block" "$back_block"$'\n'"$back_mark" '遷移: の行に当たる操作がありません: return_normal_flow'
sample 'ID の行を消す' "$steps" "$back_block" "$back_line" '遷移: の行がありません: stage 設計 ▶'
sample '定義にない ID を置く' "$steps" "$back_mark" '遷移: merge_after_fix' '定義にない遷移: merge_after_fix'
sample '定義の操作が手順にない' common/flow.json '"action": ["stage 設計 ▶"], "diagram": false},'$'\n''    {"id": "request_diagnosis",' '"action": ["stage 設計 ▶", "stage 設計 ✅"], "diagram": false},'$'\n''    {"id": "request_diagnosis",' 'return_design_change の action の操作が手順にありません: stage 設計 ✅'
sample '一覧にないサブコマンドを足す' "$steps" "$back_line" "$back_line"'`squad-task-state reset <タスク>` も使う。' '一覧にないコマンドです: squad-task-state reset'
sample '一覧にないコマンドを足す' "$steps" "$back_line" "$back_line"'`squad-new-tool <タスク>` も使う。' '一覧にないコマンドです: squad-new-tool'
sample '一覧にないタスクのコマンドを足す' "$steps" "$back_line" "$back_line"'`multica issue status <タスク> done` も使う。' '一覧にないコマンドです: multica issue status'
reset
printf '`squad-review-next request` で頼む。\n' >"$test_dir/repo/$references/leader-new.md"
denies '新しい手順のファイルに操作だけを置く' 'leader-new.md:1: 遷移: の行がありません: request'
reset
edit "$steps" "$back_line" "$back_line"'コマンドは `squad-task-state now` である。'
passes '遷移を起こさないコマンドを足す'
echo 'PASS flow: 手順の操作の過不足、行き先の違い、一覧にないコマンドは失敗する'

prepare_checks() {
	reset
	mkdir -p "$test_dir/repo/lib" "$test_dir/repo/tests" "$test_dir/repo/vm"
	cp "$root/scripts/check.sh" "$test_dir/repo/scripts/check.sh"
	: >"$test_dir/repo/setup.sh"
	: >"$test_dir/repo/install.sh"
	: >"$test_dir/repo/scripts/check-comments.py"
	: >"$test_dir/repo/tests/check-audit-targets.py"
}
checks_fail() {
	local rc=0
	bash "$test_dir/repo/scripts/check.sh" >/dev/null 2>"$test_dir/err" || rc=$?
	[ "$rc" -ne 0 ] || fail "check.sh の終了コードが 0: $1"
	grep -qF -- "$2" "$test_dir/err" || fail "check.sh の理由が違う: $1"
}
prepare_checks
bash "$test_dir/repo/scripts/check.sh" >"$test_dir/out" 2>"$test_dir/err" || fail 'check.sh が原本の写しで通らない'
grep -qxF 'PASS flow' "$test_dir/out" || fail 'check.sh が定義の照合を実行しない'
edit manual.md "$fix_line"$'\n' ''
checks_fail '図の照合' "図にない行: ${fix_line#  }"
prepare_checks
edit "$decide" "$final_fix_call" "$fix_call"
checks_fail 'decide の照合' 'decide が渡していない遷移: fix_after_final_review'
prepare_checks
edit "$steps" "$back_mark" ''
checks_fail '手順の照合' '遷移: の行がありません: stage 設計 ▶'
echo 'PASS flow: check.sh は図、decide と理由の表、手順の照合を実行し、食い違いで失敗する'
