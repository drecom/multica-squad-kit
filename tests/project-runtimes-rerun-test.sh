#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
make_completed
make_extension
agent_snapshot() { for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -c '[.name,.model,.thinking_level,.runtime_id]' "$f"; done | sort; }
for selected in both codex; do
 export TEST_ROLE_COUNT=24
 rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
 cp -R "$test_dir/completed/db" "$TEST_DB"
 cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
 astra_agents=("$TEST_DB/agents/agent-demo-codex-principal-owner.json" "$TEST_DB/agents/agent-demo-codex-planner-owner.json")
 expected_count=2
 if [[ $selected == codex ]]; then
  export TEST_RUNTIMES='["codex"]'
  run
 else
  unset TEST_RUNTIMES
 fi
 for agent in "${astra_agents[@]}"; do
  jq '.model="gpt-6.2-astra"' "$agent" >"$TEST_DB/new"
  mv "$TEST_DB/new" "$agent"
 done
 expected_updates=$(jq -cs 'map(.id) | sort' "${astra_agents[@]}")
 before=$(agent_snapshot)
 : >"$TEST_DB/calls"
 run
 after=$(agent_snapshot)
 expected_snapshot=$(jq -c 'if .[1]=="gpt-6.2-astra" then .[1]="gpt-6.3-astra" else . end' <<<"$before")
 [[ $expected_snapshot == "$after" ]]
 after_models=$(jq -r '.[1]' <<<"$after")
 if grep -qxF 'gpt-6.2-astra' <<<"$after_models"; then exit 1; fi
 [[ $(grep -cxF 'gpt-6.3-astra' <<<"$after_models") -eq $expected_count ]]
 actual_updates=$(jq -cs '[.[] | select(.[0:2]==["agent","update"]) | .[2]] | unique' "$TEST_DB/calls")
 [[ $actual_updates == "$expected_updates" ]]
 jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
 echo "PASS project runtimes: gpt-6.2-astra で登録済みの $selected を再実行すると、astra のロール $expected_count 件だけが gpt-6.3-astra に更新される"
done
unset TEST_RUNTIMES
for selected in both claude; do
 export TEST_ROLE_COUNT=24
 rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
 cp -R "$test_dir/completed/db" "$TEST_DB"
 cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
 if [[ $selected == claude ]]; then
  export TEST_RUNTIMES='["claude"]'
  run
  old_model=claude-sonnet-5-5 new_model=claude-haiku-5-5
 else
  unset TEST_RUNTIMES
  old_model=gpt-6.2-sol new_model=gpt-6-luna
 fi
 monitor_agents=("$TEST_DB/agents/agent-demo-ci-monitor-owner.json" "$TEST_DB/agents/agent-demo-usage-monitor-owner.json")
 for agent in "${monitor_agents[@]}"; do
  jq --arg model "$old_model" '.model=$model' "$agent" >"$TEST_DB/new"
  mv "$TEST_DB/new" "$agent"
 done
 expected_updates=$(jq -cs 'map(.id) | sort' "${monitor_agents[@]}")
 before=$(agent_snapshot)
 : >"$TEST_DB/calls"
 run
 after=$(agent_snapshot)
 expected_snapshot=$(jq -c --arg model "$new_model" 'if .[0]=="demo-ci-monitor-owner" or .[0]=="demo-usage-monitor-owner" then .[1]=$model else . end' <<<"$before")
 [[ $expected_snapshot == "$after" ]]
 actual_updates=$(jq -cs '[.[] | select(.[0:2]==["agent","update"]) | .[2]] | unique' "$TEST_DB/calls")
 [[ $actual_updates == "$expected_updates" ]]
 jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
 echo "PASS project runtimes: 監視が $old_model で登録済みの $selected を再実行すると、CI と使用上限の監視の 2 件だけが $new_model に更新される"
done
export TEST_ROLE_COUNT=24
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
for role in orchestrator claude-fixer; do
 jq '.thinking_level="high"' "$TEST_DB/agents/agent-demo-$role-owner.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-$role-owner.json"
done
before_codex=$(for role in codex-implementer codex-fixer; do jq -c '[.name,.thinking_level]' "$TEST_DB/agents/agent-demo-$role-owner.json"; done)
: >"$TEST_DB/calls"
run
for role in orchestrator claude-fixer; do jq -e '.thinking_level=="medium"' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null; done
jq -e '.thinking_level=="medium"' "$TEST_DB/agents/agent-demo-qa-owner.json" >/dev/null
[[ $(for role in codex-implementer codex-fixer; do jq -c '[.name,.thinking_level]' "$TEST_DB/agents/agent-demo-$role-owner.json"; done) == "$before_codex" ]]
jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
echo 'PASS project runtimes: 思考の深さが high で登録済みの Claude のリーダーと修正のロールが、再実行で medium になり、Codex のロールと QA は変わらない'
export TEST_ROLE_COUNT=24
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
for role in codex-designer codex-qa; do
 rm "$TEST_DB/agents/agent-demo-$role-owner.json" "$TEST_DB/env/agent-demo-$role-owner.json"
done
kept_identity() { for role in designer qa; do jq -c '[.id,.name,.model,.thinking_level,.runtime_id]' "$TEST_DB/agents/agent-demo-$role-owner.json"; done; }
before=$(kept_identity)
: >"$TEST_DB/calls"
run
[[ $(kept_identity) == "$before" ]]
[[ $(jq -s '[.[] | select(.[0:2]==["agent","create"])] | length' "$TEST_DB/calls") == 2 ]]
jq -e '.name=="demo-codex-designer-owner" and .model=="gpt-6.2-sol" and .thinking_level=="high" and .runtime_id=="runtime-codex"' "$TEST_DB/agents/agent-demo-codex-designer-owner.json" >/dev/null
jq -e '.name=="demo-codex-qa-owner" and .model=="gpt-6.2-sol" and .thinking_level=="medium" and .runtime_id=="runtime-codex"' "$TEST_DB/agents/agent-demo-codex-qa-owner.json" >/dev/null
jq -es 'all(.[]; .[0:2]!=["autopilot","create"])' "$TEST_DB/calls" >/dev/null
echo 'PASS project runtimes: codex-designer と codex-qa がない登録の再実行は、この 2 体だけを作り、designer と qa の ID・名前・モデルを保つ'
export TEST_ROLE_COUNT=24 TEST_RUNTIMES='["claude"]'
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
run
before=$(agent_snapshot)
: >"$TEST_DB/calls"
run
after=$(agent_snapshot)
[[ $before == "$after" ]]
jq -es 'all(.[]; (.[0:2]==["agent","update"] or .[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
for role in orchestrator claude-planner designer qa claude-code-reviewer claude-security-reviewer claude-ux-reviewer claude-performance-reviewer ci-monitor usage-monitor dependabot-merger claude-principal claude-implementer claude-fixer; do
 case $role in
  claude-planner|claude-principal) role_model=claude-fable-5-2 ;;
  designer) role_model=claude-opus-5-6 ;;
  ci-monitor|usage-monitor) role_model=claude-haiku-5-5 ;;
  *) role_model=claude-sonnet-5-6 ;;
 esac
 jq -e --arg model "$role_model" --arg runtime runtime-claude '.model==$model and .runtime_id==$runtime' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
done
claude_models=$(jq -r 'select(.runtime_id=="runtime-claude") | .model' "$TEST_DB"/agents/agent-demo-*-owner.json)
if grep -qF 'gpt-' <<<"$claude_models"; then exit 1; fi
unset TEST_RUNTIMES
echo 'PASS project runtimes: Claude Code だけへ移した登録の再実行で、エージェントは更新されず、どのロールも Claude の決まった ID のままである'
