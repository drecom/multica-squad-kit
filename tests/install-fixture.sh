root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/install.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then for log in "$test_dir"/*/out "$test_dir"/*/err; do [[ -f $log ]] && { echo "--- $log" >&8; cat "$log" >&8; }; done; fi; rm -rf -- "$test_dir"' EXIT
real_uname=$(command -v uname)
real_tar=$(command -v tar)
version=v1.6.0
asset=multica-squad-kit-$version.tar.gz
repo_name=drecom/multica-squad-kit
default_gh_out=$'gh version 2.102.0 (2026-01-01)\nhttps://github.com/cli/cli/releases/tag/v2.102.0'

mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/gh" <<'STUB'
#!/bin/bash
if [[ ${1:-} == --version ]]; then
	echo '--version' >>"$GH_LOG"
	[[ -z ${GH_VERSION_FAIL:-} ]] || exit 1
	printf '%s\n' "$GH_VERSION_OUT"
	exit 0
fi
echo "$*" >>"$GH_LOG"
if [[ ${1:-} == release && ${2:-} == view ]]; then
	[[ -z ${GH_LATEST_FAIL:-} ]] || {
		echo 'stub: no release' >&2
		exit 1
	}
	printf '%s\n' "$GH_LATEST"
	exit 0
fi
if [[ ${1:-} == release && ${2:-} == download ]]; then
	[[ -z ${GH_DOWNLOAD_FAIL:-} ]] || {
		echo 'stub: release not found' >&2
		exit 1
	}
	shift 3
	dir=
	patterns=()
	while [[ $# -gt 0 ]]; do
		case $1 in
		--pattern) patterns+=("$2"); shift 2 ;;
		--dir) dir=$2; shift 2 ;;
		*) shift ;;
		esac
	done
	[[ -d $dir ]] || exit 1
	[[ -z ${GH_DOWNLOAD_EMPTY:-} ]] || exit 0
	for pattern in "${patterns[@]}"; do
		[[ -f $GH_ASSETS/$pattern ]] || {
			echo "stub: no assets match the file pattern $pattern" >&2
			exit 1
		}
		cp "$GH_ASSETS/$pattern" "$dir/$pattern"
	done
	exit 0
fi
if [[ ${1:-} == attestation && ${2:-} == verify ]]; then
	file=${3:-}
	if [[ ${file##*/} == "${GH_FAIL_ON:-}" ]]; then
		echo 'stub: attestation failed' >&2
		exit 1
	fi
	exit 0
fi
exit 1
STUB
cat >"$test_dir/bin/uname" <<'STUB'
#!/bin/bash
if [[ ${1:-} == -s && -n ${FAKE_UNAME:-} ]]; then
	echo "$FAKE_UNAME"
else
	exec "$REAL_UNAME" "$@"
fi
STUB
cat >"$test_dir/bin/tar" <<'STUB'
#!/bin/bash
echo "$*" >>"$TAR_LOG"
if [[ -n ${TAR_RAW_NAME:-} ]]; then
	case ${1:-} in
	-tzf) printf 'multica-squad-kit-v1.6.0/%s\n' "$TAR_RAW_NAME"; exit 0 ;;
	-tvzf) printf '%s\n' '-rw-r--r-- file'; exit 0 ;;
	esac
fi
"$REAL_TAR" "$@" || exit $?
if [[ ${1:-} == -xzf && -n ${PLANT:-} ]]; then
	top=${4:-}/multica-squad-kit-v1.6.0
	case $PLANT in
	symlink) ln -s /etc/passwd "$top/planted" ;;
	hardlink) ln "$top/VERSION" "$top/hard" ;;
	fifo) mkfifo "$top/fifo" ;;
	esac
fi
exit 0
STUB
chmod +x "$test_dir/bin/gh" "$test_dir/bin/uname" "$test_dir/bin/tar"

make_archive() {
	python3 -I - "$1" "$2" <<'PY'
import hashlib
import io
import sys
import tarfile

mode, path = sys.argv[1], sys.argv[2]
prefix = "multica-squad-kit-v1.6.0/"
version = b"v1.6.0\n"
setup_stub = br"""#!/bin/bash
[[ -z ${SETUP_STARTED:-} ]] || : >"$SETUP_STARTED"
{
	printf 'args:%s\n' "$*"
	printf 'pwd:%s\n' "$PWD"
} >"$SETUP_LOG"
if [[ -n ${SETUP_READ:-} ]]; then
	read -r answer
	printf 'stdin:%s\n' "$answer" >>"$SETUP_LOG"
fi
[[ -z ${SETUP_SLEEP:-} ]] || sleep "$SETUP_SLEEP"
exit "${SETUP_EXIT:-0}"
"""
manifest = ("%s  ./VERSION\n" % hashlib.sha256(version).hexdigest()).encode()
with tarfile.open(path, "w:gz", format=tarfile.PAX_FORMAT) as tar:
    def add(name, data=None, kind=tarfile.REGTYPE, link="", dir_mode=0o755):
        info = tarfile.TarInfo(name)
        info.type = kind
        info.linkname = link
        if kind == tarfile.DIRTYPE:
            info.mode = dir_mode
            tar.addfile(info)
        elif kind == tarfile.REGTYPE:
            info.size = len(data)
            info.mode = 0o644
            tar.addfile(info, io.BytesIO(data))
        else:
            info.mode = 0o777
            tar.addfile(info)
    add(prefix, kind=tarfile.DIRTYPE)
    if mode != "no-version":
        add(prefix + "VERSION", b"v1.6.1\n" if mode == "bad-version" else version)
    add(prefix + "MANIFEST", manifest)
    if mode != "no-setup":
        add(prefix + "setup.sh", setup_stub)
    if mode == "readonly-dir":
        add(prefix + "ro/", kind=tarfile.DIRTYPE, dir_mode=0o555)
        add(prefix + "ro/file", b"x")
    elif mode == "absolute":
        add("/tmp/escape.txt", b"x")
    elif mode == "dotdot":
        add(prefix + "../escape.txt", b"x")
    elif mode == "dotdot-end":
        add(prefix + "sub/..", kind=tarfile.DIRTYPE)
    elif mode == "prefix":
        add("other-dir/file.txt", b"x")
    elif mode == "bare-file":
        add("multica-squad-kit-v1.6.0", b"x")
    elif mode == "symlink":
        add(prefix + "link", kind=tarfile.SYMTYPE, link="/etc/passwd")
    elif mode == "hardlink":
        add(prefix + "hard", kind=tarfile.LNKTYPE, link=prefix + "VERSION")
    elif mode == "backslash":
        add(prefix + "a\\b.txt", b"x")
    elif mode == "control":
        add(prefix + "a\x07b.txt", b"x")
    elif mode == "non-ascii":
        add(prefix + "保-1/scene.md", b"x")
    elif mode == "printable":
        add(prefix + "space ~.txt", b"x")
    elif mode == "newline":
        add(prefix + "a\n" + prefix + "b.txt", b"x")
    elif mode == "fifo":
        add(prefix + "fifo", kind=tarfile.FIFOTYPE)
    elif mode not in ("none", "no-version", "bad-version", "no-setup"):
        raise SystemExit("unknown mode: " + mode)
PY
}

sha_of() {
	local out
	out=$(shasum -a 256 "$1")
	printf '%s' "${out%% *}"
}

new_case() {
	case_dir="$test_dir/$1"
	assets="$case_dir/assets"
	mkdir -p "$assets"
	make_archive "${2:-none}" "$assets/$asset"
	printf '#!/bin/sh\necho install\n' >"$assets/install.sh"
	write_sums "$(sha_of "$assets/$asset")"
}
write_sums() {
	printf '%s  %s\n%s  install.sh\n' "$1" "$asset" "$(sha_of "$assets/install.sh")" >"$assets/SHA256SUMS"
}

gh_out=$default_gh_out
stub_env() {
	mkdir -p "$case_dir/tmp"
	envs=(env -u BASH_ENV PATH="$test_dir/bin:$PATH" TMPDIR="$case_dir/tmp" GH_LOG="$case_dir/gh.log" GH_ASSETS="$assets"
		GH_VERSION_OUT="$gh_out" GH_VERSION_FAIL="${GH_VERSION_FAIL:-}" GH_FAIL_ON="${GH_FAIL_ON:-}"
		GH_DOWNLOAD_FAIL="${GH_DOWNLOAD_FAIL:-}" GH_DOWNLOAD_EMPTY="${GH_DOWNLOAD_EMPTY:-}"
		GH_LATEST="${GH_LATEST-$version}" GH_LATEST_FAIL="${GH_LATEST_FAIL:-}"
		TAR_LOG="$case_dir/tar.log" REAL_TAR="$real_tar" PLANT="${PLANT:-}" TAR_RAW_NAME="${TAR_RAW_NAME:-}"
		SETUP_LOG="$case_dir/setup.log" SETUP_EXIT="${SETUP_EXIT:-0}" SETUP_READ="${SETUP_READ:-}"
		SETUP_SLEEP="${SETUP_SLEEP:-}" SETUP_STARTED="${SETUP_STARTED:-}"
		FAKE_UNAME="${FAKE_UNAME:-}" REAL_UNAME="$real_uname")
}
reset_logs() {
	: >"$case_dir/gh.log"
	: >"$case_dir/tar.log"
	rm -f "$case_dir/setup.log"
}
run_install() {
	rc=0
	reset_logs
	stub_env
	(cd "$case_dir" && "${envs[@]}" bash "$root/install.sh" "$@") \
		>"$case_dir/out" 2>"$case_dir/err" <"${INSTALL_STDIN:-/dev/null}" || rc=$?
}
run_stdin() {
	local tty_mode=$1
	shift
	rc=0
	reset_logs
	stub_env
	(cd "$case_dir" && python3 -I "$root/tests/stdin-tty-run.py" "$tty_mode" "${INSTALL_SCRIPT:-$root/install.sh}" "${TTY_ANSWERS:-/dev/null}" \
		"$case_dir/out" "$case_dir/err" -- "${envs[@]}" bash -s -- "$@") || rc=$?
}
tar_extracts() { grep -c '^-xzf ' "$case_dir/tar.log" || true; }
not_run() {
	[[ ! -e $case_dir/setup.log ]] || {
		echo "セットアップが流れています" >&2
		exit 1
	}
	[[ -z $(ls -A "$case_dir/tmp") ]] || {
		echo "一時の置き場が残っています: $(ls -A "$case_dir/tmp")" >&2
		exit 1
	}
	[[ $(grep -c '^release download ' "$case_dir/gh.log" || true) -le 1 ]]
	[[ $(tar_extracts) == "${1:-0}" ]]
}
attest_calls() { grep -c '^attestation verify ' "$case_dir/gh.log" || true; }
expect_stop() {
	[[ $rc == "$1" ]] || {
		echo "終了コードが違います（${rc}、期待 $1）: $2" >&2
		exit 1
	}
	grep -qF -- "$2" "$case_dir/err" || {
		echo "理由が違います: $2" >&2
		exit 1
	}
}
no_extract() {
	[[ $(ls "$assets" | LC_ALL=C sort | tr '\n' ' ') == "SHA256SUMS install.sh $asset " ]]
	[[ ! -e $case_dir/multica-squad-kit-$version && ! -e $assets/multica-squad-kit-$version ]]
}

expected_call() {
	printf 'attestation verify %s --repo %s --signer-workflow %s/.github/workflows/release-assets.yml --source-ref refs/tags/%s --deny-self-hosted-runners\n' \
		"$1" "$repo_name" "$repo_name" "$version"
}
