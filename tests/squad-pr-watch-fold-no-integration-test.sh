#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/pr-watch-link-retry-fixture.sh"

export MULTICA_AGENT_ID=qa
branch=agent/demo/task-branch
title='fix: デモの修正 (TASK-7)'
allowed=$test_dir/allowed-repos
shared=$test_dir/home/.multica-agent/allowed-repos
mkdir -p "${shared%/*}"
printf 'example/repo\n' >"$shared"

cat >"$test_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/gh-calls.jsonl"
[[ "${1-} ${2-} ${3-}" == 'api graphql -f' ]] || { echo "Unexpected mock call: $*" >&2; exit 1; }
case ${4-} in
'query=query('*)
	[[ "${5-} ${6-} ${7-} ${9-}" == '-f owner=example -f -F' && ${8-} == repo=repo ]] || exit 1
	number=${10#number=}
	cursor=${12-}
	size=100
	[[ ! -f $dir/page-size ]] || size=$(<"$dir/page-size")
	fields=''
	for field in title headRefName isCrossRepository; do
		[[ $4 != *"pullRequest(number:\$number){"*"$field"* ]] || fields+=" $field"
	done
	jq --arg cursor "${cursor#cursor=}" --argjson size "$size" --arg fields "$fields" --arg number "$number" \
		--slurpfile heads "$dir/pr-heads.json" '
		(if $cursor == "" then length else ($cursor | tonumber) end) as $end
		| ([$end - $size, 0] | max) as $start
		| ($heads[0][$number] | with_entries(select(.key as $key | $fields | split(" ") | index($key)))) as $head
		| {data: {repository: {pullRequest: ($head + {comments: {nodes: .[$start:$end],
			pageInfo: {hasPreviousPage: ($start > 0), startCursor: ($start | tostring)}}})}}}' "$dir/pr-comments.json"
	;;
'query=mutation{'*)
	pattern='^query=mutation\{minimizeComment\(input:\{subjectId:"([^"]+)",classifier:OUTDATED\}\)\{minimizedComment\{isMinimized\}\}\}$'
	[[ $# == 4 && $4 =~ $pattern ]] || { echo "Unexpected mutation: $4" >&2; exit 1; }
	id=${BASH_REMATCH[1]}
	jq --arg id "$id" 'map(if .id == $id then .isMinimized = true else . end)' "$dir/pr-comments.json" >"$dir/pr-comments.next"
	mv "$dir/pr-comments.next" "$dir/pr-comments.json"
	echo '{"data":{"minimizeComment":{"minimizedComment":{"isMinimized":true}}}}'
	;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
GH
chmod +x "$test_dir/bin/gh"

mv "$test_dir/bin/multica" "$test_dir/bin/multica-retry"
cat >"$test_dir/bin/multica" <<'MULTICA'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
if [[ "${1-} ${2-} ${3-}" == 'issue get test-issue' ]]; then
	if [[ -f $dir/task-was-read ]]; then
		[[ ! -f $dir/fail-reread ]] || { echo 'CLI mock failure' >&2; exit 1; }
		[[ ! -f $dir/reread-task.json ]] || cp "$dir/reread-task.json" "$dir/task.json"
	fi
	touch "$dir/task-was-read"
fi
exec "$dir/bin/multica-retry" "$@"
MULTICA
chmod +x "$test_dir/bin/multica"

node() {
	jq -cn --arg id "$1" --arg body "$2" --arg at "2026-01-01T0$3:00:00Z" \
		'{id: $id, body: $body, createdAt: $at, isMinimized: false, viewerDidAuthor: true, viewerCanMinimize: true}'
}
comments() { printf '%s\n' "$@" | jq -s . >"$test_dir/pr-comments.json"; }
head_of() {
	jq --arg number "$1" --arg title "$2" --arg branch "$3" --argjson cross "$4" \
		'.[$number] = {title: $title, headRefName: $branch, isCrossRepository: $cross}' \
		"$test_dir/pr-heads.json" >"$test_dir/pr-heads.next"
	mv "$test_dir/pr-heads.next" "$test_dir/pr-heads.json"
}
record_other() {
	update_task ".metadata.pr_url = \"$other\" | .metadata.pr_link_pending = \"$other\" | .metadata.pr_link_no_integration = \"記録した $other\""
}

first=$(node IC_first '✅ demo-qa-test: 1 回目は成功' 1)
other_role=$(node IC_other '❌ demo-code-reviewer-test: 指摘あり' 1)
second=$(node IC_second '❌ demo-qa-test: 2 回目は失敗' 3)
other_newer=$(node IC_other_newer '✅ demo-code-reviewer-test: 通った' 5)

scenario() {
	reset_retry
	rm -rf -- "$PR_LINK_STATE_ROOT"
	rm -f "$test_dir/page-size" "$test_dir/fail-reread" "$test_dir/reread-task.json" "$test_dir/task-was-read"
	printf '404' >"$test_dir/api-status"
	printf '{"pull_requests":[]}' >"$test_dir/pulls.json"
	jq '. + [.[0] + {id: "qa", name: "demo-qa-test"}]' "$test_dir/agents.base.json" >"$test_dir/agents.json"
	update_task ".identifier = \"TASK-7\" | .metadata.branch = \"$branch\" | .metadata.pr_link_no_integration = \"記録した $pr\""
	printf 'example/repo\n' >"$allowed"
	list=$allowed
	echo '{}' >"$test_dir/pr-heads.json"
	head_of 67 "$title" "$branch" false
	head_of 68 'fix: 別の修正' agent/demo/other-branch false
	comments "$first" "$other_role" "$second" "$other_newer"
}
run_fold() {
	: >"$test_dir/gh-calls.jsonl"
	output=$(env -u BASH_ENV HOME="$test_dir/home" SQUAD_KIT_ALLOWED_REPOS="$list" \
		bash "$script" fold test-issue --before 2026-01-01T04:00:00Z)
}
folded() {
	jq -rs '[.[] | .[3] | select(startswith("query=mutation")) | capture("subjectId:\"(?<id>[^\"]+)\"").id] | join(" ")' "$test_dir/gh-calls.jsonl"
}
fail() {
	printf 'FAIL %s\n期待: %s\n実際: %s\n' "$1" "$2" "$3" >&2
	exit 1
}
expect_folded_first() {
	run_fold
	[[ $output == '畳んだ古い結果: 1 件' ]] || fail "$1" '畳んだ古い結果: 1 件' "$output"
	[[ $(folded) == IC_first ]] || fail "$1" IC_first "$(folded)"
}
expect_skip() {
	run_fold
	[[ $output == "古い結果を畳めない: $2" ]] || fail "$1" "古い結果を畳めない: $2" "$output"
	[[ -z $(folded) ]] || fail "$1" '畳まない' "$(folded)"
	case $3 in
	no-gh) [[ ! -s $test_dir/gh-calls.jsonl ]] || fail "$1" 'gh を呼ばない' "$(<"$test_dir/gh-calls.jsonl")" ;;
	read) [[ -s $test_dir/gh-calls.jsonl ]] || fail "$1" 'PR を読む' '読んでいない' ;;
	esac
}

scenario
expect_folded_first '2 回目で 1 回目を畳む'
jq -e '[.[] | select(.isMinimized) | .id] == ["IC_first"]' "$test_dir/pr-comments.json" >/dev/null
scenario
comments "$first" "$other_role"
run_fold
[[ $output == '畳んだ古い結果: 0 件' ]] || fail '1 回目の結果だけ' '畳んだ古い結果: 0 件' "$output"
scenario
printf 1 >"$test_dir/page-size"
expect_folded_first '続きのページ'
scenario
printf 'Example/Repo\n' >"$allowed"
expect_folded_first '一覧の大文字と小文字'
scenario
record_other
head_of 67 'fix: 別の修正' agent/demo/other-branch false
head_of 68 "$title" "$branch" false
expect_folded_first '記録した番号の PR を読む'
echo 'PASS fold: 連携: なし でも、同じロールの前の回の結果だけを畳む'

wrong_branch='PR がこのタスクのものと確認できない（ブランチがタスクの記録と違う）'
wrong_title='PR がこのタスクのものと確認できない（タイトルの末尾にタスクの識別子がない）'
cross='PR がこのタスクのものと確認できない（別のリポジトリから出ている）'
scenario
record_other
head_of 68 "$title" agent/demo/other-branch false
expect_skip '別の PR のブランチ' "$wrong_branch" read
for wrong in 'fix: デモの修正' 'fix: デモの修正 (TASK-70)' 'fix: デモの修正 (TASK-7) の続き' 'fix: デモの修正(TASK-7)'; do
	scenario
	record_other
	head_of 68 "$wrong" "$branch" false
	expect_skip "タイトル: $wrong" "$wrong_title" read
done
scenario
head_of 67 "$title" "$branch" true
expect_skip 'fork の PR' "$cross" read
echo 'PASS fold: ブランチ・タイトル・出どころがタスクの記録と合わない PR は読むだけで畳まない'

scenario
list=''
expect_skip '一覧の指定が空' 'プロジェクトのリポジトリの一覧を特定できない（SQUAD_KIT_ALLOWED_REPOS が空）' no-gh
scenario
list=$test_dir/no-such-list
expect_skip '一覧のファイルがない' 'プロジェクトのリポジトリの一覧が見つからない' no-gh
scenario
printf 'example/repo-2\nother/repo\n' >"$allowed"
expect_skip '一覧にないリポジトリ' 'PR のリポジトリがプロジェクトのリポジトリの一覧にない' no-gh
scenario
update_task 'del(.metadata.branch)'
expect_skip 'ブランチの記録がない' 'タスクにブランチの記録がない' no-gh
scenario
touch "$test_dir/fail-reread"
expect_skip '紐付けの確認のあとにタスクを読めない' 'タスクを読めない' no-gh 2>"$test_dir/stderr"
[[ ! -s $test_dir/stderr ]] || fail '紐付けの確認のあとにタスクを読めない' '1 行だけを出す' "$(<"$test_dir/stderr")"
echo 'PASS fold: タスクを読めないか、一覧かブランチの記録で確認できなければ、PR を読まず、畳まない'

unlinked='PR がタスクに紐付いていると確認できない'
for changed in ".metadata.pr_url = \"$other\"" '.metadata.repository = "example/another"' 'del(.metadata.pr_url)'; do
	scenario
	jq "$changed" "$test_dir/task.json" >"$test_dir/reread-task.json"
	expect_skip "紐付けの確認のあとに記録が変わる: $changed" "${unlinked}（紐付けを確認できない）" no-gh
done
echo 'PASS fold: 紐付けの確認のあとに PR の記録が変われば、PR を読まず、畳まない'
scenario
update_task '.metadata.repository = "example/another"'
expect_skip '作業先と違う' "${unlinked}（紐付け: 作業先と違う pr: ${pr} 作業先: example/another）" no-gh
scenario
update_task '.metadata.pr_url = "https://example.invalid/pull/67"'
expect_skip '不正な pr_url' "${unlinked}（紐付け: 不正な pr_url pr: 表示しない 理由: GitHub の PR の URL の形でない）" no-gh
scenario
printf 'issue pull-requests test-issue' >"$test_dir/fail"
expect_skip '紐付けを確認できない' "${unlinked}（紐付け: 未確認 pr: ${pr} 理由: 紐付いた PR の一覧を読めない（CLI の失敗か欄の不正））" no-gh 2>/dev/null
scenario
update_task 'del(.metadata.pr_link_no_integration,.metadata.pr_link_pending)'
expect_skip '連携なしのマークがない' "${unlinked}（紐付け: 紐付いていない pr: ${pr}）" no-gh
echo 'PASS fold: 紐付けの確認が 連携: なし でも紐付いているでもなければ、今までどおり畳まない'
