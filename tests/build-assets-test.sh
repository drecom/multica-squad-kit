#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/build-assets.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then for log in "$test_dir"/*/out "$test_dir"/*/err; do [[ -f $log ]] && { echo "--- $log" >&8; cat "$log" >&8; }; done; fi; rm -rf -- "$test_dir"' EXIT
unset GIT_CONFIG_COUNT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME='Test User' GIT_AUTHOR_EMAIL=test@example.test
export GIT_COMMITTER_NAME='Test User' GIT_COMMITTER_EMAIL=test@example.test
real_git=$(command -v git)

mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/git" <<'STUB'
#!/bin/bash
if [[ ${1:-} == archive ]]; then printf '%s\n' "$*" >>"$ARCHIVE_LOG"; fi
if [[ ${1:-} == archive && -n ${EVIL_TAR:-} ]]; then
	while [[ $# -gt 0 ]]; do
		if [[ $1 == -o ]]; then
			cp "$EVIL_TAR" "$2"
			exit 0
		fi
		shift
	done
	exit 1
fi
exec "$REAL_GIT" "$@"
STUB
chmod +x "$test_dir/bin/git"

make_repo() {
	case_dir="$test_dir/$1"
	repo="$case_dir/repo"
	mkdir -p "$case_dir/tmp" "$repo/scripts" "$repo/lib" "$repo/dir/sub"
	git init -q -b main "$repo"
	cp "$root/scripts/build-assets.sh" "$root/scripts/manifest.sh" "$repo/scripts/"
	cp "$root/lib/ui.sh" "$root/tests/terminal-stub.sh" "$root/tests/clock-stub.sh" "$repo/lib/"
	mv "$repo/lib/terminal-stub.sh" "$repo/lib/terminal.sh"
	mv "$repo/lib/clock-stub.sh" "$repo/lib/clock.sh"
	printf 'v1.6.0\n' >"$repo/VERSION"
	cp "$root/install.sh" "$repo/install.sh"
	printf '#!/bin/sh\necho setup\n' >"$repo/setup.sh"
	chmod +x "$repo/setup.sh"
	printf 'a\n' >"$repo/dir/sub/file.txt"
	printf 'b\n' >"$repo/dir/with space.txt"
	(cd "$repo" && bash scripts/manifest.sh)
	rm -rf "$repo/tmp"
	git -C "$repo" add -A
	git -C "$repo" commit -qm 'Release content'
	git -C "$repo" tag -a v1.6.0 -m v1.6.0
}

run_build() {
	rc=0
	: >"$case_dir/archive.log"
	(cd "${caller:-$case_dir}" && env -u BASH_ENV PATH="$test_dir/bin:$PATH" REAL_GIT="$real_git" EVIL_TAR="${EVIL_TAR:-}" TMPDIR="$case_dir/tmp" \
		CHECK_INSTALL="$root/install.sh" LISTING_LOG="$case_dir/listing.log" ARCHIVE_LOG="$case_dir/archive.log" \
		bash "$repo/scripts/build-assets.sh" "$@") >"$case_dir/out" 2>"$case_dir/err" </dev/null || rc=$?
}

no_leftover() { [[ -z $(ls -A "$case_dir/tmp") ]]; }

make_repo ok
run_build v1.6.0 "$case_dir/assets"
[[ $rc == 0 ]]
[[ $(ls "$case_dir/assets" | LC_ALL=C sort | tr '\n' ' ') == 'SHA256SUMS install.sh multica-squad-kit-v1.6.0.tar.gz ' ]]
asset=$case_dir/assets/multica-squad-kit-v1.6.0.tar.gz
[[ $(tar -tzf "$asset" | cut -d/ -f1 | LC_ALL=C sort -u) == multica-squad-kit-v1.6.0 ]]
mkdir "$case_dir/x-asset" "$case_dir/x-archive"
tar -xzf "$asset" -C "$case_dir/x-asset"
git -C "$repo" archive --format=tar --prefix=multica-squad-kit-v1.6.0/ -o "$case_dir/archive.tar" v1.6.0
tar -xf "$case_dir/archive.tar" -C "$case_dir/x-archive"
diff -r "$case_dir/x-asset" "$case_dir/x-archive"
[[ -x $case_dir/x-asset/multica-squad-kit-v1.6.0/setup.sh ]]
[[ $(wc -l <"$case_dir/assets/SHA256SUMS" | tr -d ' ') == 2 ]]
(cd "$case_dir/assets" && shasum -a 256 -c SHA256SUMS >/dev/null)
cmp "$case_dir/assets/install.sh" <(git -C "$repo" show v1.6.0:install.sh)
(cd "$case_dir/x-asset/multica-squad-kit-v1.6.0" && shasum -a 256 -c MANIFEST >/dev/null)
no_leftover
mkdir "$case_dir/caller"
caller=$case_dir/caller run_build v1.6.0 rel/out
[[ $rc == 0 && -f $case_dir/caller/rel/out/SHA256SUMS ]]
mkdir "$case_dir/empty-out"
run_build v1.6.0 "$case_dir/empty-out"
[[ $rc == 0 && -f $case_dir/empty-out/SHA256SUMS ]]
run_build v1.6.0 "$case_dir/assets"
[[ $rc == 1 ]]
grep -qF '出力先が空ではありません' "$case_dir/err"
[[ $(ls "$case_dir/assets" | wc -l | tr -d ' ') == 3 ]]
no_leftover

retag() {
	git -C "$repo" add -A
	git -C "$repo" commit -qm "$1"
	git -C "$repo" tag -f -a v1.6.0 -m v1.6.0 >/dev/null
}
regen_manifest() { (cd "$repo" && bash scripts/manifest.sh && rm -rf tmp); }
expect_stop() {
	run_build v1.6.0 "$case_dir/assets"
	[[ $rc == 1 && ! -e $case_dir/assets ]] || {
		echo "止まりませんでした: $1" >&2
		exit 1
	}
	grep -qF "$1" "$case_dir/err" || {
		echo "理由が違います: $1" >&2
		exit 1
	}
	no_leftover
}

make_repo version
printf 'v1.5.0\n' >"$repo/VERSION"
regen_manifest
retag 'Wrong VERSION'
expect_stop 'の VERSION（v1.5.0）が、バージョンと違います'

make_repo head
printf 'later\n' >"$repo/later.txt"
git -C "$repo" add -A
git -C "$repo" commit -qm 'After the tag'
expect_stop 'の指すコミット'

make_repo notag
run_build v1.9.0 "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets ]]
grep -qF 'タグ v1.9.0 がありません' "$case_dir/err"
make_repo noinstall
git -C "$repo" rm -q install.sh
regen_manifest
retag 'No install.sh'
expect_stop '通常のファイルの install.sh がありません'

make_repo manifest-hash
printf 'changed\n' >"$repo/dir/sub/file.txt"
retag 'Change a file after the MANIFEST'
expect_stop 'MANIFEST のハッシュと合いません'
make_repo manifest-extra
printf 'extra\n' >"$repo/extra.txt"
retag 'Add a file after the MANIFEST'
expect_stop 'MANIFEST の一覧と、配布物の中のファイルが一致しません'
make_repo manifest-missing
printf '%s  ./not-there.txt\n' "$(printf x | shasum -a 256 | cut -d' ' -f1)" >>"$repo/MANIFEST"
retag 'MANIFEST lists a missing file'
expect_stop 'MANIFEST の一覧と、配布物の中のファイルが一致しません'
make_repo manifest-generated
git -C "$repo" rm -q MANIFEST
mkdir -p "$repo/.github/workflows"
workflow=$repo/.github/workflows/check.yml
printf '      - uses: actions/checkout@v6\n' >"$workflow"
retag 'Stop tracking MANIFEST'
printf '      - uses: actions/checkout@v7\n' >"$workflow"
retag 'Dependabot updates an action without tracking MANIFEST'
printf 'stale manifest\n' >"$repo/MANIFEST"
printf 'uncommitted change\n' >"$workflow"
run_build v1.6.0 "$case_dir/assets"
[[ $rc == 0 ]]
run_build --commit HEAD "$case_dir/commit-assets"
[[ $rc == 0 ]]
mkdir "$case_dir/from-tag" "$case_dir/from-commit"
tar -xzf "$case_dir/assets/multica-squad-kit-v1.6.0.tar.gz" -C "$case_dir/from-tag"
tar -xzf "$case_dir/commit-assets/multica-squad-kit-v1.6.0.tar.gz" -C "$case_dir/from-commit"
package=$case_dir/from-tag/multica-squad-kit-v1.6.0
diff -r "$case_dir/from-tag" "$case_dir/from-commit"
grep -qxF '      - uses: actions/checkout@v7' "$package/.github/workflows/check.yml"
(cd "$package" && shasum -a 256 -c MANIFEST >/dev/null)
grep -qxF 'stale manifest' "$repo/MANIFEST"
no_leftover

make_repo symlink
ln -s setup.sh "$repo/link"
regen_manifest
retag 'Add a symlink'
expect_stop 'リンクか特殊なファイル'

make_evil() {
	python3 -I - "$1" "$case_dir/evil.tar.gz" <<'PY'
import hashlib
import io
import sys
import tarfile

mode, path = sys.argv[1], sys.argv[2]
prefix = "multica-squad-kit-v1.6.0/"
version = b"v1.6.0\n"
manifest = ("%s  ./VERSION\n" % hashlib.sha256(version).hexdigest()).encode()
with tarfile.open(path, "w:gz", format=tarfile.PAX_FORMAT) as tar:
    def add(name, data=None, kind=tarfile.REGTYPE, link=""):
        info = tarfile.TarInfo(name)
        info.type = kind
        info.linkname = link
        if kind == tarfile.DIRTYPE:
            info.mode = 0o755
            tar.addfile(info)
        elif kind == tarfile.REGTYPE:
            info.size = len(data)
            info.mode = 0o644
            tar.addfile(info, io.BytesIO(data))
        else:
            info.mode = 0o777
            tar.addfile(info)
    add(prefix, kind=tarfile.DIRTYPE)
    add(prefix + "VERSION", version)
    add(prefix + "MANIFEST", manifest)
    if mode == "absolute":
        add("/tmp/escape.txt", b"x")
    elif mode == "dotdot":
        add(prefix + "../escape.txt", b"x")
    elif mode == "dotdot-end":
        add(prefix + "sub/..", kind=tarfile.DIRTYPE)
    elif mode == "prefix":
        add("other-dir/file.txt", b"x")
    elif mode == "symlink":
        add(prefix + "link", kind=tarfile.SYMTYPE, link="/etc/passwd")
    elif mode == "hardlink":
        add(prefix + "hard", kind=tarfile.LNKTYPE, link=prefix + "VERSION")
    elif mode == "backslash":
        add(prefix + "a\\b.txt", b"x")
    elif mode == "control":
        add(prefix + "a\x07b.txt", b"x")
    elif mode == "newline":
        add(prefix + "a\n" + prefix + "b.txt", b"x")
    elif mode == "fifo":
        add(prefix + "fifo", kind=tarfile.FIFOTYPE)
    elif mode != "none":
        raise SystemExit("unknown mode: " + mode)
PY
}

make_repo evil
evil_cases=(
	'absolute|絶対パスがあります'
	'dotdot|上へ出るパスがあります'
	'dotdot-end|上へ出るパスがあります'
	'prefix|の下ではないものがあります'
	'symlink|リンクか特殊なファイル'
	'hardlink|リンクか特殊なファイル'
	'fifo|リンクか特殊なファイル'
	'backslash|制御文字かバックスラッシュ'
	'control|制御文字かバックスラッシュ'
)
make_evil none
EVIL_TAR=$case_dir/evil.tar.gz run_build v1.6.0 "$case_dir/assets"
[[ $rc == 0 && -f $case_dir/assets/SHA256SUMS ]]
rm -rf "$case_dir/assets"
for entry in "${evil_cases[@]}"; do
	mode=${entry%%|*}
	reason=${entry#*|}
	make_evil "$mode"
	EVIL_TAR=$case_dir/evil.tar.gz run_build v1.6.0 "$case_dir/assets"
	[[ $rc == 1 && ! -e $case_dir/assets ]] || {
		echo "拒まれませんでした: $mode" >&2
		exit 1
	}
	grep -qF "$reason" "$case_dir/err" || {
		echo "理由が違います: $mode" >&2
		exit 1
	}
	grep -qF 'CONTRIBUTING.md' "$case_dir/err"
	[[ ! -e $case_dir/escape.txt ]]
	no_leftover
done
make_evil newline
EVIL_TAR=$case_dir/evil.tar.gz run_build v1.6.0 "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets ]]
grep -qF 'エラー:' "$case_dir/err"
no_leftover

make_repo commit
git -C "$repo" tag -d v1.6.0 >/dev/null
chosen=$(git -C "$repo" rev-parse HEAD)
run_build --commit HEAD "$case_dir/assets"
[[ $rc == 0 ]]
[[ $(ls "$case_dir/assets" | LC_ALL=C sort | tr '\n' ' ') == 'SHA256SUMS install.sh multica-squad-kit-v1.6.0.tar.gz ' ]]
(cd "$case_dir/assets" && shasum -a 256 -c SHA256SUMS >/dev/null)
mkdir "$case_dir/x-asset" "$case_dir/x-archive"
tar -xzf "$case_dir/assets/multica-squad-kit-v1.6.0.tar.gz" -C "$case_dir/x-asset"
git -C "$repo" archive --format=tar --prefix=multica-squad-kit-v1.6.0/ -o "$case_dir/archive.tar" "$chosen"
tar -xf "$case_dir/archive.tar" -C "$case_dir/x-archive"
diff -r "$case_dir/x-asset" "$case_dir/x-archive"
cmp "$case_dir/assets/install.sh" <(git -C "$repo" show "$chosen:install.sh")
no_leftover

printf 'v2.0.0\n' >"$repo/VERSION"
printf '# later installer\n' >>"$repo/install.sh"
printf 'later\n' >"$repo/later.txt"
regen_manifest
git -C "$repo" add -A
git -C "$repo" commit -qm 'Later content'
cat >"$repo/install.sh" <<'STUB'
#!/bin/bash
printf '%s\n' "$@" >"$LISTING_LOG"
exec /bin/bash "$CHECK_INSTALL" "$@"
STUB
run_build --commit "$chosen" "$case_dir/older-assets"
[[ $rc == 0 ]]
cmp "$case_dir/older-assets/install.sh" "$case_dir/assets/install.sh"
mkdir "$case_dir/x-older"
tar -xzf "$case_dir/older-assets/multica-squad-kit-v1.6.0.tar.gz" -C "$case_dir/x-older"
diff -r "$case_dir/x-older" "$case_dir/x-archive"
[[ $(sed -n '1p' "$case_dir/listing.log") == --check-listing && $(sed -n '2p' "$case_dir/listing.log") == v1.6.0 ]]
grep -qF 'multica-squad-kit-v1.6.0.tar.gz' "$case_dir/listing.log"
no_leftover

for kind in kanji tab backslash directory printable; do
	make_repo "name-$kind"
	case $kind in
	kanji) name='保-1.txt' ;;
	tab) name=$'tab\tname.txt' ;;
	backslash) name='back\slash.txt' ;;
	directory) name='保-1/scene.md'; mkdir "$repo/保-1" ;;
	printable) name='space ~!@#$%^&()_+-=[]{};,.txt' ;;
	esac
	printf 'x\n' >"$repo/$name"
	regen_manifest
	git -C "$repo" add -A
	git -C "$repo" commit -qm 'Named file'
	run_build --commit HEAD "$case_dir/assets"
	build_rc=$rc
	git -C "$repo" archive --format=tar.gz --prefix=multica-squad-kit-v1.6.0/ -o "$case_dir/listing.tar.gz" HEAD
	listing_rc=0
	bash "$root/install.sh" --check-listing v1.6.0 "$case_dir/listing.tar.gz" >"$case_dir/listing.out" 2>"$case_dir/listing.err" || listing_rc=$?
	[[ $build_rc == "$listing_rc" ]]
	if [[ $kind == printable ]]; then
		[[ $build_rc == 0 && -f $case_dir/assets/SHA256SUMS ]]
	else
		[[ $build_rc == 1 && ! -e $case_dir/assets && ! -s $case_dir/archive.log ]]
		grep -qF 'CONTRIBUTING.md の「ファイルとディレクトリの名前」' "$case_dir/err"
		if [[ $kind == backslash ]]; then
			grep -qF 'バックスラッシュがある' "$case_dir/err"
		else
			grep -qF '印字できる ASCII ではない文字がある' "$case_dir/err"
		fi
		if [[ $kind == tab ]]; then
			grep -qF 'tab\011name.txt' "$case_dir/err"
			! grep -q $'\t' "$case_dir/err"
		else
			grep -qF "$name" "$case_dir/err"
		fi
		if [[ $kind == directory ]]; then grep -qF 'エラー: 保-1:' "$case_dir/err"; fi
	fi
	git -C "$repo" tag -f -a v1.6.0 -m v1.6.0 >/dev/null
	run_build v1.6.0 "$case_dir/tag-assets"
	[[ $rc == "$build_rc" ]]
	no_leftover
done

make_repo many-names
for i in 1 2; do printf x >"$repo/保-$i.txt"; done
regen_manifest
git -C "$repo" add -A
git -C "$repo" commit -qm 'Two invalid names'
run_build --commit HEAD "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets && ! -s $case_dir/archive.log ]]
[[ $(grep -c '印字できる ASCII ではない文字がある' "$case_dir/err") == 2 ]]
grep -qF '保-1.txt' "$case_dir/err"
grep -qF '保-2.txt' "$case_dir/err"
for ((i = 3; i <= 22; i++)); do printf x >"$repo/保-$i.txt"; done
regen_manifest
git -C "$repo" add -A
git -C "$repo" commit -qm 'Many invalid names'
run_build --commit HEAD "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets ]]
[[ $(grep -c '印字できる ASCII ではない文字がある' "$case_dir/err") == 20 ]]
grep -qF 'ほかに 2 件' "$case_dir/err"
grep -qF '保-1.txt' "$case_dir/err"
grep -qF '保-2.txt' "$case_dir/err"
no_leftover

for kind in bad-version no-version; do
	make_repo "commit-$kind"
	if [[ $kind == bad-version ]]; then printf '1.6\n' >"$repo/VERSION"; else git -C "$repo" rm -q VERSION; fi
	regen_manifest
	git -C "$repo" add -A
	git -C "$repo" commit -qm 'Invalid VERSION'
	run_build --commit HEAD "$case_dir/assets"
	[[ $rc == 1 && ! -e $case_dir/assets ]]
	grep -qF VERSION "$case_dir/err"
	no_leftover
done
run_build --commit not-a-commit "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets ]]
grep -qF 'コミットを読めません' "$case_dir/err"

make_repo args
for args in "" "v1.6.0" "v1.6.0 a b" '--commit' '--commit HEAD' '--commit HEAD a b'; do
	run_build $args
	[[ $rc == 2 ]]
	grep -qF '使い方: bash scripts/build-assets.sh' "$case_dir/err"
done
run_build 1.6.0 "$case_dir/assets"
[[ $rc == 1 && ! -e $case_dir/assets ]]
grep -qF 'vX.Y.Z の形' "$case_dir/err"
run_build v1.6.0 ''
[[ $rc == 2 ]]
run_build --commit HEAD ''
[[ $rc == 2 ]]
for flag in --help -h; do
	run_build "$flag"
	[[ $rc == 0 ]]
	grep -qF '使い方: bash scripts/build-assets.sh' "$case_dir/out"
	grep -qF -- '--commit <コミット> <出力先>' "$case_dir/out"
done
scan_credentials() {
	python3 -I - "$1" <<'PY'
import os
import re
import sys

CREDENTIAL = re.compile(
    rb"(?<![A-Za-z0-9_])(?:"
    rb"gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{20,}"
    rb"|xox[aboprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}"
    rb"|(?:AKIA|ASIA)[A-Z0-9]{16}|(?:mul|mat|mdt)_[A-Za-z0-9]{20,}"
    rb")"
    rb"|-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----"
    rb"|https://hooks\.slack(?:\.com|\.gov)/services/[A-Za-z0-9_]+/"
    rb"|https://discord(?:app)?\.com/api/webhooks/[0-9]+/"
)
top = sys.argv[1]
found = False
for directory, _, names in os.walk(top):
    for name in names:
        path = os.path.join(directory, name)
        with open(path, "rb") as file:
            for number, line in enumerate(file, 1):
                if CREDENTIAL.search(line):
                    found = True
                    print("%s:%d" % (os.path.relpath(path, top), number))
sys.exit(1 if found else 0)
PY
}

case_dir=$test_dir/package
mkdir -p "$case_dir/tmp" "$case_dir/x"
env -u BASH_ENV TMPDIR="$case_dir/tmp" bash "$root/scripts/build-assets.sh" --commit HEAD "$case_dir/assets" >"$case_dir/out" 2>"$case_dir/err" </dev/null
version=$(git -C "$root" show HEAD:VERSION)
tar -xzf "$case_dir/assets/multica-squad-kit-$version.tar.gz" -C "$case_dir/x"
[[ -f $case_dir/x/multica-squad-kit-$version/setup.sh ]]
scan_credentials "$case_dir/x" >"$case_dir/out" 2>"$case_dir/err"
filler=$(printf 'x%.0s' {1..36})
upper=$(printf 'X%.0s' {1..16})
digits=$(printf '1%.0s' {1..18})
key='PRIVATE KEY'
mocks=(
	"ghp_$filler"
	"github_pat_$filler"
	"glpat-$filler"
	"xoxb-$filler"
	"sk-$filler"
	"AKIA$upper"
	"mul_$filler"
	"mat_$filler"
	"mdt_$filler"
	"-----BEGIN $key-----"
	"https://hooks.slack.com/services/$filler/"
	"https://discord.com/api/webhooks/$digits/"
)
printf '%s\n' "${mocks[@]}" >"$case_dir/x/multica-squad-kit-$version/mock.txt"
rc=0
scan_credentials "$case_dir/x" >"$case_dir/out" 2>"$case_dir/err" || rc=$?
[[ $rc == 1 ]]
[[ $(cat "$case_dir/out") == "$(for ((i = 1; i <= ${#mocks[@]}; i++)); do echo "multica-squad-kit-$version/mock.txt:$i"; done)" ]]
no_leftover

echo 'PASS build-assets: タグの中身から配布物と install.sh と SHA256SUMS を作る。VERSION・HEAD・MANIFEST・リンク・拒む配布物・出力先・引数の誤りで止まることと、展開した配布物に認証情報がないことを検証した'
