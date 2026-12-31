#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-failure-lib.sh"
export MULTICA_AGENT_ID=orchestrator
reset

test_reply() {
	add reply-1 claude-implementer "$1" ask-1
	jq 'map(if .id == "reply-1" then .source_task_id = "run-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	role_run run-1 claude-implementer ask-1 completed
}
conflict_case() {
	reset
	base_round
	history "$@"
	add trigger-1 claude-fixer "取り込みました。" ""
	conflicting
	failure trigger-1 --kind conflict
}
conflict_case
expect_lines $'直す失敗: コンフリクト\n修正の依頼: 1 回目'
conflict_case '直す失敗: コンフリクト'
expect_lines $'同じ誤り: コンフリクト 1 回目\n修正の依頼: 1 回目'
conflict_case '直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
expect_diagnosis trigger-1 コンフリクト
conflict_case '直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
reset
base_round
add trigger-1 claude-fixer "取り込みました。" ""
failure trigger-1 --kind conflict
expect_uncounted 'PR にコンフリクトがない'
echo 'PASS failure: コンフリクトは 2 回の再発のあと、1 回の実行で診断の依頼が出る'

ci_case() {
	reset
	base_round
	history "$@"
	add trigger-1 ci-monitor "CI が失敗しました。" ""
	failed_ci
	failure trigger-1 --kind ci
}
ci_case
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 1 回目'
ci_case '直す失敗: CI の CI / test'
expect_diagnosis trigger-1 'CI の CI / test'
ci_case '直す失敗: CI の CI / other'
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 1 回目'
reset
base_round
add trigger-1 ci-monitor "CI が失敗しました。" ""
passed_ci
failure trigger-1 --kind ci
expect_uncounted 'PR の head に失敗した CI のジョブがない'
echo 'PASS failure: 同じ CI のジョブの再発は、1 回の実行で診断の依頼が出る'

test_case() {
	local reply=$1
	shift
	reset
	base_round
	history "$@"
	asked
	test_reply "$reply"
	failure reply-1 --kind test
}
test_case '失敗したテスト: tests/a-test.sh'
expect_lines $'直す失敗: テスト tests/a-test.sh\n修正の依頼: 1 回目'
test_case '失敗したテスト: tests/a-test.sh' '直す失敗: テスト tests/a-test.sh'
expect_diagnosis reply-1 'テスト tests/a-test.sh'
test_case '落ちました。' '直す失敗: テスト tests/a-test.sh'
expect_uncounted 'きっかけに 失敗したテスト: の行がない'
reset
base_round
add reply-1 claude-implementer '失敗したテスト: tests/a-test.sh' ""
failure reply-1 --kind test
expect_uncounted 'きっかけが、同じタスクの依頼へのロールの返しでない'
reset
base_round
add note-1 human-1 '失敗したテスト: tests/a-test.sh' ""
failure note-1 --kind test
expect_uncounted 'きっかけの作者がスクワッドのロールでない'
echo 'PASS failure: 同じテストの再発は診断の依頼が出て、依頼への返しでなければ数えない'

run_case() {
	local reason=$1 error=$2
	shift 2
	reset
	base_round
	history "$@"
	asked
	role_run run-1 claude-implementer ask-1 failed
	fail_run "$reason" "$error"
	failure ask-1 --kind run
}
run_case timeout stopped
expect_lines '直す失敗: 実行 timeout'
run_case timeout stopped '直す失敗: 実行 timeout'
expect_diagnosis ask-1 '実行 timeout'
run_case agent_error.provider_quota_limit stopped '直す失敗: 実行 agent_error.provider_quota_limit'
expect_uncounted '使用上限'
run_case agent_error.unknown "You've hit your weekly limit · resets Nov 12"
expect_uncounted '使用上限'
run_case agent_error.provider_auth_or_access stopped
expect_uncounted '認証・権限'
run_case '' stopped
expect_uncounted '失敗の理由の記録がない'
reset
base_round
asked
role_run run-1 claude-implementer ask-1 completed
failure ask-1 --kind run
expect_uncounted 'きっかけの依頼に、失敗した実行がない'
reset
base_round
history '直す失敗: 実行 timeout'
asked
add cut-1 claude-implementer $'区切り: 1\n次に読む場所: テスト' ask-1
jq 'map(if .id == "cut-1" then .source_task_id = "run-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
role_run run-1 claude-implementer ask-1 completed
jq '. + [.[0] + {id: "run-2", status: "failed", failure_reason: "timeout", error: "stopped", kind: "direct", created_at: "2026-11-10T13:00:00Z"} | del(.trigger_comment_id) | .attribution.evidence = {kind: "issue_wakeup", ref_id: "wake-1"}]' "$test_dir/runs.json" >"$test_dir/runs.new"
mv "$test_dir/runs.new" "$test_dir/runs.json"
fixture issue-wakeups | jq '[. + {id: "wake-1", agent_id: "claude-implementer", instruction: "区切りの続きで起きました。 cut-1\n"}]' >"$test_dir/wakeups.json"
[[ $(cd "$test_dir" && bash monitor/squad-run-cut request-state test-issue ask-1 claude-implementer orchestrator) == '実行の状態: 続きが失敗 run-2 cut-1' ]] || fail '区切りの続きが失敗した見本になっていない'
failure ask-1 --kind run
expect_uncounted 'きっかけの依頼に、失敗した実行がない'
echo 'PASS failure: 同じ実行の失敗の再発は診断の依頼が出て、使用上限・認証・理由なし・区切りの続きの失敗は数えない'

conflict_case '直す失敗: コンフリクト'
add history-after orchestrator '同じ誤り: コンフリクト 1 回目' ""
: >"$test_dir/posted.jsonl"
failure trigger-1 --kind conflict
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "行を置いたあとは書き済み: $(<"$test_dir/out")"
expect_nothing_written
reset
base_round
history '直す失敗: CI の CI / test'
add trigger-1 ci-monitor "CI が失敗しました。" ""
failed_ci
echo orchestrator >"$test_dir/report-author"
failure trigger-1 --kind ci
expect_status 0
: >"$test_dir/watch-calls"
failure trigger-1 --kind ci
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "診断の返事を待つあいだは書き済み: $(<"$test_dir/out") / $(<"$test_dir/err")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "診断の依頼は 1 件: $(<"$test_dir/posted.jsonl")"
expect_no_calls watch-calls
echo 'PASS failure: 同じきっかけの再実行は、行も診断の依頼も重ねない'
