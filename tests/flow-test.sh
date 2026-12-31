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

back_line="設計を頼むときは、\`squad-task-state stage <タスク> 設計 ▶ 通常フローへ戻した <きっかけのコメントの ID> --reason '通常フローへ戻した: <内容>'\` を実行する。"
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

verify_failure_line=$(grep -F 'squad-review-next failure <タスク> <きっかけの ID> --kind verify --commit <SHA>' "$root/$references/leader-review-request.md")
diagnosis_mark='遷移: request_diagnosis'
sample '検証の失敗の診断の遷移マークを欠く' "$references/leader-review-request.md" \
	"$verify_failure_line"$'\n'"$diagnosis_mark" "$verify_failure_line" '遷移: の行がありません: failure'
sample '診断の遷移から failure を除く' common/flow.json '["failure", "diagnose"]' '["diagnose"]' \
	'request_diagnosis の action にない操作です: failure'
echo 'PASS flow: 診断の failure は定義と手順の遷移がそろわなければ失敗する'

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

(
	reset
	flow_repo="$test_dir/repo"
	source "$root/tests/review-next-decide-common.sh"
	covered="$test_dir/covered"
	minor_head=1111111111111111111111111111111111111111
	: >"$covered"

	origin_of() {
		local round=$1
		squad_cli_control analyze "$(<"$test_dir/comments.json")" '["orchestrator"]' null "$round" |
			jq -er --arg round "$round" '
				select(.rounds[$round].ok)
				| if any(.controls[]; .kind == "ci" and .prev == $round) then "ci"
				  elif .rounds[$round].kind == "review" then "review"
				  elif .rounds[$round].kind == "final" then "final_review"
				  else empty end'
	}

	destination_of() {
		local headline body recipients
		IFS= read -r headline <"$test_dir/out" || return 1
		[[ $(<"$test_dir/out") == "$headline"$'\n依頼: posted-comment' ]] || return 1
		body=$(jq -ers 'select(length == 1) | .[0].body | strings' "$test_dir/posted.jsonl") || return 1
		recipients=$(jq -nr --arg body "$body" '[$body | scan("mention://(?:agent|member)/[A-Za-z0-9_-]+")] | unique | join(" ")') || return 1
		case $headline:$recipients in
		'次の依頼: 頼み直し:mention://agent/qa')
			grep -qxF 'コミットが合わず頼み直すロール: qa' <<<"$body" && echo review ;;
		'次の依頼: 頼み直し:mention://agent/claude-principal')
			grep -qxF 'コミットが合わず頼み直すロール: claude-principal' <<<"$body" &&
				grep -qxF '見直しの種類: 最終レビュー' <<<"$body" && echo final_review ;;
		'次の依頼: 最終レビュー:mention://agent/claude-principal')
			grep -qxF '見直しの種類: 最終レビュー' <<<"$body" && echo final_review ;;
		'次の依頼: 修正:mention://agent/claude-fixer')
			grep -q '^修正の依頼: ' <<<"$body" && echo fix ;;
		'次の依頼: 診断:mention://agent/claude-principal')
			grep -q '^診断の依頼: ' <<<"$body" && echo review ;;
		'次の依頼: CI の待ち:')
			grep -Eq '^マージの前の CI の待ち: CI [0-9a-f]{40}: 実行中$' <<<"$body" && echo ci ;;
		'次の依頼: マージの依頼:mention://member/human-1')
			grep -q '^マージの依頼: ' <<<"$body" || return 1
			if grep -Eq '^CI [0-9a-f]{40}: 判断が要る結果あり' <<<"$body"; then
				grep -qF '待って。CI を再実行してからマージ' <<<"$body" && echo human_ci_decision
			elif grep -Eq '^CI [0-9a-f]{40}: (成功|チェックなし)' <<<"$body"; then
				echo human_merge
			else
				return 1
			fi ;;
		*) return 1 ;;
		esac
	}

	observe_example() {
		local transition=$1 round=$2
		origin=$(origin_of "$round") || fail "回の工程を読めない: $transition $round"
		run "$round"
		destination=$(destination_of) || destination=''
		if [[ $status != 0 || -z $destination ]]; then
			fail "行き先を読めない: $transition（終了 $status）" \
				"$(<"$test_dir/out")" "$(<"$test_dir/err")" "$(posted_body)"
		fi
		expected=$(jq -er --arg id "$transition" --arg from "$origin" '
			.transitions[] | select(.by == "decide" and .id == $id)
			| select((.from | if type == "array" then . else [.] end) | index($from)) | .to' "$flow_repo/common/flow.json") ||
			fail "定義にない起点: $transition $origin"
	}

	matches_definition() { [[ $destination == "$expected" ]]; }

	verify_example() {
		local origin destination expected
		observe_example "$@"
		matches_definition || fail "行き先が定義と違う: $1 $origin → $destination（定義: $expected）"
		printf '%s\t%s\n' "$1" "$origin" >>"$covered"
	}

	check_coverage() {
		local missing
		jq -r '.transitions[] | select(.by == "decide") | .id as $id
			| .from | if type == "array" then .[] else . end | [$id, .] | @tsv' "$flow_repo/common/flow.json" |
			LC_ALL=C sort >"$test_dir/required" || return 1
		LC_ALL=C sort -u "$covered" >"$test_dir/examples" || return 1
		missing=$(LC_ALL=C comm -23 "$test_dir/required" "$test_dir/examples") || return 1
		if [[ -n $missing ]]; then
			printf '見本がない遷移と起点:\n%s\n' "$missing" >&2
			return 1
		fi
	}

	final_reply() {
		local round=$1
		shift
		final_round "$round" "$sha" round-1
		result "$round" claude-principal "$@"
	}

	minor_change() {
		ok_round
		set_changed_files README.md
		final_reply final-1 ✅ "$sha" なし
		review_round round-2 "$minor_head" code-reviewer
		result round-2 code-reviewer ✅ "$minor_head" なし 結果 "軽微の判定: 軽微 起点: $sha head: $minor_head 種類: コメント"
		printf '{"headRefOid": "%s"}\n' "$minor_head" >"$test_dir/head.json"
		printf 'コンフリクト: MERGEABLE head: %s\n' "$minor_head" >"$test_dir/conf-out"
		printf 'CI %s: 実行中\n' "$minor_head" >"$test_dir/ciwait-out"
	}

	findings() {
		printf '指摘の一覧: 1 件\n- 1. 修正対象: 計算。影響: 値がずれる\n\n指摘の箇所: 1 src.js:total %s\n' "$1"
	}

	keep_post() {
		add "$1" orchestrator "$(posted_body)" "$2"
		: >"$test_dir/posted.jsonl"
	}

	reset
	base_round
	result round-1 code-reviewer ✅ "$sha" なし
	result round-1 qa ✅ "$old" なし
	verify_example retry_review round-1

	reset
	ok_round
	verify_example request_final_review round-1

	reset
	ok_round
	final_reply final-1 ✅ "$old" なし
	verify_example retry_final_review final-1

	reset
	base_round
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(findings 新しい)"
	first=$(jq -er 'last.id' "$test_dir/comments.json")
	result round-1 qa ✅ "$sha" なし
	verify_example fix_after_review round-1
	keep_post fix-1 round-1
	review_round round-2 "$sha" code-reviewer qa
	result round-2 code-reviewer ❌ "$sha" なし 結果 "$(findings "同じ $first#1")"
	result round-2 qa ✅ "$sha" なし
	verify_example diagnose_after_review round-2

	reset
	base_round
	all_ok round-1 "$sha" code-reviewer qa
	final_reply final-1 ❌ "$sha" なし 結果 "$(findings 新しい)"
	first=$(jq -er 'last.id' "$test_dir/comments.json")
	verify_example fix_after_final_review final-1
	keep_post fix-1 final-1
	final_reply final-2 ❌ "$sha" なし 結果 "$(findings "同じ $first#1")"
	verify_example diagnose_after_review final-2

	reset
	ok_round
	add path orchestrator 'フロー: 短縮'
	printf 'CI %s: 実行中\n' "$sha" >"$test_dir/ciwait-out"
	verify_example ci_after_short_review round-1

	reset
	minor_change
	verify_example ci_after_minor_change round-2

	reset
	ok_round
	final_reply final-1 ✅ "$sha" なし
	printf 'CI %s: 実行中\n' "$sha" >"$test_dir/ciwait-out"
	verify_example ci_after_final_review final-1
	keep_post ci-wait-1 final-1
	rm "$test_dir/ciwait-out"
	verify_example request_merge final-1
	: >"$test_dir/posted.jsonl"
	printf 'CI %s: 判断が要る結果あり（CANCELLED 1 件）\n' "$sha" >"$test_dir/ciwait-out"
	verify_example request_ci_decision final-1

	check_coverage
	echo 'PASS flow: decide の出力と投稿先を遷移の定義に起点ごとに照合する'

	additional='{"id": "uncovered_review", "from": "review", "to": "fix", "when": "", "by": "decide", "action": [], "diagram": false}'
	edit_file="$flow_repo/common/flow.json"
	jq --argjson transition "$additional" '.transitions += [$transition]' "$edit_file" >"$test_dir/with-extra.json"
	cp "$edit_file" "$test_dir/definition.json"
	cp "$test_dir/with-extra.json" "$edit_file"
	if check_coverage 2>"$test_dir/err"; then fail '見本がない遷移を通した'; fi
	grep -qxF $'uncovered_review\treview' "$test_dir/err" || fail '見本がない遷移を示さない'
	cp "$test_dir/definition.json" "$edit_file"
	LC_ALL=C grep -vxF $'diagnose_after_review\tfinal_review' "$covered" >"$test_dir/missing-origin"
	cp "$test_dir/missing-origin" "$covered"
	if check_coverage 2>"$test_dir/err"; then fail '片方の起点だけで通した'; fi
	grep -qxF $'diagnose_after_review\tfinal_review' "$test_dir/err" || fail '見本がない起点を示さない'
	echo 'PASS flow: 見本がない遷移と片方の起点しかない遷移は失敗する'

	(
		test_dir=${flow_repo%/repo}
		edit "$decide" 'if skipped is not None:' 'if False:'
		passes '軽微な変更の分岐を消して ID だけを残す'
	)
	cp "$flow_repo/$decide" "$test_dir/monitor/squad-review-next"
	reset
	minor_change
	observe_example ci_after_minor_change round-2
	if matches_definition; then
		fail '軽微な変更の分岐を消して ID だけを残した見本が通った'
	fi
	echo 'PASS flow: 軽微な変更の分岐を消して ID だけを残すと失敗する'
)
