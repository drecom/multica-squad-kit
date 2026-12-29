#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

sha2=89abcdef0123456789abcdef0123456789abcdef
list=$'指摘の一覧: 1 件\n- 1. 推奨: a.js。扱い: 直さない（要件の外: 別のタスクで扱う）。影響: 表示順が限られる'
expect_reason_is() {
	expect_leader "$1"
	[[ $(head -n 1 "$test_dir/out") == "次の依頼を決められません: $1" ]] || fail "理由が違う: $(<"$test_dir/out")"
}
expect_merge_requested() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
	[[ $(posted_body) == *$'\nマージの依頼: '* ]] || fail "マージの依頼の本文でない: $(posted_body)"
}
no_principal() { set_roster orchestrator code-reviewer qa; }
second_round() {
	review_round round-2 "$sha2" code-reviewer qa
	jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ⚠️ "$sha" あり 結果 "$list"
run round-1
expect_reason_is '設計への指摘: あり（qa）'
expect_no_calls pick-calls
echo 'PASS review-next-decide: ⚠️ の設計への指摘は、同じ回の ❌ のコードの指摘があっても止まる'

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり 結果 "$list"
set_principal_pick claude-principal
run round-1
expect_reason_is '設計への指摘: あり（qa）'
expect_no_calls pick-calls
reset
no_principal
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり 結果 "$list"
run round-1
expect_reason_is '設計への指摘: あり（qa）'
echo 'PASS review-next-decide: ⚠️ の設計への指摘だけの回は、最上位のロールがあってもなくても止まる'

reset
set_merge_roster
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ⚠️ "$sha" あり 結果 "$list"
run round-1
expect_leader '設計への指摘: あり'
expect_no_calls pick-calls
echo 'PASS review-next-decide: 最終レビューの ⚠️ の設計への指摘は止まる'

reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list"
result round-1 qa ❌ "$sha" なし
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merge_requested
echo 'PASS review-next-decide: 再確認で ✅ になれば、初回の ⚠️ の設計への指摘では止まらずマージの依頼へ進む'

reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list"
result round-1 qa ✅ "$sha" なし
second_round
result round-2 code-reviewer ✅ "$sha2" なし
result round-2 qa ⚠️ "$sha2" あり 結果 "$list"
run round-2
expect_reason_is '設計への指摘: あり（qa）'
echo 'PASS review-next-decide: 再確認の回の ⚠️ の設計への指摘は止まる'

reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
result round-1 qa ⚠️ "$sha" あり 結果 "$list"
run round-1
expect_reason_is '設計への指摘: あり（code-reviewer、qa）'
expect_no_calls pick-calls
reset
no_principal
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり 結果 "$list"
add path orchestrator 'フロー: 短縮'
run round-1
expect_reason_is '設計への指摘: あり（qa）'
echo 'PASS review-next-decide: ❌ と ⚠️ の設計への指摘と、短縮フローの設計への指摘は止まる'
