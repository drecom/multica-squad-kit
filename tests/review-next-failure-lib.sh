#!/usr/bin/env bash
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
expect_lines() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 数えの行を置いて頼む\n'"$1" ]] || fail "数えの行が違う: $(<"$test_dir/out") / $(<"$test_dir/err")"
	expect_nothing_written
}
expect_uncounted() {
	expect_leader "数えない（$1"
}
finding_list() {
	printf '指摘の一覧: 2 件\n- 1. 修正対象: 場所。影響: 失敗する\n- 2. 記録のみ: 場所。影響: 小さい\n\n指摘の箇所: 1 a.js:total 新しい'
}
posted_request() {
	add "$1" orchestrator "$2"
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
