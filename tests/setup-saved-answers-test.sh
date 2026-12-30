#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest

saved_run() { /bin/bash "$test_dir/package/setup.sh" "--update" "$@" <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"; }
extension_run() { /bin/bash "$test_dir/package/setup.sh" "$@" <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"; }
fresh() {
 rm -rf "$test_dir/state" "$test_dir/host-home"
 base_input yes
 run
 : >"$TEST_CALLS"
}
tree_sum() {
 (cd "$test_dir"; { find state host-home -type f 2>/dev/null || true; } | LC_ALL=C sort | while IFS= read -r file; do shasum -a 256 "$file"; done)
}
second_destination() {
 mkdir -p "$test_dir/state/ws-b"
 jq '.workspace_id="ws-b"|.workspace_name="Workspace B"|.project_name="Other project"|.project_id="project-b"|.project_key="shop"' "$test_dir/state/ws-a/demo.json" >"$test_dir/state/ws-b/shop.json"
 cp "$test_dir/state/ws-a/demo-membera.extensions.json" "$test_dir/state/ws-b/shop-membera.extensions.json"
 printf '%s\n' '[{"id":"project-a","title":"Existing project"},{"id":"project-b","title":"Other project"}]' >"$test_dir/projects.json"
 export TEST_PROJECTS_FILE="$test_dir/projects.json"
}
only_reads_before_login() { [[ -z $(grep -vE '\|(config show|workspace list --output json)$' "$TEST_CALLS") ]]; }
only_config_show() { [[ -z $(grep -v '|config show$' "$TEST_CALLS") ]]; }
question_titles_asked() { grep '^? ' "$test_dir/err" | sed 's/^? //; s/ .*//'; }

fresh
second_destination
printf '2\nyes\n' >"$test_dir/input"
saved_run
grep -qF 'Existing project（Workspace A）' "$test_dir/err"
grep -qF 'Other project（Workspace B）' "$test_dir/err"
grep -qF '導入済みのバージョン 記録なし' "$test_dir/err"
grep -q TEST-project-prepared "$test_dir/out"
jq -e '.project_key=="shop" and .workspace_id=="ws-b"' "$test_dir/state/ws-b/shop.json" >/dev/null
echo 'PASS saved: 保存済みの答えを並べ、選んだ導入先を 選択と yes だけで進める'
[[ $(question_titles_asked) == $'導入先\n保存して作りますか' ]]
for title in サーバー ワークスペース プロジェクトの区別 リポジトリ メンバーの区別 スクワッドに入れる人間 使うランタイム 拡張のディレクトリ; do
 ! grep -q "^? $title" "$test_dir/err"
done
! grep -q "^? プロジェクト " "$test_dir/err"
grep -qF '  使う答え' "$test_dir/err"
for line in 'サーバー  https://example.test' 'ワークスペース  Workspace B' 'プロジェクト  Other project' 'プロジェクトの区別  shop' 'リポジトリ  example/two' 'メンバーの区別  membera' '人間  Member A  Member B' 'ランタイム  Claude Code  Codex' '拡張のディレクトリ  使わない'; do
 grep -qF "· $line" "$test_dir/err"
done
echo 'PASS saved: 答えにある質問は聞かず、使う答えを 1 行ずつ出してから最後の確認を聞く'

fresh
jq 'del(.runtimes)' "$test_dir/state/ws-a/demo.json" >"$test_dir/answers.json"
cp "$test_dir/answers.json" "$test_dir/state/ws-a/demo.json"
printf '1\n\nyes\n' >"$test_dir/input"
saved_run
[[ $(question_titles_asked) == $'導入先\n使うランタイム\n保存して作りますか' ]]
jq -e '.runtimes==["claude","codex"]' "$test_dir/state/ws-a/demo.json" >/dev/null
cp "$test_dir/answers.json" "$test_dir/state/ws-a/demo.json"
printf '1\n2\nyes\n' >"$test_dir/input"
saved_run
jq -e '.runtimes==["claude"]' "$test_dir/state/ws-a/demo.json" >/dev/null
cp "$test_dir/answers.json" "$test_dir/state/ws-a/demo.json"
printf '\n1\n1\ndemo\n2\nmembera\n1 2\n\nno\n' >"$test_dir/input"
if /bin/bash "$test_dir/package/setup.sh" <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -qF '› 1' "$test_dir/err"
echo 'PASS saved: 答えにない質問だけを引数なしと同じ既定で聞く'

fresh
second_destination
jq '.server_url="https://other.test"' "$test_dir/state/ws-b/shop.json" >"$test_dir/answers.json"
cp "$test_dir/answers.json" "$test_dir/state/ws-b/shop.json"
: >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF 'Existing project（Workspace A）' "$test_dir/err"
! grep -qF 'Other project' "$test_dir/err"
! grep -q 'auth status' "$TEST_CALLS"
! grep -qF '警告' "$test_dir/err"
: >"$TEST_CALLS"
printf '1\nyes\n' >"$test_dir/input"
TEST_SERVER='(not set)' saved_run
grep -qF 'サーバー https://example.test' "$test_dir/err"
grep -qF 'サーバー https://other.test' "$test_dir/err"
echo 'PASS saved: 設定済みのサーバーと違う答えは候補にせず、選ぶ前にログインの確認をしない'

fresh
base_input yes
run
: >"$TEST_CALLS"
tree_before=$(tree_sum)
printf '1\nyes\n' >"$test_dir/input"
saved_run
saved_calls=$(awk '/\|agent list --output json$/{p=1} p' "$TEST_CALLS")
saved_tree=$(tree_sum)
: >"$TEST_CALLS"
base_input yes
run
arg_calls=$(awk '/\|agent list --output json$/{p=1} p' "$TEST_CALLS")
arg_tree=$(tree_sum)
[[ -n $saved_calls && $saved_calls == "$arg_calls" ]]
[[ $saved_tree == "$arg_tree" && $tree_before == "$arg_tree" ]]
echo 'PASS saved: 最後の確認のあとの CLI の呼び出しと保存されるファイルは、引数なしの再実行と同じ'

fresh
extension=$test_dir/callers/helper
mkdir -p "$extension/agents"
cp "$test_dir/package/VERSION" "$extension/kit-version"
printf '%s\n' '---' 'name: "{{project_key}}-helper-{{member_key}}"' 'description: Extra helper' 'model: gpt-6.2-sol' 'thinking_level: high' 'skills: squad-handoff' '---' '' 'Help the project.' >"$extension/agents/helper.md"
rm -rf "$test_dir/state"
base_input yes
extension_run --extension "$extension"
jq -e '.roles==["helper"]' "$test_dir/state/ws-a/demo-membera.extensions.json" >/dev/null
printf '1\nyes\n' >"$test_dir/input"
saved_run
grep -qF "· 拡張のディレクトリ  $extension" "$test_dir/err"
jq -e --arg d "$extension" '.roles==["helper"] and .directory==$d' "$test_dir/state/ws-a/demo-membera.extensions.json" >/dev/null
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: 拡張を使った導入先は、保存した拡張のディレクトリのまま拡張のロールを保つ'

fresh
printf '{"roles":[],"autopilots":"","directory":"%s/missing"}\n' "$test_dir" >"$test_dir/state/ws-a/demo-membera.extensions.json"
tree_before=$(tree_sum)
printf '1\nyes\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF "保存済みの拡張のディレクトリがありません: $test_dir/missing" "$test_dir/err"
grep -qF '拡張をその場所に戻して同じ実行をし直すか' "$test_dir/err"
grep -qF '`--extension <新しい場所>`' "$test_dir/err"
only_reads_before_login
[[ $(tree_sum) == "$tree_before" ]]
! grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: 保存した拡張のディレクトリがないときは、何も登録せず戻すか新しい場所を渡すよう案内する'

fresh
mkdir -p "$test_dir/callers/old"
printf 'v0.0.0\n' >"$test_dir/callers/old/kit-version"
printf '{"roles":[],"autopilots":"","directory":"%s/callers/old"}\n' "$test_dir" >"$test_dir/state/ws-a/demo-membera.extensions.json"
tree_before=$(tree_sum)
printf '1\nyes\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF '拡張が求める原本のバージョンと、実行しているバージョンが違います' "$test_dir/err"
grep -qF '拡張を直してから、同じ --update の実行をし直してください' "$test_dir/err"
! grep -qF '引数なし' "$test_dir/err"
only_reads_before_login
[[ $(tree_sum) == "$tree_before" ]]
! grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: 拡張の確認に失敗したときは、何も登録せず、拡張を直して同じ実行をし直すよう案内する'

fresh
for record in none '{"roles":[],"autopilots":""}'; do
 if [[ $record == none ]]; then rm "$test_dir/state/ws-a/demo-membera.extensions.json"; else printf '%s\n' "$record" >"$test_dir/state/ws-a/demo-membera.extensions.json"; fi
 : >"$TEST_CALLS"
 tree_before=$(tree_sum)
 printf '1\nyes\n' >"$test_dir/input"
 if saved_run; then exit 1; fi
 grep -qF 'この導入先は、拡張を使うかの記録がありません。' "$test_dir/err"
 grep -qF '引数なしで実行してください' "$test_dir/err"
 grep -qF '`--extension <拡張のディレクトリ>`' "$test_dir/err"
 only_reads_before_login
 [[ $(tree_sum) == "$tree_before" ]]
 ! grep -q TEST-project-prepared "$test_dir/out"
done
printf '{"roles":"x","autopilots":"","directory":null}\n' >"$test_dir/state/ws-a/demo-membera.extensions.json"
printf '1\nyes\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF '拡張の管理対象が不正です。' "$test_dir/err"
grep -qF "記録 $test_dir/state/ws-a/demo-membera.extensions.json を確認してから、引数なしで実行してください" "$test_dir/err"
echo 'PASS saved: 拡張の記録がない・directory がない・形が不正なときは、何も登録せず引数なしの実行を案内する'

fresh
tree_before=$(tree_sum)
printf '1\nno\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF '中止しました。答えは保存していません。' "$test_dir/err"
! grep -q TEST-project-prepared "$test_dir/out"
! grep -qE ' (create|update|add|delete|set)( |$)' "$TEST_CALLS"
[[ $(tree_sum) == "$tree_before" ]]
printf '1\nmaybe\nno\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF 'yes で続けるか、no で中止してください。' "$test_dir/err"
printf '1\n\n' >"$test_dir/input"
if saved_run; then exit 1; fi
[[ $(tree_sum) == "$tree_before" ]]
echo 'PASS saved: 最後の確認で no・Enter を答えると、何も登録せず保存もしない'

rm -rf "$test_dir/state" "$test_dir/host-home"
: >"$TEST_CALLS"
: >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF '使える保存済みの答えがありません。' "$test_dir/err"
grep -qF '引数なしの実行（`bash setup.sh`、または 1 行のコマンドを引数なしで）で、答えを保存してください。' "$test_dir/err"
only_config_show
echo 'PASS saved: 保存済みの答えがないときは、引数なしの実行を案内して止まる'

fresh
ln -s demo.json "$test_dir/state/ws-a/linked.json"
cp "$test_dir/state/ws-a/demo-membera.extensions.json" "$test_dir/state/ws-a/linked-membera.extensions.json"
printf '1\nyes\n' >"$test_dir/input"
saved_run
grep -qF '警告: 保存済みの答えのうち 1 件は' "$test_dir/err"
[[ $(grep -c '導入済みのバージョン' "$test_dir/err") == 1 ]]
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: リンクの答えは候補にせず、候補にしなかった件数を警告する'

fresh
printf '1\nyes\n' >"$test_dir/input"
saved_run
! grep -qF '警告' "$test_dir/err"
second_destination
jq '.server_url="https://other.test"' "$test_dir/state/ws-b/shop.json" >"$test_dir/answers.json"
cp "$test_dir/answers.json" "$test_dir/state/ws-b/shop.json"
printf '1\nyes\n' >"$test_dir/input"
saved_run
! grep -qF '警告' "$test_dir/err"
echo 'PASS saved: 拡張の記録だけのファイルと、別のサーバーの答えは、警告の件数に入れない'

fresh
second_destination
printf '%s\n' '[{"id":"ws-a","name":"Workspace A"}]' >"$test_dir/workspaces.json"
printf '1\nyes\n' >"$test_dir/input"
TEST_WORKSPACES_FILE="$test_dir/workspaces.json" saved_run
grep -qF '警告: 保存済みの答えのうち 1 件は、ワークスペースが今の一覧にないため候補に出していません。' "$test_dir/err"
grep -qF "    Other project（Workspace B）  $test_dir/state/ws-b/shop.json" "$test_dir/err"
[[ $(grep -c '導入済みのバージョン' "$test_dir/err") == 1 ]]
if grep -qE '更新していない導入先|止まるワークスペース' "$test_dir/err"; then exit 1; fi
[[ -f $test_dir/state/ws-b/shop.json ]]
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: 一覧にないワークスペースの答えは、候補にも残る導入先にも出さず、ファイルの場所を警告して残す'

printf '1\nyes\n' >"$test_dir/input"
TEST_SERVER='(not set)' TEST_WORKSPACES_FILE="$test_dir/workspaces.json" saved_run
[[ $(grep -c '導入済みのバージョン' "$test_dir/err") == 2 ]]
if grep -qE '更新していない導入先|止まるワークスペース' "$test_dir/err"; then exit 1; fi
echo 'PASS saved: サーバーの設定がないときは候補を絞らず、残る導入先からは選んだサーバーの一覧にないものを外す'

printf '%s\n' '[]' >"$test_dir/workspaces.json"
: >"$TEST_CALLS"
: >"$test_dir/input"
if TEST_WORKSPACES_FILE="$test_dir/workspaces.json" saved_run; then exit 1; fi
grep -qF '警告: 保存済みの答えのうち 2 件は、ワークスペースが今の一覧にないため' "$test_dir/err"
grep -qF '使える保存済みの答えがありません。' "$test_dir/err"
only_reads_before_login
echo 'PASS saved: どの答えのワークスペースも一覧にないときは、警告を出して登録せずに止まる'

for listing in missing '{}'; do
 if [[ $listing == missing ]]; then rm "$test_dir/workspaces.json"; else printf '%s\n' "$listing" >"$test_dir/workspaces.json"; fi
 : >"$test_dir/input"
 if TEST_WORKSPACES_FILE="$test_dir/workspaces.json" saved_run; then exit 1; fi
 [[ $(grep -c '導入済みのバージョン' "$test_dir/err") == 2 ]]
 if grep -qF '警告' "$test_dir/err"; then exit 1; fi
done
echo 'PASS saved: ワークスペースの一覧を読めないときは、候補を絞らない'

for args in '--update' '--update --extension x' '--extension x --update' '--update --extension=x'; do
 : >"$TEST_CALLS"
 # shellcheck disable=SC2086
 if /bin/bash "$test_dir/package/setup.sh" $args </dev/null >"$test_dir/out" 2>"$test_dir/err"; then [[ $args == '--update' ]] || exit 1; fi
 if [[ $args != '--update' ]]; then
  grep -qF '使い方: bash setup.sh' "$test_dir/err"
  grep -qF 'bash setup.sh --update [--no-checkout]' "$test_dir/err"
 fi
done
if /bin/bash "$test_dir/package/setup.sh" --update --update </dev/null >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -qF '使い方: bash setup.sh' "$test_dir/err"
fresh
printf '1\nyes\n' >"$test_dir/input"
/bin/bash "$test_dir/package/setup.sh" --no-checkout --update <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved: --update は 1 回だけ、--extension とは一緒に使えず、--no-checkout とは使える'

: >"$TEST_CALLS"
if /bin/bash "$test_dir/package/setup.sh" --saved-answers </dev/null >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -qF '使い方: bash setup.sh' "$test_dir/err"
grep -qF -- '--update は保存済みの答えを使う。引数なしは全項目を答え直す' "$test_dir/err"
[[ ! -s $TEST_CALLS ]]
echo 'PASS saved: 前の名前 --saved-answers は使い方を出して止まり、何も呼ばない'

mismatch() {
 local reason=$1
 : >"$TEST_CALLS"
 tree_before=$(tree_sum)
 printf '1\nyes\n' >"$test_dir/input"
 if saved_run; then exit 1; fi
 grep -qF "保存済みの答えが今の一覧と合いません: $reason" "$test_dir/err"
 grep -qF '引数なしの実行（`bash setup.sh`、または 1 行のコマンドを引数なしで）で、答えを選び直して保存してください。' "$test_dir/err"
 ! grep -qE ' (create|update|add|delete|set)( |$)' "$TEST_CALLS"
 ! grep -q 'agent list' "$TEST_CALLS"
 ! grep -q TEST-project-prepared "$test_dir/out"
 [[ $(tree_sum) == "$tree_before" ]]
}
edit_answers() { jq "$1" "$test_dir/state/ws-a/demo.json" >"$test_dir/answers.json" && cp "$test_dir/answers.json" "$test_dir/state/ws-a/demo.json"; }

fresh
printf '%s\n' '[{"id":"ws-z","name":"Workspace Z"}]' >"$test_dir/workspaces.json"
TEST_SERVER='(not set)' TEST_WORKSPACES_FILE="$test_dir/workspaces.json" mismatch 'ワークスペース「Workspace A」が一覧にありません。'
fresh
printf '%s\n' '[{"id":"project-z","title":"Existing project"}]' >"$test_dir/mismatch-projects.json"
TEST_PROJECTS_FILE="$test_dir/mismatch-projects.json" mismatch 'プロジェクト「Existing project」が一覧にありません。'
fresh
edit_answers '.project_id=""'
printf '%s\n' '[]' >"$test_dir/mismatch-projects.json"
TEST_PROJECTS_FILE="$test_dir/mismatch-projects.json" mismatch 'プロジェクト「Existing project」と同じ名前のものが 1 つではありません。'
fresh
edit_answers '.project_id=""'
printf '%s\n' '[{"id":"project-a","title":"Existing project"},{"id":"project-c","title":"Existing project"}]' >"$test_dir/mismatch-projects.json"
TEST_PROJECTS_FILE="$test_dir/mismatch-projects.json" mismatch 'プロジェクト「Existing project」と同じ名前のものが 1 つではありません。'
echo 'PASS saved-mismatch: ワークスペースとプロジェクトが今の一覧と合わないときは、何も登録せず引数なしの実行を案内する'

fresh
edit_answers '.project_id=""'
printf '1\nyes\n' >"$test_dir/input"
saved_run
grep -q TEST-project-prepared "$test_dir/out"
jq -e '.project_id=="project-a"' "$test_dir/state/ws-a/demo.json" >/dev/null
echo 'PASS saved-mismatch: project_id が空の答えは、同じ名前のプロジェクトが 1 つなら、その ID を使い保存する答えにも書く'

fresh
mv "$test_dir/state/ws-a/demo.json" "$test_dir/state/ws-a/other.json"
mv "$test_dir/state/ws-a/demo-membera.extensions.json" "$test_dir/state/ws-a/other-membera.extensions.json"
: >"$TEST_CALLS"
printf '1\nyes\n' >"$test_dir/input"
if saved_run; then exit 1; fi
grep -qF '使える保存済みの答えがありません。' "$test_dir/err"
grep -qF '引数なしの実行（`bash setup.sh`、または 1 行のコマンドを引数なしで）で、答えを保存してください。' "$test_dir/err"
grep -qF '警告: 保存済みの答えのうち 1 件は' "$test_dir/err"
only_config_show
echo 'PASS saved-mismatch: 置き場の名前が答えと合わないものは候補にせず、登録せずに止まる'

fresh
printf '%s\n' '[{"url":"https://github.com/example/one.git"}]' >"$test_dir/repos.json"
TEST_REPOS_FILE="$test_dir/repos.json" mismatch '答えのリポジトリが、登録されていないか、ほかのプロジェクトで使われています。'
fresh
printf '%s\n' '[{"id":"project-a","title":"Existing project"},{"id":"project-x","title":"Busy project"}]' >"$test_dir/mismatch-projects.json"
mkdir -p "$test_dir/resources"
printf '%s\n' '[{"resource_type":"github_repo","resource_ref":{"url":"https://github.com/example/two"}}]' >"$test_dir/resources/project-x.json"
TEST_PROJECTS_FILE="$test_dir/mismatch-projects.json" TEST_RESOURCES_DIR="$test_dir/resources" mismatch '答えのリポジトリが、登録されていないか、ほかのプロジェクトで使われています。'
echo 'PASS saved-mismatch: リポジトリの登録が消えたとき、ほかのプロジェクトが使っているときは、何も登録せず止まる'

fresh
printf '%s\n' '[{"id":"squad-a","name":"DEMO-MEMBERA"}]' >"$test_dir/squads.json"
TEST_SQUADS_FILE="$test_dir/squads.json" TEST_SQUAD_OWNER=member-z mismatch '「DEMO-MEMBERA」はほかの人が作ったスクワッドです。'
printf '1\nyes\n' >"$test_dir/input"
TEST_SQUADS_FILE="$test_dir/squads.json" saved_run
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS saved-mismatch: 自分が作っていないスクワッドがあるときだけ止まる'

fresh
printf '%s\n' '{"id":"member-z","name":"Member Z","email":"z@example.test"}' >"$test_dir/profile.json"
TEST_PROFILE_FILE="$test_dir/profile.json" mismatch '自分がワークスペースのメンバーの一覧にいません。'
fresh
edit_answers '.member_ids=["member-a","member-zz"]'
mismatch '答えの人間が、ワークスペースのメンバーの一覧にいません。'
echo 'PASS saved-mismatch: 自分か答えの人間がメンバーの一覧にいないときは、何も登録せず止まる'

fresh
edit_answers '.runtimes=["claude"]'
TEST_CLAUDE_VERSION='1.0.0 (Claude Code)' mismatch '答えのランタイムのコマンドが使えません。'
grep -qF '2.1.354' "$test_dir/err"
echo 'PASS saved-mismatch: 答えのランタイムのコマンドが使えないときは、何も登録せず止まる'

current_version=$(cat "$test_dir/package/VERSION")
notice_lines() { sed -n '/更新していない導入先が/,/^? 保存して作りますか/p' "$test_dir/err"; }
notice_before_question() {
 local notice question
 notice=$(grep -n '更新していない導入先が' "$test_dir/err" | head -1 | cut -d: -f1)
 question=$(grep -n '^? 保存して作りますか' "$test_dir/err" | head -1 | cut -d: -f1)
 [[ -n $notice && -n $question ]] && ((notice < question))
}
no_notice() { ! grep -qE '更新していない導入先|監視スクリプトとガード|止まるワークスペース' "$test_dir/err"; }
same_workspace_destination() {
 jq '.project_name="Other project"|.project_id="project-b"|.project_key="shop"' "$test_dir/state/ws-a/demo.json" >"$test_dir/state/ws-a/shop.json"
 cp "$test_dir/state/ws-a/demo-membera.extensions.json" "$test_dir/state/ws-a/shop-membera.extensions.json"
 printf '%s\n' '[{"id":"project-a","title":"Existing project"},{"id":"project-b","title":"Other project"}]' >"$test_dir/projects.json"
 export TEST_PROJECTS_FILE="$test_dir/projects.json"
}

fresh
second_destination
rm "$test_dir/state/ws-a/demo.version"
printf '2\nyes\n' >"$test_dir/input"
saved_run
grep -q TEST-project-prepared "$test_dir/out"
notice_before_question
notice_lines | grep -qF '! 更新していない導入先が 1 件残ります。'
notice_lines | grep -qF '    Existing project（Workspace A）  記録なし'
notice_lines | grep -qF "! このホストの監視スクリプトとガードが、今のバージョン ${current_version} に変わります。"
notice_lines | grep -qF '! 止まるワークスペース: Workspace A  そのワークスペースのロールは、更新するまで実行の始めの確認で止まります。'
! notice_lines | grep -qE '^    Other project（Workspace B）'
echo 'PASS saved-notice: 別のワークスペースに古い導入先が残るとき、確認の前に残る導入先・監視スクリプトとガード・止まるワークスペースを出す'

fresh
second_destination
printf 'v0.0.1\n' >"$test_dir/state/ws-a/demo.version"
printf '2\nyes\n' >"$test_dir/input"
saved_run
notice_lines | grep -qF '    Existing project（Workspace A）  v0.0.1'
grep -qF '導入済みのバージョン v0.0.1' "$test_dir/err"
echo 'PASS saved-notice: 残る導入先には、記録のバージョンを出す'

fresh
second_destination
printf '2\nyes\n' >"$test_dir/input"
saved_run
no_notice
echo 'PASS saved-notice: 残る導入先がなければ、何も出さない'

fresh
same_workspace_destination
rm "$test_dir/state/ws-a/demo.version"
printf '2\nyes\n' >"$test_dir/input"
saved_run
notice_before_question
notice_lines | grep -qF '! 更新していない導入先が 1 件残ります。'
notice_lines | grep -qF '! このホストの監視スクリプトとガードが、今のバージョン'
! grep -qF '止まるワークスペース' "$test_dir/err"
echo 'PASS saved-notice: 残る導入先が選んだのと同じワークスペースだけなら、止まるワークスペースの行は出さない'

fresh
second_destination
printf '%s\n' "$current_version" >"$test_dir/state/ws-b/shop.version"
rm "$test_dir/state/ws-a/demo.version"
jq '.project_name="Third project"|.project_id="project-c"|.project_key="third"' "$test_dir/state/ws-a/demo.json" >"$test_dir/state/ws-a/third.json"
cp "$test_dir/state/ws-a/demo-membera.extensions.json" "$test_dir/state/ws-a/third-membera.extensions.json"
printf '%s\n' "$current_version" >"$test_dir/state/ws-a/third.version"
printf '%s\n' '[{"id":"project-a","title":"Existing project"},{"id":"project-b","title":"Other project"},{"id":"project-c","title":"Third project"}]' >"$test_dir/projects.json"
printf '3\nyes\n' >"$test_dir/input"
saved_run
notice_lines | grep -qF '! 更新していない導入先が 1 件残ります。'
! grep -qF '止まるワークスペース' "$test_dir/err"
echo 'PASS saved-notice: 同じワークスペースに今のバージョンの導入先があれば、そのワークスペースは止まるワークスペースに入れない'

fresh
second_destination
touch -t 203001010000 "$test_dir/state/ws-a/demo.json"
printf '2\nyes\n' >"$test_dir/input"
saved_run
grep -qF '導入済みのバージョン 記録なし' "$test_dir/err"
notice_lines | grep -qF '    Existing project（Workspace A）  記録なし'
echo 'PASS saved-notice: 今のバージョンの記録があっても答えのファイルのほうが新しい導入先は、記録なしとして残る導入先に入る'

touch -t 203001010001 "$test_dir/state/ws-a/demo.version"
printf '2\nyes\n' >"$test_dir/input"
saved_run
no_notice
echo 'PASS saved-notice: 記録のほうが新しければ、同じ導入先は残る導入先に入らない'

fresh
second_destination
rm "$test_dir/state/ws-a/demo.version"
base_input yes
run
no_notice
echo 'PASS saved-notice: 引数なしの実行では、残る導入先の注意を出さない'
