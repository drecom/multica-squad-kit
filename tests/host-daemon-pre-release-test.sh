#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/host-daemon-fixture.sh"

reset_host
stopped
answer workspace-a codex https://example.test '["codex"]'
touch "$test_dir/no-online"
fail_run
[[ $(wc -l <"$test_dir/sleeps") -eq 2 ]]
[[ $(grep -cx 'daemon start' "$test_dir/calls") -eq 1 ]]
! grep -qx 'daemon stop' "$test_dir/calls"
grep -q 'ランタイムが 60 秒のうちにオンラインになりません' "$test_dir/err"
grep -q 'workspace-a の claude' "$test_dir/err"
grep -q 'workspace-a の codex' "$test_dir/err"
grep -q 'project-a.json' "$test_dir/err"
grep -q 'codex.json' "$test_dir/err"
grep -q 'multica daemon logs' "$test_dir/err"
echo 'PASS host-daemon: 時間切れなら、足りないランタイムと答えの名前、確認する場所を出し、起動したデーモンを止めない'

for slow_call in 'daemon start' 'daemon status --output json' 'runtime list --output json'; do
 reset_host
 stopped
 touch "$test_dir/no-online"
 printf '%s\n' "$slow_call" >"$test_dir/slow-call"
 printf '8\n' >"$test_dir/slow-delay"
 TEMPLATE_DAEMON_TIMEOUT=2 TEMPLATE_DAEMON_ATTEMPTS=30 fail_run
 python3 - "$test_dir/started-at" <<'PY'
import pathlib, sys, time
elapsed = time.monotonic() - float(pathlib.Path(sys.argv[1]).read_text())
assert elapsed >= 0.5, elapsed
PY
 [[ ! -e $test_dir/slow-finished ]]
 watch_sleeps_within 2
 grep -q 'ランタイムが 60 秒のうちにオンラインになりません' "$test_dir/err"
 [[ $(grep -cx 'daemon start' "$test_dir/calls") -eq 1 ]]
 ! grep -qx 'daemon stop' "$test_dir/calls"
 echo "PASS host-daemon: $slow_call の応答が止まっても、起動開始からの期限で終了する"
done

reset_host
stopped
answer workspace-b project-b https://example.test '["codex"]'
answer workspace-c project-c https://example.test '["codex"]'
answer workspace-d project-d https://example.test '["codex"]'
touch "$test_dir/no-online"
printf 'runtime list --output json\n' >"$test_dir/slow-call"
printf '0.6\n' >"$test_dir/slow-delay"
TEMPLATE_DAEMON_TIMEOUT=2 TEMPLATE_DAEMON_ATTEMPTS=30 fail_run
python3 - "$test_dir/started-at" <<'PY'
import pathlib, sys, time
elapsed = time.monotonic() - float(pathlib.Path(sys.argv[1]).read_text())
assert elapsed >= 0.5, elapsed
PY
[[ $(awk '$0=="daemon start" {started=1; next} started && $0=="runtime list --output json" {count++} END {print count+0}' "$test_dir/calls") -le 4 ]]
watch_sleeps_within 2
grep -q 'ランタイムが 60 秒のうちにオンラインになりません' "$test_dir/err"
! grep -qx 'daemon stop' "$test_dir/calls"
echo 'PASS host-daemon: 複数ワークスペースの応答遅延を足しても、期限を延ばさない'
