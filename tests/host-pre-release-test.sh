#!/usr/bin/env bash
# 端末の標準入力を受け継ぐ場合に Claude へ端末を渡さない。
set -euo pipefail
source "$(dirname "$0")/host-test-lib.sh"

set_mode stopped
run
set_mode running
agent_env
rm -f "$test_dir/claude-stdin"
python3 -I "$root/tests/stdin-tty-run.py" tty /dev/null /dev/null "$test_dir/out" "$test_dir/err" -- \
 /bin/bash -c 'exec </dev/tty; [[ -t 0 ]] || exit 93; exec /bin/bash "$@"' -- "$test_dir/run.sh" "$root"
grep -qx 'notty' "$test_dir/claude-stdin"
grep -qx 'daemon status --output json' "$test_dir/calls"
! grep -q 'ログインしてください' "$test_dir/err"
echo 'PASS host: 標準入力が tty でも Claude の確認には端末を渡さず、デーモンの確認へ進む'
