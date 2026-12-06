#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"
source "$root/tests/review-body-table.sh"

check_ci_wait_row() {
	local expect=$1 label=$2 json=$3 number=$4
	wait_fixture
	old_wait
	requested_chain_json principal agent 2026-01-01T00:02:00Z "$json"
	case $expect in
	control | mixed:*)
		wait_output "CI $head: マージを依頼済み" 2>/dev/null
		assert_cleared ;;
	uncounted:*)
		wait_output "CI $head: 実行中" 2>"$test_dir/wait-err"
		grep -q '^数えない行: merge-1 [0-9]* 行目: ' "$test_dir/wait-err" || { printf '（%s）数えない行を標準エラーに出していない: %s\n' "$label" "$(<"$test_dir/wait-err")" >&2; exit 1; }
		assert_jq '.metadata.ci_wait_head == "'"$head"'" and (.metadata | has("ci_wait_since") and has("ci_wait_rule"))' "$test_dir/task.json"
		[[ ! -s $test_dir/posted.jsonl ]] || { printf '（%s）コメントを書いてはいけない\n' "$label" >&2; exit 1; } ;;
	esac
}

body_table "マージの依頼: $head" final-1 check_ci_wait_row representative
rows=$body_table_count
[[ $rows -eq 10 ]] || { echo "代表の行が 10 でない: $rows" >&2; exit 1; }
echo "PASS ci-wait: 本文の読み方の表の代表の ${rows} 行で、数える制御記録だけを依頼済みと読み、数えない候補は実行中として待ち、数えない行を標準エラーに出す"
