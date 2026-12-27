#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/pr-watch-link-retry-fixture.sh"

run_link() {
	local parent=$1
	status=0
	output=$(cd "$test_dir" && bash "$script" link-check test-issue ${parent:+"$parent"}) || status=$?
}
nothing_written() {
	assert_jq -s '[.[] | select((.[0:3] == ["issue","comment","add"]) or (.[0:3] == ["issue","metadata","set"]) or (.[0:3] == ["issue","metadata","delete"]) or (.[0:2] == ["issue","pull-requests"] and (.[2] == "link")))] | length == 0' "$test_dir/calls.jsonl"
	no_api
	[[ ! -s $test_dir/posted.jsonl ]]
}

reset_retry
set_reply_run trigger-1
run_link other-comment
[[ $status == 5 ]]
[[ $output == '返信先: 合わない 親: other-comment きっかけ: trigger-1 まとめて届いた: なし' ]]
nothing_written
pending_remains
echo 'PASS link-check: 親がきっかけと合わなければ 5 と返信先の行だけを出し、書き込みも API も呼ばない'

reset_retry
set_reply_run other-trigger '["trigger-1"]'
run_link trigger-1
[[ $status == 0 && $output == "紐付け: 紐付いていない pr: $pr" ]]
api_once
check_record '一覧にない（200）'
echo 'PASS link-check: まとめて届いたコメントの下なら照合を通し、試み直しを書く'

reset_retry
set_reply_run trigger-1
run_link ''
[[ $status == 0 && $output == "紐付け: 紐付いていない pr: $pr" ]]
api_once
echo 'PASS link-check: 親を省くと照合せず今までどおり動く'

reset_retry
run_link other-comment
[[ $status == 0 && $output == "紐付け: 紐付いていない pr: $pr" ]]
echo 'PASS link-check: きっかけの分かる実行がなければ照合せず今までどおり動く'

reset_retry
set_reply_run trigger-1
reject_reply
run_link trigger-1
[[ $status == 0 ]]
[[ $output == "返信先: 拒否 親: trigger-1 示された親: $reply_uuid"$'\n'"紐付け: 紐付いていない pr: $pr" ]]
api_once
pending_remains
echo 'PASS link-check: 試み直しの投稿が拒否されたら、拒否の行を足すだけで結果と終了コードは変えない'

reset_retry
set_reply_run trigger-1
touch "$test_dir/fail-post"
run_link trigger-1
[[ $status == 0 && $output == "紐付け: 紐付いていない pr: $pr" ]]
echo 'PASS link-check: 返信先と関係のない投稿の失敗では行を足さない'

reset_retry
rm -f "$test_dir/trigger-comment"
update_task '.status = "in_review"'
set_reply_run other-trigger
jq '.[0].agent_id = "monitor"' "$test_dir/runs.json" >"$test_dir/runs-agent.json"
mv "$test_dir/runs-agent.json" "$test_dir/runs.json"
status=0
output=$(cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator monitor) || status=$?
[[ $status == 0 ]]
[[ $output != *'返信先:'* ]]
api_once
assert_jq -s '[.[] | select(.body | startswith("/note\n紐付けの試み直し:"))] | length == 1 and (.[0].args | (index("--parent") as $i | .[$i+1] == "ci-thread"))' "$test_dir/posted.jsonl"
assert_jq -s '[.[] | select(.body | contains("CI の失敗を検出しました。"))] |
	length == 1 and (.[0].body | contains("失敗の詳細は PR のチェックで確認してください。"))
	and (.[0].args | index("--attachment") == null)' "$test_dir/posted.jsonl"
echo 'PASS unlinked-check: 保存した返信先で書く経路は、きっかけと合わなくても照合せず、5 も返信先の行も出さない'
