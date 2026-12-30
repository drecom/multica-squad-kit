#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
source "$root/tests/project-runtimes-extension-test-lib.sh"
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

check_legacy_extension_keys both
