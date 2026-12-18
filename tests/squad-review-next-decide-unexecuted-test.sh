#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

unexec_line='未実行: 検証スキルが未記入'
unexec_result() {
	add "unexec-$2-$n" "$2" $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$4"$'\n'"$3 demo-$2-test: 検証できていません"$'\n設計への指摘: なし\n'"${5-$unexec_line}"$'\n\n足りない欄: 検証スキルの記入'
}
stops() {
	run "$1"
	expect_leader "$2"
	expect_no_calls pr-watch-calls
	expect_no_calls pick-calls
	expect_no_calls compare-calls
}
stops_late() {
	run "$1"
	expect_leader "$2"
	expect_no_calls pick-calls
}

for mark in ⚠️ ❌; do
	reset
	set_merge_roster
	base_round
	result round-1 qa ✅ "$sha" なし
	unexec_result round-1 code-reviewer "$mark" "$sha"
	set_principal_pick claude-principal
	stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
done
reset
set_merge_roster
base_round
result round-1 qa ✅ "$sha" なし
add unexec-nomark code-reviewer $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n設計への指摘: なし\n'"$unexec_line"
stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
reset
set_merge_roster
base_round
result round-1 qa ✅ "$sha" なし
add unexec-bare code-reviewer $'/note\n返事の回: round-1\n'"$unexec_line"
stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
reset
set_merge_roster
base_round
result round-1 qa ✅ "$sha" なし
unexec_result round-1 code-reviewer ❌ "$sha"
jq 'map(if (.id | startswith("unexec-code-reviewer")) then .content |= sub("設計への指摘: なし"; "設計への指摘: あり") else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
echo 'PASS review-next-decide: 未実行の行がある結果は、⚠️・❌・マークなしでも、修正・最終レビュー・マージの依頼を書かず理由つきで終了 3 になる'

reset
base_round
unexec_result round-1 qa ⚠️ "$sha"
unexec_result round-1 code-reviewer ⚠️ "$sha"
stops round-1 '検証スキルが未記入で未実行（code-reviewer、qa）'
[[ $(head -n 1 "$test_dir/out") == '次の依頼を決められません: 検証スキルが未記入で未実行（code-reviewer、qa）' ]] || fail "理由が決めた形でない: $(<"$test_dir/out")"
reset
base_round
unexec_result round-1 code-reviewer ⚠️ "$sha"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
echo 'PASS review-next-decide: 未実行のロールのキーを組の順にすべて並べ、同じロールの最新の結果が検証済みなら未実行にしない'

reset
base_round
unexec_result round-1 code-reviewer ⚠️ "$sha"
result round-1 qa ✅ "$sha" なし
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
add round-2 qa "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: round-1"$'\n'"対象の PR: ${pr_url}"
result round-2 qa ✅ "$sha" なし
set_principal_pick claude-principal
stops round-2 '検証スキルが未記入で未実行（code-reviewer）'
echo 'PASS review-next-decide: 前の回: でたどったロールの未実行の結果でも、理由つきで終了 3 になる'

reset
base_round
add unreadable code-reviewer $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n結論のマークがない'
unexec_result round-1 qa ⚠️ "$sha"
stops round-1 '検証スキルが未記入で未実行（qa）'
reset
base_round
result round-1 qa ✅ "$sha" なし
add unreadable code-reviewer $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n結論のマークがない'
stops round-1 '返事の結果が読めない: code-reviewer'
reset
base_round
unexec_result round-1 qa ⚠️ "$sha"
stops round-1 '検証スキルが未記入で未実行（qa）'
echo 'PASS review-next-decide: 読めない結果や結果のないロールが組にあっても、未実行の結果があれば未実行の理由で止まる'

for line in '未実行: ガードに止められた' '未実行: 検証スキルが未記入です' "  $unexec_line" "> $unexec_line" "\`$unexec_line\`"; do
	reset
	base_round
	result round-1 qa ✅ "$sha" なし
	unexec_result round-1 code-reviewer ✅ "$sha" "$line"
	set_principal_pick claude-principal
	run round-1
	expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
done
reset
base_round
result round-1 qa ✅ "$sha" なし
unexec_result round-1 code-reviewer ⚠️ "$sha" "$unexec_line   "
stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
echo 'PASS review-next-decide: 違う値の未実行: の行、字下げと引用の行は当たらず、行末の空白だけ除いて読む'

for fence in $'```\n'"$unexec_line"$'\n```' $'~~~\n'"$unexec_line"$'\n~~~'; do
	reset
	base_round
	result round-1 qa ✅ "$sha" なし
	unexec_result round-1 code-reviewer ✅ "$sha" "$fence"
	set_principal_pick claude-principal
	run round-1
	expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
done
reset
base_round
result round-1 qa ✅ "$sha" なし
unexec_result round-1 code-reviewer ⚠️ "$sha" $'```\n例\n```\n'"$unexec_line"
stops round-1 '検証スキルが未記入で未実行（code-reviewer）'
echo 'PASS review-next-decide: 囲みの中の未実行: の行は未実行の結果にならず、数える行にあれば未実行の結果になる'

reset
set_merge_roster
ok_round
final_round final-1 "$sha" older
all_ok older "$sha" code-reviewer qa
unexec_result final-1 claude-principal ⚠️ "$sha"
stops_late round-1 '同じコミットの最終レビューが済んでいない: 検証スキルが未記入で未実行（claude-principal）'
: >"$test_dir/pr-watch-calls"
stops final-1 '検証スキルが未記入で未実行（claude-principal）'
reset
set_merge_roster
ok_round
final_round final-1 "$sha" older
unexec_result final-1 claude-principal ✅ "$sha"
stops_late round-1 '同じコミットの最終レビューが済んでいない: 検証スキルが未記入で未実行（claude-principal）'
echo 'PASS review-next-decide: 最上位のロールの結果が未実行なら、同じコミットの最終レビューを済んでいないとして、マージを頼まず理由つきで終了 3 になる'

reset
final_round prev-final "$old" older-round
unexec_result prev-final claude-principal ⚠️ fedcba9
ok_round
set_principal_pick claude-principal
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
expect_no_calls compare-calls
echo 'PASS review-next-decide: 未実行の最上位のロールの結果は、見る範囲の前の結果に使わず、PR の差分全体にする'
