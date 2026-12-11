#!/usr/bin/env bash
set -euo pipefail
unset ${!MULTICA_@}
root=$1 run_dir=$2 id=$3 test=$4
work="$run_dir/$id"
limit=${SQUAD_KIT_TEST_TIMEOUT:-450}
cd "$root"
started=$(date +%s)
status=0
timed_out=no
test_pid=
stop_session() {
	python3 -I "$root/tests/stop-session.py" "$test_pid" "$@" 2>/dev/null
}
record_timeout() {
	local listing
	printf -- '---- 時間切れの記録（%s 秒）\n' "$limit" >"$work/record"
	printf 'プロセスの一覧（PID 親 グループ 状態 経過 コマンド）\n' >>"$work/record"
	listing=$(stop_session LIST) || :
	printf '%s\n' "$listing" >>"$work/record"
	printf 'SIGUSR2 の送り先（送った PID・送らなかった PID と理由）\n' >>"$work/record"
	stop_session STACKS "$work/stacks" >>"$work/record" || :
}
trap 'if [[ -n $test_pid ]]; then stop_session KILL || :; fi; exit 143' HUP INT TERM
mkdir -p "$work/stacks"
python3 -c '
import os, sys, time
registered, parent = sys.argv[1], int(sys.argv[2])
while not os.path.exists(registered):
    if os.getppid() != parent:
        sys.exit(143)
    time.sleep(0.01)
os.setsid()
os.execvp(sys.argv[3], sys.argv[3:])' \
	"$work/session" "$$" \
	env HOME="$work/home" TMPDIR="$work/tmp/" BASH_ENV="$root/tests/run-hook.sh" SQUAD_KIT_TEST_ERROR_FILE="$work/error" SQUAD_KIT_TEST_STACK_DIR="$work/stacks" \
	bash "$test" >"$work/log" 2>&1 &
test_pid=$!
printf '%s\n' "$test_pid" >"$work/session.tmp"
mv "$work/session.tmp" "$work/session"
while kill -0 "$test_pid" 2>/dev/null; do
	if (($(date +%s) - started >= limit)); then
		timed_out=yes
		record_timeout || :
		stop_session TERM || :
		for ((grace = 0; grace < 25; grace++)); do
			stop_session ALIVE || break
			sleep 0.2
		done
		stop_session KILL || :
		break
	fi
	sleep 0.2
done
wait "$test_pid" 2>/dev/null || status=$?
rm -f "$work/session"
elapsed=$(($(date +%s) - started))
if [[ $timed_out == yes ]]; then
	if [[ -f $work/record ]]; then cat "$work/record" >>"$work/log" || :; fi
	printf '124 %s %s\n' "$elapsed" "$limit" >"$work/result"
	printf 'done TIMEOUT %s %ss\n' "$test" "$limit"
	exit 0
fi
unbound_pattern='^(.+): line ([0-9]+): (.+): unbound variable$'
while IFS= read -r log_line || [[ -n $log_line ]]; do
	if [[ $log_line =~ $unbound_pattern ]]; then
		status=1
		printf '%s\n%s\n%s: unbound variable\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" >"$work/error"
		break
	fi
done <"$work/log"
printf '%s %s\n' "$status" "$elapsed" >"$work/result"
outcome=FAIL
if [[ $status == 0 ]]; then outcome=PASS; fi
printf 'done %s %s %ss\n' "$outcome" "$test" "$elapsed"
exit 0
