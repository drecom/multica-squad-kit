#!/usr/bin/env bash
# 環境の更新が途中で止まったときの共有設定と復旧を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

make_completed
export TEMPLATE_AGENT_HOME="$test_dir/ho st's home"

# 更新が途中で止まっても、共有の settings.json は書き換わらず（フックと deny は最後に書く）、登録済みの役はそのまま動く。
agent_snapshot() { for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -c '[.name,.model,.thinking_level,.runtime_id]' "$f"; done | sort; }
snapshot_shared() { { cat "$TEMPLATE_AGENT_HOME/claude/settings.json"; agent_snapshot; } | shasum | cut -d' ' -f1; }
unset TEST_COMPLETE TEST_REPOSITORIES
export TEST_EXCLUDED='[]' TEST_ROLE_COUNT=17 TEST_RUNTIMES='["claude","codex"]'
for stop in env_set; do
 rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
 cp -R "$test_dir/completed/db" "$TEST_DB"
 cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
 mkdir -p "$TEMPLATE_AGENT_HOME/claude"
 printf '%s\n' '{"theme":"dark","permissions":{"allow":["Bash(ls)"]}}' >"$TEMPLATE_AGENT_HOME/claude/settings.json"
 before=$(snapshot_shared)
 : >"$TEST_DB/calls"
 # 役の custom_env を書いている途中で止まる。
 TEST_FAIL='agent env set' deny
 [[ $(snapshot_shared) == "$before" ]]
 if grep -q 'hooks' "$TEMPLATE_AGENT_HOME/claude/settings.json"; then echo '止まったのにフックが書かれた' >&2; exit 1; fi
 # 止まったあとに流し直すと、フックと deny がそろって書かれる。
 run
 grep -q 'hooks' "$TEMPLATE_AGENT_HOME/claude/settings.json"
done
echo 'PASS project runtimes: 更新が custom_env の書き込みの途中で止まっても、共有の settings.json は変わらず、流し直すと書かれる'
