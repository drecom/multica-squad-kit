#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest
[[ $(command -v multica) == "$test_dir/bin/multica" ]]

run_extension() { (cd "$1" && shift && /bin/bash "$test_dir/package/setup.sh" "$@" <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"); }
mkdir -p "$test_dir/callers/extension"
cp "$test_dir/package/VERSION" "$test_dir/callers/extension/kit-version"
base_input yes
TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$test_dir" --extension "$test_dir/callers/extension"
grep -qF "· 拡張のディレクトリ  $test_dir/callers/extension" "$test_dir/err"
! grep -qF '使わない場合は Enter' "$test_dir/err"
grep -qF 'ワークスペース' "$test_dir/err"
grep -qF '? 保存して作りますか' "$test_dir/err"
jq -e '.workspace_id=="ws-a" and .project_key=="demo"' "$test_dir/ext-state/ws-a/demo.json" >/dev/null
jq -e '.roles==[]' "$test_dir/ext-state/ws-a/demo-membera.extensions.json" >/dev/null
jq -e --arg d "$test_dir/callers/extension" '.directory==$d' "$test_dir/ext-state/ws-a/demo-membera.extensions.json" >/dev/null
[[ -z $(find "$test_dir/package/tmp" -mindepth 1 -print) ]]
echo 'PASS setup: --extension で渡すと拡張の質問を出さず、ワークスペースと最後の確認は聞いてから保存する'
rm -rf "$test_dir/ext-state"
TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$test_dir/callers" --extension=extension
grep -qF "· 拡張のディレクトリ  $test_dir/callers/extension" "$test_dir/err"
jq -e '.project_key=="demo"' "$test_dir/ext-state/ws-a/demo.json" >/dev/null
echo 'PASS setup: --extension= の形と、実行した場所から見た相対パスを受ける'
rm -rf "$test_dir/ext-state"
base_input no
if TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$test_dir" --extension "$test_dir/callers/extension"; then exit 1; fi
grep -q '中止しました' "$test_dir/err"
[[ ! -e $test_dir/ext-state ]]
echo 'PASS setup: --extension があっても、最後の確認で no を答えると何も保存しない'
base_input yes
: >"$TEST_CALLS"
ext_deny() {
 if TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$test_dir" --extension "$1"; then exit 1; fi
 grep -qF "$2" "$test_dir/err"
 [[ ! -e $test_dir/ext-state && ! -s $TEST_CALLS ]]
 [[ -z $(find "$test_dir/package/tmp" -mindepth 1 -print) ]]
}
ext_deny "$test_dir/callers/missing" '拡張のディレクトリがありません。'
printf 'v0.0.0\n' >"$test_dir/callers/extension/kit-version"
ext_deny "$test_dir/callers/extension" '拡張が求める原本のバージョンと、実行しているバージョンが違います'
cp "$test_dir/package/VERSION" "$test_dir/callers/extension/kit-version"
: >"$test_dir/callers/extension/unknown.txt"
ext_deny "$test_dir/callers/extension" '未知の拡張の項目です'
rm "$test_dir/callers/extension/unknown.txt"
echo 'PASS setup: --extension のディレクトリがない・バージョンが違う・形式が違うときは、CLI と保存の前に止まる'
colliding=$test_dir/callers/colliding
mkdir -p "$colliding/agents"
cp "$test_dir/package/VERSION" "$colliding/kit-version"
for role in codex-qa codex-designer; do
 cp "$test_dir/package/common/agents/$role.md" "$colliding/agents/$role.md"
 ext_deny "$colliding" '原本のロールは置き換えられません'
 rm "$colliding/agents/$role.md"
 echo "PASS setup: 拡張に $role が残ると、CLI と保存の前に止まる"
done
for args in '--extension' '--extension=' '--extension a --extension b' '--extension=a --other'; do
 # shellcheck disable=SC2086
 if run_extension "$test_dir" $args; then exit 1; fi
 grep -qF '使い方: bash setup.sh [--extension <拡張のディレクトリ>]' "$test_dir/err"
done
if run_extension "$test_dir" --extension ''; then exit 1; fi
grep -qF '使い方: bash setup.sh [--extension' "$test_dir/err"
[[ ! -e $test_dir/ext-state && ! -s $TEST_CALLS ]]
echo 'PASS setup: 値のない・重なった --extension と、ほかの引数は使い方を出して止まる'
stale=$test_dir/callers/stale
old_key='古いロールのキー planner は使えません。claude-planner か codex-planner に直してください。'
mkdir -p "$stale/instructions" "$stale/agents" "$stale/skills/verify" "$stale/skills/browser-check" "$stale/monitor"
cp "$test_dir/package/VERSION" "$stale/kit-version"
printf '%s\n' '{"qa":{"instructions_file":"instructions/qa.md"}}' >"$stale/additions.json"
printf '%s\n' 'Ask {{agent.planner.name}}.' >"$stale/instructions/qa.md"
ext_deny "$stale" "拡張: instructions/qa.md:1: $old_key"
printf '%s\n' '<!-- IF planner -->' 'Ask.' '<!-- ENDIF -->' >"$stale/instructions/qa.md"
ext_deny "$stale" "拡張: instructions/qa.md:1: $old_key"
printf '%s\n' '<!-- IF claude-planner codex-planner -->' 'Ask {{agent.claude-planner.name}}.' '<!-- ENDIF -->' >"$stale/instructions/qa.md"
printf '%s\n' '{"planner":{}}' >"$stale/additions.json"
ext_deny "$stale" "拡張: additions.json:1: $old_key"
printf '%s\n' '{"claude-planner":{"instructions_file":"instructions/qa.md"}}' >"$stale/additions.json"
printf '%s\n' 'Plan.' >"$stale/agents/planner.md"
ext_deny "$stale" "拡張: agents/planner.md:1: $old_key"
rm "$stale/agents/planner.md"
for role in claude-planner codex-planner; do
 printf '%s\n' 'Plan.' >"$stale/agents/$role.md"
 ext_deny "$stale" '原本のロールは置き換えられません'
 rm "$stale/agents/$role.md"
done
printf '%s\n' '---' 'name: verify' 'description: Project verification' '---' '' 'Ask {{agent.planner.name}}.' >"$stale/skills/verify/SKILL.md"
ext_deny "$stale" "拡張: skills/verify/SKILL.md:6: $old_key"
echo 'PASS setup: 拡張の古いロールのキー planner は、ファイルと行を示して、CLI と保存の前に止まる'
rm "$stale/skills/verify/SKILL.md"
for old in code-reviewer ux-reviewer security-reviewer performance-reviewer; do
 old_reviewer="古いロールのキー $old は使えません。claude-$old か codex-$old に直してください。"
 printf '%s\n' '{"claude-planner":{"instructions_file":"instructions/qa.md"}}' >"$stale/additions.json"
 printf '%s\n' "Ask {{agent.$old.name}}." >"$stale/instructions/qa.md"
 ext_deny "$stale" "拡張: instructions/qa.md:1: $old_reviewer"
 printf '%s\n' "<!-- IF $old -->" 'Ask.' '<!-- ENDIF -->' >"$stale/instructions/qa.md"
 ext_deny "$stale" "拡張: instructions/qa.md:1: $old_reviewer"
 printf '%s\n' '<!-- IF claude-planner codex-planner -->' 'Ask.' '<!-- ENDIF -->' >"$stale/instructions/qa.md"
 printf '%s\n' "{\"$old\":{}}" >"$stale/additions.json"
 ext_deny "$stale" "拡張: additions.json:1: $old_reviewer"
 printf '%s\n' '{"claude-planner":{"instructions_file":"instructions/qa.md"}}' >"$stale/additions.json"
 printf '%s\n' 'Review.' >"$stale/agents/$old.md"
 ext_deny "$stale" "拡張: agents/$old.md:1: $old_reviewer"
 rm "$stale/agents/$old.md"
done
for role in claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer; do
 printf '%s\n' 'Review.' >"$stale/agents/$role.md"
 ext_deny "$stale" '原本のロールは置き換えられません'
 rm "$stale/agents/$role.md"
done
echo 'PASS setup: 拡張の古いレビューのキー 4 つは止まり、新しい 8 つのキーのロールは置き換えとして止まる'
printf '%s\n' '---' 'name: verify' 'description: Project verification' '---' '' 'Ask {{agent.codex-planner.name}}.' >"$stale/skills/verify/SKILL.md"
printf '%s\n' '---' 'name: browser-check' 'description: Project browser checks' '---' '' 'Ask {{agent.planner.name}}.' >"$stale/skills/browser-check/SKILL.md"
printf '%s\n' '#!/bin/bash' '# multica-squad-kit-managed' 'echo {{agent.planner.name}}' >"$stale/monitor/squad-custom-check"
TEMPLATE_STATE_ROOT="$test_dir/stale-state" run_extension "$test_dir" --extension "$stale"
jq -e '.project_key=="demo"' "$test_dir/stale-state/ws-a/demo.json" >/dev/null
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS setup: 新しいキーに直すと通り、写すだけのスキルと監視スクリプトの planner では止まらない'
: >"$TEST_CALLS"
base_input yes
run
grep -qF '? 拡張のディレクトリ' "$test_dir/err"
! grep -qF '引数で指定' "$test_dir/err"
echo 'PASS setup: 引数がないときは、今と同じく拡張のディレクトリを質問で聞く'
jq -e '.directory==null and has("directory")' "$test_dir/state/ws-a/demo-membera.extensions.json" >/dev/null
echo 'PASS setup: 拡張を使わない実行も、拡張の記録の directory に null を書く'
inventory=$test_dir/state/ws-a/demo-membera.extensions.json
for bad in '"directory":"relative/path"' '"directory":""' '"directory":1' '"directory":["/a"]'; do
 printf '{"roles":[],"autopilots":"",%s}\n' "$bad" >"$inventory"
 base_input yes
 if run; then exit 1; fi
 grep -qF '拡張の管理対象が不正です。' "$test_dir/err"
 ! grep -q TEST-project-prepared "$test_dir/out"
done
for ok in '"directory":null' '"directory":"/abs/path"' ''; do
 printf '{"roles":[],"autopilots":""%s}\n' "${ok:+,$ok}" >"$inventory"
 base_input yes
 run
 ! grep -qF '拡張の管理対象が不正です。' "$test_dir/err"
 jq -e '.directory==null and has("directory")' "$inventory" >/dev/null
done
echo 'PASS setup: 拡張の記録の directory が null か絶対パスの文字列でなければ止まり、directory のない古い記録は受ける'

renamed=$test_dir/callers/renamed
migration_state=$test_dir/migration-state
migration_inventory=$migration_state/ws-a/demo-membera.extensions.json
mkdir -p "$renamed/agents"
cp "$test_dir/package/VERSION" "$renamed/kit-version"
printf '%s\n' '---' 'name: "{{project_key}}-extra-check-{{member_key}}"' 'model: gpt-6.2-sol' 'thinking_level: high' '---' 'Check the project.' >"$renamed/agents/extra-check.md"
base_input yes
for previous in extra-check codex-qa codex-designer; do
 rm -rf "$migration_state"
 mkdir -p "$migration_state/ws-a"
 printf '{"roles":["%s"],"autopilots":""}\n' "$previous" >"$migration_inventory"
 TEMPLATE_STATE_ROOT="$migration_state" run_extension "$test_dir" --extension "$renamed"
 grep -q TEST-project-prepared "$test_dir/out"
 jq -e '.roles==["extra-check"]' "$migration_inventory" >/dev/null
 grep -qF '? 保存して作りますか' "$test_dir/err"
 sed '/? 保存して作りますか/q' "$test_dir/err" >"$test_dir/plan-$previous"
done
for previous in codex-qa codex-designer; do
 diff -u "$test_dir/plan-extra-check" "$test_dir/plan-$previous"
 echo "PASS setup: 記録の $previous を読み込んでも計画と確認の問いは同じで、登録まで進む"
done
