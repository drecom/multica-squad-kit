#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-failure-lib.sh"
export MULTICA_AGENT_ID=orchestrator
reset

for repair in '修正のロール' '設計のロール' 'なし'; do
	reset
	base_round
	history '直す失敗: CI の CI / test'
	add trigger-1 ci-monitor 'CI が失敗しました。'
	add reply-parent orchestrator '結果の返事の先'
	failed_ci
	echo orchestrator >"$test_dir/report-author"
	failure trigger-1 --kind ci --parent reply-parent
	expect_status 0
	diagnosis=直せる design=なし
	[[ $repair != '設計のロール' ]] || design=あり
	[[ $repair != なし ]] || diagnosis='人間の判断が要る'
	result posted-1 claude-principal ❌ "$sha" "$design" 結果 "診断: $diagnosis"$'\n'"直すロール: $repair"
	jq '.[-1].created_at = "2026-11-10T13:05:00Z"' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/watch-calls"
	failure trigger-1 --kind ci
	case $repair in
	'修正のロール')
		expect_lines $'同じ誤り: CI の CI / test 1 回目\n修正の依頼: 1 回目'
		add trigger-2 ci-monitor 'CI の失敗が再発しました。'
		jq 'map(if .id == "trigger-2" then .created_at = "2026-11-10T13:10:00Z" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
		mv "$test_dir/comments.new" "$test_dir/comments.json"
		failure trigger-2 --kind ci
		expect_leader '見直し'
		;;
	'設計のロール')
		expect_status 0
		[[ $(<"$test_dir/out") == '次の依頼: 修正の依頼は要らない' ]] || fail "修正への行を返した: $(<"$test_dir/out")"
		expect_nothing_written
		;;
	'なし') expect_leader '診断の直すロールを確認する' ;;
	esac
done
echo 'PASS failure: 同じきっかけで診断結果を使い、別のきっかけでは再発を見直しへ回す'

review_case() {
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	history "$@"
	review_round round-1 "$sha" code-reviewer qa
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding_list)"
	result round-1 qa ✅ "$sha" なし
	found=$(jq -r '[.[] | select(.id | startswith("res-code-reviewer"))][0].id' "$test_dir/comments.json")
}
three_requests=('修正の依頼: 1 回目' '修正の依頼: 2 回目' '修正の依頼: 3 回目')
rework='手戻りの見直し: 続ける。兆候: 修正の依頼が 4 回目。理由: テスト'

review_case "${three_requests[@]}" "$rework"
run round-1
expect_status 3
grep -qF '修正の依頼が 3 回に達している' "$test_dir/out" || fail "decide が 3 回で止まらない: $(<"$test_dir/out") / $(<"$test_dir/err")"
: >"$test_dir/posted.jsonl"
failure round-1 --kind review
expect_lines $'前の回: round-1\n同じ箇所: a.js:total 1 回目\n修正の依頼: 4 回目'
posted_request fix-4 $'前の回: round-1\n同じ箇所: a.js:total 1 回目\n修正の依頼: 4 回目'
failure round-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "review が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
review_case "${three_requests[@]}"
failure round-1 --kind review
expect_leader '数えの行き先が修正でない（修正の依頼 4 回目: 見直し）'
review_case "${three_requests[@]}" "$rework"
set_issue_labels label-imp
failure round-1 --kind review
expect_leader 'マークがあり、最上位のロールの結果がタスクにない'
review_case "${three_requests[@]}" "$rework" '同じ箇所: a.js:total 1 回目' '同じ箇所: a.js:total 2 回目'
set_issue_labels label-imp
failure round-1 --kind review
expect_status 3
grep -qF '次の依頼を決められません: マークがあり、最上位のロールの結果がタスクにない' "$test_dir/out" || fail "止まりの理由が違う: $(<"$test_dir/out")"
grep -q '^重なった診断: squad-review-next diagnose test-issue auto ' "$test_dir/out" || fail "重なった診断の行がない: $(<"$test_dir/out")"
expect_nothing_written
reset
base_round
all_ok round-1 "$sha" code-reviewer qa
failure round-1 --kind review
expect_uncounted 'この回は decide で修正の依頼にならない'
review_case
failure pr-made --kind review
expect_leader '回を認められない'
echo 'PASS failure: 3 回で止まった回は数えの行を返し、依頼のあとは書き済みになる'

item_case() {
	review_case "$@"
	add order-1 human-1 '1 と 2 を直してください。' ""
	set_human_members human-1
}
set_human_members() {
	jq --args '. as $members | . + [$ARGS.positional[] | $members[0] + {member_id: ., member_type: "member"}]' -- "$@" <"$test_dir/members.json" >"$test_dir/members.new"
	mv "$test_dir/members.new" "$test_dir/members.json"
}
item_case
failure order-1 --kind item --item "$found#1" --item "$found#2"
expect_lines $'直す指摘: 2 件（指示: order-1）\n同じ箇所: a.js:total 1 回目\n修正の依頼: 1 回目'
item_case
failure order-1 --kind item --item "$found#2"
expect_lines $'直す指摘: 1 件（指示: order-1）\n修正の依頼: 1 回目'
item_case
posted_request fix-item "直す指摘: 1 件（指示: order-1）"$'\n'"同じ箇所: a.js:total 1 回目"$'\n'"修正の依頼: 1 回目"$'\n'"- code-reviewer 1. 修正対象: 場所。影響: 失敗する（結果: [$found](#comment-$found)）"
failure order-1 --kind item --item "$found#1"
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "item が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
add order-2 human-1 '1 を直してください。' ""
failure order-2 --kind item --item "$found#1"
expect_lines $'直す指摘: 1 件（指示: order-2）\n修正の依頼: 2 回目'
item_case "${three_requests[@]}"
set_issue_labels label-imp
failure order-1 --kind item --item "$found#1"
expect_diagnosis order-1 '修正の依頼の回数（4 回目）'
evidence="$test_dir/posted-evidence.txt"
[[ $(<"$evidence") != *'1 と 2 を直してください。'* ]] || fail "診断の根拠に人間の文がある: $(<"$evidence")"
grep -qxF -- '- 1. 修正対象: 場所。影響: 失敗する' "$evidence" || fail "診断の根拠に指定の結果がない: $(<"$evidence")"
[[ $(<"$evidence") == *$'診断のあとの修正の依頼に含める指摘（直すロール: code-reviewer）:\n- 同じ箇所 a.js:total 1 回目: 修正'* ]] || fail "診断の根拠に残りの指摘がない: $(<"$evidence")"
item_case
failure order-1 --kind item --item "$found#3"
expect_uncounted "番号の指摘が実在しない: $found#3"
item_case
failure order-1 --kind item --item round-1#1
expect_uncounted '番号の指摘が実在しない: round-1#1'
item_case
set_roster orchestrator "${agent_roles[@]}"
failure order-1 --kind item --item "$found#1"
expect_uncounted 'きっかけの書き手がスクワッドの人間のメンバーでない'
item_case
add order-agent claude-fixer '1 を直してください。' ""
failure order-agent --kind item --item "$found#1"
expect_uncounted 'きっかけの書き手がスクワッドの人間のメンバーでない'
echo 'PASS failure: 番号の指定はスクワッドの人間だけを数え、実在しない番号は数えない'

diff_line='設計との差の扱い: a.js 戻す'
diff_case() {
	review_case "$@"
	add back-1 designer "$diff_line"$'\n'"戻してください。" ""
}
diff_case '同じ箇所: a.js:total 2 回目'
failure back-1 --kind diff
expect_lines $'戻す差: back-1\n修正の依頼: 1 回目'
posted_request fix-diff $'戻す差: back-1\n修正の依頼: 1 回目'
failure back-1 --kind diff
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "diff が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
diff_case
add back-2 claude-fixer "$diff_line" ""
failure back-2 --kind diff
expect_uncounted 'きっかけの書き手が設計のロールでない'
reset
base_round
add back-3 designer '設計との差の扱い: a.js 表に載せる' ""
failure back-3 --kind diff
expect_uncounted 'きっかけに 設計との差の扱い: … 戻す の行がない'
echo 'PASS failure: 戻す差は修正の依頼だけを数え、設計のロール以外の返事は数えない'

for args in 'trigger-1 --kind other' 'trigger-1 conflict' 'trigger-1 --kind' \
	'trigger-1 --kind item' 'trigger-1 --kind item --item res-1' 'trigger-1 --kind item --item res-1#0' \
	'trigger-1 --kind review --item res-1#1'; do
	reset
	read -r -a argv <<<"$args"
	failure "${argv[@]}"
	expect_status 2
	expect_nothing_written
done
echo 'PASS failure: 引数の誤りは終了 2 で何も書かない'

reset_case() {
	local head=$1
	shift
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	history "$head"
	"$@"
	review_round round-1 "$sha" code-reviewer qa
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
}
expect_reset() {
	expect_status 0
	grep -qxF "数え直し: 同じ誤り $1。理由: 直った（$2）" <<<"$(posted_body)" || fail "数え直しの行がない: $1 / $(posted_body) / $(<"$test_dir/err")"
}
expect_no_reset() {
	expect_status 0
	[[ $(posted_body) != *'数え直し:'* ]] || fail "数え直しの行を置かない: $(posted_body)"
}
passed_line() {
	asked
	test_reply '通ったテスト: ./tests/a-test.sh'
}
unbound_passed_line() { add passed-1 claude-implementer '通ったテスト: tests/a-test.sh' ""; }
request_done() {
	asked
	role_run run-1 claude-implementer ask-1 completed
}

reset_case '直す失敗: コンフリクト' true
expect_no_reset
reset_case '直す失敗: CI の CI / test' passed_ci
expect_reset 'CI の CI / test' '同じジョブが通った'
reset_case '直す失敗: CI の CI / test' failed_ci
expect_no_reset
reset_case '直す失敗: テスト tests/a-test.sh' passed_line
expect_reset 'テスト tests/a-test.sh' '同じテストが通った'
reset_case '直す失敗: テスト tests/a-test.sh' true
expect_no_reset
reset_case '直す失敗: テスト tests/a-test.sh' unbound_passed_line
expect_no_reset
reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add ask-1 orchestrator "直す失敗: 実行 timeout"$'\n'"$(mention claude-implementer) 続けてください。" ""
role_run run-1 claude-implementer ask-1 completed
review_round round-1 "$sha" code-reviewer qa
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_reset '実行 timeout' '同じ実行が成功した'
echo 'PASS failure: 直ったことを機械が確認した対象だけに、数え直し: の行を置く'
