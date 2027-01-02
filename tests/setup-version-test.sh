#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
version_test_root=$root
export TEST_SETUP_VERSION_CACHE="$test_dir/confirmation-cache" TEST_SETUP_VERSION_STUB="$test_dir/bin/multica"
mkdir -p "$TEST_SETUP_VERSION_CACHE"
printf '\n' >>"$test_dir/package/lib/questions.sh"
cat "$root/tests/setup-version-cache.sh" >>"$test_dir/package/lib/questions.sh"
manifest
base_input yes
gh_args='api repos/drecom/multica-squad-kit/releases/latest --jq .tag_name'
running=$(cat "$test_dir/package/VERSION")
record=$TEMPLATE_AGENT_HOME/template/version
fresh() { rm -rf "$test_dir/state" "$test_dir/host-home" "$test_dir/gh-calls"; : >"$test_dir/gh-calls"; }
seed() { mkdir -p "$(dirname "$record")"; printf '%s\n' "$1" >"$record"; }
calls() { wc -l <"$test_dir/gh-calls" | tr -d ' '; }
export TEST_GH_CALLS="$test_dir/gh-calls"

root=$test_dir/package
source "$root/lib/ui.sh"
source "$root/lib/version.sh"
newer() { version_newer "$1" "$2"; }
newer v1.10.0 v1.9.0
newer v2.0.0 v1.99.99
newer v1.2.10 v1.2.9
newer v1.3.0 v1.2.99
! newer v1.8.0 v1.8.0
! newer v1.9.0 v1.10.0
! newer v1.2.9 v1.2.10
version_valid v1.8.0
for bad in '' latest v1.8 1.8.0 v1.8.0-rc1 v1.8.0.1 'v1.8.0 ' vx.y.z; do ! version_valid "$bad"; done
echo 'PASS version-notice: バージョンは X・Y・Z を数として順に比べ、vX.Y.Z の形だけを受ける'

fresh
run
[[ $(calls) == 1 ]]
[[ $(cat "$test_dir/gh-calls") == "$gh_args" ]]
! grep -q '警告' "$test_dir/err"
! grep -q '更新します' "$test_dir/out" "$test_dir/err"
[[ $(cat "$record") == "$running" ]]
echo 'PASS version-notice: 記録がなく最新と同じなら何も出さず、終わったあとに記録を書く'

fresh
seed v0.9.0
run
grep -qF "導入済みのバージョンは v0.9.0 です。この実行で最新のバージョン $running に更新します。" "$test_dir/out"
! grep -q '警告' "$test_dir/err"
[[ $(cat "$record") == "$running" ]]
echo 'PASS version-notice: 最新が導入済みより新しく今実行しているものと同じなら、更新することをマークなしで出す'

IFS=. read -r run_major run_minor run_patch <<<"${running#v}"
for latest in "v$((run_major + 1)).0.0" "v$run_major.$((run_minor + 1)).0" "v$run_major.$run_minor.$((run_patch + 1))" "v$run_major.$((run_minor + 10)).0"; do
	fresh
	seed v0.9.0
	TEST_LATEST_TAG=$latest run
	grep -qF "警告: 新しいバージョン $latest があります。" "$test_dir/err"
	grep -qF 'README の更新の手順' "$test_dir/err"
	! grep -q '更新します' "$test_dir/out" "$test_dir/err"
	grep -qF '✔ 共通のラベルとスキル' "$test_dir/err"
	[[ $(cat "$record") == "$running" ]]
done
echo 'PASS version-notice: 最新が今実行しているものより新しければ警告で更新の手順を示し、実行するのは続ける'

fresh
TEST_LATEST_TAG=v9.0.0 run
grep -qF '警告: 新しいバージョン v9.0.0 があります。' "$test_dir/err"
for latest in "$running" v0.1.0; do
	fresh
	TEST_LATEST_TAG=$latest run
	! grep -q '警告' "$test_dir/err"
	! grep -q '更新します' "$test_dir/out" "$test_dir/err"
done
echo 'PASS version-notice: 記録がないときは、今実行しているバージョンを導入済みとみなす'

for installed_latest in "$running $running" "$running v0.1.0" "v9.0.0 v9.0.0" "v9.0.0 $running"; do
	set -- $installed_latest
	fresh
	seed "$1"
	TEST_LATEST_TAG=$2 run
	! grep -q '警告' "$test_dir/err"
	! grep -q '更新します' "$test_dir/out" "$test_dir/err"
done
echo 'PASS version-notice: 最新が導入済みと同じか古いときは何も出さない'

fresh
TEST_LATEST_FAIL=yes run
grep -qF '警告: 最新のバージョンを確認できませんでした。導入は続けます。' "$test_dir/err"
grep -qF '✔ 共通のラベルとスキル' "$test_dir/err"
[[ $(cat "$record") == "$running" ]]
for bad in '' latest v1.9 1.9.0 v1.9.0-rc1 v1.9.0.1 'not a tag'; do
	fresh
	TEST_LATEST_TAG=$bad run
	grep -qF '警告: 最新のバージョンを確認できませんでした。導入は続けます。' "$test_dir/err"
	grep -qF '✔ 共通のラベルとスキル' "$test_dir/err"
	! grep -q '新しいバージョン' "$test_dir/err"
done
echo 'PASS version-notice: 読めない・形の誤りの最新は警告にし、導入は続ける'

fresh
TEST_LATEST_FAIL=yes run
warn_line=$(grep -n '最新のバージョンを確認できませんでした' "$test_dir/err" | head -n 1 | cut -d: -f1)
ask_line=$(grep -n 'プロジェクト' "$test_dir/err" | head -n 1 | cut -d: -f1)
[[ -n $warn_line && -n $ask_line && $warn_line -lt $ask_line ]]
fresh
TEST_LOGIN=no deny
[[ $(calls) == 0 ]]
[[ ! -e $record ]]
echo 'PASS version-notice: 知らせはログインの確認のあと、質問の前に出て、ログイン前は読まない'

fresh
seed v0.9.0
TEST_SAVE_FAIL=yes deny
[[ $(calls) == 1 ]]
[[ $(cat "$record") == v0.9.0 ]]
fresh
TEST_SAVE_FAIL=yes deny
[[ ! -e $record ]]
fresh
printf '1\nOther project\nnext\n1\nmembera\n0\n1\n\nno\n' >"$test_dir/input"
deny
[[ ! -e $record ]]
base_input yes
echo 'PASS version-notice: 保存の失敗やキャンセルで止まったときは記録を書かず、前の記録を残す'

fresh
mkdir -p "$test_dir/host-home"
: >"$test_dir/host-home/template"
LC_ALL=en_US.UTF-8 run
grep -qF '導入済みのバージョンを記録できませんでした' "$test_dir/err"
grep -qF '/template/version。セットアップ自体は終わっています。' "$test_dir/err"
grep -qF TEST-project-prepared "$test_dir/out"
[[ -f $test_dir/host-home/template && ! -e $record ]]
echo 'PASS version-notice: 記録を書けなくても警告にとどめ、終わったセットアップは失敗にしない'

fresh
seed 'garbage'
TEST_LATEST_TAG=v9.0.0 run
grep -qF '警告: 新しいバージョン v9.0.0 があります。' "$test_dir/err"
[[ $(cat "$record") == "$running" ]]
echo 'PASS version-notice: 壊れた記録は記録がないときと同じに扱い、終わったあとに書き直す'

target_record=$test_dir/state/ws-a/demo.version
fresh
run
[[ $(cat "$target_record") == "$running" && $(cat "$record") == "$running" ]]
[[ -f $target_record && ! -L $target_record && -O $target_record && -f $test_dir/state/ws-a/demo.json ]]
[[ -z $(find "$test_dir/state/ws-a" -name '*.tmp.*' -print) ]]
echo 'PASS version-record: 終わったセットアップは導入先の記録とホストの記録に、実行したバージョンを書く'

fresh
mkdir -p "$test_dir/state/ws-a"
printf '%s\n' v0.9.0 >"$target_record"
TEST_SAVE_FAIL=yes deny
[[ $(cat "$target_record") == v0.9.0 ]]
fresh
TEST_SAVE_FAIL=yes deny
[[ ! -e $target_record ]]
fresh
printf '1\nOther project\nnext\n1\nmembera\n0\n1\n\nno\n' >"$test_dir/input"
deny
[[ ! -e $target_record ]]
base_input yes
echo 'PASS version-record: 保存の失敗やキャンセルで止まったときは導入先の記録を書かず、前の記録を残す'

fresh
mkdir -p "$test_dir/state/ws-a"
mkdir "$target_record"
run
grep -qF '導入先のバージョンを記録できませんでした' "$test_dir/err"
grep -qF '/demo.version。セットアップ自体は終わっています。' "$test_dir/err"
grep -qF TEST-project-prepared "$test_dir/out"
[[ $(cat "$record") == "$running" ]]
echo 'PASS version-record: 導入先の記録を書けなくても警告にとどめ、終わったセットアップは失敗にしない'

reader_dir=$test_dir/reader
mkdir -p "$reader_dir"
answers=$reader_dir/demo.json
reader_record=$reader_dir/demo.version
: >"$answers"
printf '%s\n' v1.2.3 >"$reader_record"
touch -t 202001010000 "$answers"
[[ $(target_installed_version "$answers") == v1.2.3 ]]
touch -t 202001010000 "$reader_record"
[[ $(target_installed_version "$answers") == v1.2.3 ]]
touch -t 202101010000 "$answers"
! target_installed_version "$answers"
touch -t 202001010000 "$answers"
rm "$reader_record"
! target_installed_version "$answers"
printf '%s\n' v1.2.3 >"$reader_dir/real"
ln -s "$reader_dir/real" "$reader_record"
touch -t 202101010000 "$reader_dir/real"
! target_installed_version "$answers"
rm "$reader_record" "$reader_dir/real"
for bad in '' garbage v1.2 'v1.2.3 ' v1.2.3-rc1; do
	printf '%s\n' "$bad" >"$reader_record"
	touch -t 202101010000 "$reader_record"
	! target_installed_version "$answers"
done
printf '%s\n%s\n' v1.2.3 v1.2.4 >"$reader_record"
! target_installed_version "$answers"
printf '%s' v1.2.3 >"$reader_record"
! target_installed_version "$answers"
rm "$reader_record"
mkdir "$reader_record"
! target_installed_version "$answers"
echo 'PASS version-record: 導入先の記録は、通常のファイルで形が正しく回答より新しくないときだけ読み、それ以外は記録なしにする'

python3 -I - "$(cd "$(dirname "$0")/.." && pwd)" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
files = [root / "setup.sh", root / "install.sh"]
files += sorted((root / "lib").glob("*.sh")) + sorted((root / "scripts").glob("*.sh")) + sorted((root / "vm").glob("*.sh"))
pattern = re.compile(r"\$[A-Za-z_][A-Za-z0-9_]*[^\x00-\x7f]")
bad = []
for f in files:
    if not f.is_file():
        continue
    for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
        if not line.lstrip().startswith("#") and pattern.search(line):
            bad.append(f"{f.relative_to(root)}:{n}")
if bad:
    sys.exit("変数の直後に日本語の文字が続いています（${変数} で区切る）: " + ", ".join(bad))
PY
echo 'PASS version-notice: 変数の直後に日本語の文字が続く形が、配るスクリプトに残っていない'
/bin/bash "$version_test_root/tests/setup-version-cache-check.sh" "$test_dir" "$version_test_root"
