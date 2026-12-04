#!/usr/bin/env bash
# update-branch の対象、取り込み後の head、mergeable による失敗の区別を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
# 直接流したときも、子の Bash がホストのガードをスタブより先に置かないようにする。
if [[ ${BASH_ENV:-} != "$root/tests/run-hook.sh" ]]; then unset BASH_ENV; fi

old_head=d1a058a24c2d8d66aeaa738a1823ad6fb0871e6a
new_head=a${old_head:1}
url=https://github.com/example/repo/pull/67
export UPDATE_BRANCH_TEST_URL=$url

cat >"$test_dir/bin/date" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == '+%s' ]]
cat "$PR_WATCH_TEST_DIR/clock"
EOF
cat >"$test_dir/bin/sleep" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
printf '%s\n' "$1" >>"$dir/sleeps"
printf '%s\n' "$(( $(<"$dir/clock") + $1 ))" >"$dir/clock"
EOF
cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
stub="$PR_WATCH_TEST_ROOT/tests/cli-stub.py"
record() { python3 "$stub" none "$dir" gh gh-calls.jsonl record -- "$@"; }
emit() { python3 "$stub" pr-watch "$dir" gh gh-calls.jsonl emit "$@"; }
url=$UPDATE_BRANCH_TEST_URL
case "$*" in
'--version') echo 'gh fixture-version' ;;
"pr view $url --json state,author,headRefOid,baseRefOid,mergeStateStatus,mergeable")
	if [[ -f $dir/branch-later.json ]] && (( $(<"$dir/clock") >= $(<"$dir/branch-at") )); then
		mv "$dir/branch-later.json" "$dir/branch-state.json"
	fi
	emit gh-pr-branch-state "$dir/branch-state.json" -- "$@"
	;;
"pr view $url --json state,headRefOid,mergeable")
	if [[ -f $dir/mergeable-later.json ]] && (( $(<"$dir/clock") >= 10 )); then
		mv "$dir/mergeable-later.json" "$dir/mergeable.json"
	fi
	emit gh-pr-mergeable "$dir/mergeable.json" -- "$@"
	;;
"pr update-branch $url")
	record "$@"
	printf '%s\n' '標準出力は結果の行に含めない'
	if [[ -f $dir/update-error ]]; then cat "$dir/update-error" >&2; exit 1; fi
	;;
*) printf 'Unexpected gh call: %s\n' "$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/gh" "$test_dir/bin/date" "$test_dir/bin/sleep"

reset_fixture
fixture gh-pr-branch-state | jq --arg head "$old_head" \
	'. + {author:{login:"reviewed-author",is_bot:false},headRefOid:$head,mergeStateStatus:"BEHIND"}' \
	>"$test_dir/behind.json"

prepare() {
	: >"$test_dir/gh-calls.jsonl"
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/sleeps"
	printf '0\n' >"$test_dir/clock"
	printf '[]\n' >"$test_dir/comments.json"
	rm -f "$test_dir/branch-later.json" "$test_dir/mergeable-later.json" "$test_dir/update-error"
	cp "$test_dir/behind.json" "$test_dir/branch-state.json"
	jq '{state,headRefOid,mergeable}' "$test_dir/behind.json" >"$test_dir/mergeable.json"
}

check_update() {
	local expected=$1 count=$2
	check_output "$expected" update-branch test-issue
	assert_jq -s --arg url "$url" --argjson count "$count" '
		[.[] | select(.[0:2] == ["pr","update-branch"])] == [range($count) | ["pr","update-branch",$url]]' "$test_dir/gh-calls.jsonl"
	assert_jq -s 'all(.[]; .[0:2] == ["issue","get"] or .[0:3] == ["issue","comment","list"] or .[0:2] == ["squad","list"])' "$test_dir/calls.jsonl"
}

prepare
jq --arg head "$new_head" '.headRefOid = $head' "$test_dir/behind.json" >"$test_dir/branch-later.json"
printf '5\n' >"$test_dir/branch-at"
check_update "取り込み: 取り込んだ head: $new_head 前の head: $old_head" 1
[[ $(<"$test_dir/sleeps") == 5 ]]
echo 'PASS update-branch: BEHIND をマージで取り込み、反映を 5 秒待って前と後の head を出す'

prepare
jq '.mergeStateStatus = "CLEAN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 不要（CLEAN） head: $old_head" 0
[[ ! -s $test_dir/sleeps ]]
echo 'PASS update-branch: BEHIND でない PR は取り込まない'

prepare
jq '.mergeStateStatus = "UNKNOWN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 未確認 head: $old_head" 0
[[ $(<"$test_dir/clock") == 60 && $(<"$test_dir/sleeps") == "$(printf '10\n%.0s' {1..6})" ]]
echo 'PASS update-branch: UNKNOWN は 10 秒おきに 60 秒まで読み直す'

prepare
printf 'missing permission\n' >"$test_dir/update-error"
jq '.mergeable = "UNKNOWN"' "$test_dir/mergeable.json" >"$test_dir/early-mergeable.json"
jq '.mergeable = "CONFLICTING"' "$test_dir/mergeable.json" >"$test_dir/mergeable-later.json"
mv "$test_dir/early-mergeable.json" "$test_dir/mergeable.json"
check_update "取り込み: 失敗（コンフリクト） head: $old_head" 1
[[ $(<"$test_dir/sleeps") == 10 ]]
echo 'PASS update-branch: エラーが権限を示す文でも、再読した mergeable が CONFLICTING ならコンフリクト'

prepare
first_line="merge conflict: $(printf 'あ%.0s' {1..84})"
printf '%s\n%s\n' "${first_line}切り取る" '2 行目' >"$test_dir/update-error"
check_update "取り込み: 失敗（${first_line}） head: $old_head" 1
[[ $(<"$test_dir/clock") == 30 && $(<"$test_dir/sleeps") == "$(printf '10\n%.0s' {1..3})" ]]
echo 'PASS update-branch: mergeable が MERGEABLE なら、コンフリクトの文でも標準エラーの先頭 100 字を出す'

prepare
check_update "取り込み: 失敗（60 秒たっても head が変わらない） head: $old_head" 1
[[ $(<"$test_dir/clock") == 60 && $(<"$test_dir/sleeps") == "$(printf '5\n%.0s' {1..12})" ]]
echo 'PASS update-branch: 成功しても 60 秒で head が変わらなければ失敗'

prepare
jq '.assignee_type = "agent" | .assignee_id = "implementer"' "$test_dir/task.json" >"$test_dir/agent-task.json"
mv "$test_dir/agent-task.json" "$test_dir/task.json"
jq -s --arg body "マージの依頼: $old_head" \
	'[.[0] + {author_id:"orchestrator",author_type:"agent",content:$body}]' \
	"$test_dir/comment-prototype.json" >"$test_dir/comments.json"
check_update "取り込み: 書かない（マージを依頼済み） head: $old_head" 0
echo 'PASS update-branch: 担当が役でも、リーダーが今の head に依頼済みなら取り込まず、コメントも書かない'

prepare
jq '.state = "CLOSED"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 書かない（PR がマージ済みか閉じている） head: $old_head" 0
prepare
fixture gh-pr-branch-state | jq '.mergeStateStatus = "BEHIND"' >"$test_dir/branch-state.json"
check_update "取り込み: しない（Dependabot の PR） head: $old_head" 0
echo 'PASS update-branch: 閉じた PR と Dependabot の PR は取り込まない'

prepare
jq '.author = null' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 未確認 head: $old_head" 0
echo 'PASS update-branch: 作者を読めない PR は取り込まない'

prepare
touch "$test_dir/allow-missing-fields"
jq 'del(.headRefOid)' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update '取り込み: 未確認 head: 不明' 0
echo 'PASS update-branch: head を読めない PR は取り込まない'
