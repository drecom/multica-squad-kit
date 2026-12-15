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
