#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest
: >"$test_dir/input"
printf '%s\n' 'エラー: 対応する OS は macOS と Linux です。この OS は対象外です。何も変更していません。' >"$test_dir/expected-err"
for os in MINGW64_NT-10.0 MSYS_NT-10.0 CYGWIN_NT-10.0 FreeBSD; do
 status=0
 TEST_OS="$os" TEST_GH_CALLS="$test_dir/gh-calls" run || status=$?
 [[ $status == 1 ]]
 cmp "$test_dir/expected-err" "$test_dir/err"
 no_state
 [[ ! -e $TEST_CALLS && ! -e $test_dir/gh-calls ]]
done
echo 'PASS setup: 対象外の OS は理由を 1 行で出し、CLI の呼び出しと保存の前に止まる'
mv "$test_dir/package/MANIFEST" "$test_dir/saved-manifest"
deny
cp "$test_dir/saved-manifest" "$test_dir/package/MANIFEST"
printf damaged >>"$test_dir/package/file with spaces"
deny
printf payload >"$test_dir/package/file with spaces"
mv "$test_dir/package/lib/check.sh" "$test_dir/check.sh"
deny
mv "$test_dir/check.sh" "$test_dir/package/lib/check.sh"
printf extra >"$test_dir/package/extra"
deny
rm "$test_dir/package/extra"
no_state
[[ ! -e $TEST_CALLS ]]
echo 'PASS setup: MANIFEST の欠落・改変・ファイル不足・余分なファイルは CLI より前に止まる'
mkdir "$test_dir/restricted"
for tool in bash cat dirname uname find sort shasum awk; do ln -s "$(command -v "$tool")" "$test_dir/restricted/$tool"; done
ln -sf "$test_dir/bin/uname" "$test_dir/restricted/uname"
TEST_OS=Darwin PATH="$test_dir/restricted" deny
grep -q 'brew install multica-ai/tap/multica' "$test_dir/err"
grep -q 'brew install jq' "$test_dir/err"
grep -q 'brew install gh' "$test_dir/err"
grep -q 'brew install python' "$test_dir/err"
no_state
TEST_OS=Linux PATH="$test_dir/restricted" deny
grep -q 'sudo apt-get install' "$test_dir/err"
grep -q 'CLI_INSTALL.md' "$test_dir/err"
no_state
[[ ! -e $TEST_CALLS ]]
echo 'PASS setup: macOS と Linux の道具の不足は入れ方を表示し、何も保存しない'
mkdir "$test_dir/old-python"
printf '#!/bin/bash\nexit 1\n' >"$test_dir/old-python/python3"
chmod +x "$test_dir/old-python/python3"
PATH="$test_dir/old-python:$PATH" deny
grep -q 'Python 3.11' "$test_dir/err"
no_state
[[ ! -e $TEST_CALLS ]]
echo 'PASS setup: tomllib を使えない Python では設定の保存・登録前に止まり、入れ方を案内する'
 printf '1\n' >"$test_dir/input-skill-only"
run_skill_only() { /bin/bash "$test_dir/package/setup.sh" "$@" <"$test_dir/input-skill-only" >"$test_dir/out" 2>"$test_dir/err"; }
for bad_args in '--skill-only --extension ext' '--extension ext --skill-only' '--skill-only --skill-only' '--skill-only=yes'; do
 # shellcheck disable=SC2086
 if run_skill_only $bad_args; then exit 1; fi
 grep -qF '使い方: bash setup.sh' "$test_dir/err"
done
[[ ! -e $TEST_CALLS ]]
run_skill_only --skill-only
grep -qF '✔ ワークスペース' "$test_dir/err"
grep -qF '✔ 共通スキルのバージョン' "$test_dir/err"
grep -qF 'セットアップを再実行' "$test_dir/err"
if grep -qF '拡張のディレクトリ' "$test_dir/err"; then exit 1; fi
if grep -q 'TEST-cleanup-called' "$test_dir/out"; then exit 1; fi
no_state
[[ ! -e $TEMPLATE_AGENT_HOME ]]
[[ $(cut -d'|' -f3 "$TEST_CALLS" | sort -u | tr '\n' ';') == 'auth status;config show;workspace list --output json;' ]]
rm -f "$TEST_CALLS"
if TEST_LOGIN=no run_skill_only --skill-only; then exit 1; fi
grep -q 'login' "$test_dir/err"
no_state
echo 'PASS setup: --skill-only は拡張と一緒に使えず、ワークスペースの選択のあとにバージョンのスキルを置くだけで、答え・ホスト・プロジェクトに書かない'
TEST_LOGIN=no deny
grep -q 'login' "$test_dir/err"
no_state
base_input no
deny
grep -q '中止しました' "$test_dir/err"
no_state
base_input yes
run
saved="$test_dir/state/ws-a/demo.json"
jq -e '.workspace_id=="ws-a" and .project_id=="project-a" and .repositories[0].repository=="example/two" and .repositories[0].url=="git@github.com:example/two.git" and .member_ids==["member-a","member-b"] and .excluded_roles==[] and has("dependabot_webhook")==false' "$saved" >/dev/null
[[ $(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777)[2:])' "$saved") == 600 ]]
grep -q 'TEST-project-prepared' "$test_dir/out"
[[ $(grep -n 'TEST-' "$test_dir/out" | tail -n 1 | cut -d: -f2-) == "TEST-cleanup-called $(cat "$test_dir/package/VERSION")" ]]
grep -qF '✔ ホストを準備' "$test_dir/err"
grep -qF '✔ 共通のラベルとスキル' "$test_dir/err"
! grep -qF -e '答えを保存しました。' -e 'ホストを準備しています。' -e 'プロジェクトの設定を始めます' "$test_dir/err"
! grep -qF "$test_dir/state" "$test_dir/err"
! grep -qF '保存先:' "$test_dir/err"
grep -q 'https://example.test|ws-a|project list' "$TEST_CALLS"
echo 'PASS setup: 確認後だけ答えを保存し、選んだ ws・repo と人間の user_id、ランタイムのロールを使う'
cp "$saved" "$test_dir/previous"
printf '1\n\n\n\n\n\n\n\nyes\n' >"$test_dir/input"
run
cmp "$saved" "$test_dir/previous"
echo 'PASS setup: ワークスペースだけは番号で選び、残りは保存した既定と最後の確認で同じ答えに収まる'
for previous_excluded in '["designer"]' '["claude-implementer","claude-fixer"]' '"unknown"'; do
 jq --argjson excluded "$previous_excluded" '.excluded_roles=$excluded' "$test_dir/previous" >"$saved"
 run
 jq -e '.excluded_roles==[]' "$saved" >/dev/null
 cmp <(jq -S 'del(.excluded_roles)' "$saved") <(jq -S 'del(.excluded_roles)' "$test_dir/previous")
 grep -qF '+ demo-designer-membera' "$test_dir/err"
 grep -qF '+ demo-claude-implementer-membera' "$test_dir/err"
 [[ $(grep -c '前の答えにはこの項目がありません' "$test_dir/err") == 0 ]]
done
cp "$test_dir/previous" "$saved"
echo 'PASS setup: 外すロールを保存した前の答えを、値によらず読み飛ばして全部のロールを登録し、空の一覧に直して保存する'
jq -e 'has("dependabot_webhook")==false' "$saved" >/dev/null
for previous_webhook in false true '"yes"' 1 null; do
 jq --argjson value "$previous_webhook" '.dependabot_webhook=$value' "$test_dir/previous" >"$saved"
 printf '1\n\n\n\n\n\n\n\nyes\n' >"$test_dir/input"
 run
 cmp "$saved" "$test_dir/previous"
done
jq 'del(.dependabot_webhook)' "$test_dir/previous" >"$saved"
run
cmp "$saved" "$test_dir/previous"
echo 'PASS setup: dependabot_webhook を含む前の答えも、値によらず読み込めて、保存し直した答えにキーを残さない'
printf '2\nNew project\nother\n1\nmemberb\n0\n1\n\nyes\n' >"$test_dir/input"
run
jq -e '.workspace_id=="ws-b" and .project_id=="" and .project_name=="New project" and .member_ids==[] and .excluded_roles==[]' "$test_dir/state/ws-b/other.json" >/dev/null
cmp "$saved" "$test_dir/previous"
echo 'PASS setup: 新しいプロジェクトは未作成のまま答えを分け、別のワークスペースの保存を変えない'
printf '1\nOther project\nnext\n1\nmembera\n0\n1\n\nno\n' >"$test_dir/input"
deny
[[ ! -e $test_dir/state/ws-a/next.json ]]
cmp "$saved" "$test_dir/previous"
echo 'PASS setup: キャンセルでは既存の答えを上書きせず、新しい保存も作らない'
base_input yes
TEST_FAIL=repo deny
grep -q 'リポジトリ を取得できません' "$test_dir/err"
TEST_FAIL=members deny
grep -q 'メンバー を取得できません' "$test_dir/err"
TEST_FAIL=project deny
grep -q 'プロジェクト を取得できません' "$test_dir/err"
TEST_MALFORMED=yes deny
TEST_NO_REPO=yes deny
grep -q 'GitHub 連携とリポジトリの紐付け' "$test_dir/err"
cmp "$saved" "$test_dir/previous"
echo 'PASS setup: CLI の失敗・不正 JSON・未連携では止め、前の答えを保つ'
printf '1\n1\ndemo\n1\nmembera\n99\n1\n1\n\nyes\n' >"$test_dir/input"
run
jq -e '.member_ids==["member-a"] and .excluded_roles==[]' "$saved" >/dev/null
echo 'PASS setup: 一覧にない人間の選択は聞き直す'
cp "$saved" "$test_dir/updated"
base_input yes
TEST_SAVE_FAIL=yes deny
grep -q '保存できませんでした' "$test_dir/err"
cmp "$saved" "$test_dir/updated"
[[ -z $(find "$test_dir/state" -name '.answers.*' -print) ]]
echo 'PASS setup: 保存の失敗を返し、前の答えと一時ファイルの片付けを確認する'
printf '1\nSecond project\nsecond\n1\nmembera\n0\n1\n\nyes\n' >"$test_dir/input"
run
jq -e '.project_name=="Second project"' "$test_dir/state/ws-a/second.json" >/dev/null
cmp "$saved" "$test_dir/updated"
echo 'PASS setup: 同じワークスペースでも別プロジェクトの答えを分ける'
printf 'https://new.example.test\n1\n1\nfresh\n1\nmembera\n0\n1\n\nyes\n' >"$test_dir/input"
TEST_SERVER='(not set)' run
jq -e '.server_url=="https://new.example.test"' "$test_dir/state/ws-a/fresh.json" >/dev/null
echo 'PASS setup: 未設定のサーバーだけ質問し、CLI の設定や既定の ws は変更しない'
printf '2\n1\nenv\n1\nmembera\n0\n1\n\nyes\n' >"$test_dir/input"
MULTICA_SERVER_URL=https://env.example.test MULTICA_WORKSPACE_ID=ws-b run
jq -e '.workspace_id=="ws-b" and .server_url=="https://env.example.test"' "$test_dir/state/ws-b/env.json" >/dev/null
echo 'PASS setup: CLI の環境のサーバーを使い、ws は環境に既定があっても番号で選ぶ'
printf 'https://saved.example.test\n2\n1\ndemo\n1\nmembera\n0\n1\n\nyes\n' >"$test_dir/input"
TEMPLATE_STATE_ROOT="$test_dir/defaults" TEST_SERVER='(not set)' run
cp "$test_dir/defaults/ws-b/demo.json" "$test_dir/default-previous"
printf 'https://saved.example.test\n2\n\n\n\n\n\n\n\nyes\n' >"$test_dir/input"
TEMPLATE_STATE_ROOT="$test_dir/defaults" TEST_SERVER='(not set)' run
cmp "$test_dir/defaults/ws-b/demo.json" "$test_dir/default-previous"
echo 'PASS setup: 保存済みでも ws と未設定の URL は毎回入力し、ほかの答えの既定を使う'
if bash "$test_dir/package/setup.sh" --project ignored >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -q '質問に答えて' "$test_dir/err"
echo 'PASS setup: 引数での値の指定は受け付けない'

unset TEST_REPOS_FILE
baseline_kernel=6.8.0-generic
for kernel in "$baseline_kernel" 4.4.0-19041-Microsoft 6.6.87.2-microsoft-standard-W''SL2; do
 export TEST_OS=Linux TEST_KERNEL="$kernel" TEMPLATE_STATE_ROOT="$test_dir/linux-$kernel"
 saved="$TEMPLATE_STATE_ROOT/ws-a/demo.json"
 base_input yes
 run
 if [[ $kernel != "$baseline_kernel" ]]; then
  cmp "$test_dir/linux-$baseline_kernel/ws-a/demo.json" "$saved"
 fi
 cp "$saved" "$test_dir/linux-before"
 run
 cmp "$saved" "$test_dir/linux-before"
done
echo 'PASS setup: Linux はカーネルの名前によらず導入・再実行で同じ保存値になる'
