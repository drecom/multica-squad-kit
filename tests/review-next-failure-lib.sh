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
