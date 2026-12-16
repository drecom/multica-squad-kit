#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

final_posted_parent() { jq -r '.args | index("--parent") as $i | .[$i + 1]' "$test_dir/posted.jsonl"; }
conf_line="コンフリクト: MERGEABLE head: $sha"
lines_all=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')
ci_final_ok() {
	set_ci_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}

reset
ok_round
set_reply_run trigger-9
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" trigger-9
expect_calls watch-calls 'watch test-issue trigger-9 --agent-id orchestrator claude-principal'
expect_calls pick-calls 'pick test-issue principal 最終レビュー --round round-1'
echo 'PASS review-next-decide: 実行のきっかけがあれば、依頼をきっかけの下に書き、監視の親にも渡し、前の回は回のコメントのままにする'

reset
ok_round
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" round-1
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator claude-principal'
echo 'PASS review-next-decide: 実行のきっかけを読めないときは、回のコメントの下に書く'

reset
ok_round
set_reply_run trigger-9
run round-1 --parent trigger-9
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" trigger-9
reset
ok_round
set_reply_run trigger-9 '["trigger-8"]'
run round-1 --parent trigger-8
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" trigger-8
expect_calls watch-calls 'watch test-issue trigger-8 --agent-id orchestrator claude-principal'
echo 'PASS review-next-decide: --parent がきっかけかまとめて届いたコメントなら、それを親にする'

reset
ok_round
set_reply_run trigger-9
run round-1 --parent other-parent
expect_status 5
[[ $(<"$test_dir/out") == '返信先: 合わない 親: other-parent きっかけ: trigger-9 まとめて届いた: なし' ]] || fail "合わない行が違う: $(<"$test_dir/out")"
expect_nothing_written
expect_no_calls pick-calls
echo 'PASS review-next-decide: --parent がきっかけに合わなければ、何も書かず 5 で止まる'

reset
ok_round
set_reply_run trigger-9
run round-1 --parent ''
expect_status 2
expect_nothing_written
reset
ok_round
set_reply_run trigger-9
run round-1 '' --parent trigger-9
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" trigger-9
echo 'PASS review-next-decide: --parent の値が空なら使い方の誤りにし、起きた規則の後ろでも受ける'

reset
ci_final_ok
set_reply_run trigger-9
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: 成功" "${lines_all[@]}")" trigger-9
expect_calls pr-watch-calls $'link-check test-issue trigger-9\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator trigger-9\nconflicts test-issue --leader orchestrator'
echo 'PASS review-next-decide: 紐付けと CI の待ちの親はきっかけ、CI の登録は回のコメントのまま'

reset
ci_final_ok
set_reply_run trigger-9
printf '返信先: 合わない 親: trigger-9 きっかけ: other 起こした: x\n' >"$test_dir/link-out"
echo 5 >"$test_dir/link-status"
run final-1
expect_status 5
[[ $(<"$test_dir/out") == '返信先: 合わない 親: trigger-9 きっかけ: other 起こした: x' ]] || fail "内側の行を渡していない: $(<"$test_dir/out")"
expect_nothing_written
reset
ci_final_ok
set_reply_run trigger-9
printf '返信先: 合わない 親: trigger-9 きっかけ: other 起こした: x\n' >"$test_dir/ciwait-out"
echo 5 >"$test_dir/ciwait-status"
run final-1
expect_status 5
[[ $(<"$test_dir/out") == '返信先: 合わない 親: trigger-9 きっかけ: other 起こした: x' ]] || fail "CI の待ちの行を渡していない: $(<"$test_dir/out")"
echo 5 >"$test_dir/ciwait-status"
rm "$test_dir/ciwait-out"
run final-1
expect_status 1
echo 'PASS review-next-decide: 内側の squad-pr-watch が 5 で返したら、その返信先の行を標準出力に出して 5 で止まる'

reset
ok_round
set_reply_run trigger-9
reject_reply
run round-1
expect_status 5
[[ $(<"$test_dir/out") == "返信先: 拒否 親: trigger-9 示された親: $reply_uuid" ]] || fail "拒否の行が違う: $(<"$test_dir/out")"
[[ ! -s $test_dir/posted.jsonl ]] || fail "拒否されたのに書けている"
expect_calls watch-calls $'watch test-issue trigger-9 --agent-id orchestrator claude-principal\nunwatch test-issue'
rm "$test_dir/reject-add"
: >"$test_dir/watch-calls"
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')" trigger-9
echo 'PASS review-next-decide: 投稿が返信先で拒まれたら、監視を外して 5 で止まり、やり直せる'

reset
ci_final_ok
set_reply_run trigger-9
printf 'CI %s: 実行中\n' "$sha" >"$test_dir/ciwait-out"
reject_reply
run final-1
expect_status 5
[[ $(<"$test_dir/out") == "返信先: 拒否 親: trigger-9 示された親: $reply_uuid" ]] || fail "待ちの記録の拒否の行が違う: $(<"$test_dir/out")"
rm "$test_dir/reject-add"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" trigger-9
echo 'PASS review-next-decide: CI の待ちの記録は、きっかけの下に書き、前の回は回のコメントのままにする'

reset
ci_final_ok
set_reply_run trigger-9
printf 'CI %s: 実行中\n' "$sha" >"$test_dir/ciwait-out"
run final-1 rule-9
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" trigger-9
expect_call_has pr-watch-calls 'ci-wait test-issue orchestrator trigger-9 rule-9'
echo 'PASS review-next-decide: 起きた規則つきの再開でも、CI の待ちの親はきっかけ、前の回は回のコメントのまま'

reset
ok_round
set_reply_run trigger-9
printf 'Error: 409 squad leader recorded no_action; comments are not allowed for this task' >"$test_dir/reject-add"
run round-1
expect_status 1
[[ $(<"$test_dir/out") != *返信先* ]] || fail "返信先と関係のない拒否で返信先の行が出た: $(<"$test_dir/out")"
echo 'PASS review-next-decide: 返信先と関係のない拒否は 5 にしない'

assert_no_rejected_calls
