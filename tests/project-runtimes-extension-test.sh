#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
[[ $(command -v multica) == "$test_dir/bin/multica" ]]

make_extension

mkdir -p "$test_dir/extension/agents"
for selected in claude codex; do
 reset_db
 if [[ $selected == claude ]]; then wrong_model=gpt-6.2-sol; else wrong_model=claude-sonnet-5-6; fi
 printf '%s\n' '---' 'name: "{{project_key}}-helper-{{member_key}}"' "model: $wrong_model" 'thinking_level: high' '---' 'Help.' >"$test_dir/extension/agents/helper.md"
 TEST_RUNTIMES="[\"$selected\"]" TEST_EXTENSION_DIR="$test_dir/extension" deny
 grep -qF '使うランタイムにないモデル' "$test_dir/err"
 ! jq -es 'any(.[]; .[0:2]==["agent","create"])' "$TEST_DB/calls" >/dev/null
done
echo 'PASS extension runtimes: 選ばなかったランタイムのモデルを、全エージェントの作成前に拒否する'
rm "$test_dir/extension/agents/helper.md"
rm -rf "$test_dir/extension"
make_extension
mkdir -p "$test_dir/extension/skills/verify"
printf '%s\n' '<!-- IF claude-planner codex-planner -->' 'Ask {{agent.claude-planner.name}}.' '<!-- ENDIF -->' >"$test_dir/extension/instructions/qa.md"
printf '%s\n' '---' 'name: verify' 'description: Project verification' '---' '' 'Ask {{agent.codex-planner.name}}.' >"$test_dir/extension/skills/verify/SKILL.md"
reset_db
TEST_EXTENSION_DIR="$test_dir/extension" run
jq -se 'any(.[]; (.name // "" | contains("-qa-")) and (.instructions | contains("-claude-planner-")))' "$TEST_DB"/agents/*.json >/dev/null
jq -es 'any(.[]; .[0:2]==["skill","import"])' "$TEST_DB/calls" >/dev/null
echo 'PASS extension runtimes: 拡張が claude-planner と codex-planner を指すと、登録が通る'

export TEST_COMPLETE=yes TEST_EXTENSION_INVENTORY=yes
export TEST_EXTENSION_DIR="$test_dir/renamed"
export TEMPLATE_STATE_ROOT="$test_dir/state"
inventory=$TEMPLATE_STATE_ROOT/workspace-a/demo-owner.extensions.json
mkdir -p "$TEST_EXTENSION_DIR/agents" "${inventory%/*}"
cp "$root/VERSION" "$TEST_EXTENSION_DIR/kit-version"

for selected in both claude codex; do
 case $selected in
  both) export TEST_RUNTIMES='["claude","codex"]' TEST_ROLE_COUNT=25 TEST_AGENT_COUNT=25; model=gpt-6.2-sol ;;
  claude) export TEST_RUNTIMES='["claude"]' TEST_ROLE_COUNT=15 TEST_AGENT_COUNT=16; model=claude-sonnet-5-6 ;;
  codex) export TEST_RUNTIMES='["codex"]' TEST_ROLE_COUNT=15 TEST_AGENT_COUNT=16; model=gpt-6.2-sol ;;
 esac
 printf '%s\n' '---' 'name: "{{project_key}}-extra-check-{{member_key}}"' "model: $model" 'thinking_level: high' 'role: Project checks' '---' '## このプロジェクトの値' '' 'Check the project.' >"$TEST_EXTENSION_DIR/agents/extra-check.md"
 for previous in codex-qa codex-designer; do
  reset_db
  legacy_id=agent-from-extension
  legacy_name=demo-$previous-owner
  legacy_body='Old extension instructions'
  old_agent=$TEST_DB/agents/$legacy_id.json
  new_agent=$TEST_DB/agents/agent-demo-extra-check-owner.json
  jq -n --arg id "$legacy_id" --arg name "$legacy_name" --arg body "$legacy_body" '{id:$id,name:$name,owner_id:"actor",instructions:("## このプロジェクトの値\n\n"+$body)}' >"$old_agent"
  cp "$old_agent" "$test_dir/legacy.json"
  printf '{}\n' >"$TEST_DB/env/$legacy_id.json"
  printf '%s\n' '{"id":"squad-a","name":"DEMO-OWNER","creator_id":"actor"}' >"$TEST_DB/squad.json"
  jq -n --arg id "$legacy_id" '[{member_id:$id,member_type:"agent",role:"Old extension role"}]' >"$TEST_DB/roster.json"
  if [[ $selected != codex ]]; then
   principal_id=agent-original-principal
   jq --arg id "$principal_id" '.id=$id | .name="demo-claude-principal-owner"' "$old_agent" >"$TEST_DB/agents/$principal_id.json"
   printf '{}\n' >"$TEST_DB/env/$principal_id.json"
   jq --arg id "$principal_id" '.+[{member_id:$id,member_type:"agent",role:"Principal"}]' "$TEST_DB/roster.json" >"$test_dir/roster.json"
   mv "$test_dir/roster.json" "$TEST_DB/roster.json"
  fi
  jq -n --arg role "$previous" '{roles:[$role,"claude-principal"],autopilots:""}' >"$inventory"

  run
  jq -e --arg id "$legacy_id" --arg name "$legacy_name" '.id==$id and .name==$name' "$old_agent" >/dev/null
  jq -e --arg id "$legacy_id" '.id!=$id and .name=="demo-extra-check-owner" and (.instructions|endswith("Check the project."))' "$new_agent" >/dev/null
  new_id=$(jq -r .id "$new_agent")
  jq -e --arg id "$new_id" 'any(.[]; .member_type=="agent" and .member_id==$id)' "$TEST_DB/roster.json" >/dev/null
  jq -e --arg dir "$TEST_EXTENSION_DIR" '.roles==["extra-check"] and .directory==$dir' "$inventory" >/dev/null
  if [[ $selected == both ]]; then
   original_heading=$(sed -n '/^# /{p;q;}' "$root/common/agents/$previous.md")
   jq -e --arg heading "$original_heading" --arg legacy "$legacy_body" '
    .instructions | ltrimstr("\n") | startswith($heading+"\n") and (contains($legacy)|not)
   ' "$old_agent" >/dev/null
   jq -e --arg id "$legacy_id" 'any(.[]; .member_type=="agent" and .member_id==$id and .role!="Old extension role")' "$TEST_DB/roster.json" >/dev/null
  else
   cmp "$test_dir/legacy.json" "$old_agent"
   jq -e --arg id "$legacy_id" 'all(.[]; .member_id!=$id)' "$TEST_DB/roster.json" >/dev/null
   grep -qF "エージェントは残しています（削除は人間が判断）: $legacy_name" "$test_dir/err"
  fi
  if [[ $selected != codex ]]; then
   jq -e --arg id "$principal_id" 'any(.[]; .member_type=="agent" and .member_id==$id)' "$TEST_DB/roster.json" >/dev/null
   echo "PASS extension runtimes: $selected で記録に claude-principal が残っていても、同じエージェントがスクワッドに残る"
  fi
  echo "PASS extension runtimes: $selected で $previous の記録があっても登録でき、以前のエージェント、メンバー、記録が期待どおりになる"

  if [[ $selected == both && $previous == codex-qa ]]; then
   mkdir "$test_dir/after-migration"
   cp -R "$TEST_DB/agents" "$TEST_DB/roster.json" "$inventory" "$test_dir/after-migration/"
   run
   diff -r "$test_dir/after-migration/agents" "$TEST_DB/agents"
   cmp "$test_dir/after-migration/roster.json" "$TEST_DB/roster.json"
   cmp "$test_dir/after-migration/${inventory##*/}" "$inventory"
   echo "PASS extension runtimes: $selected で $previous を移したあと、同じ入力で再実行しても登録と記録が変わらない"
  fi
 done
done
