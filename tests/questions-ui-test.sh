#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
cp "$root/tests/clock-stub.sh" "$test_dir/package/lib/clock.sh"
manifest
export TEMPLATE_STATE_ROOT="$test_dir/ui-state"
happy() { printf '1\nShop\n\n1,2\n\n\n1\n\nno\n' >"$test_dir/input"; }
happy
deny
no_state
for entry in '? ワークスペース  ●○○○○○○○' '? プロジェクト  ●●○○○○○○' '? プロジェクトの区別  ●●●○○○○○' '? リポジトリ  ●●●●○○○○' '? メンバーの区別  ●●●●●○○○' '? スクワッドに入れる人間  ●●●●●●○○' '? 使うランタイム  ●●●●●●●○' '? 改善のループ  ●●●●●●●●'; do grep -qxF "$entry" "$test_dir/err"; done
for entry in '✔ ワークスペース          Workspace A' '✔ プロジェクト            Shop  新しく作る' '✔ プロジェクトの区別      shop' '✔ リポジトリ              example/one  example/two' '✔ メンバーの区別          owner' '✔ スクワッドに入れる人間  Member A' '✔ 使うランタイム          Claude Code  Codex'; do grep -qxF "$entry" "$test_dir/err"; done
[[ $(grep -c '^? ' "$test_dir/err") == 10 ]]
[[ $(grep -c '^✔ ' "$test_dir/err") == 8 ]]
[[ $(grep -c '^› ' "$test_dir/err") == 10 ]]
! grep -qE '^質問 \(|^例:|^既定値:|^入力 |入力 \[' "$test_dir/err"
[[ -s $test_dir/err ]]
! grep -aqE $'\033\\[[0-9]*(A|J)' "$test_dir/err"
awk '/^\? / {print "?"} /^› / {print "›"} /^✔ / {print "✔"}' "$test_dir/err" | tr -d '\n' >"$test_dir/question-order"
[[ $(cat "$test_dir/question-order") == "?›$(printf '?›✔%.0s' 1 2 3 4 5 6 7 8)?›" ]]
[[ $(grep -c '^    + shop-.*-owner$' "$test_dir/err") == 24 ]]
! grep -qE '^エージェント:' "$test_dir/err"
! grep -qF '名前の規則:' "$test_dir/err"
grep -qxF '    + SHOP-OWNER' "$test_dir/err"
grep -qxF '    + shop-verify' "$test_dir/err"
[[ $(grep -c '^    + .*shop example/' "$test_dir/err") == 4 ]]
grep -qxF '    + 使用上限の監視 shop-owner' "$test_dir/err"
grep -qxF '    + Dependabot の PR の週次の確認 shop example/two' "$test_dir/err"
grep -qxF '    + Member A' "$test_dir/err"
grep -qF '人の目印とは別です' "$test_dir/err"
grep -qF 'ホストと AI の利用枠' "$test_dir/err"
grep -qF '選んだものだけに push と PR' "$test_dir/err"
grep -qxF '    1  使わない' "$test_dir/err"
grep -qxF '    2  使う（このホストで監視する。プロジェクトで 1 台だけ）' "$test_dir/err"
grep -qxF '    3  使う（監視は別のホスト）' "$test_dir/err"
grep -qF '作るのは改善のタスク、記録の写し、掃除の記録と報告、教訓の候補のタスクです。' "$test_dir/err"
grep -qF 'このホストで監視する場合は、定期実行と週次の掃除を登録します。' "$test_dir/err"
grep -qF '掃除にはトークンを使います' "$test_dir/err"
grep -qF '引数なしでセットアップを再実行し、「使わない」を選びます' "$test_dir/err"
awk '/^\? リポジトリ/ {show=1} /^\? メンバーの区別/ {show=0} show {print}' "$test_dir/err" >"$test_dir/repository-question"
grep -qxF '    1  example/one' "$test_dir/repository-question"
grep -qxF '    2  example/two' "$test_dir/repository-question"
! grep -qE 'https://|git@|\.git' "$test_dir/repository-question"
echo 'PASS display: リポジトリ候補を OWNER/REPO にそろえる'
esc=$'\033'
! grep -qF "$esc" "$test_dir/err"
source "$root/tests/terminal-stub-fixture.sh"
cat >"$test_dir/display.sh" <<'DRIVER'
set -euo pipefail
root=$1
source "${DRAW_UI:-$root/lib/ui.sh}"
source "$root/lib/questions.sh"
die() { ui_error "$*"; exit 1; }
ui_init
question_titles=$question_order
question_number=0
project_key=shop member_key=owner
repositories='[{"repository":"example/one"},{"repository":"example/two"}]'
runtimes='["claude","codex"]'
question_begin 'ワークスペース' 'エージェントのチームを作る置き場です。自分が入っているものから選びます。' '1（一覧の番号）'
question_items='["Workspace A","Workspace B"]'
pick_numbers '' no
question_answer 'Workspace A'
pick_project '[{"id":"project-a","title":"Existing project"}]' '{}'
question_answer "$project_name" '新しく作る'
question_begin 'プロジェクトの区別' 'プロジェクトの短い名前です。' 'shop'
question_prompt shop
question_answer "$answer"
confirmation_show '[{"group":"エージェント","mark":"add","name":"shop-orchestrator-owner","value":""}]'
DRIVER
printf '\nx\n1\nShop\n\n' >"$test_dir/display-input"
pty_setup() { env -u NO_COLOR "$@" bash "$root/tests/draw-terminal.sh" err "$test_dir/pty-out" "$test_dir/pty-err" --ui "$draw_root/lib/ui.sh" --stdin "$test_dir/display-input" -- /bin/bash "$test_dir/display.sh" "$root"; }
pty_setup TERM=xterm-256color
grep -qF "$esc[1;38;5;32m? ワークスペース$esc[0m  $esc[38;5;32m●$esc[0m$esc[38;5;244m○$esc[0m" "$test_dir/pty-err"
grep -qF "$esc[38;5;32m●$esc[0m$esc[38;5;32m●$esc[0m$esc[38;5;244m○$esc[0m" "$test_dir/pty-err"
grep -qF "$esc[38;5;244m  エージェントのチームを作る置き場です。自分が入っているものから選びます。$esc[0m" "$test_dir/pty-err"
grep -qF "$esc[38;5;244m  1（一覧の番号）$esc[0m" "$test_dir/pty-err"
grep -qF "    $esc[1;38;5;98m1$esc[0m  Workspace A" "$test_dir/pty-err"
grep -qF "$esc[38;5;32m›$esc[0m $esc[38;5;244mshop$esc[0m " "$test_dir/pty-err"
grep -qF "$esc[1;38;5;196m✖$esc[0m 1つ以上の番号を、表示された候補から半角数字で選んでください。空のままでは進めません。" "$test_dir/pty-err"
! grep -qF 'エラー: 1つ以上の番号を' "$test_dir/pty-err"
grep -qF "$esc[38;5;28m✔$esc[0m ワークスペース          Workspace A" "$test_dir/pty-err"
grep -qF "Shop  $esc[38;5;244m新しく作る$esc[0m" "$test_dir/pty-err"
pty_setup TERM=xterm-256color NO_COLOR=
! grep -qF "$esc" "$test_dir/pty-err"
grep -qF '✖ 1つ以上の番号を' "$test_dir/pty-err"
pty_setup TERM=dumb
! grep -qF "$esc" "$test_dir/pty-err"
grep -qE '^\? ワークスペース  ●' "$test_dir/pty-err"
grep -qE '^› ' "$test_dir/pty-err"
grep -qE '^✖ ' "$test_dir/pty-err"
echo 'PASS color: 質問の画面は端末のとき種類ごとの色が付き、ファイル・NO_COLOR・dumb では制御文字がなく、タイトル・入力・エラーはマークで分かる'
echo 'PASS questions: 8問の見出し・説明・例・既定と、名前と記号で示した予定を表示し、キャンセルで保存しない'

export TEST_PROJECTS_FILE="$test_dir/projects.json"
echo '[]' >"$TEST_PROJECTS_FILE"
printf '1\n\n123\n新しい店\nshop\n1\n\n\n1\n\nno\n' >"$test_dir/input"
deny; no_state
grep -qF 'まだプロジェクトがありません。新しい名前を入れると作ります' "$test_dir/err"
grep -qF 'プロジェクトの名前が空' "$test_dir/err"
grep -qF '数字だけにせず' "$test_dir/err"
grep -qF '新しい店  新しく作る' "$test_dir/err"
echo 'PASS questions: プロジェクト0件では新しい名前を直接待ち、空と数字だけの名前を同じ質問で直せる'
unset TEST_PROJECTS_FILE

printf '1\nShop\nBad\nx\n1shop\nshop-front\nabcdefghijklm\nshop\n1\nBad\nm\n1owner\nowner-name\nabcdefghijklm\nmember2\n0\n1\n\nno\n' >"$test_dir/input"
deny; no_state
[[ $(grep -c '大文字・ハイフン・記号は使えません' "$test_dir/err") == 10 ]]
grep -qxF '    + SHOP-MEMBER2' "$test_dir/err"
echo 'PASS questions: 両方の区別は英小文字から始まる英小文字と数字の2〜12文字だけを受け付ける'

export TEST_SQUADS_FILE="$test_dir/squads.json"
echo '[{"id":"squad-a","name":"SHOP-OWNER"}]' >"$TEST_SQUADS_FILE"
printf '1\nShop\nshop\n1\nowner\nowner2\n0\n1\n\nno\n' >"$test_dir/input"
TEST_SQUAD_OWNER=someone-else deny; no_state
grep -qF 'ほかの人が作ったスクワッド' "$test_dir/err"
grep -qxF '    + SHOP-OWNER2' "$test_dir/err"
echo 'PASS questions: 他人のスクワッドと同名の目印は、同じ質問で別の値へ直せる'

export TEST_AGENTS_FILE="$test_dir/agents.json" TEST_SKILLS_FILE="$test_dir/skills.json" TEST_AUTOPILOTS_FILE="$test_dir/autopilots.json"
export TEST_RESOURCES_DIR="$test_dir/resources"
mkdir -p "$TEST_RESOURCES_DIR"
echo '[{"resource_type":"github_repo","resource_ref":{"url":"https://github.com/example/one"}}]' >"$TEST_RESOURCES_DIR/project-a.json"
echo '[{"id":"agent-a","name":"shop-designer-owner","owner_id":"member-a"}]' >"$TEST_AGENTS_FILE"
echo '[{"id":"skill-a","name":"shop-verify"}]' >"$TEST_SKILLS_FILE"
echo '{"autopilots":[{"id":"auto-a","title":"Dependabot の PR の週次の確認 shop example/one","project_id":"project-a","assignee_type":"agent","assignee_id":"agent-a"}]}' >"$TEST_AUTOPILOTS_FILE"
printf '1\n1\nshop\n1\nowner\n1\n1\n\nno\n' >"$test_dir/input"
deny; no_state
grep -qxF '    ~ SHOP-OWNER' "$test_dir/err"
grep -qxF '    ~ shop-designer-owner' "$test_dir/err"
grep -qxF '    · example/one' "$test_dir/err"
grep -qxF '    · shop-verify' "$test_dir/err"
grep -qF 'Dependabot の PR の週次の確認 shop example/one' "$test_dir/err"
echo 'PASS questions: 自分のスクワッドは受け付け、名前で調べた新規・更新・既存利用を答えの一覧へ出す'
jq '.autopilots[0].assignee_id="another-person-agent"' "$TEST_AUTOPILOTS_FILE" >"$test_dir/foreign-auto"
mv "$test_dir/foreign-auto" "$TEST_AUTOPILOTS_FILE"
deny; no_state
grep -qF 'Dependabot の PR の週次の確認 shop example/one' "$test_dir/err"
grep -qxF '    ! Dependabot の PR の週次の確認 shop example/one  別の担当' "$test_dir/err"
echo 'PASS display: 名前と記号にしても、別担当の既存設定を保持する注意と対象を隠さない'
printf '[]\n' >"$TEST_AGENTS_FILE"
for template in "$root/common/agents/"*.md; do
 role=$(basename "$template" .md)
 jq --arg role "$role" '.+[{id:("existing-"+$role),name:("shop-"+$role+"-owner"),owner_id:"member-a"}]' "$TEST_AGENTS_FILE" >"$test_dir/next-agents"
 mv "$test_dir/next-agents" "$TEST_AGENTS_FILE"
done
cat >"$TEST_AUTOPILOTS_FILE" <<'AUTOS'
{"autopilots":[
 {"id":"auto-security","title":"週 1 回の依存ライブラリの脆弱性チェック shop example/one","project_id":"project-a","assignee_type":"agent","assignee_id":"existing-security-reviewer"},
 {"id":"auto-dependabot","title":"Dependabot の PR の週次の確認 shop example/one","project_id":"project-a","assignee_type":"agent","assignee_id":"existing-dependabot-merger"},
 {"id":"auto-usage","title":"使用上限の監視 shop-owner","project_id":"project-a","assignee_type":"agent","assignee_id":"existing-usage-monitor"}
]}
AUTOS
deny; no_state
[[ $(grep -c '^    ~ shop-.*-owner$' "$test_dir/err") == 24 ]]
[[ $(grep -c '^    ~ .*shop' "$test_dir/err") == 26 ]]
! grep -qF '保持する既存の設定:' "$test_dir/err"
echo 'PASS display: 全件が既存のときも正しく集計し、作り直す予定と表示しない'
cp "$TEST_AUTOPILOTS_FILE" "$test_dir/all-existing-autos"
former=$(jq -rn '"\u4f7f\u7528\u4e0a\u9650\u306e\u898b\u5f35\u308a shop-owner"')
jq --arg former "$former" '.autopilots|=map(if .id=="auto-usage" then .title=$former else . end)' "$test_dir/all-existing-autos" >"$TEST_AUTOPILOTS_FILE"
deny; no_state
grep -qxF '    ~ 使用上限の監視 shop-owner  前の名前のものの名前を変えて直す' "$test_dir/err"
[[ $(grep -c '^    ~ .*shop' "$test_dir/err") == 26 ]]
! grep -qF '新しく作る' "$test_dir/err"
! grep -q '^    + 使用上限の監視' "$test_dir/err"
echo 'PASS display: 管理する前の名前のオートパイロットは、名前を変えて直す予定として数える'
jq '.autopilots|=map(if .id=="auto-usage" then .assignee_id="another-person-agent" else . end)' "$TEST_AUTOPILOTS_FILE" >"$test_dir/foreign-former"
mv "$test_dir/foreign-former" "$TEST_AUTOPILOTS_FILE"
deny; no_state
grep -q '^    + 使用上限の監視 shop-owner' "$test_dir/err"
! grep -qF '前の名前のものの名前を変えて直す' "$test_dir/err"
echo 'PASS display: 管理しない前の名前のオートパイロットは、新しく作る予定にする'
cp "$test_dir/all-existing-autos" "$TEST_AUTOPILOTS_FILE"
cp "$TEST_AGENTS_FILE" "$test_dir/all-existing-agents"
jq 'map(select(.name|test("-(claude|codex)-planner-")|not)) + [{id:"existing-planner",name:"shop-planner-owner",owner_id:"member-a"}]' "$test_dir/all-existing-agents" >"$TEST_AGENTS_FILE"
rename='  前の名前のものの名前を変えて直す'
for case in '1 claude-planner codex-planner' '2 claude-planner -' '3 codex-planner -'; do
 read -r choice heir added <<<"$case"
 printf '1\n1\nshop\n1\nowner\n1\n%s\n\nno\n' "$choice" >"$test_dir/input"
 deny; no_state
 grep -qxF "    ~ shop-$heir-owner$rename" "$test_dir/err"
 ! grep -qF "+ shop-$heir-owner" "$test_dir/err"
 [[ $added == - ]] || grep -qxF "    + shop-$added-owner" "$test_dir/err"
 [[ $(grep -c '^    + shop-.*-planner-owner$' "$test_dir/err") == $([[ $added == - ]] && echo 0 || echo 1) ]]
done
echo 'PASS display: 改名する planner は、どの構成でも前の名前のものを直す予定にする'
jq 'map(if .id=="existing-planner" then .owner_id="someone-else" else . end)' "$TEST_AGENTS_FILE" >"$test_dir/foreign-planner"
mv "$test_dir/foreign-planner" "$TEST_AGENTS_FILE"
printf '1\n1\nshop\n1\nowner\n1\n1\n\nno\n' >"$test_dir/input"
deny; no_state
grep -qxF '    + shop-claude-planner-owner' "$test_dir/err"
! grep -qF "shop-claude-planner-owner$rename" "$test_dir/err"
echo 'PASS display: ほかの人の前の名前の planner は、直す予定にしない'
jq 'map(select(.name|test("-(claude|codex)-(code|ux|security|performance)-reviewer-")|not)) + [("code","ux","security","performance") as $v | {id:("existing-"+$v),name:("shop-"+$v+"-reviewer-owner"),owner_id:"member-a"}]' "$test_dir/all-existing-agents" >"$TEST_AGENTS_FILE"
for case in '1 codex claude' '2 claude -' '3 codex -'; do
 read -r choice heir added <<<"$case"
 printf '1\n1\nshop\n1\nowner\n1\n%s\n\nno\n' "$choice" >"$test_dir/input"
 deny; no_state
 for viewpoint in code ux security performance; do
  grep -qxF "    ~ shop-$heir-$viewpoint-reviewer-owner$rename" "$test_dir/err"
  ! grep -qF "+ shop-$heir-$viewpoint-reviewer-owner" "$test_dir/err"
  [[ $added == - ]] || grep -qxF "    + shop-$added-$viewpoint-reviewer-owner" "$test_dir/err"
 done
 [[ $(grep -c '^    + shop-.*-reviewer-owner$' "$test_dir/err") == $([[ $added == - ]] && echo 0 || echo 4) ]]
done
echo 'PASS display: 改名するレビューの 4 体は、どの構成でも前の名前のものを直す予定にする'
jq 'map(if (.name|test("^shop-(code|ux|security|performance)-reviewer-owner$")) then .owner_id="someone-else" else . end)' "$TEST_AGENTS_FILE" >"$test_dir/foreign-reviewer"
mv "$test_dir/foreign-reviewer" "$TEST_AGENTS_FILE"
printf '1\n1\nshop\n1\nowner\n1\n1\n\nno\n' >"$test_dir/input"
deny; no_state
grep -qxF '    + shop-codex-code-reviewer-owner' "$test_dir/err"
! grep -qF "shop-codex-code-reviewer-owner$rename" "$test_dir/err"
echo 'PASS display: ほかの人の前の名前のレビューは、直す予定にしない'
cp "$test_dir/all-existing-agents" "$TEST_AGENTS_FILE"
printf '1\n1\nshop\n1\nowner\n1\n1\n\nno\n' >"$test_dir/input"
echo '[{"id":"squad-a","name":"Shop-owner"}]' >"$TEST_SQUADS_FILE"
deny; no_state
grep -qxF '    ~ Shop-owner' "$test_dir/err"
echo 'PASS questions: 大文字・小文字が違っても既存の表記で引き継ぐ予定を表示する'
echo '[{"id":"squad-a","name":"Shop-owner"},{"id":"squad-b","name":"SHOP-OWNER"}]' >"$TEST_SQUADS_FILE"
deny; no_state
grep -qF '大文字小文字の違いだけのスクワッドが複数あります' "$test_dir/err"
echo 'PASS questions: 表記の違いだけの候補が複数なら登録前に止まる'
echo '[{"id":"squad-a","name":"Shop-owner"}]' >"$TEST_SQUADS_FILE"
printf '1\n1\nshop\n1\nowner\nowner2\n0\n1\n\nno\n' >"$test_dir/input"
TEST_SQUAD_OWNER=someone-else deny; no_state
grep -qF 'ほかの人が作ったスクワッド' "$test_dir/err"
echo 'PASS questions: 表記が違っても他人のスクワッドの所有者確認を省かない'
unset TEST_SQUADS_FILE TEST_AGENTS_FILE TEST_SKILLS_FILE TEST_AUTOPILOTS_FILE TEST_RESOURCES_DIR

printf 'http://wrong.example.test\nhttps://offline.example.test\nhttps://okay.example.test\n1\n1\nsecure\n1\nowner\n0\n1\n\nno\n' >"$test_dir/input"
TEST_SERVER='(not set)' TEST_UNREACHABLE_URL=https://offline.example.test deny; no_state
[[ $(grep -c '^? サーバーの URL  ○○○○○○○○$' "$test_dir/err") == 1 ]]
[[ $(grep -c '^✖ ' "$test_dir/err") == 2 ]]
grep -qxF '✔ サーバーの URL          https://okay.example.test' "$test_dir/err"
grep -qF 'https:// で始まるサーバー' "$test_dir/err"
grep -qF 'サーバーに接続できないか' "$test_dir/err"
echo 'PASS questions: サーバー未設定なら URL を含む 9 問を表示し、HTTPS でない入力と応答しない接続先を同じ質問へ戻す'

export TEST_WORKSPACES_FILE="$test_dir/workspaces.json"
echo '[]' >"$TEST_WORKSPACES_FILE"
: >"$test_dir/input"
deny; no_state
grep -qF '? ワークスペース  ●○○○○○○○' "$test_dir/err"
grep -qF '管理者に招待' "$test_dir/err"
echo 'PASS questions: ワークスペース0件は説明と作成・招待の案内を出して保存前に止まる'
unset TEST_WORKSPACES_FILE


happy
TEST_FAIL=agents deny; no_state
grep -qF 'エージェント を取得できませんでした' "$test_dir/err"
echo 'PASS questions: 最終一覧の読み取りに失敗したら、未存在と決めず保存前に止まる'

printf '1\nShop\nshop\n1\nowner\n0\n1\n\nmaybe\nno\n' >"$test_dir/input"
deny; no_state
grep -qF 'yes で続けるか、no で中止' "$test_dir/err"
! grep -qxF '  ロール' "$test_dir/err"
echo 'PASS questions: 最後の確認も不正な入力はやり直し、noなら状態を残さない'


export TEST_PROFILE_FILE="$test_dir/profile.json"
echo '{"id":"member-a","name":"Member A","email":"Mixed.User123456@example.test"}' >"$TEST_PROFILE_FILE"
printf '1\nAB\n\n1\n\n0\n1\n\nno\n' >"$test_dir/input"
deny; no_state
grep -qxF '    + AB-MIXEDUSER123' "$test_dir/err"
echo 'PASS questions: プロジェクト名とメールから有効な既定を作り、2文字と12文字の目印を受け付ける'
unset TEST_PROFILE_FILE


export TEST_WORKSPACES_FILE="$test_dir/single-workspace.json"
echo '[{"id":"ws-a","name":"Only workspace"}]' >"$TEST_WORKSPACES_FILE"
printf '\n' >"$test_dir/input"
: >"$TEST_CALLS"
MULTICA_WORKSPACE_ID=ws-a deny; no_state
[[ $(grep -cF '? ワークスペース  ●○○○○○○○' "$test_dir/err") == 1 ]]
[[ $(grep -c '^› ' "$test_dir/err") == 3 ]]
grep -qF '✖ 1つ以上の番号を' "$test_dir/err"
! grep -qF '? プロジェクト ' "$test_dir/err"
! grep -q 'project list' "$TEST_CALLS"
grep -qxF '› ' "$test_dir/err"
unset TEST_WORKSPACES_FILE
echo 'PASS questions: 候補が一つでもCLIの設定だけでは選ばず、Enter のみでは後続の取得・保存へ進まない'

printf '2\nShop\nshop\n1\nowner\n0\n1\n\nyes\n' >"$test_dir/input"
run
cp "$TEMPLATE_STATE_ROOT/ws-b/shop.json" "$test_dir/saved-before"
mkdir -p "$TEMPLATE_STATE_ROOT/ws-a"
jq '.workspace_id="ws-a" | .workspace_name="Workspace A" | .project_name="Earlier" | .project_key="earlier"' "$test_dir/saved-before" >"$TEMPLATE_STATE_ROOT/ws-a/earlier.json"
touch -t 202001010000 "$TEMPLATE_STATE_ROOT/ws-a/earlier.json"
printf '\n2\n\n\n\n\n\n\n\nno\n' >"$test_dir/input"
MULTICA_WORKSPACE_ID=ws-a deny
cmp "$TEMPLATE_STATE_ROOT/ws-b/shop.json" "$test_dir/saved-before"
grep -qF 'Workspace B' "$test_dir/err"
[[ $(grep -cF '? ワークスペース  ●○○○○○○○' "$test_dir/err") == 1 ]]
grep -qxF '✔ ワークスペース          Workspace B' "$test_dir/err"
echo 'PASS questions: 前回の答えとCLIの既定があっても Enter では進まず、番号で選んだ ws の保存値を使う'
