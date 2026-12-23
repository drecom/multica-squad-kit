#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
make_completed
make_extension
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
