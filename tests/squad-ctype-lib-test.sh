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
