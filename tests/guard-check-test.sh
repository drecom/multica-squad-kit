#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/guard-check-test.XXXXXX")
# 標準エラーを err に向けたまま止まっても、trap が err 自身へ書き足し続けないよう、元の標準エラーを控えて出す。
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
export TEMPLATE_AGENT_HOME="$test_dir/agent's home" TEST_GUARD_CALLS="$test_dir/calls"
mkdir -p "$test_dir/bin" "$TEMPLATE_AGENT_HOME/bin" "$TEMPLATE_AGENT_HOME/git-hooks" "$TEMPLATE_AGENT_HOME/allowed-repos.d" "$TEMPLATE_AGENT_HOME/template/shell/project-a"
mkdir -p "$test_dir/package/common"
cp -R "$root/common/shell" "$test_dir/package/common/"
cp "$root/tests/guard-backend.sh" "$test_dir/bin/gh"
chmod +x "$test_dir/bin/gh"
export PATH="$test_dir/bin:$PATH"
unset GH_HOST GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
# 人の gh の置き場と、役が使う空の置き場。人の置き場は、本物の gh が認証を読む場所の代わりである。
export GH_CONFIG_DIR="$test_dir/human-gh"
mkdir -p "$GH_CONFIG_DIR" "$TEMPLATE_AGENT_HOME/guard/gh-empty"
sed '/^# multica-squad-kit-managed$/d' "$root/common/guard/gh" >"$test_dir/shared-gh"
sed '/^# multica-squad-kit-managed$/d' "$root/common/guard/pre-push" >"$test_dir/shared-push"
reset_guards() {
 cp "$test_dir/shared-gh" "$TEMPLATE_AGENT_HOME/bin/gh"
 cp "$test_dir/shared-push" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
 cp "$root/common/guard/multica" "$TEMPLATE_AGENT_HOME/bin/multica"
 chmod +x "$TEMPLATE_AGENT_HOME/bin/gh" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" "$TEMPLATE_AGENT_HOME/bin/multica"
 : >"$TEST_GUARD_CALLS"
}
# 管理マークのある、前のバージョンの起動ファイル。更新では、ひな形の内容に置き換わる。
old_shell_file() {
 local file=$1 label=$2 content escaped_bin=${TEMPLATE_AGENT_HOME//\'/\'\\\'\'}/bin
 content=$(cat "$root/common/shell/$file")
 content=${content//"{{AGENT_BIN_DIR}}"/"$escaped_bin"}
 content=${content//"{{ALLOWED_REPOS_FILE}}"/"$test_dir/old-allowed"}
 printf '# %s\n%s\n' "$label" "$content"
}
write_old_shell() {
 old_shell_file .zshenv 'old shell' >"$TEMPLATE_AGENT_HOME/template/shell/project-a/.zshenv"
 old_shell_file env.sh 'old bash' >"$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh"
}
printf 'example/old\n' >"$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
write_old_shell
printf 'example/neighbor\n' >"$TEMPLATE_AGENT_HOME/allowed-repos"
cat >"$test_dir/driver" <<'DRIVER'
set -euo pipefail
source_root=$1
root=$2
die() { echo "$*" >&2; exit 1; }
source "$source_root/lib/ui.sh"
source "$source_root/lib/host.sh"
prepare_project_host project-a example/one example/two example/third
DRIVER
run() { /bin/bash "$test_dir/driver" "$root" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; }
deny() {
 cp "$TEMPLATE_AGENT_HOME/allowed-repos" "$test_dir/shared-before"
 if run; then echo 'unexpected success'; exit 1; fi
 [[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/old ]]
 [[ $(cat "$TEMPLATE_AGENT_HOME/template/shell/project-a/.zshenv") == "$(old_shell_file .zshenv 'old shell')" ]]
 [[ $(cat "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh") == "$(old_shell_file env.sh 'old bash')" ]]
 cmp "$test_dir/shared-before" "$TEMPLATE_AGENT_HOME/allowed-repos"
 [[ -z $(find "$test_dir/package/tmp" -maxdepth 1 -name 'guard-check.*' -print) ]]
 grep -q '従来の許可とシェル起動ファイルを保って停止' "$test_dir/err"
}
reset_guards
for status in 401 403 404 500 empty bad-json 201; do
 TEST_GUARD_RESPONSE=$status deny
 grep -Eq '入力検証まで届きませんでした|想定外に成功' "$test_dir/err"
 grep -q '確認' "$test_dir/err"
done
echo 'PASS guard-check: 認証・権限・不明な応答・接続失敗・想定外の成功では止まり、従来の許可と起動ファイルを保つ'

reset_guards
sed 's|^ALLOWED_FILE=.*|ALLOWED_FILE=$TEMPLATE_AGENT_HOME/allowed-repos|' "$test_dir/shared-gh" >"$TEMPLATE_AGENT_HOME/bin/gh"
deny
[[ ! -s $TEST_GUARD_CALLS ]]
grep -q 'SQUAD_KIT_ALLOWED_REPOS' "$test_dir/err"
echo 'PASS guard-check: 共有の固定許可だけを読む古いガードは、起動ファイルを用意しただけで成功とせず拒否を検出する'

# 共有許可に選択全件があっても、空のプロジェクト許可で拒否しなければならない。
printf 'example/one\nexample/two\nexample/third\nexample/neighbor\n' >"$TEMPLATE_AGENT_HOME/allowed-repos"
for fixed in gh push both; do
 reset_guards
 if [[ $fixed == gh || $fixed == both ]]; then
  sed 's|^ALLOWED_FILE=.*|ALLOWED_FILE=$TEMPLATE_AGENT_HOME/allowed-repos|' "$test_dir/shared-gh" >"$TEMPLATE_AGENT_HOME/bin/gh"
 fi
 if [[ $fixed == push || $fixed == both ]]; then
  sed 's|^ALLOWED_FILE=.*|ALLOWED_FILE=$TEMPLATE_AGENT_HOME/allowed-repos|' "$test_dir/shared-push" >"$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
 fi
 cp "$TEMPLATE_AGENT_HOME/bin/gh" "$test_dir/expected-gh"
 cp "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" "$test_dir/expected-push"
 deny
 cmp "$test_dir/expected-gh" "$TEMPLATE_AGENT_HOME/bin/gh"
 cmp "$test_dir/expected-push" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
 grep -q '空の許可' "$test_dir/err"
 grep -q 'SQUAD_KIT_ALLOWED_REPOS' "$test_dir/err"
 grep -q '管理者' "$test_dir/err"
 echo "PASS guard-check: $fixed が共有の全選択と選択外の許可を固定で読んでも、空の許可で検出し従来の設定を保つ"
done
printf 'example/neighbor\n' >"$TEMPLATE_AGENT_HOME/allowed-repos"

# 先の二つだけでは成功にしない。三つ目を拒否する既存 gh を使う。
reset_guards
cp "$test_dir/shared-gh" "$TEMPLATE_AGENT_HOME/bin/previous-gh"
chmod +x "$TEMPLATE_AGENT_HOME/bin/previous-gh"
{
 printf '#!/bin/bash\nif [[ " $* " == *" repos/example/third/git/refs "* ]]; then echo "existing gh denied third" >&2; exit 72; fi\n'
 printf 'exec %q "$@"\n' "$TEMPLATE_AGENT_HOME/bin/previous-gh"
} >"$TEMPLATE_AGENT_HOME/bin/gh"
cp "$TEMPLATE_AGENT_HOME/bin/gh" "$test_dir/expected-gh"
deny
cmp "$test_dir/expected-gh" "$TEMPLATE_AGENT_HOME/bin/gh"
grep -q 'existing gh denied third' "$test_dir/err"
grep -q 'example/third' "$test_dir/err"
grep -q 'SQUAD_KIT_ALLOWED_REPOS' "$test_dir/err"
[[ $(wc -l <"$TEST_GUARD_CALLS" | tr -d ' ') == 4 ]]
echo 'PASS guard-check: マークのない既存 gh が三つ目を拒否すると、その理由と直し方を出して全選択の反映前に止まる'

reset_guards
cp "$test_dir/shared-push" "$TEMPLATE_AGENT_HOME/git-hooks/previous-push"
chmod +x "$TEMPLATE_AGENT_HOME/git-hooks/previous-push"
{
 printf '#!/bin/bash\nif [[ $2 == https://github.com/example/third.git ]]; then echo "existing push denied third" >&2; exit 73; fi\n'
 printf 'exec %q "$@"\n' "$TEMPLATE_AGENT_HOME/git-hooks/previous-push"
} >"$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
cp "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" "$test_dir/expected-push"
deny
cmp "$test_dir/expected-push" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
grep -q 'existing push denied third' "$test_dir/err"
grep -q 'pre-push が選択先を拒否' "$test_dir/err"
grep -q 'SQUAD_KIT_ALLOWED_REPOS' "$test_dir/err"
[[ $(wc -l <"$TEST_GUARD_CALLS" | tr -d ' ') == 5 ]]
echo 'PASS guard-check: マークのない既存 pre-push が後ろの選択を拒否しても、既存ファイルを変えず対処を案内する'

# 前の頭で拒否するマークのないガード。前の頭は、bash 3.2 の printf が展開する 16 進のエスケープで、UTF-8 のバイト列として書く。
previous_gh_head=$(printf 'gh \xe3\x81\xae\xe9\x96\xa2\xe6\x89\x80:')
previous_push_head=$(printf 'git push \xe3\x81\xae\xe9\x96\xa2\xe6\x89\x80:')
reset_guards
sed "s|gh のガード:|$previous_gh_head|" "$test_dir/shared-gh" >"$TEMPLATE_AGENT_HOME/bin/gh"
cp "$TEMPLATE_AGENT_HOME/bin/gh" "$test_dir/expected-gh"
deny
cmp "$test_dir/expected-gh" "$TEMPLATE_AGENT_HOME/bin/gh"
grep -q '拒否の文が「gh のガード:」で始まりません。前のバージョンのガードか、マークのないガードです' "$test_dir/err"
grep -q "^$previous_gh_head" "$test_dir/err"
grep -q '既存のガードの確認' "$test_dir/err"
! grep -q '拒否したと確認できません' "$test_dir/err"
echo 'PASS guard-check: 前の頭で拒否するマークのない gh は、頭が違う文と拒否の文を出し、既存のガードの確認を案内して止まる'

reset_guards
sed "s|git push のガード:|$previous_push_head|" "$test_dir/shared-push" >"$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
cp "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" "$test_dir/expected-push"
deny
cmp "$test_dir/expected-push" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
grep -q '拒否の文が「git push のガード:」で始まりません。前のバージョンのガードか、マークのないガードです' "$test_dir/err"
grep -q "^$previous_push_head" "$test_dir/err"
grep -q '既存のガードの確認' "$test_dir/err"
! grep -q 'のガードによる拒否を確認できません' "$test_dir/err"
echo 'PASS guard-check: 前の頭で拒否するマークのない pre-push は、頭が違う文と拒否の文を出し、既存のガードの確認を案内して止まる'

# 標準エラーが空の拒否は頭が違うとは言えないので、今の文のまま止まる。
reset_guards
cp "$test_dir/shared-gh" "$TEMPLATE_AGENT_HOME/bin/previous-gh"
chmod +x "$TEMPLATE_AGENT_HOME/bin/previous-gh"
printf '#!/bin/bash\nexec %q "$@" 2>/dev/null\n' "$TEMPLATE_AGENT_HOME/bin/previous-gh" >"$TEMPLATE_AGENT_HOME/bin/gh"
deny
grep -q '空の許可で選択先を拒否したと確認できません' "$test_dir/err"
! grep -q '始まりません' "$test_dir/err"
echo 'PASS guard-check: 標準エラーが空の拒否は頭が違う文にせず、今の文のまま止まる'

reset_guards
run
[[ $(grep -c '^許可の確認:' "$test_dir/err") == 3 ]]
[[ $(wc -l <"$TEST_GUARD_CALLS" | tr -d ' ') == 6 ]]
for repo in one two third; do
 [[ $(grep -c "repos/example/$repo/git/refs" "$TEST_GUARD_CALLS") == 2 ]]
done
cmp "$test_dir/shared-gh" "$TEMPLATE_AGENT_HOME/bin/gh"
cmp "$test_dir/shared-push" "$TEMPLATE_AGENT_HOME/git-hooks/pre-push"
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos") == example/neighbor ]]
printf 'example/one\nexample/two\nexample/third\n' >"$test_dir/expected-allowed"
cmp "$test_dir/expected-allowed" "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
echo 'PASS guard-check: マークのない実際のガードを bash・zsh と起動ファイルから通し、全三リポジトリの確認後に許可を反映する'
TEST_GUARD_RESPONSE=409 run
[[ $(grep -c '^許可の確認:' "$test_dir/err") == 3 ]]
echo 'PASS guard-check: 空リポジトリなどの GitHub の409応答もガード通過として確認し、参照を作らない'

# gh 2.104.0 以降の help の形（--include[=true|false]）でも、ガードを通して確認が最後まで進む。
reset_guards
TEST_GUARD_BOOL_FORM=brackets run
[[ $(grep -c '^許可の確認:' "$test_dir/err") == 3 ]]
[[ $(wc -l <"$TEST_GUARD_CALLS" | tr -d ' ') == 6 ]]
echo 'PASS guard-check: bool のフラグが --name[=true|false] の形でも、ガードを通して許可の確認が最後まで進む'

# PATH を直さない古い起動ファイルでは、絶対パスのガードだけを確認して成功にしない。
for file in .zshenv env.sh; do
 head -n 2 "$root/common/shell/$file" >"$test_dir/package/common/shell/$file"
done
printf 'example/old\n' >"$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
write_old_shell
reset_guards
deny
grep -q '通常の gh がガードを選びません' "$test_dir/err"
[[ ! -s $TEST_GUARD_CALLS ]]
echo 'PASS guard-check: 通常の gh が本物を先に選ぶと、通信せず既存の許可と起動ファイルを保って止まる'

# 役の gh の認証の分離を確認できないときは、通信もファイルの反映もせずに止まり、直し方を出す。
cp "$root/common/shell/.zshenv" "$root/common/shell/env.sh" "$test_dir/package/common/shell/"
# 成功した実行が書き換えた許可と起動ファイルを、従来の内容へ戻す。
restore_old() {
 printf 'example/old\n' >"$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
 write_old_shell
}
restore_old
reset_guards
mv "$TEMPLATE_AGENT_HOME/bin/multica" "$test_dir/multica-saved"
deny
grep -q '通常の multica がガードを選びません' "$test_dir/err"
[[ ! -s $TEST_GUARD_CALLS ]]
mv "$test_dir/multica-saved" "$TEMPLATE_AGENT_HOME/bin/multica"
echo 'PASS guard-check: 役のシェルで multica が配置先のガードに解決しない場合は、許可を反映する前に止まる'

# 名前がガードに解決していても、変数を替えない起動ファイルでは止まる。
for file in .zshenv env.sh; do
 reset_guards
 sed '/^[[:space:]]*export MULTICA_CLI_PATH=/d' "$root/common/shell/$file" >"$test_dir/package/common/shell/$file"
 deny
 if [[ $file == .zshenv ]]; then
  grep -q '^MULTICA_CLI_PATH が投稿ガードに替わらない' "$test_dir/err"
 else
  grep -q '^Claude の実行の順で MULTICA_CLI_PATH が投稿ガードに替わらない' "$test_dir/err"
 fi
 [[ ! -s $TEST_GUARD_CALLS ]]
 cp "$root/common/shell/$file" "$test_dir/package/common/shell/$file"
done
echo 'PASS guard-check: 名前だけが投稿ガードに解決すると、既存の許可とシェル起動ファイルを保って止まる'

run
restore_old
echo 'PASS guard-check: 分離の確認がそろっていれば、続けて通る'

# マークのない起動ファイル、シンボリックリンク、ディレクトリは、使わずに、役の登録の前で止まる。
# 起動順で動かして確認することはしない（3 つの起動順は tests/multica-guard-test.sh が見る）。
kept_dir=$TEMPLATE_AGENT_HOME/template/shell/project-a
stop_case() {
 local label=$1 file=$2 shape=$3 other before_other
 other=env.sh
 [[ $file == env.sh ]] && other=.zshenv
 reset_guards
 restore_old
 rm -rf "$kept_dir/$file"
 case $shape in
 unmarked) printf '# 人の設定\nexport HUMAN_SETTING=1\n' >"$kept_dir/$file" ;;
 marked-symlink) old_shell_file "$file" 'link target' >"$test_dir/link-target"; ln -s "$test_dir/link-target" "$kept_dir/$file" ;;
 dangling-symlink) ln -s "$test_dir/no-such-target" "$kept_dir/$file" ;;
 directory) mkdir "$kept_dir/$file" ;;
 esac
 before_other=$(cat "$kept_dir/$other")
 cp "$TEMPLATE_AGENT_HOME/allowed-repos" "$test_dir/shared-before"
 : >"$TEST_GUARD_CALLS"
 if run; then echo "FAIL ${label}: 止まるはずの起動ファイルで通った" >&2; exit 1; fi
 grep -qF "マークのない既存の起動ファイルがあります: $kept_dir/$file" "$test_dir/err" || { echo "FAIL ${label}: 止まる文がない" >&2; cat "$test_dir/err" >&2; exit 1; }
 grep -q '何も書き換えていません' "$test_dir/err"
 grep -q '別の名前に移してから流し直してください' "$test_dir/err"
 ! grep -q '実際の起動順' "$test_dir/err"
 # 役の登録の前（ガードの確認の通信より前）で止まり、2 つのファイルと許可を変えない。
 [[ ! -s $TEST_GUARD_CALLS ]]
 [[ $(cat "$kept_dir/$other") == "$before_other" ]]
 [[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/old ]]
 cmp "$test_dir/shared-before" "$TEMPLATE_AGENT_HOME/allowed-repos"
 case $shape in
 unmarked) [[ $(cat "$kept_dir/$file") == $'# 人の設定\nexport HUMAN_SETTING=1' ]] ;;
 marked-symlink) [[ -L $kept_dir/$file && $(readlink "$kept_dir/$file") == "$test_dir/link-target" ]] ;;
 dangling-symlink) [[ -L $kept_dir/$file && ! -e $kept_dir/$file ]] ;;
 directory) [[ -d $kept_dir/$file && ! -L $kept_dir/$file ]] ;;
 esac
 rm -rf "$kept_dir/$file"
 restore_old
}
for file in .zshenv env.sh; do
 for shape in unmarked marked-symlink dangling-symlink directory; do
  stop_case "$file $shape" "$file" "$shape"
 done
done
echo 'PASS guard-check: マークのない起動ファイル、シンボリックリンク、ディレクトリは、役の登録の前で止まり、2 つのファイルと許可を変えず、移して流し直す案内を出す'

# 管理マークのある前のバージョンの内容は、ひな形に置き換わり、確認を通る。
reset_guards
restore_old
run
for file in .zshenv env.sh; do
 grep -qx '# multica-squad-kit-managed' "$kept_dir/$file"
 ! grep -q '^# old' "$kept_dir/$file"
done
restore_old
echo 'PASS guard-check: 管理マークのある前のバージョンの起動ファイルは、ひな形の内容に置き換わり、確認を通る'

# 確認のコマンドが 0 で終わっても、最後の行を出さなければ止まる。
# 子プロセスの確認は、export しない起動ファイルを止めることで見る。
reset_guards
restore_old
# 確認のコマンドの最後の行を出さない形の host.sh で流す（確認のコマンドは、その行がなくても 0 で終わる）。
mkdir -p "$test_dir/no-last-line/lib"
cp "$root"/lib/*.sh "$test_dir/no-last-line/lib/"
sed 's|^echo "\$guard_check_done"$|: # last line removed|' "$root/lib/host.sh" >"$test_dir/no-last-line/lib/host.sh"
! cmp -s "$root/lib/host.sh" "$test_dir/no-last-line/lib/host.sh"
if /bin/bash "$test_dir/driver" "$test_dir/no-last-line" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; then echo 'FAIL: 最後の行を出さない確認が通った' >&2; exit 1; fi
grep -q '最後の行を出さずに終わりました' "$test_dir/err"
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/old ]]
[[ $(cat "$kept_dir/.zshenv") == "$(old_shell_file .zshenv 'old shell')" ]]
[[ $(cat "$kept_dir/env.sh") == "$(old_shell_file env.sh 'old bash')" ]]
echo 'PASS guard-check: 確認のコマンドが最後の行を出さずに終わると、0 で終わっていても止まり、従来の許可と起動ファイルを保つ'

# 子プロセスにも、元の CLI の保存先が渡ることを見る。export を外した起動ファイルでは止まる。
# （MULTICA_CLI_PATH はデーモンが export 済みで渡すので、保存先の変数で見る。）
for file in .zshenv env.sh; do
 reset_guards
 restore_old
 sed 's/^\([[:space:]]*\)export SQUAD_KIT_MULTICA_CLI=/\1SQUAD_KIT_MULTICA_CLI=/' "$root/common/shell/$file" >"$test_dir/package/common/shell/$file"
 deny
 grep -q '元の CLI が残りません' "$test_dir/err"
 cp "$root/common/shell/$file" "$test_dir/package/common/shell/$file"
done
echo 'PASS guard-check: 子プロセスに投稿ガードと元の CLI が渡らない起動ファイルのひな形では止まる'

for token in GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; do
 reset_guards
 export "$token=secret-test-value"
 deny
 unset "$token"
 grep -q "セットアップを流した端末に ${token} があります" "$test_dir/err"
 grep -q '新しい端末でセットアップを流し直してください' "$test_dir/err"
 ! grep -q 'secret-test-value' "$test_dir/err" "$test_dir/out"
 [[ ! -s $TEST_GUARD_CALLS ]]
done
reset_guards
export GH_TOKEN=secret-a GITHUB_TOKEN=secret-b
deny
unset GH_TOKEN GITHUB_TOKEN
grep -q 'セットアップを流した端末に GH_TOKEN、GITHUB_TOKEN があります' "$test_dir/err"
# 空の値は、gh も設定ありとして扱わない。
reset_guards
GH_TOKEN= run
restore_old
echo 'PASS guard-check: トークンの変数があると、名前（値は出さない）と直し方を出し、通信せず従来の設定を保って止まる'

reset_guards
printf 'token\n' >"$TEMPLATE_AGENT_HOME/guard/gh-empty/hosts.yml"
touch "$TEMPLATE_AGENT_HOME/guard/gh-empty/.hidden"
deny
rm -f "$TEMPLATE_AGENT_HOME/guard/gh-empty/hosts.yml" "$TEMPLATE_AGENT_HOME/guard/gh-empty/.hidden"
grep -q '空の gh の置き場にファイルがあります' "$test_dir/err"
grep -q 'hosts.yml' "$test_dir/err"
grep -q '.hidden' "$test_dir/err"
grep -q '中のファイルを消してから、セットアップを流し直してください' "$test_dir/err"
[[ ! -s $TEST_GUARD_CALLS ]]
reset_guards
rmdir "$TEMPLATE_AGENT_HOME/guard/gh-empty"
deny
mkdir "$TEMPLATE_AGENT_HOME/guard/gh-empty"
grep -q '空の gh の置き場がありません' "$test_dir/err"
echo 'PASS guard-check: 空の置き場にファイルがあるか、置き場がないと、直し方を出して止まる'

# 置き場の外の認証（キーチェーンなど）が残っていて、空の置き場でも gh が認証済みなら止まる。
reset_guards
TEST_GH_AUTH=yes TEST_GH_AUTH_CALLS="$test_dir/auth-calls" deny
grep -q '空の gh の置き場でも、本物の gh' "$test_dir/err"
grep -q 'gh auth status の表示から認証の置き場' "$test_dir/err"
grep -q 'Logged in (test)' "$test_dir/err"
# 確認は、役と同じ空の置き場を指して行う。
[[ $(cat "$test_dir/auth-calls") == "$TEMPLATE_AGENT_HOME/guard/gh-empty" ]]
[[ ! -s $TEST_GUARD_CALLS ]]
echo 'PASS guard-check: 空の置き場でも本物の gh が認証済みなら、認証の置き場を探す案内を出して止まる'

# gh auth status が実行できない（終了コード 126）か異常終了なら、未認証と確認できないので止まる。
for code in 126 2; do
	reset_guards
	TEST_GH_AUTH_EXIT=$code deny
	grep -q '未認証かを確認できませんでした' "$test_dir/err"
	grep -q "gh auth status の終了コード: $code" "$test_dir/err"
	grep -q '確認した gh: ' "$test_dir/err"
	if grep -q '端末で' "$test_dir/err"; then
		echo '端末で gh auth status を流す案内が残っている' >&2
		exit 1
	fi
	grep -q '何も変更していません' "$test_dir/err"
	[[ ! -s $TEST_GUARD_CALLS ]]
done
echo 'PASS guard-check: gh auth status が 126 などで異常終了したときは、未認証と同じに扱わず、確認できないと案内して止まる'

# 人の gh の置き場が見つからなければ、gh auth login を案内して止まる。
reset_guards
saved_config=$GH_CONFIG_DIR
export GH_CONFIG_DIR="$test_dir/no-human-gh"
deny
export GH_CONFIG_DIR=$saved_config
grep -q '人の gh の置き場が見つかりません' "$test_dir/err"
grep -q 'gh auth login' "$test_dir/err"
echo 'PASS guard-check: 人の gh の置き場がなければ、gh auth login を案内して止まる'

# 再確認の時点で、マークのない起動ファイルが現れても、最初の書き込みの前に止まり、何も書き換わらない。
cp "$root/common/shell/.zshenv" "$root/common/shell/env.sh" "$test_dir/package/common/shell/"
cat >"$test_dir/driver-recheck" <<'DRIVER'
set -euo pipefail
source_root=$1
root=$2
die() { echo "$*" >&2; exit 1; }
source "$source_root/lib/ui.sh"
source "$source_root/lib/host.sh"
project_host_recheck=yes
project_repositories_recheck() { printf '# appeared\n' >"$project_shell_dir/$APPEAR_FILE"; }
prepare_project_host project-a example/one example/two example/third
DRIVER
for appear in .zshenv env.sh; do
 reset_guards
 shell_dir=$TEMPLATE_AGENT_HOME/template/shell/project-a
 rm -f "$shell_dir/.zshenv" "$shell_dir/env.sh"
 printf 'example/old\n' >"$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
 if APPEAR_FILE=$appear /bin/bash "$test_dir/driver-recheck" "$root" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; then echo 'unexpected success'; exit 1; fi
 grep -qF "マークのない既存の起動ファイルがあります: $shell_dir/$appear" "$test_dir/err"
 [[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/old ]]
 [[ $(cat "$shell_dir/$appear") == '# appeared' ]]
 for other in .zshenv env.sh; do
  [[ $other == "$appear" ]] || [[ ! -e $shell_dir/$other ]]
 done
done
echo 'PASS guard-check: 再確認の時点でマークのない起動ファイルが現れると、最初の書き込みの前に止まり、許可も起動ファイルも書き換わらない'

# 書き込みの途中（許可のファイルを書いた直後）で管理外のファイルが現れても、上書きせずに止まり、適用済みの許可と戻し方を示す。
cat >"$test_dir/driver-midwrite" <<'DRIVER'
set -euo pipefail
source_root=$1
root=$2
die() { echo "$*" >&2; exit 1; }
source "$source_root/lib/ui.sh"
source "$source_root/lib/host.sh"
eval "orig_$(declare -f host_write)"
host_write() {
	local dst=$1
	orig_host_write "$@"
	[[ $dst != "$allowed_repos_file" ]] || printf '# appeared\n' >"$project_shell_dir/$APPEAR_FILE"
}
prepare_project_host project-a example/one example/two example/third
DRIVER
for appear in .zshenv env.sh; do
 reset_guards
 shell_dir=$TEMPLATE_AGENT_HOME/template/shell/project-a
 rm -f "$shell_dir/.zshenv" "$shell_dir/env.sh"
 printf 'example/old\n' >"$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
 if APPEAR_FILE=$appear /bin/bash "$test_dir/driver-midwrite" "$root" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; then echo 'unexpected success'; exit 1; fi
 [[ $(cat "$shell_dir/$appear") == '# appeared' ]]
 grep -qF 'すでに新しい内容に更新されています' "$test_dir/err"
 grep -qF 'example/old' "$test_dir/err"
 [[ -z $(find "$shell_dir" -name '.host.*' -print) ]]
done
echo 'PASS guard-check: 書き込みの途中で管理外の起動ファイルが現れると、上書きせずに止まり、適用済みの許可と戻し方を示す'
