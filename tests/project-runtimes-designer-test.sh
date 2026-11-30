#!/usr/bin/env bash
# 構成ごとに設計の役の既存モデルを流し直しで合わせる。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

make_completed

# 設計の役が別のモデルで登録済みの状態から流し直すと、設計の役のモデルだけが替わる。
for selected in both claude codex; do
 export TEST_EXCLUDED='[]' TEST_ROLE_COUNT=17
 rm -rf "$TEST_DB" "$TEMPLATE_AGENT_HOME"
 cp -R "$test_dir/completed/db" "$TEST_DB"
 cp -R "$test_dir/completed/host" "$TEMPLATE_AGENT_HOME"
 if [[ $selected == both ]]; then
  unset TEST_RUNTIMES; old_model=claude-fable-5-2; new_model=claude-opus-5-5
 elif [[ $selected == claude ]]; then
  export TEST_RUNTIMES='["claude"]'; old_model=claude-fable-5-2; new_model=claude-opus-5-5
 else
  export TEST_RUNTIMES='["codex"]'; old_model=gpt-6.2-astra; new_model=gpt-6.2-sol
 fi
 # 両方の構成の見本に Codex の設計の役はいない。片方だけの構成は、見本の設計の役を移し先のランタイムの前の値にする。
 jq --arg model "$old_model" '.model=$model' "$TEST_DB/agents/agent-demo-designer-owner.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-designer-owner.json"
 before=$(for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -c '[.name,.model,.thinking_level]' "$f"; done | grep -v '"demo-designer-owner"' | sort)
 names_before=$(for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -r .name "$f"; done | sort)
 : >"$TEST_DB/calls"
 run
 jq -e --arg model "$new_model" '.model==$model and .thinking_level=="high"' "$TEST_DB/agents/agent-demo-designer-owner.json" >/dev/null
 after=$(for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -c '[.name,.model,.thinking_level]' "$f"; done | grep -v '"demo-designer-owner"' | sort)
 # 片方だけへの移しでほかの役も替わることは project-runtimes-test.sh で見る。ここでは両方の構成で、ほかの役が変わらないことを見る。
 if [[ $selected == both ]]; then [[ $after == "$before" ]]; fi
 [[ $(for f in "$TEST_DB"/agents/agent-demo-*-owner.json; do jq -r .name "$f"; done | sort) == "$names_before" ]]
 ! jq -es 'any(.[]; .[0:2]==["agent","create"] or .[0:2]==["autopilot","create"])' "$TEST_DB/calls" >/dev/null
 echo "PASS project runtimes: 設計の役が前のモデルで登録済みの $selected の流し直しで、設計の役のモデルが $new_model になり、エージェントとオートパイロットは作られない"
done
unset TEST_RUNTIMES
