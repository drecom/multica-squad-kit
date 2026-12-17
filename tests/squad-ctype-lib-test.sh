#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
lib="$root/common/monitor/squad-ctype-lib"

fail() {
	echo "FAIL $*" >&2
	exit 1
}

without_locale() {
	env -u LANG -u LC_ALL -u LC_CTYPE -u LC_COLLATE -u LC_TIME "$@"
}

result=$(without_locale bash -c 'set -euo pipefail; . "$1"; s=あ; echo ${#s}; locale charmap' _ "$lib")
[[ $result == $'1\nUTF-8' ]] || fail "bash から読んだとき: $result"
result=$(without_locale /bin/sh -c 'set -eu; . "$1"; locale charmap' _ "$lib")
[[ $result == UTF-8 ]] || fail "sh から読んだとき: $result"
echo 'PASS ctype-lib: ロケールのない環境では、読んだシェルと子のプロセスが UTF-8 になる'

report='set -eu; . "$1"; echo "${LANG-未設定}|${LC_ALL-未設定}|${LC_CTYPE-未設定}|${LC_COLLATE-未設定}|${LC_TIME-未設定}"'
for shell in bash /bin/sh; do
	for pair in 'LANG C|未設定|未設定' 'LC_ALL 未設定|C|未設定' 'LC_CTYPE 未設定|未設定|C'; do
		name=${pair%% *}
		result=$(without_locale "$name=C" "$shell" -c "$report" _ "$lib")
		[[ $result == "${pair#* }|未設定|未設定" ]] || fail "$shell で $name があるとき: $result"
	done
	result=$(without_locale "$shell" -c "$report" _ "$lib")
	[[ $result == '未設定|未設定|C.UTF-8|未設定|未設定' || $result == '未設定|未設定|en_US.UTF-8|未設定|未設定' ]] ||
		fail "$shell でロケールがないとき: $result"
done
echo 'PASS ctype-lib: 呼ぶ側のロケールは残し、LC_CTYPE のほかは設定しない'

mkdir "$test_dir/ascii" "$test_dir/second" "$test_dir/empty"
printf '#!/bin/sh\necho ANSI_X3.4-1968\n' >"$test_dir/ascii/locale"
printf '#!/bin/sh\nif [ "$LC_CTYPE" = en_US.UTF-8 ]; then echo UTF-8; else echo ANSI_X3.4-1968; fi\n' >"$test_dir/second/locale"
chmod +x "$test_dir/ascii/locale" "$test_dir/second/locale"
unset_report='set -eu; . "$1"; echo "$?|${LC_CTYPE-未設定}"'
for shell in "$(command -v bash)" /bin/sh; do
	for path in "$test_dir/ascii:$PATH" "$test_dir/empty"; do
		result=$(without_locale PATH="$path" "$shell" -c "$unset_report" _ "$lib" 2>"$test_dir/err") ||
			fail "$shell が失敗して終わりました: $(cat "$test_dir/err")"
		[[ $result == '0|未設定' && ! -s $test_dir/err ]] ||
			fail "$shell で UTF-8 の候補がないとき: $result $(cat "$test_dir/err")"
	done
done
echo 'PASS ctype-lib: UTF-8 の候補がないときは、何も設定せず、何も出さない'

result=$(without_locale PATH="$test_dir/second:$PATH" /bin/sh -c "$unset_report" _ "$lib")
[[ $result == '0|en_US.UTF-8' ]] || fail "C.UTF-8 が使えないとき: $result"
echo 'PASS ctype-lib: C.UTF-8 が使えないときは en_US.UTF-8 を使う'

lib_dir=$test_dir
source "$root/tests/review-next-decide-common.sh"
trap 'code=$?; rm -rf "$lib_dir"; arg_limit_finish "$code" "$test_dir"' EXIT

approval_line() {
	reset
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
	add dv-approved orchestrator "設計の確認: 通った $1" ""
	printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
	echo 0 >"$test_dir/dv-status"
}

mkdir "$lib_dir/record" "$lib_dir/python"
: >"$lib_dir/decide-charmap"
: >"$lib_dir/task-id-charmap"
printf '#!/bin/sh\nlocale charmap >>"%s/decide-charmap"\nexec "%s/bin/multica" "$@"\n' "$lib_dir" "$test_dir" >"$lib_dir/record/multica"
printf '#!/bin/sh\nlocale charmap >>"%s/task-id-charmap"\n' "$lib_dir" >"$lib_dir/python/python3"
chmod +x "$lib_dir/record/multica" "$lib_dir/python/python3"
approval_line 'claude-principal、codex-principal 0123456789ab'
(
	export PATH="$lib_dir/record:$PATH"
	unset LANG LC_ALL LC_CTYPE LC_COLLATE LC_TIME
	run final-1
)
without_locale PATH="$lib_dir/python:$PATH" /bin/sh "$root/common/monitor/squad-task-id"
result="decide: $(sort -u "$lib_dir/decide-charmap")"$'\n'"task-id: $(cat "$lib_dir/task-id-charmap")"
[[ $result == $'decide: UTF-8\ntask-id: UTF-8' ]] || fail "ロケールのない環境で入口が呼んだコマンドの locale charmap: $result"
echo 'PASS ctype-lib: ロケールのない環境で入口を呼ぶと、入口が呼ぶコマンドは UTF-8 で動く'

for name in squad-dependabot-merge squad-dispatch-pick squad-pr-link squad-pr-watch squad-review-next squad-review-wait \
	squad-run-cut squad-task-post squad-task-read squad-task-state squad-usage-check squad-usage-read squad-usage-wait; do
	result=$(sed -n '/^set -euo pipefail$/{n;p;q;}' "$root/common/monitor/$name")
	[[ $result == 'source "$(dirname "${BASH_SOURCE[0]}")/squad-ctype-lib"' ]] || fail "$name がヘッダーの直後で読み込まない: $result"
done
sh_load=$'if [ -n "$(sed -n \'/^# multica-squad-kit-managed$/p\' "$bin_dir/squad-ctype-lib" 2>/dev/null)" ]; then\n\t. "$bin_dir/squad-ctype-lib"\nfi'
for name in squad-preflight squad-task-id; do
	result=$(awk 'p { print; if (++n == 3) exit } /^bin_dir=/ { p = 1 }' "$root/common/monitor/$name")
	[[ $result == "$sh_load" ]] || fail "$name が bin_dir の直後で読み込まない: $result"
done
echo 'PASS ctype-lib: 入口の 15 本は、ヘッダーの直後にライブラリを読み込む'

mkdir "$lib_dir/unmarked"
cp "$root/common/monitor/squad-task-id" "$lib_dir/unmarked/"
printf ': >"%s/sourced"\n' "$lib_dir" >"$lib_dir/unmarked/squad-ctype-lib"
PATH="$lib_dir/python:$PATH" /bin/sh "$lib_dir/unmarked/squad-task-id"
[[ ! -e $lib_dir/sourced ]] || fail 'squad-task-id がマークのない squad-ctype-lib を読み込んだ'
echo 'PASS ctype-lib: squad-task-id は、マークのない squad-ctype-lib を読み込まない'

export PATH="$lib_dir/ascii:$PATH"
unset LANG LC_ALL LC_CTYPE LC_COLLATE LC_TIME
approval_line 'claude-principal、codex-principal 0123456789ab'
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n'* ]] || fail "「、」の行でマージを頼まない: $(<"$test_dir/out")"
approval_line 'claude-principal　codex-principal 0123456789ab'
run final-1
expect_leader '設計の確認の行を読めない'
echo 'PASS ctype-lib: UTF-8 のロケールが使えなくても、decide は「、」の行を読み、全角空白の行で止まる'
