#!/usr/bin/env bash
# 既存の役の引数・指示・モデル・環境を同じ ID で修復する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

reset_db
run
jq '.+{EXTRA:"keep"}' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"

jq '.custom_args=["--keep","value","--agents={\"personal\":{}}","--enable","shell_snapshot","--enable=shell_snapshot","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","allow_login_shell=true","--config","features.shell_snapshot=true","--config=allow_login_shell=true","--config=features.shell_snapshot=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes=1","--config","project_doc_max_bytes=2","--config=project_doc_max_bytes=3","-c","project_doc_max_bytes_extra=1","-c","hooks.PreToolUse=[]","--config=hooks.Stop=[]","-c","hooks_extra=1"]' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.custom_args=["--claude-extra","--enable=shell_snapshot","--enable","shell_snapshot","-c","features.shell_snapshot=false","--config","allow_login_shell=false","--config=features.shell_snapshot=false","--config=allow_login_shell=false","--other","value","-c","allow_login_shell_other=true",
 "--agents","{\"squad-researcher\":{},\"squad-explorer\":{}}","--agents={\"squad-explorer\":{},\"squad-researcher\":{}}","--append-subagent-system-prompt","人の指示\nあなたはサブエージェントです。Multica のタスクにコメントもメンションもせず、タスクの状態も変えないでください。結果は、最後の返答として親のエージェントに返してください。","--advisor","claude-opus-5-5","--advisor=claude-opus-5-5","--advisor","personal-model","--advisor=other-model"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_ENABLE_TODO_TOOLS:"1",CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL:"1"}' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_DISABLE_ADVISOR_TOOL:"1",CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL:"0",CLAUDE_CODE_ENABLE_TODO_TOOLS:"1"}' "$TEST_DB/env/agent-demo-claude-fixer-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-claude-fixer-owner.json"
: >"$TEST_DB/calls"
run
jq -e --arg g "$TEMPLATE_AGENT_HOME/guard" "$HOOK_ARGS_DEF"'.custom_args==(["--keep","value","--agents={\"personal\":{}}","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes_extra=1","-c","hooks_extra=1"]+codex_args($g))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e "$CLAUDE_ARGS_DEF"'
 .custom_args==(["--claude-extra","--other","value","-c","allow_login_shell_other=true","--advisor","personal-model","--advisor=other-model"]+(claude_args|.[1]="人の指示\n"+.[1]))' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.CLAUDE_CODE_ENABLE_TODO_TOOLS==null and .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==null' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.CLAUDE_CODE_DISABLE_ADVISOR_TOOL=="1" and .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==null and .CLAUDE_CODE_ENABLE_TODO_TOOLS==null' "$TEST_DB/env/agent-demo-claude-fixer-owner.json" >/dev/null
[[ $(jq -s '[.[]|select(.[0:2]==["agent","update"])]|length' "$TEST_DB/calls") == 2 ]]
jq -e '.mcp_config=={}' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.mcp_config==null' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
echo 'PASS mcp: Claude の役の MCP の設定は拡張がなければ {} になり、Codex の役は空のまま'
echo 'PASS custom args: 引数だけの不一致でも更新し、両形式の上書きと重複を除き、ほかの引数の順を保つ'
echo 'PASS custom args: shell_snapshot の両形式の --enable を除き、ほかの機能の有効化は順も保つ'
echo 'PASS custom args: Codex のままの役では人の --agents で止まらず、その値を保つ'
echo 'PASS Claude settings: 古いキットの両形式の引数と対象外の役の変数を除き、人の引数とアドバイザーを止める変数は保つ'

agent_file=$TEST_DB/agents/agent-demo-designer-owner.json
cp "$agent_file" "$test_dir/agent-before"
jq '.custom_args=["--keep","value","--agents","{\"squad-old\":{},\"personal\":{}}","--agents={\"squad-legacy\":{}}","--agents={\"squad-researcher\":{},\"squad-explorer\":{}}"]' "$test_dir/agent-before" >"$agent_file"
run
jq -e "$CLAUDE_ARGS_DEF"'
 .custom_args==(["--keep","value","--agents","{\"squad-old\":{},\"personal\":{}}","--agents={\"squad-legacy\":{}}"]+claude_args)' "$agent_file" >/dev/null
cp "$test_dir/agent-before" "$agent_file"
echo 'PASS custom args: Claude の役でも人の --agents を保ち、キットが試しで書いた 2 つちょうどの定義だけ外す'

for form in separate equals; do
	if [[ $form == separate ]]; then
		jq '.custom_args=["--keep","--append-subagent-system-prompt","- 箇条書きの指示"]' "$test_dir/agent-before" >"$agent_file"
	else
		jq '.custom_args=["--keep","--append-subagent-system-prompt=- 箇条書きの指示"]' "$test_dir/agent-before" >"$agent_file"
	fi
	for _ in 1 2 3; do
		run
		jq -e "$CLAUDE_ARGS_DEF"'
		 .custom_args==(["--keep"]+(claude_args|.[1]="- 箇条書きの指示\n"+.[1]))' "$agent_file" >/dev/null
	done
done
cp "$test_dir/agent-before" "$agent_file"
echo 'PASS custom args: 人の追加の指示が "- " で始まっても 1 つの値として保ち、どちらの形式でも流し直しを重ねて同じ値が残る'

jq '.model="old" | .instructions="old"' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.ZDOTDIR="old" | .CLAUDE_ENV_FILE="old"' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"
jq '.CLAUDE_ENV_FILE="old" | .EXTRA="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
run
jq -e '.model=="gpt-6.2-sol" and (.instructions|contains("このプロジェクトの値"))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.EXTRA=="keep" and (.ZDOTDIR|endswith("/project-a")) and .CLAUDE_ENV_FILE==null' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e --arg env "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh" '.EXTRA=="keep" and .CLAUDE_ENV_FILE==$env' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
echo 'PASS project: 既存のエージェントの本指示・モデル・環境を ID を変えずに合わせる'
echo 'PASS Claude env: 古い CLAUDE_ENV_FILE を Claude では修復し、Codex では除き、追加の環境を保つ'
