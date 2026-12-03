#!/usr/bin/env bash
# host_install が、一時ファイルへ書いてから mv -f で置き換えることを確認する。開いている古いファイルは変わらず、権限は cp で上書きしたときと同じである。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/host-install.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
# 失敗させるコマンドごとに、PATH の先頭に置く失敗するスタブを作る。
for name in cp chmod mv; do
	mkdir -p "$test_dir/stubs-$name"
	printf '#!/bin/bash\nexit 1\n' >"$test_dir/stubs-$name/$name"
	chmod 755 "$test_dir/stubs-$name/$name"
done

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
inode_of() { stat -c %i "$1" 2>/dev/null || stat -f %i "$1"; }
# 第 1 引数の umask で host_install を流す。残りの引数は host_install の引数（原本・置き場・実行するか）である。
install() {
	local mask=$1
	shift
	bash -c 'umask "$1"; die() { echo "$*" >&2; exit 1; }; source "$2"; shift 2; host_install "$@"' -- "$mask" "$root/lib/host.sh" "$@"
}
no_temporary() { [[ -z $(find "$1" -name '.host.*') ]]; }

src=$test_dir/src
printf 'new version\n' >"$src"
chmod 644 "$src"

# 1・2: 置き換える前に開いていたファイルの中身は変わらず、置き換えたファイルは原本と同じになる。
dst=$test_dir/replace/file
mkdir "$test_dir/replace"
printf 'old version that is longer than the new one\n' >"$dst"
old_inode=$(inode_of "$dst")
exec 3<"$dst"
install 022 "$src" "$dst" no
[[ $(cat <&3) == 'old version that is longer than the new one' ]]
exec 3<&-
cmp "$src" "$dst"
[[ $(inode_of "$dst") != "$old_inode" ]]
no_temporary "$test_dir/replace"
echo 'PASS host-install: 置き換えのあと、開いていた古いファイルは変わらず、置き換えたファイルは原本と同じになる'

# 3: すでにあるファイルの権限は、置き換える前と同じになる。実行するファイルは、実行権限のある権限も保つ。
dst=$test_dir/replace/keep
printf 'old\n' >"$dst"
chmod 640 "$dst"
install 022 "$src" "$dst" no
cmp "$src" "$dst"
[[ $(mode_of "$dst") == 640 ]]
dst=$test_dir/replace/keep-exec
printf 'old\n' >"$dst"
chmod 700 "$dst"
install 022 "$src" "$dst" yes
cmp "$src" "$dst"
[[ $(mode_of "$dst") == 700 ]]
echo 'PASS host-install: すでにあるファイルの権限は、置き換える前と同じになる'

# 4: 実行するファイルに実行権限がなければ、置いたあとに 755 になる。
dst=$test_dir/replace/make-exec
printf 'old\n' >"$dst"
chmod 644 "$dst"
install 022 "$src" "$dst" yes
cmp "$src" "$dst"
[[ $(mode_of "$dst") == 755 ]]
no_temporary "$test_dir/replace"
echo 'PASS host-install: 実行権限のないファイルは、置いたあとに 755 になる'

# 5: 新しく置くファイルの権限は、変更の前（cp で新しく作る）と同じになる。原本の権限と umask の組み合わせごとに、cp の結果と比べる。
exec_src=$test_dir/exec-src
printf '#!/bin/bash\n' >"$exec_src"
chmod 700 "$exec_src"
case_number=0
for source_file in "$src" "$exec_src"; do
	for mask in 022 077 002; do
		for executable in no yes; do
			case_number=$((case_number + 1))
			dst=$test_dir/new/case-$case_number
			expected=$test_dir/new/expected-$case_number
			mkdir -p "$test_dir/new"
			bash -c 'umask "$1"; cp "$2" "$3"; [[ $4 != yes || -x $3 ]] || chmod 755 "$3"' -- "$mask" "$source_file" "$expected" "$executable"
			install "$mask" "$source_file" "$dst" "$executable"
			cmp "$source_file" "$dst"
			[[ $(mode_of "$dst") == "$(mode_of "$expected")" ]]
		done
	done
done
no_temporary "$test_dir/new"
echo 'PASS host-install: 新しく置くファイルの権限は、変更の前と同じになる'

# 6: 中身が原本と同じファイルは置き換えない。実行権限だけは、今と同じく足す。
dst=$test_dir/replace/same
cp "$src" "$dst"
chmod 600 "$dst"
same_inode=$(inode_of "$dst")
install 022 "$src" "$dst" no
[[ $(inode_of "$dst") == "$same_inode" && $(mode_of "$dst") == 600 ]]
install 022 "$src" "$dst" yes
[[ $(inode_of "$dst") == "$same_inode" && $(mode_of "$dst") == 755 ]]
no_temporary "$test_dir/replace"
echo 'PASS host-install: 中身が原本と同じファイルは置き換えない'

# 7: 一時ファイルの作成・書き込み・権限の設定・置き換えのどれが失敗しても、一時ファイルを残さず、置き場のファイルを変えない。
for failing in cp chmod mv; do
	mkdir "$test_dir/fail-$failing"
	printf 'old\n' >"$test_dir/fail-$failing/file"
	chmod 644 "$test_dir/fail-$failing/file"
	result=0
	PATH=$test_dir/stubs-$failing:$PATH install 022 "$src" "$test_dir/fail-$failing/file" yes 2>"$test_dir/err" || result=$?
	[[ $result == 1 ]]
	grep -q 'ファイルを写せません' "$test_dir/err"
	[[ $(cat "$test_dir/fail-$failing/file") == old && $(mode_of "$test_dir/fail-$failing/file") == 644 ]]
	no_temporary "$test_dir/fail-$failing"
done
# 置き場に書けないと、一時ファイルを作れない。root は書けてしまうので、root のときは確かめない。
if [[ $(id -u) != 0 ]]; then
	mkdir "$test_dir/readonly"
	printf 'old\n' >"$test_dir/readonly/file"
	chmod 555 "$test_dir/readonly"
	result=0
	install 022 "$src" "$test_dir/readonly/file" no 2>"$test_dir/err" || result=$?
	chmod 755 "$test_dir/readonly"
	[[ $result == 1 ]]
	grep -q '一時ファイルを作れません' "$test_dir/err"
	[[ $(cat "$test_dir/readonly/file") == old ]]
	no_temporary "$test_dir/readonly"
fi
echo 'PASS host-install: 失敗したときは一時ファイルを残さず、置き場のファイルを変えない'

# シンボリックリンクは上書きしない。
mkdir "$test_dir/link"
printf 'target\n' >"$test_dir/link/target"
ln -s target "$test_dir/link/file"
result=0
install 022 "$src" "$test_dir/link/file" no 2>"$test_dir/err" || result=$?
[[ $result == 1 && -L $test_dir/link/file && $(cat "$test_dir/link/target") == target ]]
grep -q 'シンボリックリンクは上書きしません' "$test_dir/err"
no_temporary "$test_dir/link"
echo 'PASS host-install: シンボリックリンクは上書きしない'
