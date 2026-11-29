# 振り分けのテストで、CLI と読み取りの応答を差し替える。
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/dispatch-pick-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export USAGE_FIXTURE_ROOT=$root
mkdir -p "$test_dir/monitor" "$test_dir/bin"
cp "$root/common/monitor/squad-dispatch-pick" "$test_dir/monitor/"
script=$test_dir/monitor/squad-dispatch-pick
export DISPATCH_TEST_DIR=$test_dir
for cmd in python3 bash dirname mkdir mktemp jq cat rm sed grep seq head ps tr; do
	ln -s "$(command -v "$cmd")" "$test_dir/bin/$cmd"
done
cat >"$test_dir/bin/date" <<'MOCK'
#!/bin/bash
if [[ "$*" == '+%s' ]]; then echo 1793059200; else exec /bin/date "$@"; fi
MOCK
cat >"$test_dir/bin/sleep" <<'MOCK'
#!/bin/bash
[[ "$*" == 1 ]] || exit 99
# usage-lib が応答を待つときは、Codex stub が書き終えるまで同期する。
IFS= read -r ready <&9
[[ "$ready" == ready ]]
MOCK
cat >"$test_dir/synchronize.sh" <<'DRIVER'
#!/bin/bash
# 対象の起動時だけ sleep を差し替える。子の CLI・読み取りには適用しない。
# 本体は source せず直接実行し、コマンドとしての入口も検査する。
if [[ ${DISPATCH_TEST_INITIALIZE:-} == yes ]]; then
export DISPATCH_TEST_INITIALIZE=no
set -euo pipefail
exec 9<>"$DISPATCH_TEST_DIR/usage-ready"
slow_ticks=0
sleep() {
[[ "$*" == 1 ]] || return 99
if [[ -e "$DISPATCH_TEST_DIR/hang" ]]; then
	# 意図的な時間切れだけを仮想的に進める。子の準備は FIFO で同期する。
	if [[ ! -e "$DISPATCH_TEST_DIR/timeout-ready" ]]; then
		IFS= read -r ready <"$DISPATCH_TEST_DIR/timeout-fifo"
		[[ "$ready" == ready ]] || exit 98
		: >"$DISPATCH_TEST_DIR/timeout-ready"
	fi
	printf 'tick\n' >>"$DISPATCH_TEST_DIR/timeout-ticks"
elif [[ -e "$DISPATCH_TEST_DIR/slow" ]]; then
	if ((slow_ticks == 0)); then
		IFS= read -r ready <"$DISPATCH_TEST_DIR/slow-ready"
		[[ "$ready" == ready ]] || return 98
	fi
	slow_ticks=$((slow_ticks+1))
	printf 'tick\n' >>"$DISPATCH_TEST_DIR/slow-ticks"
	if ((slow_ticks == 5)); then
		printf 'resume\n' >"$DISPATCH_TEST_DIR/slow-release"
		wait "$reader_pid" 2>/dev/null || true
	fi
else
	# 本体が始めた読み取りの完了まで待つ。時間を待つ必要はない。
	wait "$reader_pid" 2>/dev/null || true
fi
}
fi
DRIVER
# 使用率の読み取りと共通関数は本体を使う。
cp "$root/common/monitor/squad-usage-read" "$root/common/monitor/squad-usage-lib" "$root/common/monitor/squad-cli-lib" "$test_dir/monitor/"
cat >"$test_dir/bin/cli-reset" <<'MOCK'
#!/bin/bash
set -euo pipefail
# 表示だけの Claude CLI を模倣するため、fixture の時差付きの時刻を表示にする。
reset=$(jq -r '.claude.week.resets_at' "$DISPATCH_TEST_DIR/usage.json" | sed -E 's/Z$/+0000/; s/([+-][0-9]{2}):([0-9]{2})$/\1\2/')
LC_ALL=C python3 - "$reset" <<'PYTIME'
import sys
from datetime import datetime, timezone
reset = datetime.fromisoformat(sys.argv[1]).astimezone(timezone.utc)
print(reset.strftime('%b %d at %I:%M%p (UTC)').replace('AM ', 'am ').replace('PM ', 'pm '))
PYTIME
MOCK
cat >"$test_dir/bin/claude" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ "$*" == '-p /usage --output-format json' ]]
stub_args=("$@")
stub() { recorded=1; python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "$DISPATCH_TEST_DIR" claude - "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
echo read >>"$DISPATCH_TEST_DIR/calls"
reset=$("$DISPATCH_TEST_DIR/bin/cli-reset")
jq -c --arg reset "$reset" '{is_error:false,result:
	("Current session: " + (.claude.session.used_percent | tostring) + "% used · resets Oct 27 at 1am (UTC)\n"
	+ "Current week (all models): " + (.claude.week.used_percent | tostring) + "% used · resets " + $reset)}' "$DISPATCH_TEST_DIR/usage.json" >"$DISPATCH_TEST_DIR/claude.json"
stub emit claude-usage "$DISPATCH_TEST_DIR/claude.json"
MOCK
cat >"$test_dir/bin/codex" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [[ "$*" == --version ]]; then
	jq -r '.versions.codex' "$USAGE_FIXTURE_ROOT/tests/fixtures/cli/USAGE-CAPTURE.json"
	exit 0
fi
[[ "$*" == app-server ]]
stub_args=("$@")
stub() { recorded=1; python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "${USAGE_TEST_DIR:-$DISPATCH_TEST_DIR}" codex - "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
for _ in 1 2 3; do IFS= read -r request; done
jq -c '
	def timestamp:
		capture("^(?<date>[0-9T:-]+)(?<zone>Z|[+-][0-9]{2}:[0-9]{2})$")
		| (.date + "Z" | fromdateiso8601) as $utc
		| if .zone == "Z" then $utc else
			((.zone[1:3] | tonumber)*3600 + (.zone[4:6] | tonumber)*60) as $offset
			| $utc - ($offset * (if .zone[0:1] == "-" then -1 else 1 end)) end;
	{id:2,result:{ordinaryUsageAllowed:.codex.allowed,rateLimitsByLimitId:{codex:{primary:{
		windowDurationMins:10080,usedPercent:.codex.week.used_percent,resetsAt:(.codex.week.resets_at | timestamp)}}}}}' "$DISPATCH_TEST_DIR/usage.json" >"$DISPATCH_TEST_DIR/codex.jsonl"
stub emit codex-rate-limits "$DISPATCH_TEST_DIR/codex.jsonl"
printf 'ready\n' >&9
cat >/dev/null
MOCK
chmod +x "$test_dir/bin/cli-reset" "$test_dir/bin/claude" "$test_dir/bin/codex"
chmod +x "$test_dir/bin/date" "$test_dir/bin/sleep"

fixtures() {
	echo 0 >"$test_dir/status"
	cat >"$test_dir/usage.json" <<'JSON'
{
  "read_at": "2026-10-27T00:00:00Z",
  "claude": {
    "week": {"used_percent": 20, "resets_at": "2026-10-30T12:00:00Z"},
    "session": {"used_percent": 10, "resets_at": null}
  },
  "codex": {"week": {"used_percent": 50, "resets_at": "2026-10-30T12:00:00Z"}, "allowed": true}
}
JSON
}
change() {
	jq "$1" "$test_dir/usage.json" >"$test_dir/changed"
	mv "$test_dir/changed" "$test_dir/usage.json"
}
run_pick() {
	local expected_status=$1 expected_role=$2 status=0
	shift 2
	# 別の作業ディレクトリから呼び、PATH も閉じる。
	rm -f "$test_dir/usage-ready"
	mkfifo "$test_dir/usage-ready"
	(cd "$test_dir"; PATH="$test_dir/bin" BASH_ENV="$test_dir/synchronize.sh" DISPATCH_TEST_INITIALIZE=yes /bin/bash "$script" "$@") \
		>"$test_dir/out" 2>"$test_dir/err" || status=$?
	if [[ "$status" != "$expected_status" ]] \
		|| [[ $(head -n 1 "$test_dir/out") != "役: $expected_role" ]] \
		|| [[ $(wc -l <"$test_dir/out" | tr -d ' ') != 2 ]] \
		|| [[ -s "$test_dir/err" ]]; then
		echo "FAIL: $* status=$status (expected $expected_status), role=$expected_role" >&2
		cat "$test_dir/out" "$test_dir/err" >&2
		exit 1
	fi
	grep -q '^振り分け: ' "$test_dir/out"
	if compgen -G "$test_dir/tmp/dispatch-pick.*" >/dev/null; then
		echo 'FAIL: 一時ファイルが残った' >&2; exit 1
	fi
}
assert_line() {
	grep -Fq -- "$1" "$test_dir/out" || { cat "$test_dir/out" >&2; exit 1; }
}

mock_usage_read() {
	cat >"$test_dir/monitor/squad-usage-read" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo read >>"$DISPATCH_TEST_DIR/calls"
[[ "$#" == 0 ]]
if [[ -e "$DISPATCH_TEST_DIR/hang" ]]; then
	# 子も壁時計では終わらず、読み取りのプロセスグループと一緒に止まる。
	cat "$DISPATCH_TEST_DIR/timeout-hold" >/dev/null &
	printf '%s\n' "$$" "$!" >"$DISPATCH_TEST_DIR/pids"
	# 読み取りが自分のグループの先頭で、子も同じグループにいることを、時間切れの前に控える。
	printf '%s\n' "$(ps -o pgid= -p "$$" | tr -d ' ')" "$(ps -o pgid= -p "$!" | tr -d ' ')" >"$DISPATCH_TEST_DIR/pgids"
	printf 'ready\n' >"$DISPATCH_TEST_DIR/timeout-fifo"
	wait
fi
if [[ -e "$DISPATCH_TEST_DIR/slow" ]]; then
	printf 'ready\n' >"$DISPATCH_TEST_DIR/slow-ready"
	IFS= read -r resume <"$DISPATCH_TEST_DIR/slow-release"
	[[ "$resume" == resume ]]
fi
echo mock-private-diagnostic >&2
cat "$DISPATCH_TEST_DIR/usage.json"
exit "$(cat "$DISPATCH_TEST_DIR/status")"
MOCK
}
