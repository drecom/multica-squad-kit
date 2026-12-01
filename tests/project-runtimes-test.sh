#!/usr/bin/env bash
# ZIP のルートから bash tests/project-runtimes-test.sh で実行する。
# 登録済みのプロジェクトを両方のランタイムから片方だけへ移す。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

make_completed

# 同じエージェントを両方から片方へ移し、以前のランタイムの環境を残さない。
export TEST_EXCLUDED='[]' TEST_ROLE_COUNT=17
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
jq '.custom_args=["--keep","value","--agents","{\"personal\":{}}"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-orchestrator-owner.json"
# リーダーには、人が上げた手数の上限とコマンドの時間切れの既定を置く。Claude では残り、Codex へ移すと外れる。
# 圧縮の窓も同じ決まりにする。リーダーが上げた 200000 は Claude で残り、Codex へ移すと外れる。
# 企画の役が 100000 に下げた窓は、150000 に戻る。ほかの役は上げていないので 150000 になる。
jq '.+{EXTRA:"keep",CLAUDE_CODE_MAX_TURNS:"9999",BASH_DEFAULT_TIMEOUT_MS:"900000",CLAUDE_CODE_AUTO_COMPACT_WINDOW:"200000"}' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_AUTO_COMPACT_WINDOW:"100000"}' "$TEST_DB/env/agent-demo-planner-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-planner-owner.json"
for selected in claude codex; do
 export TEST_RUNTIMES="[\"$selected\"]"
 if [[ $selected == claude ]]; then absent=codex; expected=claude-sonnet-5-5; else absent=claude; expected=gpt-6.2-sol; fi
 : >"$TEST_DB/calls"
 run
 grep -qF 'エージェント 14 件の既存設定' "$test_dir/err"
 grep -q '^✔ ' "$test_dir/out"
 ! grep -q '^✔ .*エージェント' "$test_dir/out"
 ! jq -es --arg prefix "agent-demo-$absent-" 'any(.[]; .[0]=="agent" and (.[2] // ""|startswith($prefix)))' "$TEST_DB/calls" >/dev/null
 for role in orchestrator planner designer qa code-reviewer security-reviewer ux-reviewer performance-reviewer ci-monitor usage-monitor dependabot-merger; do
  role_model=$expected
  if [[ $role == planner ]]; then role_model=$(if [[ $selected == claude ]]; then echo claude-fable-5-2; else echo gpt-6.2-astra; fi); fi
  if [[ $role == designer ]]; then role_model=$(if [[ $selected == claude ]]; then echo claude-opus-5-5; else echo gpt-6.2-sol; fi); fi
  jq -e --arg role "$role" --arg model "$role_model" --arg runtime "runtime-$selected" '.id==("agent-demo-"+$role+"-owner") and .model==$model and .runtime_id==$runtime' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
  if [[ $role == planner || $role == designer ]]; then jq -e '.thinking_level=="high"' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null; fi
  # リーダーは Claude で medium、Codex で high。QA は medium のまま。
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
 jq -e --arg selected "$selected" --arg model "$(if [[ $selected == claude ]]; then echo claude-fable-5-2; else echo gpt-6.2-astra; fi)" '.model==$model and .runtime_id==("runtime-"+$selected) and .thinking_level=="xhigh"' "$TEST_DB/agents/agent-demo-$selected-principal-owner.json" >/dev/null
 jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
 if [[ $selected == codex ]]; then
  for role in orchestrator usage-monitor ci-monitor; do
   jq -e '.CLAUDE_CONFIG_DIR==null and .CLAUDE_CODE_SHELL==null and .ENABLE_CLAUDEAI_MCP_SERVERS==null and .CLAUDE_CODE_AUTO_COMPACT_WINDOW==null and .CLAUDE_CODE_DISABLE_BACKGROUND_TASKS==null and .CLAUDE_CODE_DISABLE_CRON==null and .DISABLE_AUTOUPDATER==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  # Codex へ替えた役からは、手数の上限と時間切れを外す。人が上げた値も外す。圧縮の窓は、上のリーダーの確認で、上げた値も外れている。
  for role in orchestrator planner designer qa code-reviewer security-reviewer ux-reviewer performance-reviewer ci-monitor usage-monitor dependabot-merger; do
   jq -e '.CLAUDE_CODE_MAX_TURNS==null and .BASH_DEFAULT_TIMEOUT_MS==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
  ! grep -q 'CLAUDE_CONFIG_DIR=' "$test_dir/out"
  grep -q 'CODEX_HOME=' "$test_dir/out"
 else
  jq -e '.CLAUDE_CONFIG_DIR!=null and .CLAUDE_CODE_SHELL=="/bin/zsh"' "$TEST_DB/env/agent-demo-usage-monitor-owner.json" >/dev/null
  for role in orchestrator planner designer qa code-reviewer security-reviewer ux-reviewer performance-reviewer ci-monitor usage-monitor dependabot-merger; do
   jq -e '.CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=="1" and .CLAUDE_CODE_DISABLE_CRON=="1" and .DISABLE_AUTOUPDATER=="1"' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
   # 手数の上限は、決まった手順の 3 役が 300、ほかが 2500。リーダーは人が上げた値が残る。
   want_turns=2500 want_timeout=600000
   case $role in ci-monitor | usage-monitor | dependabot-merger) want_turns=300 ;; orchestrator) want_turns=9999 want_timeout=900000 ;; esac
   jq -e --arg turns "$want_turns" --arg timeout "$want_timeout" '.CLAUDE_CODE_MAX_TURNS==$turns and .BASH_DEFAULT_TIMEOUT_MS==$timeout' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
   # 圧縮の窓は、リーダーが上げた 200000 だけが残り、下げた役と上げていない役は 150000 になる。
   want_window=150000
   if [[ $role == orchestrator ]]; then want_window=200000; fi
   jq -e --arg window "$want_window" '.CLAUDE_CODE_AUTO_COMPACT_WINDOW==$window' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
  done
  ! grep -q 'CODEX_HOME=' "$test_dir/out"
  grep -q 'CLAUDE_CONFIG_DIR=' "$test_dir/out"
 fi
 echo "PASS project runtimes: $selected だけへ同じIDで移し、ない系統を登録せず、環境と完了の案内を合わせる"
done
unset TEST_RUNTIMES
