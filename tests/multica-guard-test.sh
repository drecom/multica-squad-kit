#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/multica-guard-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/guard-bin" "$test_dir/real-bin" "$test_dir/stdin-tmp"
cp "$root/common/guard/multica" "$test_dir/guard-bin/multica"
export MULTICA_GUARD_TEST_DIR="$test_dir"
export TMPDIR="$test_dir/stdin-tmp"
export PATH="$test_dir/guard-bin:$test_dir/real-bin:$PATH"

cat >"$test_dir/real-bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\0' "$@" >"$MULTICA_GUARD_TEST_DIR/real-args"
cat >"$MULTICA_GUARD_TEST_DIR/real-stdin"
EOF
chmod +x "$test_dir/guard-bin/multica" "$test_dir/real-bin/multica"

unsafe='../private-secret.txt'
escaped_body='1 行目\n2 行目\n'"$unsafe"
printf '1 行目\n2 行目\n%s\n' "$unsafe" >"$test_dir/body"
printf 'https://example.invalid/projects/list\nreviewer/image.png\n./setup.sh\n' >"$test_dir/allowed"
printf 'https://example.invalid/projects/list\nreviewer/image.png\n\000\377\n\n' >"$test_dir/allowed-stdin"
printf '%s\000\n' "$unsafe" >"$test_dir/binary.png"

assert_block() {
	local location=$1 input=$2 status=0
	shift 2
	rm -f -- "$test_dir/real-args" "$test_dir/real-stdin"
	multica "$@" <"$input" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ $status == 1 && ! -e $test_dir/real-args && ! -e $test_dir/real-stdin && ! -s $test_dir/out ]]
	if ! grep -Fq "multica のガード: $location" "$test_dir/err"; then
		cat "$test_dir/err" >&2
		return 1
	fi
	grep -Fq '親をたどる記法（点 2 つのすぐあとにスラッシュ）' "$test_dir/err"
	grep -Fq '理由: 接続先の WAF が、パスをたどる攻撃に見えるこの記法を含む要求を止め、CLI は権限のエラーとして出す。' "$test_dir/err"
	grep -Fq '書き直し方: 記法を外して送り直す。リポジトリのパスはルートから、省略した URL のパスは先頭から書く。直せない出力は、記法を言葉に置き換え、置き換えたことを書き添える。' "$test_dir/err"
	if grep -Fq -e '../' -e 'private-secret.txt' "$test_dir/err"; then
		echo 'FAIL multica guard: 診断に検査した行の中身が出た' >&2
		return 1
	fi
	[[ -z $(find "$TMPDIR" -type f -print) ]]
}

assert_pass() {
	local input=$1
	shift
	rm -f -- "$test_dir/real-args" "$test_dir/real-stdin"
	printf '%s\0' "$@" >"$test_dir/expected-args"
	multica "$@" <"$input" >"$test_dir/out" 2>"$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $test_dir/err ]]
	cmp "$test_dir/expected-args" "$test_dir/real-args"
	cmp "$input" "$test_dir/real-stdin"
	[[ -z $(find "$TMPDIR" -type f -print) ]]
}

for action in add update; do
	assert_block '本文の 3 行目に' /dev/null issue comment "$action" 123 --content "$(cat "$test_dir/body")"
	assert_block '本文の 3 行目に' /dev/null issue comment "$action" 123 --content="$escaped_body"
	assert_block '本文の 3 行目に' /dev/null issue comment "$action" 123 --content-file="$test_dir/body"
	assert_block '本文の 3 行目に' "$test_dir/body" issue comment "$action" 123 --content-stdin=true
done
assert_block '本文の 1 行目に' /dev/null --profile issue --server-url=https://example.invalid \
	--workspace-id comment issue comment add 123 --content="$unsafe"
assert_block '本文の 1 行目に' /dev/null --profile=development issue comment add 123 --content "$unsafe"
echo 'PASS multica guard: コメントの追加と更新で、本文を渡す 3 つの形を検査する'

for action in create update; do
	issue_args=(issue "$action")
	if [[ $action == update ]]; then issue_args+=(123); fi
	assert_block 'タイトルの 1 行目に' /dev/null "${issue_args[@]}" --title "$unsafe"
	assert_block '説明の 1 行目に' /dev/null "${issue_args[@]}" --title safe --description="$unsafe"
	assert_block '説明の 3 行目に' /dev/null "${issue_args[@]}" --title safe --description="$escaped_body"
	assert_block '説明の 3 行目に' /dev/null "${issue_args[@]}" --title safe --description-file "$test_dir/body"
	assert_block '説明の 3 行目に' "$test_dir/body" "${issue_args[@]}" --title safe --description-stdin
	assert_block '添付 body の 3 行目に' /dev/null "${issue_args[@]}" --title safe \
		--attachment "$test_dir/allowed,$test_dir/body"
done
echo 'PASS multica guard: タスクの作成と更新で、タイトル・説明・添付を検査する'

assert_block '添付 body の 3 行目に' /dev/null issue comment add 123 \
	--content safe --attachment "$test_dir/allowed" --attachment="$test_dir/body"
cp "$test_dir/body" "$test_dir/body,copy"
assert_block '添付 body,copy の 3 行目に' /dev/null issue comment add 123 \
	--attachment "$test_dir/body,copy"
assert_block '添付 body,copy の 3 行目に' /dev/null issue update 123 \
	--attachment "$test_dir/allowed,\"$test_dir/body,copy\""
for sample in 'docs/../README.md' '.../docs/README.md'; do
	printf '\377%s\n' "$sample" >"$test_dir/non-utf8"
	assert_block '本文の 1 行目に' /dev/null issue comment add 123 --content "$sample"
	assert_block '添付 non-utf8 の 1 行目に' /dev/null issue comment add 123 \
		--content safe --attachment="$test_dir/non-utf8"
done
echo 'PASS multica guard: 途中の記法も点 3 つの形も、本文と添付で送信前に止める'

printf '%s\n' "$unsafe $unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" >"$test_dir/many-lines"
assert_block '本文の 1、2、3、4、5 行目（ほか 2 件）に' /dev/null issue comment add 123 \
	--content-file "$test_dir/many-lines" --attachment "$test_dir/body"
grep -Fq '添付 body の 3 行目に' "$test_dir/err"
[[ $(grep -c '^理由:' "$test_dir/err") == 1 && $(grep -c '^書き直し方:' "$test_dir/err") == 1 ]]
echo 'PASS multica guard: 送り先ごとに最初の 5 行を出し、残りは件数で示す'

assert_pass "$test_dir/allowed-stdin" --profile development issue comment add 123 --content-stdin \
	--attachment "$test_dir/allowed" --attachment "$test_dir/binary.png"
assert_pass "$test_dir/allowed" issue update 123 --title '/projects/list' --description-stdin \
	--attachment "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content "$(cat "$test_dir/allowed")" \
	--attachment "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content-file "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content-file "$test_dir/missing" --attachment "$test_dir/missing"
assert_pass "$test_dir/body" issue comment add 123 --content safe --content-stdin=false
assert_pass /dev/null issue create --title safe --property "Note=$unsafe"
assert_pass "$test_dir/body" issue list --content "$unsafe" --content-stdin
assert_pass "$test_dir/body" daemon start
echo 'PASS multica guard: 通す場合はすべての引数と標準入力をそのまま渡す'

status=0
PATH="$test_dir/guard-bin:/usr/bin:/bin" multica issue list >"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ $status == 1 && ! -s $test_dir/out ]]
grep -Fxq 'multica のガード: 本物の multica が PATH に見つからない' "$test_dir/err"
echo 'PASS multica guard: 本物の multica が PATH にないときの診断'
