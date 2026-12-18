#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-recover-common.sh"

arm_hook() {
	printf '%s\n' "$1" >"$test_dir/hook-match"
	printf 'cd %q && env MULTICA_AGENT_ID=%q bash %q %s\n' "$test_dir" "$2" "$script" "$3" >"$test_dir/hook"
	chmod +x "$test_dir/hook"
}

arm_recover() { arm_hook "$1" orchestrator 'recover test-issue trigger-comment'; }

requested_a() {
	[[ -f $test_dir/hook-ran || -f $test_dir/decide-hook-ran ]] || fail '差し込みが流れていない'
	[[ $(comment_count 'レビュー結果の再報告: round agent-a') == 1 ]] || fail "再報告を頼んでいない: $(<"$test_dir/hook-output")"
	set_run "$a" running "$(jq -r '[.[] | select(.content | contains("レビュー結果の再報告: round agent-a"))][0].id' "$test_dir/comments.json")"
}

epoch_now() { model | jq -r .epoch; }

return_after_request() {
	return_role "$a" R
	[[ $(decides_of "$(epoch_now)") == 1 ]] || fail "頼んだロールが返ったあとの decide が $(decides_of "$(epoch_now)") 回"
	[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼がない'
	[[ ! -s $test_dir/violations ]] || fail "返っていないロールがいるのに decide が流れた: $(<"$test_dir/violations")"
}

new_round
label='settle が記録を書く直前の再報告'
return_role "$a" U
arm_recover '返事の待ち: 次の依頼を決めます'
return_role "$b" R
requested_a
[[ $(decides) == 0 ]] || fail '再報告を頼んだあとに decide が流れた'
return_after_request

new_round
label='proceed が記録を書く直前の再報告'
return_role "$a" U
return_role "$b" R
[[ $(decides) == 1 ]] || fail "止まりまでの decide が $(decides) 回"
arm_recover '返事の待ち: この回を次へ回します'
proceed_now
requested_a
[[ $proceed_output == *'返事の待ち: 再報告が頼まれたので何もしない'* ]] || fail "proceed が止まらない: $proceed_output"
[[ $(deleted_rules) == 0 ]] || fail '監視を消した'
has_watch '--timeout trigger-comment' || fail '回の監視がない'
has_watch '--recovery-timeout round agent-a' || fail '再報告の期限の監視がない'
return_after_request

new_round
label='decide が流れているあいだの再報告'
return_role "$a" U
printf 'cd %q && env MULTICA_AGENT_ID=orchestrator bash %q recover test-issue trigger-comment\n' "$test_dir" "$script" >"$test_dir/decide-hook"
return_role "$b" R
requested_a
[[ $(comment_count '返事がそろいました') == 1 ]] || fail '止まりの知らせがない'
[[ $(comment_count '世代:') == 0 ]] || fail '止まりの知らせが新しい世代になった'
model | jq -e '.notice | not' >/dev/null || fail '前の世代の知らせを新しい世代に数えた'
[[ $(state_now | jq '.ready_ids | length') == 0 ]] || fail '前の世代の知らせが ready_ids に入った'
return_after_request

for order in "$a $b" "$b $a"; do
	read -r first second <<<"$order"
	new_round
	label="最後の 2 ロールの結果が重なる: ${order}"
	return_role "$a" U
	return_role "$b" U
	recover_now
	arm_hook '返事の回: round' "$second" "report test-issue $(run_trigger "$second") $(printf %q "$test_dir/readable.md")"
	return_role "$first" R
	[[ -f $test_dir/hook-ran ]] || fail '差し込みが流れていない'
	end_run "$second" completed
	[[ $(decides_of "$(epoch_now)") == 1 ]] || fail "decide が $(decides_of "$(epoch_now)") 回"
	[[ ! -s $test_dir/violations ]] || fail "返っていないロールがいるのに decide が流れた: $(<"$test_dir/violations")"
done

concurrent() {
	local request_a request_b pid_a pid_b status_a=0 status_b=0
	request_a=$(run_trigger "$a")
	request_b=$(run_trigger "$b")
	mkdir "$test_dir/gate-result" "$test_dir/gate-record"
	report_as "$a" "$request_a" R >"$test_dir/report-a" 2>&1 &
	pid_a=$!
	report_as "$b" "$request_b" R >"$test_dir/report-b" 2>&1 &
	pid_b=$!
	wait "$pid_a" || status_a=$?
	wait "$pid_b" || status_b=$?
	[[ $status_a == 0 && $status_b == 0 ]] || fail "report の終了: $status_a $status_b $(cat "$test_dir/report-a" "$test_dir/report-b")"
	[[ $(comment_count '返事の待ち: 次の依頼を決めます') == "$1" ]] || fail "決める記録が $(comment_count '返事の待ち: 次の依頼を決めます') 件"
	[[ $(decides_of "$(epoch_now)") == 1 ]] || fail "decide が $(decides_of "$(epoch_now)") 回"
	[[ ! -s $test_dir/violations ]] || fail "返っていないロールがいるのに decide が流れた: $(<"$test_dir/violations")"
}

new_round
label='2 ロールの settle が同時に記録を書く'
concurrent 2

new_round
label='2 ロールの再報告の settle が同時に記録を書く'
return_role "$a" U
return_role "$b" U
recover_now
concurrent 3
