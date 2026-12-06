#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$root/tests/review-body-table.sh"

check() {
	local expect=$1 label=$2 json=$3 number=$4
	reset
	ok_round
	add_json next orchestrator "$json"
	run round-1
	case $expect in
	control | mixed:*)
		expect_status 0
		[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "（${label}）書き済みにしていない: $(<"$test_dir/out")"
		expect_nothing_written ;;
	uncounted:*)
		expect_status 0
		[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "（${label}）書き済みにしている"
		[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "（${label}）次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")" ;;
	esac
}
body_table '修正の依頼: 1 回目' round-1 check representative
[[ $body_table_count -eq 10 ]] || fail "代表の行が 10 でない: ${body_table_count}"
echo "PASS review-next-decide: 本文の読み方の表の代表の ${body_table_count} 行で、数える制御記録は書き済み、数えない制御記録は次の依頼を 1 回書き、どれも止まらない"
