#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
make_completed
make_extension
registration_snapshot() { for f in "$TEST_DB"/agents/agent-*.json; do jq -c '[.id,.name,.model,.thinking_level,.runtime_id]' "$f"; done | sort; }
creations() { jq -cs '[.[] | select(.[0:2]==["agent","create"]) | .[.|index("--name")+1]]' "$TEST_DB/calls"; }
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
