#!/usr/bin/env bash
# 既存の役の引数・指示・モデル・環境を同じ ID で修復する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

reset_db
run
jq '.+{EXTRA:"keep"}' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"

jq '.custom_args=["--keep","value","--enable","shell_snapshot","--enable=shell_snapshot","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","allow_login_shell=true","--config","features.shell_snapshot=true","--config=allow_login_shell=true","--config=features.shell_snapshot=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes=1","--config","project_doc_max_bytes=2","--config=project_doc_max_bytes=3","-c","project_doc_max_bytes_extra=1","-c","hooks.PreToolUse=[]","--config=hooks.Stop=[]","-c","hooks_extra=1"]' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.custom_args=["--claude-extra","--enable=shell_snapshot","--enable","shell_snapshot","-c","features.shell_snapshot=false","--config","allow_login_shell=false","--config=features.shell_snapshot=false","--config=allow_login_shell=false","--other","value","-c","allow_login_shell_other=true"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-orchestrator-owner.json"
: >"$TEST_DB/calls"
run
jq -e --arg g "$TEMPLATE_AGENT_HOME/guard" "$HOOK_ARGS_DEF"'.custom_args==(["--keep","value","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes_extra=1","-c","hooks_extra=1"]+codex_args($g))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.custom_args==["--claude-extra","--other","value","-c","allow_login_shell_other=true"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
[[ $(jq -s '[.[]|select(.[0:2]==["agent","update"])]|length' "$TEST_DB/calls") == 2 ]]
jq -e '.mcp_config=={}' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.mcp_config==null' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
echo 'PASS mcp: Claude の役の MCP の設定は拡張がなければ {} になり、Codex の役は空のまま'
echo 'PASS custom args: 引数だけの不一致でも更新し、両形式の上書きと重複を除き、ほかの引数の順を保つ'
echo 'PASS custom args: shell_snapshot の両形式の --enable を除き、ほかの機能の有効化は順も保つ'

jq '.model="old" | .instructions="old"' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.ZDOTDIR="old" | .CLAUDE_ENV_FILE="old"' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"
jq '.CLAUDE_ENV_FILE="old" | .EXTRA="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
run
jq -e '.model=="gpt-6.2-sol" and (.instructions|contains("このプロジェクトの値"))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.EXTRA=="keep" and (.ZDOTDIR|endswith("/project-a")) and .CLAUDE_ENV_FILE==null' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e --arg env "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh" '.EXTRA=="keep" and .CLAUDE_ENV_FILE==$env' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
echo 'PASS project: 既存のエージェントの本指示・モデル・環境を ID を変えずに合わせる'
echo 'PASS Claude env: 古い CLAUDE_ENV_FILE を Claude では修復し、Codex では除き、追加の環境を保つ'
