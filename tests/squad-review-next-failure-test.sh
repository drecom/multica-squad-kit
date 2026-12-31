#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
export MULTICA_AGENT_ID=orchestrator
reset

failure() {
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next failure test-issue "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
history() {
	local line i=0
	for line; do
		i=$((i + 1))
		add "history-$i-$n" orchestrator "$line"
	done
}
conflicting() { printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"; }
failed_ci() {
	fixture gh-pr-checks | jq --arg sha "$sha" '.headRefOid = $sha | .statusCheckRollup = [.statusCheckRollup[0] + {__typename: "CheckRun", workflowName: "CI", name: "test", status: "COMPLETED", conclusion: "FAILURE"}]' >"$test_dir/checks.json"
}
passed_ci() {
	failed_ci
	jq '.statusCheckRollup[0].conclusion = "SUCCESS"' "$test_dir/checks.json" >"$test_dir/checks.new" && mv "$test_dir/checks.new" "$test_dir/checks.json"
}
role_run() {
	local id=$1 role=$2 trigger=$3 state=$4
	fixture issue-runs comment | jq --arg id "$id" --arg role "$role" --arg trigger "$trigger" --arg state "$state" \
		'. + {id: $id, agent_id: $role, status: $state, trigger_comment_id: $trigger, delivered_comment_ids: [], created_at: "2026-11-10T12:30:00Z"}' |
		jq -s '.' >"$test_dir/runs.json"
}
fail_run() {
	jq --arg reason "$1" --arg error "${2-stopped}" 'map(. + {failure_reason: $reason, error: $error})' "$test_dir/runs.json" >"$test_dir/runs.new"
	mv "$test_dir/runs.new" "$test_dir/runs.json"
}
asked() {
	add ask-1 orchestrator "$(mention claude-implementer) テストを実行してください。" ""
}
test_reply() {
	add reply-1 claude-implementer "$1" ask-1
	jq 'map(if .id == "reply-1" then .source_task_id = "run-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	role_run run-1 claude-implementer ask-1 completed
}
expect_diagnosis() {
	local parent=$1 target=$2
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "診断の依頼でない: $(<"$test_dir/out") / $(<"$test_dir/err")"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	jq -e --arg parent "$parent" '.args | index("--parent") as $i | .[$i + 1] == $parent' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "返信先が違う: $(<"$test_dir/posted.jsonl")"
	local body
	body=$(posted_body)
	[[ $body == *"見直しの種類: 診断"* && $body == *"確認するコミット: $sha"* ]] || fail "診断の依頼の本文が違う: $body"
	grep -qxF "診断の依頼: 1 回目。失敗: 同じ誤り $target" <<<"$body" || fail "診断の依頼の行がない: $body"
	[[ $body != *'前の回:'* ]] || fail "きっかけは回でないので 前の回: を書かない: $body"
}
expect_lines() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 数えの行を置いて頼む\n'"$1" ]] || fail "数えの行が違う: $(<"$test_dir/out") / $(<"$test_dir/err")"
	expect_nothing_written
}
expect_uncounted() {
	expect_leader "数えない（$1"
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
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "診断のあとは書き済み: $(<"$test_dir/out") / $(<"$test_dir/err")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "診断の依頼は 1 件: $(<"$test_dir/posted.jsonl")"
expect_no_calls watch-calls
echo 'PASS failure: 同じきっかけの再実行は、行も診断の依頼も重ねない'

for args in 'trigger-1 --kind record' 'trigger-1 --kind other' 'trigger-1 conflict' 'trigger-1 --kind'; do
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
passed_line() { add passed-1 claude-implementer "通ったテスト: tests/a-test.sh" ""; }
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
