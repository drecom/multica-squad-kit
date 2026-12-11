#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

fix_body() {
	printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention "$1")" "$2" "$3" "$pr_url"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_posted 修正 "$(fix_body claude-fixer 1 'code-reviewer、qa')"
expect_calls pick-calls 'pick test-issue fix --round round-1'
expect_no_calls watch-calls
reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ✅ "$sha" なし '前からある不具合 2 件'
result round-1 qa ✅ "$sha" なし
merge_depth='読む深さ: このコメントと PR の注意（重要でない。注意なし、残した指摘 0 件、前からある不具合 2 件）'
merge_pre='前からある不具合: 2 件（demo-code-reviewer-test 2 件）'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "コンフリクト: MERGEABLE head: $sha" '✅ demo-code-reviewer-test: 前からある不具合 2 件' '✅ demo-qa-test: 結果')"
expect_no_calls pick-calls
echo 'PASS review-next-decide: ✅ で前からある不具合の件数だけの結果は、修正の依頼を書かずマージの依頼へ進む'
second_reason='修正の依頼が 2 回目から（同じ誤りと同じ部品はリーダーが判断する）'
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
expect_no_calls watch-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
for i in 1 2 3; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '修正の依頼が 3 回に達している（手戻りの見直しか続行の確認）'
[[ $(<"$test_dir/out") != *'（共通 4）'* ]] || fail "古い理由の行のまま: $(<"$test_dir/out")"
[[ $(<"$test_dir/out") != *"$second_reason"* ]] || fail "3 回の理由に 2 回目からの理由が混ざった: $(<"$test_dir/out")"
expect_no_calls pick-calls
reset
base_round
add conflict-fix orchestrator $'コンフリクトを解消してください。\n修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
set_issue_labels label-imp
add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result design-r claude-principal ✅ "$old" なし
for i in 1 2 3 4 5 6; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: decide の修正の依頼\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: decide の修正の依頼\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: decide の修正の依頼\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ誤り: 同じ入力で同じ部品が落ちる\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
design_stop='設計の変更が実装を始めたあとで、マークも 手戻りの見直し: もない（手戻りの見直しの判断）'
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
expect_no_calls pick-calls
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
add rework-review orchestrator $'手戻りの見直し: 頼まない。兆候: 設計の変更。理由: 見直しの結果が PR にある'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "リーダーの 手戻りの見直し: があるのに修正でない: $(<"$test_dir/out")"
