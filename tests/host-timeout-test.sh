#!/usr/bin/env bash
# 古い Codex と、プロジェクトごとの許可ファイルを確認する。
set -euo pipefail
source "$(dirname "$0")/host-timeout-fixture.sh"

echo old >"$test_dir/codex-strict"
set_mode running
agent_env
run
grep -qF '警告: この Codex は --strict-config を受け付けないため、設定を検証できませんでした' "$test_dir/err"
grep -q '^daemon status' "$test_dir/calls"
echo ok >"$test_dir/codex-strict"
echo 'PASS host: 古い Codex は警告して進む'

# ID を受け取る関数を、実際の bash と zsh の起動ファイルで確認する。
cat >"$test_dir/project.sh" <<'RUN'
#!/bin/bash
set -euo pipefail
root=$1
source "${DRAW_UI:-$root/lib/ui.sh}"
source "$root/lib/host.sh"
die() { echo "$*" >&2; exit 1; }
shift
prepare_project_host "$@"
RUN
/bin/bash "$test_dir/project.sh" "$root" project-a example/one
/bin/bash "$test_dir/project.sh" "$root" project-b example/two
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/one ]]
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-b") == example/two ]]
for id in project-a project-b; do
 shell_dir="$TEMPLATE_AGENT_HOME/template/shell/$id"
 ! grep -q '{{' "$shell_dir/.zshenv"
 cmp "$shell_dir/.zshenv" "$shell_dir/env.sh"
 BASH_ENV="$shell_dir/env.sh" /bin/bash -c 'test "$SQUAD_KIT_ALLOWED_REPOS" = "$1"' -- "$TEMPLATE_AGENT_HOME/allowed-repos.d/$id"
 ZDOTDIR="$shell_dir" /bin/zsh -c 'test "$SQUAD_KIT_ALLOWED_REPOS" = "$1"' -- "$TEMPLATE_AGENT_HOME/allowed-repos.d/$id"
done
cmp "$TEMPLATE_AGENT_HOME/allowed-repos" "$test_dir/original/allowed-repos"
cp "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a" "$test_dir/previous-project"
/bin/bash "$test_dir/project.sh" "$root" project-b example/updated
cmp "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a" "$test_dir/previous-project"
if /bin/bash "$test_dir/project.sh" "$root" '../bad' example/no >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
echo 'PASS host: プロジェクトごとの許可ファイルが、引用符や空白のある保存先でも bash・zsh の子へ届く'

/bin/bash "$test_dir/project.sh" "$root" project-a example/one EXAMPLE/TWO example/one
printf 'example/one\nexample/two\n' >"$test_dir/selected"
cmp "$test_dir/selected" "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
[[ $(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777)[2:])' "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == 600 ]]
before_inode=$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a")
/bin/bash "$test_dir/project.sh" "$root" project-a example/one example/two
[[ $(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == "$before_inode" ]]
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-b") == example/updated ]]
cmp "$TEMPLATE_AGENT_HOME/allowed-repos" "$test_dir/original/allowed-repos"
echo 'PASS host: 選んだ全件を一行ずつ小文字で重複なく許し、同じ選択の再実行と別プロジェクト・共有ファイルを保つ'

# 起動ファイルと共有のガードは本体を使い、送信先の gh だけを PATH で差し替える。
cp "$root/tests/guard-backend.sh" "$test_dir/bin/gh"
chmod +x "$test_dir/bin/gh"
export HOST_GH_CALLS="$test_dir/gh-calls" PATH="$TEMPLATE_AGENT_HOME/bin:$PATH"
unset GH_HOST
: >"$HOST_GH_CALLS"
mkdir "$test_dir/repository"
git -C "$test_dir/repository" init -q
shell_dir="$TEMPLATE_AGENT_HOME/template/shell/project-a"
probe() (
 cd "$test_dir/repository"
 ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" "$1" -c "$2" -- "$3" "$4" >"$test_dir/out" 2>"$test_dir/err"
)
for shell in /bin/bash /bin/zsh; do
 for repo in example/one example/two; do
  probe "$shell" 'gh pr comment 1 --repo "$1" --body probe' "$repo" ''
  probe "$shell" '"$1" origin "$2" </dev/null' "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" "https://github.com/$repo"
 done
 before=$(wc -l <"$HOST_GH_CALLS")
 if probe "$shell" 'gh pr comment 1 --repo "$1" --body probe' example/updated ''; then exit 1; fi
 [[ $(wc -l <"$HOST_GH_CALLS") == "$before" ]]
 if probe "$shell" '"$1" origin "$2" </dev/null' "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" https://github.com/example/updated; then exit 1; fi
done
[[ $(wc -l <"$HOST_GH_CALLS" | tr -d ' ') == 4 ]]
echo 'PASS host: bash・zsh の起動ファイルから両方の選択が gh と pre-push まで届き、別プロジェクトは送信前に拒否する'

/bin/bash "$test_dir/project.sh" "$root" project-a example/one >"$test_dir/out" 2>"$test_dir/err"
grep -qx '許すリポジトリから外しました: example/two' "$test_dir/err"
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/one ]]
for shell in /bin/bash /bin/zsh; do
 probe "$shell" 'gh pr comment 1 --repo "$1" --body probe' example/one ''
 before=$(wc -l <"$HOST_GH_CALLS")
 if probe "$shell" 'gh pr comment 1 --repo "$1" --body probe' example/two ''; then exit 1; fi
 [[ $(wc -l <"$HOST_GH_CALLS") == "$before" ]]
 if probe "$shell" '"$1" origin "$2" </dev/null' "$TEMPLATE_AGENT_HOME/git-hooks/pre-push" https://github.com/example/two; then exit 1; fi
done
/bin/bash "$test_dir/project.sh" "$root" project-a example/one >"$test_dir/out" 2>"$test_dir/err"
! grep -q '許すリポジトリから外しました' "$test_dir/err"
cmp "$TEMPLATE_AGENT_HOME/allowed-repos" "$test_dir/original/allowed-repos"
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-b") == example/updated ]]
echo 'PASS host: 外した全件を許可から消して表示し、既存の起動ファイルのまま次の gh・push で拒否する'

for invalid in '' 'bad/repo/path' $'example/two\nexample/three'; do
 if /bin/bash "$test_dir/project.sh" "$root" project-a example/one "$invalid" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 [[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/one ]]
done
if /bin/bash "$test_dir/project.sh" "$root" project-new >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
[[ ! -e $TEMPLATE_AGENT_HOME/allowed-repos.d/project-new ]]
echo 'PASS host: 空の選択や後ろの不正な値で前の許可を壊さず、空の許可ファイルも作らない'

# プロジェクト作成の置き先（許可ファイルと起動ファイル）も、書く前に確認して、1 件でも置けなければ何も書かずに止まる。
stage_dir="$TEMPLATE_AGENT_HOME/template/shell/project-stage"
stage_allowed="$TEMPLATE_AGENT_HOME/allowed-repos.d/project-stage"
stage_stop() {
 local pattern=$1
 if /bin/bash "$test_dir/project.sh" "$root" project-stage example/one >"$test_dir/out" 2>"$test_dir/err"; then echo "止まらなかった: $pattern" >&2; exit 1; fi
 grep -qF "$pattern" "$test_dir/err" || { echo "メッセージが違う: $pattern" >&2; cat "$test_dir/err" >&2; exit 1; }
 grep -qF '何も書き換えていません' "$test_dir/err"
 [[ -d $stage_allowed && ! -L $stage_allowed ]] || [[ ! -e $stage_allowed && ! -L $stage_allowed ]]
 [[ -z $(ls -A "$stage_allowed" 2>/dev/null) ]]
}
mkdir -p "$stage_dir"
printf '# multica-squad-kit-managed\n' >"$test_dir/stage-managed"
ln -s "$test_dir/stage-managed" "$stage_dir/.zshenv"
stage_stop 'シンボリックリンクは、リンク先にマークがあっても使いません'
rm "$stage_dir/.zshenv"
printf '# 人の設定\n' >"$stage_dir/.zshenv"
stage_stop 'マークのない既存の起動ファイルがあります'
rm "$stage_dir/.zshenv"
chmod 555 "$stage_dir"
stage_stop '置き場がないか、書けません'
chmod 755 "$stage_dir"
mkdir "$stage_allowed"
stage_stop '通常のファイルではありません'
rmdir "$stage_allowed"
/bin/bash "$test_dir/project.sh" "$root" project-stage example/one >"$test_dir/out" 2>"$test_dir/err"
[[ $(cat "$stage_allowed") == example/one ]]
rm -rf "$stage_dir" "$stage_allowed"
echo 'PASS host: プロジェクト作成の置き先（許可ファイルのリンク・起動ファイルのリンク・書けない置き場）で、許可を書かずに止まり、直して流し直せば通る'

# 本物の gh が PATH の先でも、起動時と Claude の順の両方を確認する。
export TEST_GUARD_CALLS="$test_dir/guard-calls"
: >"$TEST_GUARD_CALLS"
PATH="$test_dir/bin:$TEMPLATE_AGENT_HOME/bin:$PATH" /bin/bash "$test_dir/project.sh" "$root" project-a example/one example/two >"$test_dir/out" 2>"$test_dir/err"
[[ $(grep -c '^許可の確認:' "$test_dir/err") == 2 ]]
[[ $(wc -l <"$TEST_GUARD_CALLS" | tr -d ' ') == 4 ]]
for repo in one two; do
 [[ $(grep -c "repos/example/$repo/git/refs" "$TEST_GUARD_CALLS") == 2 ]]
done
echo 'PASS host: 本物の gh が先でも起動時と Claude の順で確認し、許可の通信は各リポジトリ・シェルにつき 1 回に保つ'

for target in allowed-repos.d/project-a template/shell/project-a/.zshenv template/shell/project-a/env.sh; do
 cp "$TEMPLATE_AGENT_HOME/$target" "$test_dir/before-${target##*/}"
done
assert_previous_project() {
 for target in allowed-repos.d/project-a template/shell/project-a/.zshenv template/shell/project-a/env.sh; do
  cmp "$test_dir/before-${target##*/}" "$TEMPLATE_AGENT_HOME/$target"
 done
 [[ ! -e $TEMPLATE_AGENT_HOME/allowed-repos.d/project-new && ! -e $TEMPLATE_AGENT_HOME/template/shell/project-new ]]
 [[ ! -s $TEST_GUARD_CALLS ]]
 grep -q '従来の許可とシェル起動ファイルを保って停止' "$test_dir/err"
}
mkdir -p "$test_dir/package/lib" "$test_dir/package/common"
cp "$root/lib/host.sh" "$root/lib/ui.sh" "$root/lib/terminal.sh" "$root/lib/clock.sh" "$test_dir/package/lib/"
cp -R "$root/common/shell" "$test_dir/package/common/"
# .zshenv は起動時に直せても、env.sh がコマンド直前に戻さなければ止める。
head -n 2 "$root/common/shell/env.sh" >"$test_dir/package/common/shell/env.sh"
for id in project-a project-new; do
 : >"$TEST_GUARD_CALLS"
 if PATH="$test_dir/bin:$TEMPLATE_AGENT_HOME/bin:$PATH" /bin/bash "$test_dir/project.sh" "$test_dir/package" "$id" example/changed >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 grep -q 'Claude の実行の順で gh がガードを選びません' "$test_dir/err"
 grep -q 'ひな形の env.sh' "$test_dir/err"
 assert_previous_project
done
echo 'PASS host: env.sh が PATH を戻さなければ Claude の順で通信前に止まり、既存の許可・起動ファイルを保ち新規にも書かない'

# ガード以外に gh がない PATH でも、ほかのホストの本物を探しに行かない。
mkdir "$test_dir/no-gh-bin"
for tool in tr cat grep; do ln -s "$(command -v "$tool")" "$test_dir/no-gh-bin/$tool"; done
for id in project-a project-new; do
 : >"$TEST_GUARD_CALLS"
 if PATH="$TEMPLATE_AGENT_HOME/bin:$test_dir/no-gh-bin" /bin/bash "$test_dir/project.sh" "$root" "$id" example/changed >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 grep -q '本物の gh がガードの外の PATH に見つかりません' "$test_dir/err"
 assert_previous_project
done
echo 'PASS host: ガードの外に gh がなければ理由を出し、従来の許可・起動ファイルを保って止まる'
