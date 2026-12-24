#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
if [[ ${BASH_ENV:-} != "$root/tests/run-hook.sh" ]]; then unset BASH_ENV; fi

old_head=d1a058a24c2d8d66aeaa738a1823ad6fb0871e6a
new_head=a${old_head:1}
url=https://github.com/example/repo/pull/67
export UPDATE_BRANCH_TEST_URL=$url UPDATE_BRANCH_OLD_HEAD=$old_head
endpoint=repos/example/repo/pulls/67/update-branch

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
printf 'wait:%s\n' "$(grep -cF '"comment","list"' "$dir/calls.jsonl" || true)" >>"$dir/comment-checks"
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
"pr view $url --json state,author,headRefOid,baseRefOid,mergeStateStatus,mergeable,headRepository")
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
"api --method PUT repos/example/repo/pulls/67/update-branch -f expected_head_sha=$UPDATE_BRANCH_OLD_HEAD")
	record "$@"
	printf 'put:%s\n' "$(grep -cF '"comment","list"' "$dir/calls.jsonl" || true)" >>"$dir/comment-checks"
	printf '%s\n' '標準出力は結果の行に含めない'
	if [[ -f $dir/update-error ]]; then cat "$dir/update-error" >&2; exit 1; fi
	;;
*) printf 'Unexpected gh call: %s\n' "$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/gh" "$test_dir/bin/date" "$test_dir/bin/sleep"

reset_fixture
fixture gh-pr-branch-state | jq --arg head "$old_head" \
	'. + {author:{login:"reviewed-author",is_bot:false},headRefOid:$head,mergeStateStatus:"BEHIND",headRepository:(.headRepository + {nameWithOwner:"example/repo"})}' \
	>"$test_dir/behind.json"

prepare() {
	: >"$test_dir/gh-calls.jsonl"
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/sleeps"
	: >"$test_dir/comment-checks"
	printf '0\n' >"$test_dir/clock"
	printf '[]\n' >"$test_dir/comments.json"
	printf '[]\n' >"$test_dir/runs.json"
	rm -f "$test_dir/branch-later.json" "$test_dir/mergeable-later.json" "$test_dir/update-error"
	cp "$test_dir/behind.json" "$test_dir/branch-state.json"
	jq '{state,headRefOid,mergeable}' "$test_dir/behind.json" >"$test_dir/mergeable.json"
}

check_update() {
	local expected=$1 count=$2
	shift 2
	check_output "$expected" update-branch test-issue "$url" "$old_head" "$@"
	assert_jq -s --arg endpoint "$endpoint" --arg head "$old_head" --argjson count "$count" '
		[.[] | select(.[0:3] == ["api","--method","PUT"])] ==
			[range($count) | ["api","--method","PUT",$endpoint,"-f",("expected_head_sha="+$head)]]' "$test_dir/gh-calls.jsonl"
	assert_jq -s 'all(.[]; .[0:2] == ["issue","get"] or .[0:3] == ["issue","comment","list"] or .[0:2] == ["issue","runs"] or .[0:2] == ["squad","list"] or .[0:2] == ["agent","get"] or .[0:3] == ["squad","member","list"])' "$test_dir/calls.jsonl"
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
cp "$test_dir/task.json" "$test_dir/squad-task.json"
jq '.assignee_type = "agent" | .assignee_id = "implementer"' "$test_dir/task.json" >"$test_dir/agent-task.json"
mv "$test_dir/agent-task.json" "$test_dir/task.json"
jq -s --arg body "マージの依頼: $old_head" \
	'[.[0] + {author_id:"orchestrator",author_type:"agent",content:$body}]' \
	"$test_dir/comment-prototype.json" >"$test_dir/comments.json"
check_update "取り込み: 書かない（マージを依頼済み） head: $old_head" 0 --leader orchestrator
mv "$test_dir/squad-task.json" "$test_dir/task.json"
echo 'PASS update-branch: 担当がロールでも、リーダーが今の head に依頼済みなら取り込まず、コメントも書かない'

prepare
jq -s --arg head "$old_head" '
	def comment($id; $time; $text):
		.[0] + {id:$id, author_type:"agent", author_id:"orchestrator", created_at:$time, content:$text};
	[comment("final-1"; "2026-01-01T00:00:00Z";
		"見直しの種類: 最終レビュー\n確認するコミット: " + $head + "\n返事を待つロール: [@p](mention://agent/principal)"),
	 comment("merge-1"; "2026-01-01T00:02:00Z";
		"> マージの依頼: " + $head + "\n> 前の回: final-1")]' \
	"$test_dir/comment-prototype.json" >"$test_dir/comments.json"
cp "$test_dir/comments.json" "$test_dir/merge-comments.json"
jq --arg head "$new_head" '.headRefOid = $head' "$test_dir/behind.json" >"$test_dir/branch-later.json"
printf '5\n' >"$test_dir/branch-at"
check_update "取り込み: 取り込んだ head: $new_head 前の head: $old_head" 1 --leader orchestrator
assert_jq -s 'any(.[]; .[0:2] == ["issue","runs"])' "$test_dir/calls.jsonl"
prepare
cp "$test_dir/merge-comments.json" "$test_dir/comments.json"
fixture issue-runs comment | jq '[. + {trigger_comment_id:"merge-1",delivered_comment_ids:[]}]' >"$test_dir/runs.json"
check_update "取り込み: 書かない（マージを依頼済み） head: $old_head" 0 --leader orchestrator
echo 'PASS update-branch: 引用だけのマージの依頼は、実行の一覧で着手を確認してから依頼済みとする'

substitute_decided_round() {
	prepare
	jq '.[0] as $base | [
		$base + {id:"codex-sec",name:"demo-codex-security-reviewer-test",model:"gpt-5",archived_at:null},
		$base + {id:"claude-sec",name:"demo-claude-security-reviewer-test",model:"claude-opus-4",archived_at:null}]' "$test_dir/agents.base.json" >"$test_dir/agents.json"
	fixture squad-member-list | jq '. as $base | [
		$base + {member_type:"agent",member_id:"codex-sec"},
		$base + {member_type:"agent",member_id:"claude-sec"}]' >"$test_dir/members.json"
	jq -s --arg head "$old_head" '
		def comment($id; $time; $author; $text):
			.[0] + {id:$id, author_type:"agent", author_id:$author, created_at:$time, content:$text};
		[comment("final-1"; "2026-01-01T00:00:00Z"; "orchestrator";
			"見直しの種類: 最終レビュー\n確認するコミット: " + $head + "\n返事を待つロール: [@s](mention://agent/codex-sec)"),
		 (comment("retry-1"; "2026-01-01T00:01:00Z"; "orchestrator";
			"[@s](mention://agent/claude-sec) 頼み直します。\n\n代わりのロール: codex-sec claude-sec") + {parent_id:"final-1"}),
		 comment("decide-1"; "2026-01-01T00:02:00Z"; "claude-sec"; "返事の待ち: 次の依頼を決めます"),
		 comment("merge-1"; "2026-01-01T00:03:00Z"; "claude-sec";
			"> マージの依頼: " + $head + "\n> 前の回: final-1")]' \
		"$test_dir/comment-prototype.json" >"$test_dir/comments.json"
	fixture issue-runs comment | jq '[. + {trigger_comment_id:"merge-1",delivered_comment_ids:[]}]' >"$test_dir/runs.json"
}

substitute_decided_round
check_update "取り込み: 書かない（マージを依頼済み） head: $old_head" 0 --leader orchestrator
echo 'PASS update-branch: 代わりのロールが決めた回のあとに、そのロールが書いたマージの依頼も、実行の一覧で着手を確認して依頼済みと読む'

unreadable_expect="取り込み: 未確認 head: $old_head"
cp "$test_dir/squads.json" "$test_dir/squads.saved.json"
cp "$test_dir/task.json" "$test_dir/task.saved.json"

substitute_decided_round
rm "$test_dir/members.json"
check_update "$unreadable_expect" 0 --leader orchestrator
echo 'PASS update-branch: 代わりのロールの回で、ロールの一覧の読み取り（メンバー一覧）が失敗したら、取り込まず未確認'

substitute_decided_round
rm "$test_dir/agents.json"
check_update "$unreadable_expect" 0 --leader orchestrator
echo 'PASS update-branch: 代わりのロールの回で、ロールの一覧の読み取り（エージェント）が失敗したら、取り込まず未確認'

substitute_decided_round
rm "$test_dir/squads.json"
check_update "$unreadable_expect" 0 --leader orchestrator
cp "$test_dir/squads.saved.json" "$test_dir/squads.json"
echo 'PASS update-branch: 代わりのロールの回で、スクワッドの一覧を読めなければ、取り込まず未確認'

substitute_decided_round
jq '.assignee_type = "agent" | .assignee_id = "implementer"' "$test_dir/task.json" >"$test_dir/agent-task.json"
mv "$test_dir/agent-task.json" "$test_dir/task.json"
MULTICA_AGENT_ID=implementer check_update "取り込み: 書かない（マージを依頼済み） head: $old_head" 0 --leader orchestrator
cp "$test_dir/task.saved.json" "$test_dir/task.json"
echo 'PASS update-branch: 代わりのロールの回で、担当がロールのタスクをリーダーでないロールが実行しても、行を書いたリーダーのスクワッドの一覧で読み、担当がスクワッドのときと同じ結果になる'

prepare
jq '. += [ (.[0] | .id="second-squad" | .leader_id="other-leader") ]' "$test_dir/squads.json" >"$test_dir/two-squads.json"
mv "$test_dir/two-squads.json" "$test_dir/squads.json"
jq -s --arg body "マージの依頼: $old_head" \
	'[.[0] + {author_id:"other-leader",author_type:"agent",content:$body}]' \
	"$test_dir/comment-prototype.json" >"$test_dir/comments.json"
jq '.mergeStateStatus = "CLEAN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 不要（CLEAN） head: $old_head" 0
echo 'PASS update-branch: 別のスクワッドのリーダーが書いた行は依頼済みと読まない'

prepare
jq '.state = "CLOSED"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 書かない（PR がマージ済みか閉じている） head: $old_head" 0
prepare
jq '.author.login = "app/dependabot"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: しない（Dependabot の PR） head: $old_head" 0
echo 'PASS update-branch: 閉じた PR と Dependabot の PR は取り込まない'

prepare
jq '.author = null' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 未確認 head: $old_head" 0
echo 'PASS update-branch: 作者を読めない PR は取り込まない'

prepare
touch "$test_dir/allow-missing-fields"
jq 'del(.headRefOid)' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 未確認 head: $old_head" 0
echo 'PASS update-branch: head を読めない PR は取り込まない'

prepare
jq --arg head "$new_head" '.headRefOid = $head' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: やり直す（head が変わった） head: $new_head" 0
prepare
jq '.mergeStateStatus = "UNKNOWN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
jq --arg head "$new_head" '.headRefOid = $head' "$test_dir/behind.json" >"$test_dir/branch-later.json"
echo 10 >"$test_dir/branch-at"
check_update "取り込み: やり直す（head が変わった） head: $new_head" 0
prepare
echo 'head changed' >"$test_dir/update-error"
jq --arg head "$new_head" '.headRefOid = $head | .mergeable = "CONFLICTING"' "$test_dir/mergeable.json" >"$test_dir/new-mergeable.json"
mv "$test_dir/new-mergeable.json" "$test_dir/mergeable.json"
check_update "取り込み: やり直す（head が変わった） head: $new_head" 1
echo 'PASS update-branch: 最初の読み取り、UNKNOWN の待ち、失敗後の head の変化を見分ける'

prepare
jq '.headRepository.nameWithOwner = "example/fork"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: しない（fork の PR） head: $old_head" 0
jq '.headRepository = null' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 未確認 head: $old_head" 0
echo 'PASS update-branch: fork と head のリポジトリを読めない PR は取り込まない'

prepare
check_update "取り込み: 書かない（終わった規則で起きた） head: $old_head" 0 --rule stale-rule
[[ ! -s $test_dir/gh-calls.jsonl ]]
echo 'PASS update-branch: 終わった規則では PR を読まない'

prepare
jq '.mergeStateStatus = "UNKNOWN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
cp "$test_dir/behind.json" "$test_dir/branch-later.json"
echo 30 >"$test_dir/branch-at"
echo 'missing permission' >"$test_dir/update-error"
check_update "取り込み: 失敗（missing permission） head: $old_head" 1
assert_jq -s '[.[] | select(.[0:3] == ["issue","comment","list"])] | length == 2' "$test_dir/calls.jsonl"
[[ $(head -4 "$test_dir/comment-checks") == $'wait:1\nwait:1\nwait:1\nput:2' ]]
echo 'PASS update-branch: UNKNOWN を待つ間はコメントを読まず、更新直前に読み直す'

prepare
jq '.metadata.pr_url = "https://github.com/wrong/repo/pull/2"' "$test_dir/task.json" >"$test_dir/other-task.json"
mv "$test_dir/other-task.json" "$test_dir/task.json"
jq '.mergeStateStatus = "CLEAN"' "$test_dir/behind.json" >"$test_dir/branch-state.json"
check_update "取り込み: 不要（CLEAN） head: $old_head" 0
check_output "取り込み: 失敗（作業先の PR でない） head: $old_head" \
	update-branch test-issue https://github.com/wrong/repo/pull/2 "$old_head"
echo 'PASS update-branch: 引数の PR を使い、作業先と違う URL を拒む'
