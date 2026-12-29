#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

final_pick_call() { printf 'pick test-issue principal 最終レビュー --round round-1'; }

reset
ok_round
set_principal_pick codex-principal
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体' codex-principal)"
expect_calls pick-calls "$(final_pick_call)"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator codex-principal'
reset
ok_round
set_principal_pick codex-principal
set_metadata ci_wait_head "$sha"
set_unfilled_skill
run round-1
expect_gate_stop 'レビュー前の検証の欄が未記入（demo/project）'
expect_no_calls pick-calls
expect_call_lacks pr-watch-calls ci-wait-clear
echo 'PASS review-next-decide: 最終レビューの依頼は、レビュー前の検証を確認し直し、止まるときは最上位のロールを選ばず、投稿も監視もしない'
reset
ok_round
set_principal_pick codex-principal
touch "$test_dir/post-fail"
run round-1
expect_failure 'コメントの投稿に失敗した'
expect_calls watch-calls $'watch test-issue round-1 --agent-id orchestrator codex-principal\nunwatch test-issue'
reset
ok_round
touch "$test_dir/runs-fail"
run round-1
expect_status 0
expect_calls pick-calls "$(final_pick_call)"
echo 'PASS review-next-decide: 最終レビューは、場面 最終レビュー を渡して最上位のロールを選ぶ。ランタイムは渡さず、実行の一覧を読まない'

reset
ok_round
jq '.assignee_type = "member" | .assignee_id = "human-1"' "$test_dir/issue.json" >"$test_dir/issue.new" && mv "$test_dir/issue.new" "$test_dir/issue.json"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "担当がメンバーのとき、回のスクワッドから決めていない: $(<"$test_dir/out")"
reset
ok_round
jq '. + [.[0] + {id: "squad-other", name: "DEMO-OTHER", leader_id: "other-leader", creator_id: "human-2"}]' "$test_dir/squads.json" >"$test_dir/squads.new" && mv "$test_dir/squads.new" "$test_dir/squads.json"
jq '.assignee_id = "squad-other"' "$test_dir/issue.json" >"$test_dir/issue.new" && mv "$test_dir/issue.new" "$test_dir/issue.json"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "担当が別のスクワッドのとき、回のスクワッドから決めていない: $(<"$test_dir/out")"
grep -q 'squad-test' "$test_dir/calls.jsonl" || fail "回のスクワッドのロールの一覧を読んでいない: $(<"$test_dir/calls.jsonl")"
! grep -q 'squad-other' "$test_dir/calls.jsonl" || fail "担当の別のスクワッドのロールの一覧を読んでいる: $(<"$test_dir/calls.jsonl")"
jq 'map(select(.id == "squad-test"))' "$test_dir/squads.json" >"$test_dir/squads.new" && mv "$test_dir/squads.new" "$test_dir/squads.json"
reset
ok_round
jq 'map(.leader_id = "someone-else")' "$test_dir/squads.json" >"$test_dir/squads.new" && mv "$test_dir/squads.new" "$test_dir/squads.json"
run round-1
expect_failure 'スクワッドを決められない'
jq 'map(.leader_id = "orchestrator")' "$test_dir/squads.json" >"$test_dir/squads.new" && mv "$test_dir/squads.new" "$test_dir/squads.json"
echo 'PASS review-next-decide: スクワッドは、回を書いたロールから決める'

reset
set_merge_roster
ok_round
add path orchestrator 'フロー: 短縮'
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail '短縮フローがマージの依頼へ進まない'
expect_no_calls pick-calls
expect_no_calls watch-calls
reset
ok_round
add path orchestrator 'フロー: 短縮'
set_issue_labels label-imp
run round-1
expect_leader '短縮フローに重要のマークがある'
expect_no_calls pick-calls
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
add path orchestrator 'フロー: 短縮'
set_issue_labels label-imp
run round-1
expect_leader '短縮フローに重要のマークがある'
reset
ok_round
add path-short orchestrator 'フロー: 短縮'
add path-normal orchestrator 'フロー: 通常'
set_issue_labels label-imp
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
reset
ok_round
add path-short orchestrator 'フロー: 短縮'
add path-normal orchestrator 'フロー: 通常'
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
echo 'PASS review-next-decide: 短縮フローだけ最終レビューを飛ばし、重要が付いた短縮フローは止め、通常フローでは頼む'

reset
ok_round
final_round final-1 "$sha" round-1
result final-1 claude-principal ⚠️ "$sha" なし
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "最上位のロールの ⚠️ が修正でない: $(<"$test_dir/out")"
grep -q '直す指摘: claude-principal（' <<<"$(posted_body)" || fail "直す指摘が最上位のロールでない: $(posted_body)"
reset
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ⚠️ "$sha" なし
run round-1
expect_leader '⚠️ の結果がある'
expect_no_calls pick-calls
echo 'PASS review-next-decide: 最終レビューの ⚠️ は修正の依頼を書き、マージの依頼を書かない'
