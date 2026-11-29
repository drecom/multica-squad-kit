# README の導入手順を、スタブの curl・gh と配布物で確認するための準備。
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/install-command.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then for log in "$test_dir"/*/out "$test_dir"/*/err; do [[ -f $log ]] && { echo "--- $log" >&8; cat "$log" >&8; }; done; fi; rm -rf -- "$test_dir"' EXIT
real_mktemp=$(command -v mktemp)
version=v1.6.0
asset=multica-squad-kit-$version.tar.gz
repo_name=drecom/multica-squad-kit
default_gh_out=$'gh version 2.102.0 (2026-01-01)'

# README.md から、1 行のコマンドと、手動の手順のコードブロックを取り出す。
python3 -I - "$root/README.md" "$test_dir/oneline.sh" "$test_dir/manual.sh" <<'PY'
import re
import sys

readme, oneline_path, manual_path = sys.argv[1:4]
text = open(readme, encoding="utf-8").read()
blocks = re.findall(r"^[ ]*```bash\n(.*?)^[ ]*```$", text, re.S | re.M)
oneline = [b for b in blocks if b.lstrip().startswith("curl ")]
assert len(oneline) == 1, "1 行のコマンドのブロックが 1 つではありません"
lines = oneline[0].splitlines()
assert len(lines) == 1, "1 行のコマンドが複数の行に分かれています"
assert lines[0].strip() == "curl -fsSL https://github.com/drecom/multica-squad-kit/releases/latest/download/install.sh | bash", "1 行のコマンドが設計と違います"
assert "bash -s --" in text, "バージョンと拡張の渡し方（bash -s --）が README にありません"
section = text.split("\n## 手動の手順\n", 1)[1].split("\n## ", 1)[0]
manual = re.findall(r"^[ ]*```bash\n(.*?)^[ ]*```$", section, re.S | re.M)
assert len(manual) >= 8, "手動の手順のコードブロックが足りません"
with open(oneline_path, "w", encoding="utf-8") as out:
    out.write(lines[0].strip() + "\n")
with open(manual_path, "w", encoding="utf-8") as out:
    out.write("".join("\n".join(l.strip() for l in b.splitlines()) + "\n" for b in manual))
PY

# スタブの gh は、呼び方を GH_LOG に 1 行で残す。release view は GH_LATEST の最新のタグを出し（GH_LATEST_FAIL で失敗）、
# release download は --pattern のファイルを GH_ASSETS から --dir へ写し、attestation verify は GH_FAIL_ON の名前のファイルだけ失敗する。
mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/gh" <<'STUB'
#!/bin/bash
echo "$*" >>"$GH_LOG"
if [[ ${1:-} == --version ]]; then
	[[ -z ${GH_VERSION_FAIL:-} ]] || exit 1
	printf '%s\n' "$GH_VERSION_OUT"
	exit 0
fi
if [[ ${1:-} == release && ${2:-} == view ]]; then
	[[ -z ${GH_LATEST_FAIL:-} ]] || {
		echo 'stub: no release' >&2
		exit 1
	}
	printf '%s\n' "$GH_LATEST"
	exit 0
fi
if [[ ${1:-} == release && ${2:-} == download ]]; then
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
	if [[ ${3:-} == */"${GH_FAIL_ON:-}" ]]; then
		echo 'stub: attestation failed' >&2
		exit 1
	fi
	exit 0
fi
exit 1
STUB
# スタブの curl は、受けた引数を CURL_LOG に残し、最新の Release の入口の URL だけに、置き場の install.sh を返す。
# CURL_FAIL は HTTP の誤り（-f で本文なしの 22）、CURL_MODE=trunc は最後の閉じ括弧を欠いた入口、cut は main の関数の途中で切れた入口、mid は最後の呼び出しの `main` まででバイトの途中で切れた入口を返す。
cat >"$test_dir/bin/curl" <<'STUB'
#!/bin/bash
echo "$*" >>"$CURL_LOG"
[[ $# -eq 2 && $1 == -fsSL && $2 == "$CURL_URL" ]] || {
	echo "stub: unexpected curl call: $*" >&2
	exit 2
}
[[ -z ${CURL_FAIL:-} ]] || {
	echo 'curl: (22) The requested URL returned error: 404' >&2
	exit 22
}
case ${CURL_MODE:-} in
trunc) sed '$d' "$GH_ASSETS/install.sh" ;;
cut) head -n "$CURL_CUT_LINES" "$GH_ASSETS/install.sh" ;;
mid) { sed '$d' "$GH_ASSETS/install.sh" | sed '$d'; printf '\tmain'; } ;;
*) cat "$GH_ASSETS/install.sh" ;;
esac
STUB
# 引数なしの mktemp -d は、macOS で TMPDIR の下に作らないので、テストの置き場の下に作らせる。
cat >"$test_dir/bin/mktemp" <<'STUB'
#!/bin/bash
[[ $# -eq 1 && $1 == -d ]] || exec "$REAL_MKTEMP" "$@"
exec "$REAL_MKTEMP" -d "$MK_ROOT/d.XXXXXX"
STUB
# 手順の閲覧は、端末のないテストでは中身をそのまま出す。
cat >"$test_dir/bin/less" <<'STUB'
#!/bin/bash
cat "$@"
STUB
chmod +x "$test_dir/bin/gh" "$test_dir/bin/curl" "$test_dir/bin/mktemp" "$test_dir/bin/less"

# 配布物（展開した setup.sh は、受けた引数と流した場所を SETUP_LOG に残すスタブ）。
make_archive() {
	python3 -I - "$1" <<'PY'
import hashlib
import io
import sys
import tarfile

prefix = "multica-squad-kit-v1.6.0/"
version = b"v1.6.0\n"
setup_stub = br"""#!/bin/bash
{
	printf 'args:%s\n' "$*"
	printf 'pwd:%s\n' "$PWD"
} >"$SETUP_LOG"
if [[ -n ${SETUP_READ:-} ]]; then
	read -r answer
	printf 'stdin:%s\n' "$answer" >>"$SETUP_LOG"
fi
exit 0
"""
manifest = ("%s  ./VERSION\n" % hashlib.sha256(version).hexdigest()).encode()
with tarfile.open(sys.argv[1], "w:gz", format=tarfile.PAX_FORMAT) as tar:
    info = tarfile.TarInfo(prefix)
    info.type = tarfile.DIRTYPE
    info.mode = 0o755
    tar.addfile(info)
    for name, data in (("VERSION", version), ("MANIFEST", manifest), ("setup.sh", setup_stub)):
        info = tarfile.TarInfo(prefix + name)
        info.size = len(data)
        info.mode = 0o644
        tar.addfile(info, io.BytesIO(data))
PY
}
sha_of() {
	local out
	out=$(shasum -a 256 "$1")
	printf '%s' "${out%% *}"
}
# new_case <名前>: 置き場（配布物、本物の install.sh、SHA256SUMS）を作る。SHA256SUMS は今の配布物と合う。
new_case() {
	case_dir="$test_dir/$1"
	assets="$case_dir/assets"
	mkdir -p "$assets" "$case_dir/mk"
	make_archive "$assets/$asset"
	cp "$root/install.sh" "$assets/install.sh"
	printf '%s  %s\n%s  install.sh\n' "$(sha_of "$assets/$asset")" "$asset" "$(sha_of "$assets/install.sh")" >"$assets/SHA256SUMS"
}

# run_script <シェル> <コマンドの種類: c か e> <ファイルの中身: 1 つの文字列か、ファイル> : 終了コードを rc に置く。
# 1 行のコマンド（c）は、擬似端末の中で -c で流す。TTY_MODE=notty のときは制御端末のない新しいセッションで流す。
# 擬似端末の入力には、TTY_ANSWERS のファイルの中身を送る（セットアップが端末から読む）。
# 手動の手順（e）は、端末なしで -e のスクリプトで流す（手順は、失敗したらそこで止める）。
# 実行環境の BASH_ENV が PATH の先頭へ本物の gh を戻すことがあるので、外して、スタブを先に選ばせる。
gh_out=$default_gh_out
latest=$version
curl_url=https://github.com/$repo_name/releases/latest/download/install.sh
run_script() {
	local shell=$1 kind=$2 body=$3 flags=() envs
	[[ $shell != zsh ]] || flags=(-f)
	rc=0
	: >"$case_dir/gh.log"
	: >"$case_dir/curl.log"
	rm -f "$case_dir/setup.log"
	rm -rf "$case_dir/mk" && mkdir -p "$case_dir/mk"
	envs=(env -u BASH_ENV PATH="$test_dir/bin:$PATH" TMPDIR="$case_dir/mk" MK_ROOT="$case_dir/mk" REAL_MKTEMP="$real_mktemp"
		GH_LOG="$case_dir/gh.log" GH_ASSETS="$assets" GH_VERSION_OUT="$gh_out" GH_VERSION_FAIL="${GH_VERSION_FAIL:-}"
		GH_LATEST="$latest" GH_LATEST_FAIL="${GH_LATEST_FAIL:-}" GH_FAIL_ON="${GH_FAIL_ON:-}" SETUP_LOG="$case_dir/setup.log" SETUP_READ="${SETUP_READ:-}"
		CURL_LOG="$case_dir/curl.log" CURL_URL="$curl_url" CURL_FAIL="${CURL_FAIL:-}" CURL_MODE="${CURL_MODE:-}" CURL_CUT_LINES="${CURL_CUT_LINES:-}")
	if [[ $kind == c ]]; then
		(cd "$case_dir" && python3 -I "$root/tests/stdin-tty-run.py" "${TTY_MODE:-tty}" /dev/null "${TTY_ANSWERS:-/dev/null}" \
			"$case_dir/out" "$case_dir/err" -- "${envs[@]}" "$shell" ${flags[@]+"${flags[@]}"} -c "$body") || rc=$?
	else
		(cd "$case_dir" && "${envs[@]}" "$shell" ${flags[@]+"${flags[@]}"} -e "$body") >"$case_dir/out" 2>"$case_dir/err" </dev/null || rc=$?
	fi
}
oneline=$(<"$test_dir/oneline.sh")
shells=(bash)
if command -v zsh >/dev/null; then
	shells+=(zsh)
else
	echo 'zsh がないので、zsh のケースを飛ばします（CI では両 OS に zsh がある）'
fi

fail() {
	echo "$*" >&2
	exit 1
}
# calls <接頭辞>: gh の呼び方のうち、接頭辞で始まるものの数。
calls() { grep -c "^$1" "$case_dir/gh.log" || true; }
# normalized_attestations: attestation verify の行から、置き場のパスを外して並べる。
normalized_attestations() {
	sed -n 's|^attestation verify [^ ]*/\([^/ ]*\) |attestation verify \1 |p' "$case_dir/gh.log"
}
specs=" --repo $repo_name --signer-workflow $repo_name/.github/workflows/release-assets.yml --source-ref refs/tags/$version --deny-self-hosted-runners"
not_started() {
	[[ ! -e $case_dir/setup.log ]] || fail "セットアップが流れています"
	! grep -q '取得します' "$case_dir/out" || fail "入口のスクリプトが流れています"
}

# setup_not_run: 証明の失敗のように、取得を始めたあとで止まったときに、セットアップが流れていない。
setup_not_run() { [[ ! -e $case_dir/setup.log ]] || fail "セットアップが流れています"; }

# curl_calls: スタブの curl の呼び方の数。
curl_calls() { grep -c . "$case_dir/curl.log" || true; }
# nothing_ran: 入口が何も取らず、何も流していない（切れた入口と、curl の失敗のとき）。
nothing_ran() {
	[[ ! -s $case_dir/gh.log ]] || fail "gh が呼ばれています: $(<"$case_dir/gh.log")"
	not_started
}
# one_line_args <末尾の引数>: README の 1 行のコマンドの末尾の bash に、bash -s -- のあとの引数を足したもの。
one_line_args() { printf '%s' "${oneline%| bash}| bash -s -- $1"; }
