#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/pre-release-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

kit="$test_dir/kit"
mkdir -p "$kit/tests" "$test_dir/bin"
cp "$root/tests/pre-release.sh" "$root/tests/pre-release-list.sh" "$kit/tests/"
touch "$kit/tests/release-test.sh" "$kit/tests/squad-serial-test.sh" "$kit/tests/squad-check-test.sh"
cat >"$kit/tests/pre-release-tests" <<'LIST'
all tests/release-test.sh
all tests/squad-serial-test.sh
macos tests/squad-*-test.sh
macos tests/squad-check-test.sh
LIST

cat >"$test_dir/bin/uname" <<'STUB'
#!/usr/bin/env bash
[[ $1 == -s ]] || exit 2
printf '%s\n' "$PRE_RELEASE_TEST_OS"
STUB
chmod +x "$test_dir/bin/uname"
cat >"$kit/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ ! ${SQUAD_KIT_TEST_SHARD+x} ]]
files=$(printf '%s\n' "$@" | LC_ALL=C sort | paste -sd ' ' -)
printf '%s %s\n' "${SQUAD_KIT_TEST_JOBS:-default}" "$files" >>"$PRE_RELEASE_TEST_CALLS"
if [[ ${SQUAD_KIT_TEST_JOBS-} == 1 ]]; then
	[[ $(command -v bash) == "$PRE_RELEASE_TEST_BASH" ]]
	exit "$PRE_RELEASE_TEST_SERIAL_STATUS"
fi
[[ ! ${SQUAD_KIT_TEST_JOBS+x} ]]
[[ $(command -v bash) == "$BASH" && $(readlink "$BASH") == /bin/bash ]]
exit "$PRE_RELEASE_TEST_MACOS_STATUS"
STUB

export PATH="$test_dir/bin:$PATH"
export PRE_RELEASE_TEST_BASH
PRE_RELEASE_TEST_BASH=$(command -v bash)
export PRE_RELEASE_TEST_CALLS="$test_dir/calls"
export PRE_RELEASE_TEST_SERIAL_STATUS=0 PRE_RELEASE_TEST_MACOS_STATUS=0

status=0
PRE_RELEASE_TEST_OS=Linux bash "$kit/tests/pre-release.sh" >"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ $status == 2 && ! -e $PRE_RELEASE_TEST_CALLS ]]
grep -qxF '出す前のテストは macOS で流してください' "$test_dir/err"
echo 'PASS pre-release: Darwin でなければテストを流さず 2 で終わる'

cat >"$test_dir/expected" <<'CALLS'
1 tests/release-test.sh tests/squad-serial-test.sh
default tests/squad-check-test.sh tests/squad-serial-test.sh
CALLS
run_pre_release() {
	local expected_status=$1 status=0
	: >"$PRE_RELEASE_TEST_CALLS"
	PRE_RELEASE_TEST_OS=Darwin SQUAD_KIT_TEST_JOBS=7 SQUAD_KIT_TEST_SHARD=1/2 \
		bash "$kit/tests/pre-release.sh" || status=$?
	[[ $status == "$expected_status" ]]
	diff -u "$test_dir/expected" "$PRE_RELEASE_TEST_CALLS"
	[[ -z $(find "$kit/tmp" -mindepth 1 -print) ]]
}
run_pre_release 0
echo 'PASS pre-release: all は並列 1、macos は /bin/bash と既定の並列数で流し、両方に当たるファイルは両方で流す'

PRE_RELEASE_TEST_SERIAL_STATUS=3 run_pre_release 3
PRE_RELEASE_TEST_MACOS_STATUS=4 run_pre_release 4
echo 'PASS pre-release: どちらの手順の失敗も終了コードに反映する'
