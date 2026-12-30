#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

design_stop='設計の変更が実装を始めたあとで、マークも 手戻りの見直し: もない（手戻りの見直しの判断）'

fix_body() {
	printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention "$1")" "$2" "$3" "$pr_url"
}

review_record='手戻りの見直し: 頼まない。兆候: 設計の変更。理由: 見本'
for body in \
	$'記録の見本\n```text\n'"$review_record"$'\n```' \
	$'~~~text\n'"$review_record"$'\n~~~' \
	$'<!--\n'"$review_record"$'\n-->' \
	$'> 引用\n'"$review_record" \
	$'    '"$review_record" \
	$'- '"$review_record" \
	$'```text\n'"$review_record" \
	"$review_record"$'\033'; do
	reset
	base_round
	add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
	add rework-example orchestrator "$body"
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_leader "$design_stop"
	expect_no_calls pick-calls
	expect_no_calls watch-calls
done
for body in \
	$'/note\n'"$review_record" \
	$'/note '"$review_record" \
	$'```text\n見本\n```\n'"$review_record" \
	"$review_record"$'\n別の行に制御文字\033がある'; do
	reset
	base_round
	add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
	add rework-review orchestrator "$body"
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_posted 修正 "$(fix_body claude-fixer 1 code-reviewer)"
done
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n手戻りの見直し: 頼まない。兆候: 設計の変更。理由: テスト'
add rework-review-other code-reviewer $'手戻りの見直し: 頼まない。兆候: 設計の変更。理由: テスト'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
expect_no_calls pick-calls
for desc in $'```text\n設計の変更: 実装を始めたあと\n```' $'> 設計の変更: 実装を始めたあと'; do
	reset
	base_round
	jq --arg d "$desc" '.description = $d' "$test_dir/issue.json" >"$test_dir/issue.new" && mv "$test_dir/issue.new" "$test_dir/issue.json"
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_posted 修正 "$(fix_body claude-fixer 1 code-reviewer)"
done
reset
base_round
jq '.description = "説明\n設計の変更: 実装を始めたあと"' "$test_dir/issue.json" >"$test_dir/issue.new" && mv "$test_dir/issue.new" "$test_dir/issue.json"
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n重要のマーク: 付けない（テスト）'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
expect_no_calls pick-calls
reset
set_issue_labels label-imp
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result design-r claude-principal ✅ "$old" なし
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "マークがあり最上位のロールの結果もあるのに修正でない: $(<"$test_dir/out")"
reset
set_issue_labels label-imp
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '最上位のロールの結果がタスクにない'
expect_no_calls pick-calls
reset
set_issue_labels label-imp
add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result design-r claude-principal ✅ "$old" なし
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "最上位のロールの結果があるのに修正でない: $(<"$test_dir/out")"
echo 'PASS review-next-decide: ❌ があれば修正を書き、実装を始めたあとの設計の変更と、重要で最上位の結果がないときはリーダーを起こす'
