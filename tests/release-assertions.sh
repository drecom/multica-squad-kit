#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/release.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then for log in "$test_dir"/*/out "$test_dir"/*/err "$test_dir"/*/gh.log; do [[ -f $log ]] && { echo "--- $log" >&8; cat "$log" >&8; }; done; fi; rm -rf -- "$test_dir"' EXIT
source "$root/tests/release-test-lib.sh"

printf 'y\n' >"$test_dir/answer-y"
printf 'n\n' >"$test_dir/answer-n"
printf '\n' >"$test_dir/answer-empty"
: >"$test_dir/answer-eof"
printf 'yes\n' >"$test_dir/answer-yes"

log_count() { grep -c -- "$1" "$case_dir/gh.log" || true; }
log_has() { [[ -f $case_dir/gh.log ]] && grep -q -- "$1" "$case_dir/gh.log"; }
log_lacks() { [[ ! -f $case_dir/gh.log ]] || ! grep -q -- "$1" "$case_dir/gh.log"; }
before_in_log() {
	local a b
	a=$(grep -n -m1 -- "$1" "$case_dir/gh.log" | cut -d: -f1 || true)
	b=$(grep -n -m1 -- "$2" "$case_dir/gh.log" | cut -d: -f1 || true)
	[[ -n $a && -n $b && $a -lt $b ]]
}
no_write() { log_lacks '^release \(create\|edit\|delete\|upload\)\|^workflow run\|^api -X\|^api --method'; }
no_download() { log_lacks 'releases/assets/'; }
no_tag() { [[ -z $(git -C "$work" tag) && -z $(git -C "$bare" tag) ]]; }
no_leftover() { [[ -z $(ls -A "$case_dir/tmp") ]]; }

draft_note="      → ${published_url}"
step_names=(
	'タグを作って push する'
	'下書きの Release を作る'
	'発行のワークフローに配布物を作らせ、終わるまで待つ'
	'配布物を検証する'
	'Release を公開する'
)
steps_expected() {
	local first=$1
	while [[ $first -le 5 ]]; do
		printf '  ○ %s\n' "${step_names[$((first - 1))]}"
		first=$((first + 1))
	done
}
expect_steps() {
	[[ $(grep '^  ○ ' "$case_dir/out") == "$(steps_expected "$1")" ]]
}
expect_headings() {
	local first=$1 pattern= expected actual
	expected=$(
		while [[ $first -le 5 ]]; do
			printf '%s\n' "${step_names[$((first - 1))]}"
			first=$((first + 1))
		done
	)
	first=$1
	while [[ $first -le 5 ]]; do
		pattern="$pattern${pattern:+|}${step_names[$((first - 1))]}"
		first=$((first + 1))
	done
	actual=$(grep -E "^  ✔ ($pattern)( |\$)" "$case_dir/out" | sed -E 's/^  ✔ //; s/  +.*$//')
	[[ $actual == "$expected" ]]
	! grep -qE '^\[[0-9]/[0-9]\] ' "$case_dir/out"
}
expect_command_output() {
	python3 - "$case_dir/err" "$1" "$2" <<'PY'
from pathlib import Path
import sys
output = Path(sys.argv[1]).read_bytes()
command, raw = sys.argv[2:]
start = f'$ {command}\n'.encode()
body = Path(raw).read_bytes()
if body and not body.endswith(b'\n'):
    body += b'\n'
at = output.index(start)
assert output[at + len(start):].startswith(body)
assert at + len(start) + len(body) <= output.index('エラー:'.encode())
assert '出力 ここから'.encode() not in output and '出力 ここまで'.encode() not in output
PY
}
expect_verify_rows() {
	local expected
	expected=$(
		printf '      ✔ タグの install.sh    証明  チェックサム  tar.gz の中の一覧\n'
		printf '      ✔ 配布物の install.sh  証明  SHA256SUMS の行  タグの install.sh\n'
		printf '      ✔ 配布物の中身         git archive v1.6.0\n'
		printf '      ✔ 証明                 配布物  SHA256SUMS\n'
	)
	[[ $(grep '^      ✔ ' "$case_dir/out") == "$expected" ]]
	! grep -qF '展開も実行もしていません' "$case_dir/out" "$case_dir/err"
	! grep -qF '確認が通りました' "$case_dir/out" "$case_dir/err"
}
expect_summary() {
	local run_line expected
	run_line=$3
	[[ -n $run_line ]] || run_line='! 発行のワークフローの実行が見つかりません。GitHub の Actions の画面で確認してください。'
	expected=$(
		printf '\n✔ v1.6.0  %s\n' "$2"
		printf '  %s\n\n' "$1"
		printf '  multica-squad-kit-v1.6.0.tar.gz\n  install.sh\n  SHA256SUMS\n  multica-squad-kit-v1.6.0.sigstore.json\n\n'
		printf '  %s\n' "$run_line"
	)
	[[ $(tail -n 10 "$case_dir/out") == "$expected" ]]
	grep -qE '^  ✔ Release を公開する$' "$case_dir/out"
}
expect_screen() {
	local head12 commit12
	head12=$(git -C "$work" rev-parse HEAD)
	head12=${head12:0:12}
	commit12=${3:0:12}
	local expected
	expected=$(
		if (($4 <= 3)); then
			printf 'タグを付ける前に、配布物を作って確認します（検証の 9）。\n'
		fi
		printf '  ✔ 道具              git gh tar shasum diff cmp  gh 2.102.0  2.102.0 以上\n'
		printf '  ✔ 場所              example/kit  main\n'
		printf '  ✔ 未コミットの変更  なし\n'
		printf '  ✔ origin/main       %s\n' "$head12"
		printf '  ✔ バージョン        VERSION v1.6.0  CHANGELOG.md v1.6.0\n'
		printf '  ✔ タグと Release    %s\n' "$2"
		printf '\n'
		while IFS= read -r line; do
			if [[ -n $line ]]; then printf '  │ %s\n' "$line"; else printf '  │\n'; fi
		done <<<"$notes_expected"
		printf '\n  v1.6.0  example/kit\n  %s  Release content\n\n' "$commit12"
		steps_expected "$4"
	)
	[[ $(cat "$case_dir/out") == "$expected" ]]
	grep -qF '公開しますか [y/N]: ' "$case_dir/err"
}

expect_stop_keep() {
	local before
	before=$(snapshot)
	run_release "$test_dir/answer-y"
	[[ $rc == 1 ]]
	no_write
	no_download
	[[ $(snapshot) == "$before" ]]
	grep -qF "$1" "$case_dir/err"
	! grep -qF '公開しますか' "$case_dir/err"
	! grep -qF '✔ 道具' "$case_dir/out"
}
expect_stop() {
	expect_stop_keep "$1"
	no_tag
}
