#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export PR_LINK_STATE_ROOT="$test_dir/pr-link"
export MULTICA_AGENT_ID=qa
reset_fixture

cat >"$test_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/gh-calls.jsonl"
[[ "${1-} ${2-} ${3-}" == 'api graphql -f' ]] || { echo "Unexpected mock call: $*" >&2; exit 1; }
case ${4-} in
'query=query('*)
	[[ ! -f $dir/fail-read ]] || { echo 'gh mock failure' >&2; exit 1; }
	[[ "${5-} ${6-} ${7-} ${8-} ${9-} ${10-}" == '-f owner=example -f repo=repo -F number=67' ]] || exit 1
	cursor=${12-}
	size=100
	[[ ! -f $dir/page-size ]] || size=$(<"$dir/page-size")
	jq --arg cursor "${cursor#cursor=}" --argjson size "$size" '
		(if $cursor == "" then length else ($cursor | tonumber) end) as $end
		| ([$end - $size, 0] | max) as $start
		| {data: {repository: {pullRequest: {comments: {nodes: .[$start:$end],
			pageInfo: {hasPreviousPage: ($start > 0), startCursor: ($start | tostring)}}}}}}' "$dir/pr-comments.json"
	;;
'query=mutation{'*)
	pattern='^query=mutation\{minimizeComment\(input:\{subjectId:"([^"]+)",classifier:OUTDATED\}\)\{minimizedComment\{isMinimized\}\}\}$'
	[[ $# == 4 && $4 =~ $pattern ]] || { echo "Unexpected mutation: $4" >&2; exit 1; }
	id=${BASH_REMATCH[1]}
	if [[ -f $dir/fail-minimize && $(<"$dir/fail-minimize") == "$id" ]]; then
		echo 'gh mock failure' >&2; exit 1
	fi
	jq --arg id "$id" 'map(if .id == $id then .isMinimized = true else . end)' "$dir/pr-comments.json" >"$dir/pr-comments.next"
	mv "$dir/pr-comments.next" "$dir/pr-comments.json"
	echo '{"data":{"minimizeComment":{"minimizedComment":{"isMinimized":true}}}}'
	;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
GH
chmod +x "$test_dir/bin/gh"

jq '. + [.[0] + {id: "qa", name: "demo-qa-test"}]' "$test_dir/agents.base.json" >"$test_dir/agents.json"
jq 'del(.metadata.pr_link_pending)' "$test_dir/task.json" >"$test_dir/task.next"
mv "$test_dir/task.next" "$test_dir/task.json"
linked='{"pull_requests":[{"html_url":"https://github.com/example/repo/pull/67"}]}'
jq --argjson linked "$linked" '. + $linked' "$test_dir/pulls.json" >"$test_dir/pulls.next"
mv "$test_dir/pulls.next" "$test_dir/pulls.json"

node() {
	jq -cn --arg id "$1" --arg body "$2" --arg at "2026-01-01T0$3:00:00Z" --argjson extra "${4:-null}" \
		'{id: $id, body: $body, createdAt: $at, isMinimized: false, viewerDidAuthor: true, viewerCanMinimize: true} + ($extra // {})'
}
comments() { printf '%s\n' "$@" | jq -s . >"$test_dir/pr-comments.json"; }
request() { printf '2026-01-01T0%s:00:00Z' "$1"; }
run_fold() {
	: >"$test_dir/gh-calls.jsonl"
	output=$(env -u BASH_ENV bash "$script" fold test-issue --before "$(request "$1")")
}
expect_output() {
	[[ $output == "$1" ]] || { printf 'FAIL %s\n期待: %s\n実際: %s\n' "$2" "$1" "$output" >&2; exit 1; }
}
expect_folded() {
	local actual
	actual=$(jq -rs '[.[] | .[3] | select(startswith("query=mutation")) | capture("subjectId:\"(?<id>[^\"]+)\"").id] | join(" ")' "$test_dir/gh-calls.jsonl")
	[[ $actual == "$1" ]] || { printf 'FAIL %s\n畳む期待: %s\n実際: %s\n' "$2" "$1" "$actual" >&2; exit 1; }
}

first=$(node IC_first '✅ demo-qa-test: 1 回目は成功' 1)
other=$(node IC_other '❌ demo-code-reviewer-test: 指摘あり' 1)
other_newer=$(node IC_other_newer '✅ demo-code-reviewer-test: 通った' 5)
foreign=$(node IC_foreign '✅ demo-qa-test: ほかの認証の投稿' 1 '{"viewerDidAuthor":false}')
plain=$(node IC_plain 'demo-qa-test: マークのないメモ' 1)
quoted=$(node IC_quoted $'見出し\n✅ demo-qa-test: 2 行目' 1)
similar=$(node IC_similar '✅ demo-qa-test-2: 名前が前方だけ同じ' 1)

comments "$first" "$other"
run_fold 2
expect_output '畳んだ古い結果: 0 件' '1 回目の結果だけ'
expect_folded '' '1 回目の結果だけ'
second=$(node IC_second '❌ demo-qa-test: 2 回目は失敗' 3)
comments "$first" "$other" "$foreign" "$plain" "$quoted" "$similar" "$second" "$other_newer"
run_fold 2
expect_output '畳んだ古い結果: 1 件' '2 回目で 1 回目を畳む'
expect_folded IC_first '2 回目で 1 回目を畳む'
jq -e '[.[] | select(.isMinimized) | .id] == ["IC_first"]' "$test_dir/pr-comments.json" >/dev/null
jq -se 'all(.[]; .[0:3] == ["api", "graphql", "-f"] and (.[3] | startswith("query=query(") or startswith("query=mutation{minimizeComment(")))' \
	"$test_dir/gh-calls.jsonl" >/dev/null
echo 'PASS fold: 2 回目の結果で 1 回目だけを畳み、ほかのロール・ほかの認証・結果の形でないコメントは畳まない。削除と本文の書き換えはしない'

run_fold 2
expect_output '畳んだ古い結果: 0 件' '2 回実行する'
expect_folded '' '2 回実行する'
echo 'PASS fold: 2 回実行しても、畳んだコメントは飛ばす'

comments "$first" "$second" "$(node IC_third '✅ demo-qa-test: 同じ回の 1 件目' 5)" "$(node IC_fourth '✅ demo-qa-test: 同じ回の 2 件目' 6)"
run_fold 4
expect_folded 'IC_first IC_second' '今の回の分'
comments "$first" "$second"
run_fold 9
expect_folded IC_first 'いちばん新しい結果'
comments "$(node IC_warn '⚠️ demo-qa-test: 一部未確認' 1)" "$second"
run_fold 2
expect_folded IC_warn '警告のマーク'
echo 'PASS fold: 依頼より後の今の回の結果と、いちばん新しい結果は畳まない'

printf 2 >"$test_dir/page-size"
comments "$first" "$other" "$second" "$plain" "$(node IC_third '✅ demo-qa-test: 3 回目' 5)"
run_fold 4
expect_output '畳んだ古い結果: 2 件' '続きのページ'
expect_folded 'IC_first IC_second' '続きのページ'
printf 1 >"$test_dir/page-size"
comments "$first" "$second" "$other" "$other" "$other" "$other" "$other" "$other" "$other" "$other" "$other" "$other_newer"
run_fold 4
jq -se '[.[] | select(.[3] | startswith("query=query("))] | length == 10' "$test_dir/gh-calls.jsonl" >/dev/null
rm "$test_dir/page-size"
echo 'PASS fold: コメントは続きのページも読み、10 回で止める'

comments "$(node IC_locked '✅ demo-qa-test: 畳めない' 1 '{"viewerCanMinimize":false}')" "$second" "$(node IC_third '✅ demo-qa-test: 3 回目' 5)"
run_fold 4
expect_output $'畳んだ古い結果: 1 件\n古い結果を畳めない: この認証では畳めないコメントがある（viewerCanMinimize が偽）' '権限がない'
expect_folded IC_second '権限がない'
comments "$first" "$second"
printf IC_first >"$test_dir/fail-minimize"
run_fold 2 2>/dev/null
expect_output '古い結果を畳めない: コメントを畳む呼び出しが失敗した（IC_first）' '畳む呼び出しの失敗'
rm "$test_dir/fail-minimize"
touch "$test_dir/fail-read"
run_fold 2 2>/dev/null
expect_output '古い結果を畳めない: PR のコメントを読めない' '読み取りの失敗'
expect_folded '' '読み取りの失敗'
rm "$test_dir/fail-read"
output=$(env -u BASH_ENV bash "$script" fold test-issue --before 昨日 2>/dev/null)
expect_output '古い結果を畳めない: PR のコメントか依頼の時刻を読めない' '時刻の形でない'
output=$(env -u BASH_ENV -u MULTICA_AGENT_ID bash "$script" fold test-issue --before "$(request 2)")
expect_output '古い結果を畳めない: MULTICA_AGENT_ID がない' 'ロールが分からない'
echo 'PASS fold: 畳めないときは理由を出して終了 0 にする'

jq '.pull_requests = []' "$test_dir/pulls.json" >"$test_dir/pulls.next"
mv "$test_dir/pulls.next" "$test_dir/pulls.json"
run_fold 2 2>/dev/null
[[ $output == '古い結果を畳めない: PR がタスクに紐付いていると確認できない（紐付け: 紐付いていない pr: '* ]]
[[ ! -s $test_dir/gh-calls.jsonl ]]
echo 'PASS fold: PR がタスクに紐付いていなければ、PR を読まず、畳まない'

for arguments in 'test-issue' 'test-issue --before' 'test-issue --after 2026-01-01T00:00:00Z'; do
	status=0
	env -u BASH_ENV bash "$script" fold $arguments >/dev/null 2>&1 || status=$?
	[[ $status == 2 ]]
done
echo 'PASS fold: 引数が足りない呼び出しは使い方を出して終了 2'
