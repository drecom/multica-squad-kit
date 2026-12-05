#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

run_item=$(fixture issue-runs)
set_runs() {
	jq -n --argjson base "$run_item" --args '[$ARGS.positional[] | split(":") as $p | $base + {agent_id: $p[0], status: $p[1]}]' -- "$@" >"$test_dir/runs.json"
}
final_pick_call() { printf 'pick test-issue principal%s --round round-1' "${1:+ $1}"; }

prev_final() {
	final_round prev-final "$old" older-round
	result prev-final claude-principal ✅ "$1" なし
}
reset
prev_final fedcba9
ok_round
set_principal_pick claude-principal
run round-1
expect_posted 最終レビュー "$(final_request_body "fedcba9..$sha")"
expect_calls compare-calls "fedcba9...$sha"
reset
prev_final fedcba9
ok_round
fixture gh-compare | jq '.status = "identical"' >"$test_dir/compare.json"
run round-1
[[ $(posted_body) == *"見る範囲: fedcba9..$sha"* ]] || fail "identical を祖先にしていない: $(posted_body)"
for state in diverged behind; do
	reset
	prev_final fedcba9
	ok_round
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run round-1
	[[ $(posted_body) == *'見る範囲: PR の差分全体'* ]] || fail "$state を全体にしていない: $(posted_body)"
done
reset
prev_final fedcba9
ok_round
touch "$test_dir/compare-fail"
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
reset
prev_final なし
ok_round
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
expect_no_calls compare-calls
reset
final_round prev-final "$old" older-round
result prev-final claude-principal ✅ 1111111 なし
result prev-final claude-principal ✅ fedcba9 なし
ok_round
run round-1
[[ $(posted_body) == *"見る範囲: fedcba9..$sha"* ]] || fail "最新の結果を使っていない: $(posted_body)"
reset
final_round prev-final "$old" older-round
result prev-final claude-principal ✅ 1111111 なし
add res-unreadable claude-principal $'/note\n返事の回: prev-final\n確認したコミット: fedcba9\n設計への指摘: なし\n\n結論のマークがない'
ok_round
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
expect_no_calls compare-calls
reset
final_round prev-final "$old" older-round
result older-round claude-principal ✅ fedcba9 なし
ok_round
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
expect_no_calls compare-calls
reset
ok_round
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体')"
expect_no_calls compare-calls
echo 'PASS review-next-decide: 最終レビューの範囲は、前の最終レビューのコミットが祖先のときだけ差分にする'
