#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"

run_cmd() {
	status=0
	output=$(cd "$test_dir" && bash "$script" "$@") || status=$?
}
no_post() { [[ ! -s $test_dir/posted.jsonl ]]; }
expected_mismatch='返信先: 合わない 親: other-comment きっかけ: handoff-comment まとめて届いた: なし'

reset_fixture
set_reply_run handoff-comment
printf 'other-comment' >"$test_dir/allowed-parent"
run_cmd ci-held test-issue other-comment
[[ $status == 5 && $output == "$expected_mismatch" ]]
no_post
echo 'PASS ci-held: 親がきっかけと合わなければ 5 と返信先の行だけを出し、投稿しない'

reset_fixture
set_reply_run handoff-comment
printf 'handoff-comment' >"$test_dir/allowed-parent"
run_cmd ci-held test-issue handoff-comment
[[ $status == 0 && $output == $'CI / test\nexternal' ]]
assert_jq -s 'length == 1 and (.[0].args | index("--parent") as $i | .[$i+1] == "handoff-comment")' "$test_dir/posted.jsonl"
echo 'PASS ci-held: 親がきっかけと合えば投稿し、失敗を出す'

reset_fixture
set_reply_run other-trigger '["handoff-comment"]'
printf 'handoff-comment' >"$test_dir/allowed-parent"
run_cmd ci-held test-issue handoff-comment
[[ $status == 0 && $output == $'CI / test\nexternal' ]]
echo 'PASS ci-held: まとめて届いたコメントの下でも投稿する'

reset_fixture
set_reply_run handoff-comment
reject_reply
run_cmd ci-held test-issue handoff-comment
[[ $status == 5 && $output == "返信先: 拒否 親: handoff-comment 示された親: $reply_uuid" ]]
no_post
echo 'PASS ci-held: 投稿が拒否されたら 5 と拒否の行だけを出し、失敗を出さない'

reset_fixture
set_reply_run handoff-comment
printf 'issue comment add' >"$test_dir/fail"
run_cmd ci-held test-issue handoff-comment
[[ $status != 0 && $status != 5 && $output != 返信先:* ]]
echo 'PASS ci-held: 返信先と関係のない投稿の失敗は 5 にしない'

reset_fixture
printf 'other-comment' >"$test_dir/allowed-parent"
run_cmd ci-held test-issue other-comment
[[ $status == 0 && $output == $'CI / test\nexternal' ]]
echo 'PASS ci-held: きっかけの分かる実行がなければ照合しない'

wait_fixture
old_wait
status_pr FAILURE
set_reply_run trigger-comment
cp "$test_dir/task.json" "$test_dir/task-before.json"
cp "$test_dir/rules.json" "$test_dir/rules-before.json"
run_cmd ci-wait test-issue orchestrator other-comment
[[ $status == 5 && $output == '返信先: 合わない 親: other-comment きっかけ: trigger-comment まとめて届いた: なし' ]]
cmp -s "$test_dir/task.json" "$test_dir/task-before.json"
cmp -s "$test_dir/rules.json" "$test_dir/rules-before.json"
[[ ! -s $test_dir/wakeups.jsonl ]]
no_post
echo 'PASS ci-wait: 親がきっかけと合わなければ 5 と返信先の行だけを出し、待ちの記録も規則も投稿も変えない'

wait_fixture
old_wait
status_pr FAILURE
set_reply_run trigger-comment
run_cmd ci-wait test-issue orchestrator trigger-comment
[[ $status == 0 ]]
[[ $output == "CI $head: 失敗あり"$'\nCI / test' ]]
assert_cleared
assert_jq -s 'length == 1 and (.[0].args | index("--parent") as $i | .[$i+1] == "trigger-comment")' "$test_dir/posted.jsonl"
echo 'PASS ci-wait: 親がきっかけと合えば、失敗を投稿してから待ちを片づける'

wait_fixture
old_wait
status_pr FAILURE
set_reply_run trigger-comment
reject_reply
run_cmd ci-wait test-issue orchestrator trigger-comment
[[ $status == 5 && $output == "返信先: 拒否 親: trigger-comment 示された親: $reply_uuid" ]]
no_post
assert_jq --arg head "$head" '.metadata.ci_wait_head == $head and .metadata.ci_wait_rule == "old-wait"' "$test_dir/task.json"
assert_jq '[.[] | select(.id == "old-wait")] | length == 1' "$test_dir/rules.json"
rm -f "$test_dir/reject-add"
run_cmd ci-wait test-issue orchestrator trigger-comment
[[ $status == 0 && $output == "CI $head: 失敗あり"$'\nCI / test' ]]
assert_cleared
assert_jq -s 'length == 1' "$test_dir/posted.jsonl"
echo 'PASS ci-wait: 失敗の投稿が拒否されたら 5 を返して待ちの記録と規則を残し、直した親で再実行すれば片づく'

wait_fixture
old_wait
status_pr SUCCESS
set_reply_run trigger-comment
reject_reply
run_cmd ci-wait test-issue orchestrator trigger-comment
[[ $status == 0 && $output == "CI $head: 成功" ]]
no_post
assert_cleared
echo 'PASS ci-wait: 投稿のない終わり方は拒否の設定があっても今までどおり終える'

wait_fixture
old_wait
status_pr none
set_reply_run trigger-comment
run_cmd ci-wait test-issue orchestrator other-comment
[[ $status == 5 ]]
echo 'PASS ci-wait: 待ちの続きの経路でも親の不一致は 5 を返す'
