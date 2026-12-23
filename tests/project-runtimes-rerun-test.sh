#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
make_completed
make_extension
agent_snapshot() { for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -c '[.name,.model,.thinking_level,.runtime_id]' "$f"; done | sort; }
for selected in both codex; do
 export TEST_ROLE_COUNT=22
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
 export TEST_ROLE_COUNT=22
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
export TEST_ROLE_COUNT=22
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
export TEST_ROLE_COUNT=22 TEST_RUNTIMES='["claude"]'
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
full_snapshot() {
 local f env
 for f in "$TEST_DB"/agents/agent-*.json; do
  env="$TEST_DB/env/$(basename "$f")"
  [[ -f $env ]] || env=/dev/null
  jq -cS --slurpfile env "$env" '{agent:., env:$env}' "$f"
 done | sort
}
registration_snapshot() { for f in "$TEST_DB"/agents/agent-*.json; do jq -c '[.id,.name,.model,.thinking_level,.runtime_id]' "$f"; done | sort; }
register_as_old_planner() {
 local key=$1 part
 for part in agents env; do mv "$TEST_DB/$part/agent-demo-$key-owner.json" "$TEST_DB/$part/agent-demo-planner-owner.json"; done
 jq '.id="agent-demo-planner-owner" | .name="demo-planner-owner"' "$TEST_DB/agents/agent-demo-planner-owner.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-planner-owner.json"
}
renamed_snapshot() {
 jq -c --arg name "demo-$1-owner" 'if .[0]=="agent-demo-planner-owner" then .[1]=$name else . end' <<<"$2" | sort
}
creations() { jq -cs '[.[] | select(.[0:2]==["agent","create"]) | .[.|index("--name")+1]]' "$TEST_DB/calls"; }
claude_model_roles=(orchestrator designer qa claude-code-reviewer claude-security-reviewer claude-ux-reviewer claude-performance-reviewer dependabot-merger claude-implementer claude-fixer)
for selected in both claude; do
 export TEST_ROLE_COUNT=22
 rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
 cp -R "$test_dir/completed/db" "$TEST_DB"
 cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
 if [[ $selected == claude ]]; then
  export TEST_RUNTIMES='["claude"]'
  run
 else
  unset TEST_RUNTIMES
 fi
 old_targets=()
 for role in "${claude_model_roles[@]}"; do
  agent="$TEST_DB/agents/agent-demo-$role-owner.json"
  jq -e '.runtime_id=="runtime-claude"' "$agent" >/dev/null || continue
  old_model=claude-sonnet-5-5
  if [[ $role == designer ]]; then old_model=claude-opus-5-5; fi
  jq --arg model "$old_model" '.model=$model' "$agent" >"$TEST_DB/new"
  mv "$TEST_DB/new" "$agent"
  old_targets+=("$agent")
 done
 expected_count=$(if [[ $selected == claude ]]; then echo 10; else echo 9; fi)
 [[ ${#old_targets[@]} -eq $expected_count ]]
 expected_updates=$(jq -cs 'map(.id) | sort' "${old_targets[@]}")
 before=$(full_snapshot)
 : >"$TEST_DB/calls"
 run
 after=$(full_snapshot)
 expected_snapshot=$(jq -c 'if .agent.name=="demo-designer-owner" and .agent.model=="claude-opus-5-5" then .agent.model="claude-opus-5-6" elif (.agent.name | test("^demo-(orchestrator|qa|claude-code-reviewer|claude-security-reviewer|claude-ux-reviewer|claude-performance-reviewer|dependabot-merger|claude-implementer|claude-fixer)-owner$")) and .agent.model=="claude-sonnet-5-5" then .agent.model="claude-sonnet-5-6" else . end' <<<"$before" | sort)
 [[ $expected_snapshot == "$after" ]]
 actual_updates=$(jq -cs '[.[] | select(.[0:2]==["agent","update"]) | .[2]] | unique' "$TEST_DB/calls")
 [[ $actual_updates == "$expected_updates" ]]
 jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
 [[ $(jq -r '.agent.model' <<<"$after" | grep -cxF 'claude-opus-5-5') -eq 0 ]]
 [[ $(jq -r '.agent.model' <<<"$after" | grep -cxF 'claude-opus-5-6') -eq 1 ]]
 [[ $(jq -r '.agent.model' <<<"$after" | grep -cxF 'claude-sonnet-5-5') -eq 0 ]]
 [[ $(jq -r '.agent.model' <<<"$after" | grep -cxF 'claude-sonnet-5-6') -eq $((expected_count - 1)) ]]
 echo "PASS project runtimes: Opus 5.5 と Sonnet 5.5 で登録済みの $selected を再実行すると、Claude の対象の $expected_count 件だけが ID を変えずに Opus 5.6 と Sonnet 5.6 に更新され、ほかの登録と作成は起きない"
done

export TEST_ROLE_COUNT=22
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
register_as_old_planner claude-planner
rm "$TEST_DB/agents/agent-demo-codex-planner-owner.json" "$TEST_DB/env/agent-demo-codex-planner-owner.json"
before=$(registration_snapshot)
: >"$TEST_DB/calls"
run
expected=$({ renamed_snapshot claude-planner "$before"; jq -c '[.id,.name,.model,.thinking_level,.runtime_id]' "$TEST_DB/agents/agent-demo-codex-planner-owner.json"; } | sort)
[[ $(registration_snapshot) == "$expected" ]]
jq -e '.name=="demo-claude-planner-owner" and .model=="claude-fable-5-2"' "$TEST_DB/agents/agent-demo-planner-owner.json" >/dev/null
jq -e '.model=="gpt-6.3-astra"' "$TEST_DB/agents/agent-demo-codex-planner-owner.json" >/dev/null
[[ $(creations) == '["demo-codex-planner-owner"]' ]]
: >"$TEST_DB/calls"
run
[[ $(registration_snapshot) == "$expected" && $(creations) == '[]' ]]
echo 'PASS project runtimes: 両方のランタイムの更新で、古い planner は同じ ID のまま claude-planner になり、codex-planner が 1 体増え、ほかの登録は変わらない'

for selected in claude codex; do
 export TEST_RUNTIMES="[\"$selected\"]" TEST_ROLE_COUNT=14
 reset_db
 run
 register_as_old_planner "$selected-planner"
 before=$(registration_snapshot)
 : >"$TEST_DB/calls"
 run
 [[ $(registration_snapshot) == "$(renamed_snapshot "$selected-planner" "$before")" ]]
 [[ $(creations) == '[]' ]]
 jq -es --arg name "demo-$selected-planner-owner" 'any(.[]; .[0:5]==["agent","update","agent-demo-planner-owner","--name",$name])' "$TEST_DB/calls" >/dev/null
 echo "PASS project runtimes: $selected だけの更新で、古い planner は同じ ID のまま $selected-planner になり、エージェントは増えない"
done

export TEST_ROLE_COUNT=22
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
register_as_old_planner claude-planner
jq '.owner_id="other"' "$TEST_DB/agents/agent-demo-planner-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-planner-owner.json"
before=$(registration_snapshot)
: >"$TEST_DB/calls"
deny
grep -qF 'ほかの人のエージェントです。メンバーの区別を変えてください: demo-planner-owner' "$test_dir/err"
[[ $(registration_snapshot) == "$before" ]]
jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["agent","update"] or .[0:3]==["agent","env","set"] or .[0:2]==["squad","create"] or .[0:2]==["squad","update"] or .[0:2]==["skill","import"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
echo 'PASS project runtimes: 古い planner がほかの人のものなら、書き込む前に止まる'

register_as_old_reviewer() {
 local key=$1 old=${1#*-} part
 for part in agents env; do mv "$TEST_DB/$part/agent-demo-$key-owner.json" "$TEST_DB/$part/agent-demo-$old-owner.json"; done
 jq --arg old "$old" '.id="agent-demo-\($old)-owner" | .name="demo-\($old)-owner"' "$TEST_DB/agents/agent-demo-$old-owner.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-$old-owner.json"
}
reviewers_renamed() {
 local side=$1 snapshot=$2 viewpoint
 for viewpoint in code ux security performance; do
  snapshot=$(jq -c --arg name "demo-$side-$viewpoint-reviewer-owner" --arg id "agent-demo-$viewpoint-reviewer-owner" 'if .[0]==$id then .[1]=$name else . end' <<<"$snapshot")
 done
 sort <<<"$snapshot"
}
viewpoints='code ux security performance'

export TEST_ROLE_COUNT=22
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
for viewpoint in $viewpoints; do
 rm "$TEST_DB/agents/agent-demo-claude-$viewpoint-reviewer-owner.json" "$TEST_DB/env/agent-demo-claude-$viewpoint-reviewer-owner.json"
 register_as_old_reviewer "codex-$viewpoint-reviewer"
done
before=$(registration_snapshot)
: >"$TEST_DB/calls"
run
not_new_claude='select(.[1]|test("^demo-claude-(code|ux|security|performance)-reviewer-owner$")|not)'
[[ $(jq -c "$not_new_claude" <<<"$(registration_snapshot)" | sort) == "$(reviewers_renamed codex "$before")" ]]
[[ $(jq -c 'select(.[1]|test("^demo-claude-(code|ux|security|performance)-reviewer-owner$"))|[.[2],.[3],.[4]]' <<<"$(registration_snapshot)" | sort -u) == '["claude-sonnet-5-6","high","runtime-claude"]
["claude-sonnet-5-6","medium","runtime-claude"]' ]]
for viewpoint in $viewpoints; do
 jq -e --arg name "demo-codex-$viewpoint-reviewer-owner" --arg id "agent-demo-$viewpoint-reviewer-owner" '.id==$id and .name==$name and .model=="gpt-6.2-sol" and .runtime_id=="runtime-codex"' "$TEST_DB/agents/agent-demo-$viewpoint-reviewer-owner.json" >/dev/null
 jq -e --arg name "demo-codex-$viewpoint-reviewer-owner" --arg id "agent-demo-$viewpoint-reviewer-owner" 'any(.[]; .[0:5]==["agent","update",$id,"--name",$name])' <(jq -cs . "$TEST_DB/calls") >/dev/null
done
[[ $(creations) == '["demo-claude-code-reviewer-owner","demo-claude-ux-reviewer-owner","demo-claude-security-reviewer-owner","demo-claude-performance-reviewer-owner"]' ]]
[[ $(find "$TEST_DB/agents" -name 'agent-*.json' | wc -l | tr -d ' ') -eq 22 ]]
snapshot_after_first=$(registration_snapshot)
: >"$TEST_DB/calls"
run
[[ $(registration_snapshot) == "$snapshot_after_first" && $(creations) == '[]' ]]
jq -es 'all(.[]; (.[0:2]==["agent","update"] and (.[3]=="--name"))|not)' "$TEST_DB/calls" >/dev/null
echo 'PASS project runtimes: 両方のランタイムの更新で、古いレビューの 4 体は同じ ID のまま codex-… に改名され、claude-… が 4 体増え、2 回目は何も変わらない'

for selected in claude codex; do
 export TEST_RUNTIMES="[\"$selected\"]" TEST_ROLE_COUNT=14
 reset_db
 run
 for viewpoint in $viewpoints; do register_as_old_reviewer "$selected-$viewpoint-reviewer"; done
 before=$(registration_snapshot)
 : >"$TEST_DB/calls"
 run
 [[ $(registration_snapshot) == "$(reviewers_renamed "$selected" "$before")" && $(creations) == '[]' ]]
 for viewpoint in $viewpoints; do
  jq -es --arg name "demo-$selected-$viewpoint-reviewer-owner" --arg id "agent-demo-$viewpoint-reviewer-owner" 'any(.[]; .[0:5]==["agent","update",$id,"--name",$name])' "$TEST_DB/calls" >/dev/null
 done
 echo "PASS project runtimes: $selected だけの更新で、古いレビューの 4 体は同じ ID のまま $selected-… になり、エージェントは増えない"
done

export TEST_ROLE_COUNT=22
unset TEST_RUNTIMES
rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
cp -R "$test_dir/completed/db" "$TEST_DB"
cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
rm "$TEST_DB/agents/agent-demo-claude-ux-reviewer-owner.json" "$TEST_DB/env/agent-demo-claude-ux-reviewer-owner.json"
register_as_old_reviewer codex-ux-reviewer
jq '.owner_id="other"' "$TEST_DB/agents/agent-demo-ux-reviewer-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-ux-reviewer-owner.json"
before=$(registration_snapshot)
: >"$TEST_DB/calls"
deny
grep -qF 'ほかの人のエージェントです。メンバーの区別を変えてください: demo-ux-reviewer-owner' "$test_dir/err"
[[ $(registration_snapshot) == "$before" ]]
jq -es 'all(.[]; (.[0:2]==["agent","create"] or .[0:2]==["agent","update"] or .[0:2]==["squad","create"] or .[0:2]==["squad","update"] or .[0:2]==["autopilot","create"])|not)' "$TEST_DB/calls" >/dev/null
echo 'PASS project runtimes: 古いレビューのエージェントがほかの人のものなら、書き込む前に止まる'
