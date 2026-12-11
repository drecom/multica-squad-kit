#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

reset
ok_round
add round-9 claude-fixer "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"観点: qa（テスト）"$'\n'"前の回: round-1"
run round-9
expect_leader '回を認められない'
reset
ok_round
add round-9 claude-fixer "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"観点: qa（テスト）"
run round-9
expect_failure 'スクワッドを決められない'
reset
ok_round
add round-9 orchestrator $'> 返事を待つロール: '"$(mentions qa)"$'\n確認するコミット: '"$sha"
run round-9
expect_leader '回を認められない（返事を待つロール: の行'
reset
ok_round
add round-9 orchestrator $'```\n返事を待つロール: '"$(mentions qa)"$'\n```\n確認するコミット: '"$sha"
run round-9
expect_leader '回を認められない（返事を待つロール: の行'
reset
ok_round
add round-9 qa $'/note\n返事の回: round-1\n返事を待つロール: '"$(mentions qa)"$'\n確認するコミット: '"$sha"$'\n前の回: round-1'
run round-9
expect_leader '回を認められない'
reset
ok_round
add round-9 human-1 "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n観点: qa（テスト）\n前の回: round-1'
run round-9
expect_leader '回を認められない'
reset
ok_round
add forged claude-fixer "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n観点: qa（テスト）'
add round-9 orchestrator "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: forged"
result round-9 qa ✅ "$sha" なし
result forged qa ✅ "$old" なし
run round-9
expect_leader '回を認められない'
echo 'PASS review-next-decide: 認めない回（作者違い・引用・囲み・結果・人間・途中に認めない回）では、何も書かず理由つきで終了 3 になる'

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
add round-2 qa "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: round-1"$'\n'"対象の PR: ${pr_url}"
result round-2 qa ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "決める実行のロールの頼み直しの回を認めていない: $(<"$test_dir/out")"
echo 'PASS review-next-decide: 決める実行のロールが書いた頼み直しの回は、リーダーの回につながれば認める'

final_case() {
	reset
	ok_round
	add final-1 "$2" "見直しの種類: 最終レビュー"$'\n'"確認するコミット: $4"$'\n'"見る範囲: PR の差分全体"$'\n'"返事を待つロール: $3"$'\n'"$principal_line"${5:+$'\n'"$5"}$'\n'"対象の PR: ${pr_url}"
	result final-1 "${7-claude-principal}" ✅ "$sha" なし
	run final-1
	expect_leader "${6-認められない（}"
	[[ -s $test_dir/status-calls ]] && fail "in_review にしている: $1"
	return 0
}
final_case '最上位のロールでないロールを待つ' orchestrator "$(mentions qa)" "$sha" '前の回: round-1' '最終レビューを認められない' qa
final_case 'リーダーでも決める実行のロールでもない作者' claude-fixer "$(mentions claude-principal)" "$sha" '前の回: round-1'
final_case '前の回: がない' orchestrator "$(mentions claude-principal)" "$sha" ''
final_case '前の回: が指す回がない' orchestrator "$(mentions claude-principal)" "$sha" '前の回: round-99'
final_case '待つロールが 2 つ' orchestrator "$(mentions claude-principal qa)" "$sha" '前の回: round-1'
final_case '確認するコミット: が指す回と違う' orchestrator "$(mentions claude-principal)" "$old" '前の回: round-1'
reset
ok_round
add design-1 orchestrator "見直しの種類: 設計の見直し"$'\n'"確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions claude-principal)"
add final-1 orchestrator "見直しの種類: 最終レビュー"$'\n'"確認するコミット: $sha"$'\n'"見る範囲: PR の差分全体"$'\n'"返事を待つロール: $(mentions claude-principal)"$'\n'"$principal_line"$'\n'"前の回: design-1"
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_leader '最終レビューを認められない'
reset
set_merge_roster
ok_round
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "認める最終レビューの回で進んでいない: $(<"$test_dir/out")"
echo 'PASS review-next-decide: 最終レビューの回は、条件を 1 つでも満たさなければ、マージを頼まず in_review にもせず、理由つきで終了 3 になる'

reset
set_merge_roster
ok_round
final_round final-1 "$sha" round-1
result final-1 qa ✅ "$sha" なし
run final-1
expect_leader '返事の結果がない: claude-principal'
reset
set_merge_roster
ok_round
review_round round-0b "$sha" code-reviewer qa
final_round final-1 "$sha" round-0b
result final-1 qa ✅ "$sha" なし
run round-1
expect_leader '同じコミットの最終レビューが済んでいない'
echo 'PASS review-next-decide: 最上位のロールでないロールの結果は、最終レビューの組にも済みにも数えない'

bad_final() {
	add final-bad claude-fixer "見直しの種類: 最終レビュー"$'\n'"確認するコミット: $sha"$'\n'"見る範囲: PR の差分全体"$'\n'"返事を待つロール: $(mentions claude-principal)"$'\n'"前の回: round-1"
}
reset
set_merge_roster
ok_round
review_round round-0b "$sha" code-reviewer qa
final_round final-1 "$sha" round-0b
result final-1 claude-principal ✅ "$sha" なし
bad_final
run round-1
expect_leader '最終レビューを認められない'
reset
set_merge_roster
ok_round
review_round round-0b "$sha" code-reviewer qa
final_round final-1 "$sha" round-0b
result final-1 qa ✅ "$sha" なし
bad_final
result final-bad claude-principal ✅ "$sha" なし
run round-1
expect_leader '最終レビューを認められない'
echo 'PASS review-next-decide: 元の回で実行したとき、同じコミットの認めない最終レビューの回があれば終了 3 になり、認める回に結果がなければ済みとしない'

reset
set_merge_roster
ok_round
review_round round-0b "$sha" code-reviewer qa
final_round final-1 "$sha" round-0b
result final-1 claude-principal ❌ "$sha" なし
bad_final
result final-bad claude-principal ✅ "$sha" なし
run round-1
expect_leader '最終レビューを認められない'
echo 'PASS review-next-decide: 認めない回への最上位のロールの結果を、修正の依頼にもマージの依頼にも数えない'
