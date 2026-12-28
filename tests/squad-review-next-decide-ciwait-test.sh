#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

conf_line="コンフリクト: MERGEABLE head: $sha"
lines_all=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')
ci_final_ok() {
	set_ci_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
ciwait() { printf '%s\n' "$@" >"$test_dir/ciwait-out"; }
expect_merge_with_ci_at_top() {
	local line=$1 expected
	expected=$(merge_body final-1 "$sha" "$conf_line" "${lines_all[@]}" | grep -vxF "CI ${sha}: 成功")
	expect_merge_posted "${expected%%$'\n'*}"$'\n'"$line"$'\n'"${expected#*$'\n'}" final-1
}

reset
ci_final_ok
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: 成功" "${lines_all[@]}")" final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator'
reset
ci_final_ok
ciwait "CI ${sha}: チェックなし"
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: チェックなし" "${lines_all[@]}")" final-1
reset
ci_final_ok
ciwait "CI ${sha}: 実行中（待つ上限の 2 時間を超えた）"
run final-1
expect_merge_with_ci_at_top "CI ${sha}: 実行中（待つ上限の 2 時間を超えた）"
reset
ci_final_ok
ciwait "CI ${sha}: 未確認（待つ上限の 2 時間を超えた）"
run final-1
expect_merge_with_ci_at_top "CI ${sha}: 未確認（待つ上限の 2 時間を超えた）"
expect_call_lacks pr-watch-calls ci-now
echo 'PASS review-next-decide: CI の成功とチェックなしはコンフリクトの行の次、待つ上限を超えた行は冒頭の 1 行の直下に置く'

reset
ci_final_ok
ciwait "CI ${sha}: チェックなし（すべて SKIPPED か NEUTRAL）"
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: チェックなし（すべて SKIPPED か NEUTRAL）" "${lines_all[@]}")" final-1
expect_call_lacks pr-watch-calls ci-now
echo 'PASS review-next-decide: CI がすべて SKIPPED か NEUTRAL のチェックなしなら、待ちの記録を書かず、その行を添えてマージの依頼を書く'

for line in "CI ${sha}: 判断が要る結果あり（CANCELLED 1 件）" "CI ${sha}: 判断が要る結果あり（CANCELLED 2 件、ACTION_REQUIRED 1 件、STALE 1 件、結論を読めない 1 件）"; do
	reset
	ci_final_ok
	ciwait "$line"
	run final-1
	expect_status 0
	expect_merge_with_ci_at_top "$line"
	[[ $(posted_body) == *'マージの依頼: '* ]] || fail "マージの依頼を書いていない: $(posted_body)"
	[[ $(posted_body) != *'マージの前の CI の待ち:'* ]] || fail "待ちの記録を書いている: $(posted_body)"
	[[ $(grep -c '^CI .*判断が要る結果あり' <<<"$(posted_body)") == 1 ]] || fail "判断が要る結果ありの行が 1 回でない: $(posted_body)"
	[[ $(<"$test_dir/out") != *'修正'* ]] || fail "修正へ回している: $(<"$test_dir/out")"
	expect_call_lacks pr-watch-calls ci-wait-clear
	expect_call_has pr-watch-calls 'conflicts test-issue --leader orchestrator'
	[[ $(posted_body) == *'待って。CI を再実行してからマージ'* && $(posted_body) == *'<th scope="row">CI</th>'* ]] ||
		fail '判断表に CI の再実行の推奨がない'
	case $line in
	*'CANCELLED 1 件'*) [[ $(posted_body) == *'<th scope="row">CI</th><td>取り消し 1 件</td>'* ]] || fail '判断表に取り消し 1 件がない' ;;
	esac
done
echo 'PASS review-next-decide: CI が判断が要る結果ありなら、修正へ回さず、その行を冒頭の 1 行の直下に置いてマージの依頼を 1 回書く'

reset
ci_final_ok
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
[[ $(posted_body) != *'mention://'* ]] || fail "CI の待ちの記録にメンションがある: $(posted_body)"
expect_no_calls status-calls
expect_call_lacks pr-watch-calls 'conflicts test-issue'
expect_call_lacks pr-watch-calls 'unlinked test-issue'
expect_call_lacks pr-watch-calls ci-wait-clear
reset
ci_final_ok
ciwait "CI ${sha}: 未確認"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 未確認\n前の回: final-1\n' "$sha")" final-1
expect_no_calls status-calls
reset
ci_final_ok
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
expect_call_lacks pr-watch-calls ci-now
expect_call_lacks pr-watch-calls 'unlinked test-issue'
reset
ci_final_ok
add ci-wait-1 orchestrator "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1' "$sha")" final-1
ciwait "CI ${sha}: 実行中"
run final-1
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: CI の待ち（記録は書き済み）' ]] || fail "標準出力が違う: $(<"$test_dir/out")"
expect_nothing_written
reset
ci_final_ok
ciwait "CI ${sha}: 実行中"
jq --arg body "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1' "$sha")" \
	'. + [(map(select(.id == "final-1")) | first) + {id: "ci-wait-late", author_id: "orchestrator", author_type: "agent", content: $body, created_at: "2026-11-10T13:00:00Z"}]' \
	"$test_dir/comments.json" >"$test_dir/comments.later.json"
run final-1
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: CI の待ち（記録は書き済み）' ]] || fail "読み直しで見えた記録を数えていない: $(<"$test_dir/out")"
expect_nothing_written
reset
ci_final_ok
add ci-wait-1 orchestrator "$(printf '````\n```\nマージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n```\n````' "$sha")" final-1
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
reset
ci_final_ok
add ci-wait-1 orchestrator "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n\n```\nマージの前の CI の待ち: CI %s: 実行中\n```' "$old" "$sha")" final-1
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
reset
ci_final_ok
add ci-wait-1 orchestrator "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: round-1' "$sha")" round-1
add ci-wait-2 orchestrator "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1' "$old")" final-1
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
reset
ci_final_ok
ciwait "CI ${sha}: 実行中"
touch "$test_dir/post-fail"
run final-1
expect_failure 'コメントの投稿に失敗した'
reset
ci_final_ok
ciwait "CI ${sha}: 実行中"
touch "$test_dir/comments-fail"
run final-1
expect_failure 'コメントを読めない'
echo 'PASS review-next-decide: CI が実行中か未確認なら、同じ回と head に 1 回だけ CI の待ちの記録を書き、状態を変えない'
