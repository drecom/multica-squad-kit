#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
make_completed
export TEST_ROLE_COUNT=22
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
jq '.custom_args=["--keep","value","--agents","{\"personal\":{}}"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-orchestrator-owner.json"
jq '.+{EXTRA:"keep",CLAUDE_CODE_MAX_TURNS:"9999",BASH_DEFAULT_TIMEOUT_MS:"900000",CLAUDE_CODE_AUTO_COMPACT_WINDOW:"200000"}' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_AUTO_COMPACT_WINDOW:"100000"}' "$TEST_DB/env/agent-demo-claude-planner-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-claude-planner-owner.json"
for selected in claude codex; do
 export TEST_RUNTIMES="[\"$selected\"]"
 if [[ $selected == claude ]]; then absent=codex; expected=claude-sonnet-5-6; else absent=claude; expected=gpt-6.2-sol; fi
 : >"$TEST_DB/calls"
 run
 grep -qF 'エージェント 14 件の既存設定' "$test_dir/err"
 grep -q '^✔ ' "$test_dir/out"
 ! grep -q '^✔ .*エージェント' "$test_dir/out"
 ! jq -es --arg prefix "agent-demo-$absent-" 'any(.[]; .[0]=="agent" and (.[2] // ""|startswith($prefix)))' "$TEST_DB/calls" >/dev/null
 planner=$selected-planner
 for role in orchestrator "$planner" designer qa "$selected-code-reviewer" "$selected-security-reviewer" "$selected-ux-reviewer" "$selected-performance-reviewer" ci-monitor usage-monitor dependabot-merger; do
  role_model=$expected
  if [[ $role == "$planner" ]]; then role_model=$(if [[ $selected == claude ]]; then echo claude-fable-5-2; else echo gpt-6.3-astra; fi); fi
  if [[ $role == designer ]]; then role_model=$(if [[ $selected == claude ]]; then echo claude-opus-5-6; else echo gpt-6.2-sol; fi); fi
  if [[ $role == ci-monitor || $role == usage-monitor ]]; then role_model=$(if [[ $selected == claude ]]; then echo claude-haiku-5-5; else echo gpt-6-luna; fi); fi
  jq -e --arg role "$role" --arg model "$role_model" --arg runtime "runtime-$selected" '.id==("agent-demo-"+$role+"-owner") and .model==$model and .runtime_id==$runtime' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
  if [[ $role == "$planner" || $role == designer ]]; then jq -e '.thinking_level=="high"' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null; fi
  if [[ $role == orchestrator ]]; then jq -e --arg want "$(if [[ $selected == claude ]]; then echo medium; else echo high; fi)" '.thinking_level==$want' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null; fi
  if [[ $role == qa ]]; then jq -e '.thinking_level=="medium"' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null; fi
  jq -e --arg selected "$selected" --arg env "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh" 'if $selected=="claude" then .CLAUDE_ENV_FILE==$env else .CLAUDE_ENV_FILE==null end' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  role_args='[]'
  if [[ $role == orchestrator ]]; then role_args='["--keep","value","--agents","{\"personal\":{}}"]'; fi
  jq -e --arg selected "$selected" --arg g "$TEMPLATE_AGENT_HOME/guard" --argjson prefix "$role_args" \
   "$HOOK_ARGS_DEF$CLAUDE_ARGS_DEF"'.custom_args==($prefix+(if $selected=="codex" then codex_args($g) else claude_args end))' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
  jq -e '
   .CLAUDE_CODE_ENABLE_TODO_TOOLS==null and
   .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  jq -e --arg selected "$selected" 'if $selected=="claude" then .mcp_config=={} else .mcp_config==null end' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
 done
 jq -e --arg selected "$selected" --arg model "$(if [[ $selected == claude ]]; then echo claude-fable-5-2; else echo gpt-6.3-astra; fi)" '.model==$model and .runtime_id==("runtime-"+$selected) and .thinking_level=="xhigh"' "$TEST_DB/agents/agent-demo-$selected-principal-owner.json" >/dev/null
 jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
 if [[ $selected == codex ]]; then
  for role in orchestrator usage-monitor ci-monitor; do
   jq -e '.CLAUDE_CONFIG_DIR==null and .CLAUDE_CODE_SHELL==null and .ENABLE_CLAUDEAI_MCP_SERVERS==null and .CLAUDE_CODE_AUTO_COMPACT_WINDOW==null and .CLAUDE_CODE_DISABLE_BACKGROUND_TASKS==null and .CLAUDE_CODE_DISABLE_CRON==null and .DISABLE_AUTOUPDATER==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  for role in orchestrator "$planner" designer qa "$selected-code-reviewer" "$selected-security-reviewer" "$selected-ux-reviewer" "$selected-performance-reviewer" ci-monitor usage-monitor dependabot-merger; do
   jq -e '.CLAUDE_CODE_MAX_TURNS==null and .BASH_DEFAULT_TIMEOUT_MS==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
  ! grep -q 'CLAUDE_CONFIG_DIR=' "$test_dir/out"
  grep -q 'CODEX_HOME=' "$test_dir/out"
 else
  jq -e '.CLAUDE_CONFIG_DIR!=null and .CLAUDE_CODE_SHELL=="/bin/zsh"' "$TEST_DB/env/agent-demo-usage-monitor-owner.json" >/dev/null
  for role in orchestrator "$planner" designer qa "$selected-code-reviewer" "$selected-security-reviewer" "$selected-ux-reviewer" "$selected-performance-reviewer" ci-monitor usage-monitor dependabot-merger; do
   jq -e '.CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=="1" and .CLAUDE_CODE_DISABLE_CRON=="1" and .DISABLE_AUTOUPDATER=="1"' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
   want_turns=2500 want_timeout=600000
   case $role in ci-monitor | usage-monitor | dependabot-merger) want_turns=300 ;; orchestrator) want_turns=9999 want_timeout=900000 ;; esac
   jq -e --arg turns "$want_turns" --arg timeout "$want_timeout" '.CLAUDE_CODE_MAX_TURNS==$turns and .BASH_DEFAULT_TIMEOUT_MS==$timeout' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
   want_window=150000
   if [[ $role == orchestrator ]]; then want_window=200000; fi
   jq -e --arg window "$want_window" '.CLAUDE_CODE_AUTO_COMPACT_WINDOW==$window' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  ! grep -q 'CODEX_HOME=' "$test_dir/out"
  grep -q 'CLAUDE_CONFIG_DIR=' "$test_dir/out"
 fi
 echo "PASS project runtimes: $selected だけへ同じIDで移し、ないランタイムを登録せず、環境と完了の案内を合わせる"
done
unset TEST_RUNTIMES
