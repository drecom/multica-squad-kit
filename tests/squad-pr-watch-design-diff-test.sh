#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
reset_fixture

cat >"$test_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
if [[ "${1-} ${2-} ${3-} ${4-} ${5-}" == "pr view 67 --repo example/repo" ]]; then
	[[ -f $dir/fail-gh ]] && { echo 'gh mock failure' >&2; exit 1; }
	cat "$dir/body.json"
	exit 0
fi
if [[ "${1-} ${2-}" == "api graphql" ]]; then
	[[ -f $dir/fail-edits ]] && { echo 'gh mock graphql failure' >&2; exit 1; }
	printf '%s\n' "$*" >>"$dir/graphql-calls"
	args=" $* "
	for want in ' -f owner=example ' ' -f name=repo ' ' -F number=67 '; do
		[[ $args == *"$want"* ]] || { echo "Unexpected graphql arguments: $*" >&2; exit 1; }
	done
	page=1
	for arg in "$@"; do
		[[ $arg == after=cursor-* ]] && page=$((${arg#after=cursor-} + 1))
	done
	cat "$dir/edits-$page.json"
	exit 0
fi
echo "Unexpected mock call: $*" >&2
exit 1
GH
chmod +x "$test_dir/bin/gh"

allowed="$test_dir/allowed-repos"
printf 'example/repo\n' >"$allowed"
export SQUAD_KIT_ALLOWED_REPOS="$allowed"
export MULTICA_AGENT_ID=orchestrator

body() { jq -n --arg body "$1" '{body: $body}' >"$test_dir/body.json"; }
design_version_of() {
	body "$1"
	env -u BASH_ENV bash "$script" design-version test-issue | sed 's/^設計の版: //'
}
edits_page() {
	local number=$1 has_next=$2 end=$3 nodes='[]' text
	shift 3
	for text in "$@"; do
		if [[ $text == NULL ]]; then
			nodes=$(jq -c '. + [{createdAt: "2026-12-28T05:00:00Z", diff: null}]' <<<"$nodes")
		else
			nodes=$(jq -c --arg text "$text" '. + [{createdAt: "2026-12-28T05:00:00Z", diff: $text}]' <<<"$nodes")
		fi
	done
	jq -n --argjson nodes "$nodes" --argjson next "$has_next" --arg end "$end" \
		'{data: {repository: {pullRequest: {userContentEdits: {pageInfo: {hasNextPage: $next, endCursor: $end}, nodes: $nodes}}}}}' \
		>"$test_dir/edits-$number.json"
}
run_diff() {
	status=0
	: >"$test_dir/graphql-calls"
	out=$(env -u BASH_ENV bash "$script" design-diff test-issue "$@" 2>"$test_dir/err") || status=$?
	err=$(<"$test_dir/err")
}
calls() { wc -l <"$test_dir/graphql-calls" | tr -d ' '; }
fail() { echo "FAIL $1" >&2; exit 1; }

head=$'## 概要\n\n前置き。\n\n'
list=$'### 変更の一覧\n\n| ファイル | 変えること |\n| --- | --- |\n| a | b |\n'
design=$'## 設計\n\n### 決めたこと\n\n設計の中身。\n\n'
tail=$'\n## 注意\n\n別のセクション。\n'
current="${head}${design}${list}${tail}"
older="${head}${design/設計の中身。/前の設計の中身。}${list}${tail}"
list_only="${head}${design}${list/| a | b |/| c | d | e |}${tail}"

body "$current"
now=$(design_version_of "$current")
before=$(design_version_of "$older")
body "$current"
[[ $now =~ ^[0-9a-f]{12}$ && $before =~ ^[0-9a-f]{12}$ && $now != "$before" ]] || fail "設計の版を取れない: $now $before"

run_diff "$now"
expected_full=$'## 設計\n\n### 決めたこと\n\n設計の中身。\n\n### 変更の一覧\n\n| ファイル | 変えること |\n| --- | --- |\n| a | b |'
[[ $status == 0 && $out == "$expected_full" && -z $err ]] || fail "前のバージョンなし: 全体が違う: $status $out / $err"
[[ $out == *'### 変更の一覧'* && $out == *'| a | b |'* && $out != *'別のセクション'* && $out != *'前置き'* ]] || fail '前のバージョンなし: 変更の一覧を含むセクションだけになっていない'
[[ $(calls) == 0 ]] || fail '前のバージョンなし: 編集の履歴を読んだ'
without_list="${head}${design}${tail}"
body "$without_list"
without_version=$(env -u BASH_ENV bash "$script" design-version test-issue | sed 's/^設計の版: //')
run_diff "$without_version"
[[ $status == 0 && $out == $'## 設計\n\n### 決めたこと\n\n設計の中身。' && $out != *'変更の一覧'* ]] || fail "前のバージョンなし: 一覧を消した本文の出力が違う: $out"
echo 'PASS design-diff: 前のバージョンがなければ、変更の一覧を含む ## 設計 の全体を標準出力へ出して 0 で終わる'

spaced_design=$'## 設計\n\n1 行目  \n2 行目\t\n\n```text\nコードの行   \n```'
body "${head}${spaced_design}"$'\n\n  \n'"${tail}"
spaced_version=$(env -u BASH_ENV bash "$script" design-version test-issue | sed 's/^設計の版: //')
run_diff "$spaced_version"
[[ $status == 0 && $out == "$spaced_design" && -z $err ]] || fail "前のバージョンなし: 行末の空白が落ちた: $status $out / $err"
body "${head//$'\n'/$'\r\n'}${spaced_design//$'\n'/$'\r\n'}"$'\r\n'"${tail}"
run_diff "$spaced_version"
[[ $status == 0 && $out == "$spaced_design" && -z $err ]] || fail "前のバージョンなし: CRLF の本文の出力かバージョンが違う: $status $out / $err"
echo 'PASS design-diff: 全体は行末の空白とコードの行をそのまま出し、バージョンは行末を除いて計算する'

body "$current"
edits_page 1 false end-1 "$current" "$older"
run_diff "$now" "$before"
[[ $status == 0 && -z $err ]] || fail "前のバージョンあり: 終了コード $status: $err"
[[ $out == *$'-前の設計の中身。'* && $out == *$'+設計の中身。'* && $out == *'--- 前の設計'* && $out == *'+++ 今の設計'* ]] || fail "前のバージョンあり: 差分が違う: $out"
[[ $out != *'変更の一覧'* ]] || fail '前のバージョンあり: 変更の一覧の行が差分に出た'
[[ $out != *'別のセクション'* ]] || fail '前のバージョンあり: 設計の外が差分に入った'
first=$out
run_diff "$now" "$before"
[[ $out == "$first" ]] || fail '前のバージョンあり: 同じ入力から違う差分が出た'
[[ $(calls) == 1 ]] || fail "前のバージョンあり: 履歴の読み取りが $(calls) 回"
echo 'PASS design-diff: 前のバージョンがあれば、履歴の編集と今の本文の ## 設計 の差分を出して 0 で終わる'

edits_page 1 false end-1 "$current" "$list_only"
list_version=$(design_version_of "$list_only")
body "$current"
[[ $list_version == "$now" ]] || fail '変更の一覧だけの変更で設計の版が変わった'
run_diff "$now" "$list_version"
[[ $status == 0 && -z $out && -z $err ]] || fail "変更の一覧だけの変更が差分になった: $status $out $err"
echo 'PASS design-diff: 変更の一覧だけの変更は範囲の外で、空の差分を 0 で返す'

edits_page 1 true cursor-1 "$current"
edits_page 2 false end-2 "$list_only" "$older"
run_diff "$now" "$before"
[[ $status == 0 && $out == *$'-前の設計の中身。'* && $(calls) == 2 ]] || fail "次のページの編集を読めない: $status $(calls) $out"
edits_page 1 false end-1 NULL "$current"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'編集の履歴にない'* ]] || fail "diff が null の編集の扱い: $status $out $err"
edits_page 1 false end-1 NULL "$current" "$older"
run_diff "$now" "$before"
[[ $status == 0 && $out == *$'-前の設計の中身。'* ]] || fail "diff が null の編集のあとの編集を読めない: $status $out $err"
echo 'PASS design-diff: 次のページまで読み、diff が null の編集は飛ばす'

for number in 1 2 3 4 5 6 7 8 9 10 11; do
	edits_page "$number" true "cursor-$number" "$current"
done
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'先頭 10 ページ'* && $(calls) == 10 ]] || fail "ページの上限: $status $(calls) $out / $err"
edits_page 10 false end-10 "$current"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'編集の履歴にない'* && $(calls) == 10 ]] || fail "最後のページでの打ち切り: $status $(calls) $out / $err"
edits_page 10 false end-10 "$older"
run_diff "$now" "$before"
[[ $status == 0 && $out == *$'-前の設計の中身。'* && $(calls) == 10 ]] || fail "10 ページ目の編集を読めない: $status $(calls) $out / $err"
echo 'PASS design-diff: 履歴は 10 ページまで読み、前のバージョンがなければ読み切らず 1 で終わる'

edits_page 1 false end-1 "$current" "$older"
body "$current"
other=ffffffffffff
[[ $before != "$other" ]] || other=000000000000
run_diff "$now" "$other"
[[ $status == 1 && -z $out && $err == *'編集の履歴にない'* ]] || fail "履歴にない前のバージョン: $status $out / $err"
for malformed in abc "${before}0" "${before:0:11}" "$(printf '%s' "$before" | tr a-f A-F)" 'zzzzzzzzzzzz' ''; do
	run_diff "$now" "$malformed"
	[[ $status == 1 && -z $out && $err == *'12 桁の 16 進数でない'* ]] || fail "前のバージョンの形が不正（$malformed）: $status $out / $err"
done
for malformed in abc "${now}0" "$(printf '%s' "$now" | tr a-f A-F)" 'zzzzzzzzzzzz'; do
	run_diff "$malformed"
	[[ $status == 1 && -z $out && $err == *'12 桁の 16 進数でない'* ]] || fail "依頼のバージョンの形が不正（$malformed）: $status $out / $err"
done
touch "$test_dir/fail-edits"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'履歴を読めない'* ]] || fail "履歴の読み取りの失敗: $status $out / $err"
rm -f "$test_dir/fail-edits"
printf '{"data":{"repository":{"pullRequest":null}}}\n' >"$test_dir/edits-1.json"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'履歴を読めない'* ]] || fail "PR のない履歴の応答: $status $out / $err"
printf '{"data":{"repository":{"pullRequest":{"userContentEdits":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":"x"}}}}}\n' >"$test_dir/edits-1.json"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'履歴を読めない'* ]] || fail "nodes が配列でない履歴の応答: $status $out / $err"
edits_page 1 false end-1 "$current" "$older"
touch "$test_dir/fail-gh"
run_diff "$now"
[[ $status == 1 && -z $out && $err == *'PR の本文を読めない'* ]] || fail "本文の読み取りの失敗: $status $out / $err"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'PR の本文を読めない'* && $(calls) == 0 ]] || fail "本文を読めないとき履歴を読んだ: $status $(calls) $out / $err"
rm -f "$test_dir/fail-gh"
body "${head}設計がない本文。"$'\n'
run_diff "$now"
[[ $status == 1 && -z $out && $err == *'## 設計 の行がない'* ]] || fail "## 設計 がない本文（前のバージョンなし）: $status $out / $err"
run_diff "$now" "$before"
[[ $status == 1 && -z $out && $err == *'## 設計 の行がない'* && $(calls) == 0 ]] || fail "## 設計 がない本文（前のバージョンあり）: $status $out / $err"
echo 'PASS design-diff: 前のバージョンが履歴にない・バージョンの形が不正・履歴か本文を読めない・## 設計 がないときは、標準出力に何も出さず 1 で終わる'

body "$current"
run_diff "$before"
[[ $status == 3 && -z $out && $err == "設計の版が依頼と違う: 依頼 $before 今 $now" ]] || fail "依頼と違うバージョン: $status $out / $err"
run_diff "$before" "$before"
[[ $status == 3 && -z $out && $err == "設計の版が依頼と違う: 依頼 $before 今 $now" && $(calls) == 0 ]] || fail "依頼と違うバージョン（前のバージョンあり）: $status $out / $err"
run_diff "$now"
[[ $status == 0 && -n $out ]] || fail "依頼と同じバージョン: $status $out / $err"
echo 'PASS design-diff: 今の本文の設計の版が依頼と違えば、標準出力に何も出さず 3 で終わる'

[[ -n $(env -u BASH_ENV bash "$script" design-diff 2>&1 || true) ]] || fail '引数なしで使い方を出さない'
status=0
env -u BASH_ENV bash "$script" design-diff test-issue 2>/dev/null || status=$?
[[ $status == 2 ]] || fail "引数が足りないときの終了コード: $status"
status=0
env -u BASH_ENV bash "$script" design-diff test-issue "$now" "$before" extra 2>/dev/null || status=$?
[[ $status == 2 ]] || fail "引数が多いときの終了コード: $status"
echo 'PASS design-diff: 引数の数が違えば使い方を出して 2 で終わる'
