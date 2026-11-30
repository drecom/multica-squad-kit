#!/usr/bin/env bash
# デーモンの起動からランタイムがオンラインになるまでの期限を確認する。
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

# 応答を待つ時間も、起動開始からの共通の期限に含める。
for slow_call in 'daemon start' 'daemon status --output json' 'runtime list --output json'; do
 reset_host
 stopped
 touch "$test_dir/no-online"
 printf '%s\n' "$slow_call" >"$test_dir/slow-call"
 printf '8\n' >"$test_dir/slow-delay"
 TEMPLATE_DAEMON_TIMEOUT=2 TEMPLATE_DAEMON_ATTEMPTS=30 fail_run
 # 期限の前に終わらないことは経過時間で、期限で止まったこと（8 秒の応答を待っていないこと）は応答の終わりのマークがないことで確認する。
 # 経過時間の上限は、負荷で伸びるので置かない。期限を超えて待たせないことは、見張りに頼んだ待ちの秒数で確認する。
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
# 起動のあとの 1 回の応答は 0.6 秒で、4 つのワークスペースを読むと 1 周が 2.4 秒かかり、期限（2 秒）を超える。呼び出しは
# 前の呼び出しが返ってから、期限の前にだけ始まるので、期限が呼び出しごとに延びていなければ、起動のあとに始まる数は、
# 期限の 2 秒を 0.6 秒で割った 4 回までになる。延びていれば、30 周で 120 回に届く。
# 負荷で応答が遅れるほど数は減るので、この上限は負荷で破れない。
[[ $(awk '$0=="daemon start" {started=1; next} started && $0=="runtime list --output json" {count++} END {print count+0}' "$test_dir/calls") -le 4 ]]
watch_sleeps_within 2
grep -q 'ランタイムが 60 秒のうちにオンラインになりません' "$test_dir/err"
! grep -qx 'daemon stop' "$test_dir/calls"
echo 'PASS host-daemon: 複数ワークスペースの応答遅延を足しても、期限を延ばさない'
