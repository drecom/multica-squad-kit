#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/audit-targets.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

sandbox=$test_dir/repo
mkdir -p "$sandbox/scripts" "$sandbox/tests" "$sandbox/vm" "$sandbox/lib" "$sandbox/common" "$sandbox/.github/workflows"
cp "$root/scripts/check.sh" "$root/scripts/check-comments.py" "$sandbox/scripts/"
cp "$root/tests/check-audit-targets.py" "$sandbox/tests/"
cp "$root/vm/wsl.ps1" "$sandbox/vm/"
: >"$sandbox/setup.sh"
: >"$sandbox/install.sh"
git -C "$sandbox" init -q
printf 'jobs:\n  a:\n    steps:\n      - uses: actions/cache@0000000000000000000000000000000000000000\n      - uses: actions/checkout@0000000000000000000000000000000000000000\n' >"$sandbox/.github/workflows/a.yml"
printf 'actions/cache\tGitHub Actions\t.github/workflows/\nactions/checkout\tGitHub Actions\t.github/workflows/\n' >"$sandbox/tests/audit-targets.tsv"
table=$(cat "$sandbox/tests/audit-targets.tsv")

fail() {
	echo "FAIL audit-targets: $1" >&2
	[ ! -s "$test_dir/out" ] || cat "$test_dir/out" >&2
	exit 1
}
run() {
	rc=0
	(cd "$sandbox" && git add -A && bash scripts/check.sh) >"$test_dir/out" 2>&1 || rc=$?
}
expect_pass() {
	run
	[ "$rc" -eq 0 ] || fail "$1: 終了コードが 0 でない（${rc}）"
	grep -q '^PASS audit-targets:' "$test_dir/out" || fail "$1: PASS の行がない"
}
expect_fail() {
	run
	[ "$rc" -ne 0 ] || fail "$1: 終了コードが 0 のまま"
	grep -qxF -- "$2" "$test_dir/out" || fail "$1: 行がない: $2"
}

expect_pass '表と宣言が合う'
echo 'PASS audit-targets: 表と宣言が合うと、構文の確認が通り PASS の行を出す'

printf '%s\n' "${table#*$'\n'}" >"$sandbox/tests/audit-targets.tsv"
expect_fail '表から 1 行を消した' '不足: actions/cache（宣言にあるが、正本の表にない）'
echo 'PASS audit-targets: 表から消した依存は、不足の行に名前が出て失敗する'

printf '%s\nactions/stale\tGitHub Actions\t.github/workflows/\n' "$table" >"$sandbox/tests/audit-targets.tsv"
expect_fail '宣言にない行を足した' '余り: actions/stale（正本の表にあるが、宣言にない）'
echo 'PASS audit-targets: 宣言にない依存の行は、余りの行に名前が出て失敗する'

printf '%s\n' "$table" >"$sandbox/tests/audit-targets.tsv"
printf '{}\n' >"$sandbox/package.json"
expect_fail '未対応の宣言を置いた' '未対応の宣言: package.json（読み方を足してください）'
echo 'PASS audit-targets: 未対応の宣言は、パスが出て失敗する'
rm "$sandbox/package.json"

expect_pass '元に戻した'
echo 'PASS audit-targets: 元に戻すと、また通る'
