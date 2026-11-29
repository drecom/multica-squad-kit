#!/usr/bin/env bash
# hooks/list が応答しないとき、設定や出力を残さずに止まる。
set -euo pipefail
source "$(dirname "$0")/host-test-lib.sh"

set_mode stopped
run
config=$TEMPLATE_AGENT_HOME/codex/config.toml
rm -f "$config"
: >"$test_dir/codex-hooks-calls"
echo hang >"$test_dir/codex-hooks"
set_mode running
agent_env
TEST_CODEX_SECONDS=1 deny
[[ ! -e $config ]]
grep -qE 'hooks/list|フックの一覧' "$test_dir/err"
! grep -q 'SYNTHETIC_SECRET_VALUE' "$test_dir/out" "$test_dir/err"
! grep -Eq '^daemon (stop|start)$' "$test_dir/calls"
echo 'PASS host: hooks/list の時間切れでは、設定を書かず、Codex の出力を写さずに止まる'
