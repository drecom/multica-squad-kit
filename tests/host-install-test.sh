#!/usr/bin/env bash
# host_install が、一時ファイルへ書いてから mv -f で置き換えることを確認する。開いている古いファイルは変わらず、権限は cp で上書きしたときと同じである。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/host-install.XXXXXX")
trap 'if [[ $(uname -s) == Darwin ]]; then chmod -RN "$test_dir"; fi; rm -rf -- "$test_dir"' EXIT
# 失敗させるコマンドごとに、PATH の先頭に置く失敗するスタブを作る。
for name in chmod mv; do
	mkdir -p "$test_dir/stubs-$name"
	printf '#!/bin/bash\nexit 1\n' >"$test_dir/stubs-$name/$name"
	chmod 755 "$test_dir/stubs-$name/$name"
done

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
inode_of() { stat -c %i "$1" 2>/dev/null || stat -f %i "$1"; }
group_of() { stat -c %g "$1" 2>/dev/null || stat -f %g "$1"; }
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
for mask in 022 0200 0100 0777; do
	printf 'old\n' >"$dst"
	chmod 700 "$dst"
	install "$mask" "$src" "$dst" yes
	cmp "$src" "$dst"
	[[ $(mode_of "$dst") == 700 ]]
done
echo 'PASS host-install: すでにあるファイルの権限は、置き換える前と同じになる'

# 親と違う所有グループ、およびファイル固有の ACL を持つ既存ファイルを更新する。
dst=$test_dir/replace/keep-access
printf 'old\n' >"$dst"
chmod 640 "$dst"
original_group=$(group_of "$dst")
for group in $(id -G); do
	[[ $group != "$original_group" ]] || continue
	chgrp "$group" "$dst"
	break
done
if [[ $(group_of "$dst") == "$original_group" ]]; then
	echo 'SKIP host-install: 所有グループの比較に使える別のグループがない'
fi
expected_group=$(group_of "$dst")
case $(uname -s) in
	Darwin)
		chmod +a 'group:everyone deny write' "$dst"
		expected_acl=$(ls -le "$dst" | tail -n +2)
		[[ -n $expected_acl ]]
		without_acl=$test_dir/replace/without-acl
		printf 'old\n' >"$without_acl"
		chmod +a 'group:everyone allow read,file_inherit' "$test_dir/replace"
		install 022 "$src" "$dst" no
		[[ $(ls -le "$dst" | tail -n +2) == "$expected_acl" ]]
		install 022 "$src" "$without_acl" no
		[[ -z $(ls -le "$without_acl" | tail -n +2) ]]
		chmod -N "$test_dir/replace"
		;;
	Linux)
		python3 - "$dst" <<'PY'
import os
import struct
import sys

# Linux の ACL は、所有者・名前付き利用者・所有グループ・マスク・その他の順に置く。
entries = [(1, 6, -1), (2, 4, 65534), (4, 4, -1), (16, 4, -1), (32, 0, -1)]
acl = struct.pack("<I", 2) + b"".join(struct.pack("<HHi", *entry) for entry in entries)
os.setxattr(sys.argv[1], "system.posix_acl_access", acl)
PY
		cp -p "$dst" "$test_dir/access-reference"
		install 022 "$src" "$dst" no
		python3 - "$dst" "$test_dir/access-reference" <<'PY'
import os
import sys

name = "system.posix_acl_access"
assert os.getxattr(sys.argv[1], name) == os.getxattr(sys.argv[2], name)
PY
		;;
esac
[[ $(group_of "$dst") == "$expected_group" && $(mode_of "$dst") == 640 ]]
cmp "$src" "$dst"
echo 'PASS host-install: 置き換え前の所有グループと ACL を保つ'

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
	for mask in 022 077 002 0200 0100 0777; do
		for executable in no yes; do
			case_number=$((case_number + 1))
			dst=$test_dir/new/case-$case_number
			expected=$test_dir/new/expected-$case_number
			mkdir -p "$test_dir/new"
			bash -c 'umask "$1"; cp "$2" "$3"; [[ $4 != yes || -x $3 ]] || chmod 755 "$3"' -- "$mask" "$source_file" "$expected" "$executable"
			install "$mask" "$source_file" "$dst" "$executable"
			[[ $(mode_of "$dst") == "$(mode_of "$expected")" ]]
			[[ -r $dst ]] || chmod u+r "$dst"
			cmp "$source_file" "$dst"
		done
	done
done
no_temporary "$test_dir/new"
echo 'PASS host-install: 新しく置くファイルの権限は、変更の前と同じになる'

if [[ $(uname -s) == Linux ]]; then
	mkdir "$test_dir/default-acl"
	python3 - "$test_dir/default-acl" <<'PY'
import os
import struct
import sys

# 親の ACL で、名前付き利用者に読み取りを許し、マスクとその他の権限を制限する。
entries = [(1, 7, -1), (2, 4, 65534), (4, 5, -1), (16, 4, -1), (32, 0, -1)]
acl = struct.pack("<I", 2) + b"".join(struct.pack("<HHi", *entry) for entry in entries)
os.setxattr(sys.argv[1], "system.posix_acl_default", acl)
PY
	chmod 755 "$exec_src"
	dst=$test_dir/default-acl/install
	expected=$test_dir/default-acl/cp
	(umask 0200; cp "$exec_src" "$expected")
	install 0200 "$exec_src" "$dst" yes
	[[ $(mode_of "$dst") == 740 && $(mode_of "$dst") == "$(mode_of "$expected")" ]]
	python3 - "$dst" "$expected" <<'PY'
import os
import sys

name = "system.posix_acl_access"
assert os.getxattr(sys.argv[1], name) == os.getxattr(sys.argv[2], name)
PY
	cmp "$exec_src" "$dst"
	no_temporary "$test_dir/default-acl"
	echo 'PASS host-install: 新規配置は親のデフォルト ACL を保つ'
fi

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
for failing in chmod mv; do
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
mkdir "$test_dir/fail-write"
printf 'old\n' >"$test_dir/fail-write/file"
dd if=/dev/zero of="$test_dir/large-source" bs=1024 count=64 2>/dev/null
result=0
(ulimit -f 1; install 022 "$test_dir/large-source" "$test_dir/fail-write/file" no) 2>"$test_dir/err" || result=$?
[[ $result == 1 ]]
grep -q 'ファイルを写せません' "$test_dir/err"
[[ $(cat "$test_dir/fail-write/file") == old ]]
no_temporary "$test_dir/fail-write"
# 置き場に書けないと、一時ファイルを作れない。root は書けてしまうので、root のときは確認しない。
if [[ $(id -u) != 0 ]]; then
	mkdir "$test_dir/readonly"
	printf 'old\n' >"$test_dir/readonly/file"
	chmod 555 "$test_dir/readonly"
	result=0
	install 022 "$src" "$test_dir/readonly/file" no 2>"$test_dir/err" || result=$?
	chmod 755 "$test_dir/readonly"
	[[ $result == 1 ]]
	grep -Eq '一時ファイルを作れません|置き場で子を削除できません' "$test_dir/err"
	[[ $(cat "$test_dir/readonly/file") == old ]]
	no_temporary "$test_dir/readonly"

	# 置き場の一覧を読めなくても、分かっている名前に新規配置と更新ができる。
	mkdir "$test_dir/search-only"
	dst=$test_dir/search-only/file
	chmod 300 "$test_dir/search-only"
	install 022 "$src" "$dst" yes
	exec 3<"$dst"
	printf 'next version\n' >"$test_dir/next"
	install 022 "$test_dir/next" "$dst" yes
	[[ $(cat <&3) == 'new version' && $(mode_of "$dst") == 755 ]]
	exec 3<&-
	cmp "$test_dir/next" "$dst"
	chmod 700 "$test_dir/search-only"
	no_temporary "$test_dir/search-only"
	echo 'PASS host-install: モード 0300 の置き場で新規配置と更新ができる'
fi
echo 'PASS host-install: 失敗したときは一時ファイルを残さず、置き場のファイルを変えない'

if [[ $(uname -s) == Darwin && $(id -u) != 0 ]]; then
	# ファイル固有の削除拒否は、配置や片付けのときに一時ファイルにも効く。
	mkdir "$test_dir/deny-delete"
	dst=$test_dir/deny-delete/file
	printf 'old\n' >"$dst"
	chmod +a 'group:everyone deny delete,writesecurity' "$dst"
	expected_acl=$(ls -le "$dst" | tail -n +2)
	result=0
	install 022 "$src" "$dst" no 2>"$test_dir/err" || result=$?
	[[ $result == 1 && $(cat "$dst") == old ]]
	[[ $(ls -le "$dst" | tail -n +2) == "$expected_acl" ]]
	no_temporary "$test_dir/deny-delete"
	chmod -N "$dst"

	# 新規配置は親の ACL を継承する。書き込みに失敗しても、開いた記述子で片付けられる。
	mkdir "$test_dir/inherited-delete"
	chmod +a 'group:everyone deny delete,file_inherit' "$test_dir/inherited-delete"
	dst=$test_dir/inherited-delete/file
	result=0
	(ulimit -f 1; LC_ALL=C install 0777 "$test_dir/large-source" "$dst" no) 2>"$test_dir/err" || result=$?
	[[ $result == 1 && ! -e $dst ]]
	grep -q 'File too large' "$test_dir/err"
	no_temporary "$test_dir/inherited-delete"

	# 親が子の削除を拒むときは、一時ファイルを作る前に止まる。
	mkdir "$test_dir/deny-delete-child"
	printf 'old\n' >"$test_dir/deny-delete-child/existing"
	chmod 640 "$test_dir/deny-delete-child/existing"
	chmod +a 'group:everyone deny delete_child' "$test_dir/deny-delete-child"
	dst=$test_dir/deny-delete-child/file
	result=0
	install 022 "$src" "$dst" no 2>"$test_dir/err" || result=$?
	[[ $result == 1 && ! -e $dst ]]
	grep -q '置き場で子を削除できません' "$test_dir/err"
	dst=$test_dir/deny-delete-child/existing
	result=0
	install 022 "$src" "$dst" no 2>"$test_dir/err" || result=$?
	[[ $result == 1 && $(cat "$dst") == old && $(mode_of "$dst") == 640 ]]
	grep -q '置き場で子を削除できません' "$test_dir/err"
	no_temporary "$test_dir/deny-delete-child"
	chmod -N "$test_dir/deny-delete-child"

	mkdir "$test_dir/other-user-deny"
	other_user=daemon
	[[ $(id -un) != daemon ]] || other_user=nobody
	chmod +a "user:$other_user deny delete_child" "$test_dir/other-user-deny"
	dst=$test_dir/other-user-deny/file
	install 022 "$src" "$dst" no
	cmp "$src" "$dst"
	install 022 "$test_dir/next" "$dst" no
	cmp "$test_dir/next" "$dst"
	no_temporary "$test_dir/other-user-deny"
	echo 'PASS host-install: 別の利用者だけが子の削除を拒まれていても配置できる'
	echo 'PASS host-install: ファイルや親の ACL が削除を拒む場合に一時ファイルを残さない'
fi

mkdir "$test_dir/stage-access"
printf 'old\n' >"$test_dir/stage-access/file"
python3 - "$root/lib/host-install.py" "$src" "$test_dir/stage-access/file" <<'PY'
from contextlib import ExitStack
import os
from pathlib import Path
import runpy
import stat
import struct
import subprocess
import sys
from unittest.mock import patch

stage = runpy.run_path(sys.argv[1])
src, dst = map(Path, sys.argv[2:])
mac = stage["MacAccess"]() if sys.platform == "darwin" else None
dst.chmod(0o666)
if mac:
    subprocess.run(["chmod", "+a", "group:everyone deny write,append", dst], check=True)
    subprocess.run(["chmod", "+a", "group:everyone allow write,append,file_inherit", dst.parent], check=True)
else:
    # 任意の他の利用者だけを書き込み不可にし、数値モードだけなら書けるようにする。
    other_uid = 65534 if os.geteuid() != 65534 else 65533
    entries = [(1, 6, -1), (2, 0, other_uid), (4, 6, -1), (16, 6, -1), (32, 6, -1)]
    data = struct.pack("<I", 2) + b"".join(struct.pack("<HHi", *entry) for entry in entries)
    os.setxattr(dst, stage["POSIX_ACL"], data)
for gid in os.getgroups():
    if gid != dst.stat().st_gid:
        os.chown(dst, -1, gid)
        break


def read_acl(path):
    if mac:
        with path.open("rb") as file:
            return mac.acl_text(file.fileno())
    return os.getxattr(path, stage["POSIX_ACL"])


original = dst.stat()
expected_acl = read_acl(dst)
observed = set()


def observe(path):
    info = path.stat()
    if info.st_mode & 0o022:
        assert (info.st_uid, info.st_gid) == (original.st_uid, original.st_gid)
        assert read_acl(path) == expected_acl, "一時ファイルの書き込み制限が緩んだ"


def watch(stack, module, method):
    action = getattr(module, method)

    def invoke(*args, **kwargs):
        [temporary] = dst.parent.glob(".host.*")
        if method == "copyfileobj":
            assert stat.S_IMODE(temporary.stat().st_mode) == 0o600
            if mac:
                assert read_acl(temporary).splitlines()[1:] == []
        observe(temporary)
        result = action(*args, **kwargs)
        observe(dst if method == "run" else temporary)
        observed.add(method)
        return result

    stack.enter_context(patch.object(module, method, invoke))


with dst.open("rb") as opened, ExitStack() as watches:
    for module, method in [(stage["shutil"], "copyfileobj"), (os, "fchown"), (os, "fchmod"), (subprocess, "run")]:
        watch(watches, module, method)
    acl_method = "apply_acl" if mac else "setxattr"
    watch(watches, stage["MacAccess"] if mac else os, acl_method)
    stage["install"](src, dst, dst.parent, "no")
    assert opened.read() == b"old\n"

assert {"copyfileobj", "fchmod", acl_method, "run"} <= observed
if original.st_gid != dst.parent.stat().st_gid:
    assert "fchown" in observed
assert dst.read_bytes() == src.read_bytes()
assert stat.S_IMODE(dst.stat().st_mode) == 0o666 and read_acl(dst) == expected_acl
assert not list(dst.parent.glob(".host.*"))
PY
echo 'PASS host-install: 作成から所有者・ACL・モードの設定、配置まで書き込み制限を保つ'

case $(uname -s) in
	Linux)
		mkdir "$test_dir/unverified-acl"
		dst=$test_dir/unverified-acl/file
		printf 'old\n' >"$dst"
		python3 - "$root/lib/host-install.py" "$src" "$dst" <<'PY'
import errno
from pathlib import Path
import runpy
import sys
from unittest.mock import patch

stage = runpy.run_path(sys.argv[1])
src, dst = map(Path, sys.argv[2:])
for expected in ("system.nfs4_acl", "POSIX ACL"):
    def get_acl(fd, name):
        if name == "system.nfs4_acl" and expected == name:
            return b"nfs4"
        raise OSError(errno.ENOTSUP, "unsupported")

    with patch.object(stage["os"], "getxattr", get_acl):
        try:
            stage["install"](src, dst, dst.parent, "no")
        except OSError as error:
            assert expected in str(error)
        else:
            raise AssertionError("ACL を確認できない配置先を更新した")
    assert dst.read_text() == "old\n"
    assert not list(dst.parent.glob(".host.*"))
PY
		echo 'PASS host-install: NFSv4 ACL や確認できない ACL は作成前に止まる'
		;;
esac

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
