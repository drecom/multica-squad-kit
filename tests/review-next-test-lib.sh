#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/review-next-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export REVIEW_NEXT_TEST_DIR=$test_dir REVIEW_NEXT_TEST_ROOT=$root REVIEW_WAIT_TEST_DIR=$test_dir
unset MULTICA_AGENT_ID MULTICA_TASK_ID MULTICA_TASK_ENV_FILE
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"
fixture() { python3 "$root/tests/review-wait-fixture.py" base "$@"; }

mkdir -p "$test_dir/monitor" "$test_dir/bin" "$test_dir/guard"
cp "$root/common/monitor/squad-card" "$root/common/monitor/squad-review-next" "$root/common/monitor/squad-cli-lib" "$root/common/monitor/squad-task-id" "$root/common/monitor/squad-ctype-lib" "$root/common/monitor/squad-repeat-lib" "$test_dir/monitor/"
cp "$root/common/guard/task_env.py" "$test_dir/guard/"
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
export PATH="$test_dir/bin:$PATH"

cat >"$test_dir/monitor/squad-review-wait" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
printf '%s\n' "$*" >>"$dir/watch-calls"
exit "$(<"$dir/watch-status")"
EOF
cat >"$test_dir/monitor/squad-task-state" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
printf '%s\n' "$*" >>"$dir/state-calls"
if [[ -f $dir/state-fail ]]; then cat "$dir/state-fail" >&2; exit 1; fi
if [[ ${1-} != show ]]; then
	[[ ! -f $dir/state-out ]] || cat "$dir/state-out"
	exit 0
fi
[[ -f $dir/state-show ]] || { printf '%s\n' "${REVIEW_NEXT_TEST_STATE_MISSING:-今の状態のセクションがない}" >&2; exit 1; }
cat "$dir/state-show"
EOF
cat >"$test_dir/monitor/squad-usage-wait" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
if [[ ${3-} == review ]]; then
	printf '%s\n' "$*" >>"$dir/review-pick-calls"
	if [[ -f $dir/review-pick-out ]]; then
		cat "$dir/review-pick-out"
	else
		for arg in "${@:4}"; do
			[[ $arg == --* ]] && break
			printf 'ロール: %s %s\n' "$arg" "$(jq -r --arg v "$arg" '[.[].member_id] as $m | first([$v, "codex-" + $v, "claude-" + $v][] | select(. as $k | $m | index($k))) // $v' "$dir/members.json")"
		done
		echo '使用率の確認: review は待たない（頼むロール: テスト）。上限に達した枠はない'
	fi
	exit "$(cat "$dir/review-pick-status" 2>/dev/null || echo 0)"
fi
echo "予期しない呼び出し: $*" >&2
exit 1
EOF
chmod +x "$test_dir/monitor/squad-review-wait" "$test_dir/monitor/squad-task-state" "$test_dir/monitor/squad-usage-wait"

cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$REVIEW_NEXT_TEST_DIR
stub_args=("$@")
stub() { python3 "$REVIEW_NEXT_TEST_ROOT/tests/cli-stub.py" review-wait "$dir" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
case "${1-} ${2-} ${3-}" in
'version  ') echo 'multica fixture-version' ;;
'issue get test-issue') stub emit issue-get "$dir/issue.json" ;;
'issue comment list')
	[[ ! -f $dir/comments-fail ]] || { echo 'CLI mock comment list failure' >&2; exit 1; }
	stub emit issue-comments "$dir/comments.json" ;;
'issue label list') [[ ! -f $dir/labels-fail ]] || { echo 'CLI mock label failure' >&2; exit 1; }
	stub emit issue-labels "$dir/issue-labels.json" ;;
'label list --output') stub emit label-list "$dir/labels.json" ;;
'squad list --output') stub emit squad-list "$dir/squads.json" ;;
'squad member list') stub emit squad-member-list "$dir/members.json" ;;
"agent get $3")
	jq --arg id "$3" '.[] | select(.id == $id)' "$dir/agents.json" >"$dir/agent-response.json"
	stub emit agent-get "$dir/agent-response.json" ;;
"issue runs test-issue") stub emit issue-runs "$dir/runs.json" ;;
'skill get skill-demo')
	[[ ! -f $dir/skill-fail ]] || { echo 'CLI mock skill failure' >&2; exit 1; }
	stub emit skill-get-content "$dir/skill.json" ;;
'issue comment add')
	[[ ! -f $dir/post-fail ]] || { echo 'CLI mock comment add failure' >&2; exit 1; }
	args=$(jq -cn --args '$ARGS.positional' -- "$@")
	file=$(jq -er 'index("--content-file") as $i | .[$i+1]' <<<"$args")
	if [[ -f $dir/reject-add ]]; then
		jq -Rs --argjson args "$args" '{args: $args, body: .}' <"$file" >>"$dir/rejected.jsonl"
		cat "$dir/reject-add" >&2
		exit 1
	fi
	jq -Rs --argjson args "$args" '{args: $args, body: .}' <"$file" >>"$dir/posted.jsonl"
	stub posted issue-comment-add posted-comment ;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/multica"

cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$REVIEW_NEXT_TEST_DIR
stub_args=("$@")
stub() { python3 "$REVIEW_NEXT_TEST_ROOT/tests/cli-stub.py" gh "$dir" gh calls-gh.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
if [[ ${1-} == pr && ${2-} == view && ${3-} == https://github.com/demo/project/pull/7 ]]; then
	[[ ! -f $dir/state-pr-fail ]] || { echo 'gh mock pr state failure' >&2; exit 1; }
	echo x >>"$dir/state-reads"
	if [[ -f $dir/state-second.json && $(wc -l <"$dir/state-reads") -gt 1 ]]; then
		stub emit gh-pr-branch-state "$dir/state-second.json"
	else
		stub emit gh-pr-branch-state "$dir/state.json"
	fi
elif [[ ${1-} == pr && ${2-} == view ]]; then
	[[ ${3-} == 7 && ${4-} == --repo && ${5-} == demo/project ]] || { echo "Unexpected mock call: $*" >&2; exit 1; }
	[[ ! -f $dir/pr-fail ]] || { echo 'gh mock pr failure' >&2; exit 1; }
	stub emit gh-dependabot-pr "$dir/pr.json"
elif [[ ${1-} == api ]]; then
	case "${2-}" in
	user)
		[[ ! -f $dir/viewer-fail ]] || { echo 'gh mock viewer failure' >&2; exit 1; }
		stub emit gh-viewer "$dir/viewer.json" ;;
	'repos/demo/project/issues/7/comments?per_page=100')
		[[ ${3-} == --paginate ]]
		[[ ! -f $dir/pr-comments-fail ]] || { echo 'gh: Bad Gateway (HTTP 502)' >&2; exit 1; }
		stub emit gh-pr-comments "$dir/pr-comments.json" ;;
	--help)
		printf 'FLAGS\n      --paginate        Make additional HTTP requests to fetch all pages of results\n  -X, --method string   The HTTP method for the request\n' ;;
	'repos/demo/project/compare/'*)
		echo "${2#repos/demo/project/compare/}" >>"$dir/compare-calls"
		[[ ! -f $dir/compare-fail ]] || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; }
		stub emit gh-compare "$dir/compare.json" ;;
	'repos/demo/project/pulls/7/files?per_page=100')
		[[ ${3-} == --paginate ]]
		[[ ! -f $dir/files-fail ]] || { echo 'gh: Bad Gateway (HTTP 502)' >&2; exit 1; }
		stub emit gh-pr-files "$dir/files.json" ;;
	'repos/demo/project/contents/.agents/review-paths?ref='*)
		echo "${2#*ref=}" >>"$dir/paths-refs"
		case $(<"$dir/paths-mode") in
		absent) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;;
		error) echo 'gh: Internal Server Error (HTTP 500)' >&2; exit 1 ;;
		*) stub emit gh-file "$dir/paths-file.json" ;;
		esac ;;
	*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
	esac
else
	echo "Unexpected mock call (書き込みは禁止): $*" >&2
	exit 1
fi
EOF
chmod +x "$test_dir/bin/gh"

fail() { printf '%s\n' "$*" >&2; exit 1; }
sha=0123456789abcdef0123456789abcdef01234567

jq '.[2] + {assignee_type: "squad", assignee_id: "squad-test"}
	| .metadata += {pr_url: "https://github.com/demo/project/pull/7", repository: "demo/project"}' \
	"$root/tests/fixtures/cli/issue-get.json" >"$test_dir/issue.base.json"
fixture squad-list | jq '[. + {id: "squad-test", name: "DEMO-TEST", leader_id: "orchestrator", archived_at: null}]' >"$test_dir/squads.json"
fixture agent-get | jq '. as $base | [
	"code-reviewer", "ux-reviewer", "security-reviewer", "performance-reviewer", "qa", "claude-implementer", "claude-principal",
	(("claude-", "codex-") as $side | ("code", "ux", "security", "performance") as $view | $side + $view + "-reviewer")
	| . as $role | $base + {id: $role, name: ("demo-" + $role + "-test"), model: "claude-sonnet-5-5", archived_at: null}
		| if $role == "claude-implementer" then .skills = [{description: "fixture", enabled: true, id: "skill-demo", name: "demo-verify"}] else . end
] + [
	$base + {id: "orchestrator", name: "demo-orchestrator-test", model: "claude-fable-5-2", archived_at: null},
	$base + {id: "archived-qa", name: "demo-qa-test", model: "claude-sonnet-5-5", archived_at: "2026-01-01T00:00:00Z"},
	$base + {id: "other-ux-reviewer", name: "other-ux-reviewer-test", model: "claude-sonnet-5-5", archived_at: null}
]' >"$test_dir/agents.json"
set_roster() {
	fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$@" >"$test_dir/members.json"
}
fixture label-list | jq '. as $base | [
	$base + {id: "label-imp", name: "重要", resource_type: "issue"},
	$base + {id: "label-dev", name: "開発", resource_type: "issue"},
	$base + {id: "label-imp-project", name: "重要", resource_type: "project"}
]' >"$test_dir/labels.json"
set_issue_labels() {
	fixture issue-labels | jq --args '. as $base | [$ARGS.positional[] | $base + {id: .}]' -- "$@" >"$test_dir/issue-labels.json"
}
set_files() {
	fixture gh-pr-files | jq --args '. as $base | [$ARGS.positional[] | split(":") as $p
		| $base + {filename: $p[0], status: (if $p[1] then "renamed" else "modified" end)}
		| if $p[1] then del(.patch) + {previous_filename: $p[1]} else . end]' -- "$@" >"$test_dir/files.json"
}
set_paths() {
	local content
	content=$(base64 | tr -d '\n')
	fixture gh-file | jq --arg content "$content" '. + {content: $content, encoding: "base64", type: "file"}' >"$test_dir/paths-file.json"
	echo present >"$test_dir/paths-mode"
}
all_roles=(code-reviewer ux-reviewer security-reviewer performance-reviewer qa)
side_roles=(claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer qa)

status=0
reset() {
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/calls-gh.jsonl"
	: >"$test_dir/watch-calls"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/rejected.jsonl"
	printf '[]' >"$test_dir/runs.json"
	unset MULTICA_TASK_ID
	: >"$test_dir/paths-refs"
	: >"$test_dir/compare-calls"
	: >"$test_dir/state-calls"
	: >"$test_dir/state-reads"
	rm -f "$test_dir/state-second.json" "$test_dir/state-pr-fail" "$test_dir/viewer-fail" "$test_dir/pr-comments-fail" "$test_dir/skill-fail"
	fixture gh-pr-branch-state >"$test_dir/state.json"
	fixture gh-viewer >"$test_dir/viewer.json"
	echo '[]' >"$test_dir/pr-comments.json"
	fixture skill-get-content | jq '.content = "fixture"' >"$test_dir/skill.json"
	rm -f "$test_dir/state-fail" "$test_dir/state-show" "$test_dir/state-out" "$test_dir/review-pick-calls" "$test_dir/review-pick-out" "$test_dir/review-pick-status"
	fixture gh-compare | jq '.status = "ahead"' >"$test_dir/compare.json"
	rm -f "$test_dir/compare-fail"
	rm -f "$test_dir/reject-add"
	rm -f "$test_dir/comments-fail" "$test_dir/labels-fail" "$test_dir/post-fail" "$test_dir/pr-fail" "$test_dir/files-fail"
	echo 0 >"$test_dir/watch-status"
	echo absent >"$test_dir/paths-mode"
	echo '[]' >"$test_dir/comments.json"
	cp "$test_dir/issue.base.json" "$test_dir/issue.json"
	jq '.baseRefName = "release"' <(fixture gh-dependabot-pr) >"$test_dir/pr.json"
	set_roster claude-implementer orchestrator "${all_roles[@]}" archived-qa other-ux-reviewer
	set_issue_labels label-dev
	set_files README.md
}
reply_run_id=fixture-id-000014
reply_uuid=$(printf '%s-%s-%s-%s-%s' 0123abcd 4567 89ef 0123 456789abcdef)
set_reply_run() {
	local trigger=$1 ids=${2:-[]}
	fixture issue-runs comment | jq --arg id "$reply_run_id" --arg trigger "$trigger" --argjson ids "$ids" \
		'. + {id: $id, status: "running", trigger_comment_id: $trigger, delivered_comment_ids: [], coalesced_comment_ids: $ids}' | jq -s '.' >"$test_dir/runs.json"
	export MULTICA_TASK_ID=$reply_run_id
}
reject_reply() {
	printf 'Error: 409 parent_id x is not a comment this task may reply under; set parent_id (--parent) to %s or a coalesced comment id' "$reply_uuid" >"$test_dir/reject-add"
}
run() {
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next request test-issue trigger-1 "$sha" "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
expect_status() {
	[[ $status == "$1" ]] || { printf '終了コード %s を期待したが %s\n出力:\n%s\n標準エラー:\n%s\n' "$1" "$status" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
}
read_range_rereview=$SQUAD_READ_RANGE_REREVIEW
read_range_review='読む範囲: レビューのロールは、対象の差分か成果物と、それが触れる箇所を読む。タスクと PR のコメントは、この依頼と、成功の条件の表を置いた、設計の確認が通った最新の設計のロールのコメントと、実装・修正のロールの確認の結果と、自分の前の結果と、そのあとの修正の依頼のほかは読まない'
expect_key() {
	if [[ $1 == qa || -z ${EXPECT_KEY_PREFIX-} ]]; then printf '%s' "$1"; else printf '%s%s' "$EXPECT_KEY_PREFIX" "$1"; fi
}
expect_request() {
	local roles=$1 reason=$2 mentions='' role id watch=''
	for role in ${roles//、/ }; do
		id=$(expect_key "$role")
		mentions+="${mentions:+ }[@demo-${id}-test](mention://agent/${id})"
		watch+="${watch:+ }${id}"
	done
	expect_status 0
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	jq -e '.args[0:3] == ["issue", "comment", "add"] and .args[3] == "test-issue" and (.args | index("--parent") as $i | .[$i + 1]) == "trigger-1"' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "投稿の引数が違う: $(<"$test_dir/posted.jsonl")"
	local expected actual
	expected=$(printf '確認するコミット: %s\n返事を待つロール: %s\n観点: %s（%s）\n%s対象の PR: https://github.com/demo/project/pull/7\n%s\nレビューの回: %s\n' "$sha" "$mentions" "$roles" "$reason" "${EXPECT_CARRY:+${EXPECT_CARRY}$'\n'}" "${expect_gate:-レビュー前の検証: 定義なし}" "${4:-初回}")
	[[ -z ${3-} ]] || expected+=$'\n'"$3"
	[[ -z ${5-} ]] || expected+=$'\n'"$5"
	if [[ " ${roles//、/ } " != *' qa '* ]]; then
		if [[ -n ${5-} ]]; then expected+=$'\n'"$read_range_rereview"; else expected+=$'\n'"$read_range_review"; fi
	fi
	actual=$(jq -rs '.[0].body' "$test_dir/posted.jsonl")
	[[ $actual == "$expected" ]] || { printf '期待したコメント:\n%s\n実際のコメント:\n%s\n標準エラー:\n%s\n' "$expected" "$actual" "$(<"$test_dir/err")" >&2; exit 1; }
	[[ $(<"$test_dir/watch-calls") == "watch test-issue trigger-1 $watch" ]] || fail "監視の引数が違う: $(<"$test_dir/watch-calls")"
	[[ $(<"$test_dir/out") == $'観点: '"${roles}（${reason}）"$'\n依頼: posted-comment' ]] || fail "標準出力が違う: $(<"$test_dir/out")"
}
expect_no_comment() {
	[[ ! -s $test_dir/posted.jsonl ]] || fail "コメントを書いてはいけない: $(<"$test_dir/posted.jsonl")"
}
all='code-reviewer、ux-reviewer、security-reviewer、performance-reviewer、qa'
all_reason() { printf '対応を読めないため、有効な観点をすべて頼む: %s' "$1"; }
