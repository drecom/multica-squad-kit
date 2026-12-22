#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/squad-usage-check-fixture.sh"

now=1793059200
iso() { jq -nr --argjson t "$1" '$t | todateiso8601'; }
mkdir -p "$test_dir/clock"
cat >"$test_dir/clock/date" <<'MOCK'
#!/usr/bin/env bash
if [[ $# == 1 && $1 == +%s ]]; then printf '%s\n' "$USAGE_TEST_NOW"; exit 0; fi
exec /bin/date "$@"
MOCK
chmod +x "$test_dir/clock/date"
export USAGE_TEST_NOW=$now
task_base=$(python3 "$root/tests/multica-fixture.py" "$test_dir" base agent-tasks)
wake_base=$(python3 "$root/tests/multica-fixture.py" "$test_dir" base issue-wakeups)
export task_base wake_base

eval "$(declare -f multica | sed '1s/^multica/multica_base/')"
multica() {
	case "$1 $2 ${3-}" in
	'agent tasks leader-1')
		printf '%s\n' "$*" >>"$test_dir/leader-calls"
		cat "$test_dir/leader-tasks.json" ;;
	'issue wakeup list')
		[[ ! -f $test_dir/fail-wakeups ]] || return 1
		if [[ -f $test_dir/wakeups-$4.json ]]; then cat "$test_dir/wakeups-$4.json"; else echo '[]'; fi ;;
	'issue wakeup create')
		local issue=$4 file at agent
		shift 4
		while (($#)); do
			case $1 in
			--instruction-file) file=$2 ;;
			--at) at=$2 ;;
			--agent-id) agent=$2 ;;
			esac
			shift
		done
		jq -cn --arg issue "$issue" --arg at "$at" --arg agent "$agent" --rawfile instruction "$file" \
			'{issue: $issue, at: $at, agent: $agent, instruction: $instruction}' >>"$test_dir/created.jsonl"
		echo '{"id":"wake-new"}' ;;
	'issue get '*)
		if [[ -f $test_dir/status-$3 ]]; then
			jq --arg id "$3" --arg status "$(<"$test_dir/status-$3")" '.id = $id | .status = $status' <<<"$get_default"
		else
			multica_base "$@"
		fi ;;
	*) multica_base "$@" ;;
	esac
}
export -f multica_base multica
export task_base wake_base

run_task() {
	jq -cn --argjson base "$task_base" --arg id "$1" --arg issue "$2" --arg status "$3" --arg at "$(iso "$4")" --arg error "${5-}" \
		'$base + {id: $id, agent_id: "leader-1", issue_id: $issue, status: $status, created_at: $at, completed_at: $at,
			error: (if $error == "" then null else $error end), runtime_id: "rt-1"}'
}
set_tasks() { printf '%s\n' "$@" | jq -s . >"$test_dir/leader-tasks.json"; }
add_wakeup() {
	local file=$test_dir/wakeups-$1.json
	[[ -f $file ]] || echo '[]' >"$file"
	jq --argjson base "$wake_base" --arg agent "$2" --argjson enabled "$3" --arg instruction "$4" \
		'. + [$base + {id: ("w" + (length | tostring)), agent_id: $agent, enabled: $enabled, instruction: $instruction}]' "$file" >"$file.tmp"
	mv "$file.tmp" "$file"
}
resume_reset() {
	login_reset
	rm -f "$test_dir"/wakeups-*.json "$test_dir"/status-* "$test_dir/fail-wakeups" "$test_dir/created.jsonl" "$test_dir/leader-calls"
	: >"$test_dir/created.jsonl"
	echo '[]' >"$test_dir/leader-tasks.json"
}
resume_run() {
	local code=0
	PATH="$test_dir/clock:$PATH" login_run "${1:-claude}" USAGE_CHECK_LEADER=leader-1 || code=$?
	return "$code"
}
created() { jq -s length "$test_dir/created.jsonl"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

hour="You've hit your 5-hour limit · resets 3pm (Asia/Tokyo)"
credits='Your workspace is out of credits. Ask your workspace owner to refill in order to continue.'
resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$hour")" \
	"$(run_task r0 issue-a completed $((now - 3600)))" \
	"$(run_task r2 issue-b failed $((now - 600)) "> $hour")" \
	"$(run_task r3 issue-c failed $((now - 600)) "error: $hour")" \
	"$(run_task r4 issue-d failed $((now - 900)) "$hour")" \
	"$(run_task r5 issue-d queued $((now - 300)))" \
	"$(run_task r6 issue-e failed $((now - 700000)) "$hour")" \
	"$(run_task r7 issue-f failed $((now - 600)) 'Some other failure')" \
	"$(run_task r8 issue-g failed $((now - 600)) "$hour" | jq -c 'del(.issue_id)')"
resume_run || fail "終了コードが 0 でない: $(<"$test_dir/err")"
[[ $(created) == 1 ]] || fail "予約の数が違う: $(<"$test_dir/created.jsonl")"
jq -e --arg at "$(iso $((now + 60)))" --arg failed "$(iso $((now - 600)))" --arg hour "$hour" '
	.issue == "issue-a" and .agent == "leader-1" and .at == $at
	and .instruction == ("上限で止まったリーダーの再開の予約で起きました。\n止まった実行: r1（" + $failed + "、" + $hour + "）\nタスクとコメントを読み、止まった工程から続けてください。\n")' "$test_dir/created.jsonl" >/dev/null \
	|| fail "予約の中身が違う: $(<"$test_dir/created.jsonl")"
echo 'PASS usage-check resume: 最後の実行が上限のエラーで失敗したタスクだけに、枠が空いていれば 1 分後の再開の予約を置く。引用や途中の一致、あとの実行、8 日より古い失敗、ほかのエラー、タスクのない実行には置かない'

resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$hour")"
echo "$(claude_slots 100 40)" >"$test_dir/claude.json"
resume_run || fail "終了コードが 0 でない: $(<"$test_dir/err")"
jq -e --arg at "$(iso 4102448400)" '.at == $at' "$test_dir/created.jsonl" >/dev/null || fail "達した枠のリセット時刻でない: $(<"$test_dir/created.jsonl")"
resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$credits")"
resume_run claude || fail "終了コードが 0 でない: $(<"$test_dir/err")"
jq -e --arg at "$(iso $((now + 3600)))" '.at == $at' "$test_dir/created.jsonl" >/dev/null || fail "読めないランタイムで 1 時間後でない: $(<"$test_dir/created.jsonl")"
resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$credits")"
echo '{"id":2,"result":{"ordinaryUsageAllowed":false,"rateLimitsByLimitId":{}}}' >"$test_dir/codex.jsonl"
resume_run 'claude codex' || fail "終了コードが 0 でない: $(<"$test_dir/err")"
jq -e --arg at "$(iso $((now + 3600)))" '.at == $at' "$test_dir/created.jsonl" >/dev/null || fail "Codex の利用不可で 1 時間後でない: $(<"$test_dir/created.jsonl")"
echo 'PASS usage-check resume: 上限に達した枠があればそのリセット時刻、読めないか Codex が利用不可なら 1 時間後に置く'

resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$hour")" "$(run_task r2 issue-b failed $((now - 600)) "$hour")" \
	"$(run_task r3 issue-c failed $((now - 600)) "$hour")" "$(run_task r4 issue-d failed $((now - 600)) "$hour")"
add_wakeup issue-a leader-1 false $'上限で止まったリーダーの再開の予約で起きました。\n止まった実行: r1（x、y）'
add_wakeup issue-b leader-1 true $'使用率の待ちの再開の予約で起きました。\n工程: fix'
echo done >"$test_dir/status-issue-c"
add_wakeup issue-d other true $'使用率の待ちの再開の予約で起きました。\n工程: fix'
add_wakeup issue-d leader-1 false $'上限で止まったリーダーの再開の予約で起きました。\n止まった実行: r0（x、y）'
resume_run || fail "終了コードが 0 でない: $(<"$test_dir/err")"
[[ $(created) == 1 ]] && jq -e '.issue == "issue-d"' "$test_dir/created.jsonl" >/dev/null || fail "置く先が違う: $(<"$test_dir/created.jsonl")"
echo 'PASS usage-check resume: 同じ失敗の予約、リーダー宛ての有効な再開の予約、done のタスクには置かず、前の失敗の予約は数えない'

resume_reset
set_tasks "$(run_task r1 issue-a failed $((now - 600)) "$hour")"
touch "$test_dir/fail-wakeups"
code=0
resume_run || code=$?
[[ $code == 1 && $(created) == 0 ]] || fail "予約を読めないのに終了 ${code}、予約 $(created)"
grep -qF 'タスク issue-a の再開の予約を読めなかった' "$test_dir/err" || fail "理由がない: $(<"$test_dir/err")"
resume_reset
login_run claude || fail "リーダーなしで失敗した: $(<"$test_dir/err")"
[[ ! -f $test_dir/leader-calls ]] || fail 'リーダーの ID がないのに実行の一覧を読んだ'
echo 'PASS usage-check resume: 予約を読めなければ置かずに終了 1。リーダーの ID がなければ読まない'
