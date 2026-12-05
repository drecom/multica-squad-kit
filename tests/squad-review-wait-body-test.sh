#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"
source "$root/tests/review-body-table.sh"

round_ts=$((now - 120))
both='result:a:r1:5 result:b:r2:6'

expect_not_blocked() {
	[[ $2 == 0 ]] || { printf '（%s）終了コード 0 を期待したが %s（標準エラー: %s）\n本文: %s\n' "$1" "$2" "$3" "$4" >&2; exit 1; }
	[[ $3 != *'制御記録を読めない'* ]] || { printf '（%s）止まってはいけない: %s\n' "$1" "$3" >&2; exit 1; }
}

check_status_row() {
	local expect=$1 label=$2 json=$3 number=$4 out code=0
	reset_calls
	build_comments $both decide:a:d1:90 | with_json x orchestrator agent 95 "$json" >"$test_dir/comments.json"
	out=$(REVIEW_WAIT_TEST_NOW=$((now + 870)) bash "$script" status test-issue 2>"$test_dir/err") || code=$?
	expect_not_blocked "status: $label" "$code" "$(<"$test_dir/err")" "$json"
}

check_proceed_row() {
	local expect=$1 label=$2 json=$3 number=$4 out code=0
	reset_calls
	build_comments $both ready:orch:k1:7 | with_json x orchestrator agent 8 "$json" >"$test_dir/comments.1.json"
	build_comments $both ready:orch:k1:7 claim:orch:posted-1:9 | with_json x orchestrator agent 8 "$json" >"$test_dir/comments.json"
	out=$(bash "$script" proceed test-issue k1 2>"$test_dir/err") || code=$?
	expect_not_blocked "proceed: $label" "$code" "$(<"$test_dir/err")" "$json"
}

body_table '修正の依頼: 1 回目' round check_status_row representative
rows=$body_table_count
body_table '修正の依頼: 1 回目' round check_proceed_row representative
[[ $rows -eq 10 && $body_table_count -eq 10 ]] || { echo "代表の行が 10 でない: ${rows}、${body_table_count}" >&2; exit 1; }
echo "PASS review-wait: 本文の読み方の表の代表の ${rows} 行で、status と proceed が、数える行の候補も数えない行の候補も止めない"
