#!/usr/bin/env bash
# squad-pr-watch-*-test.sh が読み込む共通の準備。単独では実行しない。

script="$root/common/monitor/squad-pr-watch"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/pr-watch-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export PR_WATCH_TEST_DIR="$test_dir"
export PR_WATCH_TEST_ROOT="$root"
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"
fixture() { python3 "$root/tests/pr-watch-fixture.py" base "$@"; }
fixture issue-comments agent >"$test_dir/comment-prototype.json"
fixture issue-runs direct >"$test_dir/run-prototype.json"
fixture gh-pr-checks | jq '.statusCheckRollup[0]' >"$test_dir/check-prototype.json"
mkdir -p "$test_dir/bin"
# Linux の引数の上限を超える jq の呼び出しを拒む包み。拒んだ呼び出しは、終わるときに記録を確認する。
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
export PATH="$test_dir/bin:$PATH"

cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
stub_args=("$@")
# 記録と見本の返却は、補助の 1 回の呼び出しで済ませる。見本を返さずに終わる呼び出しは、終了時に記録だけする。
stub() { recorded=1; python3 "$PR_WATCH_TEST_ROOT/tests/cli-stub.py" pr-watch "$dir" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
if [[ -f $dir/fail && "${1-} ${2-} ${3-}" == "$(<"$dir/fail")" ]]; then
	echo 'CLI mock failure' >&2
	exit 1
fi
emit() { stub emit "$@"; }
run_hook() {
	local hook="$dir/$1"
	if [[ -f $hook ]]; then
		mv "$hook" "$hook.used"
		bash "$hook.used" >&2
	fi
}
case "${1-} ${2-} ${3-}" in
'version  ') echo 'multica fixture-version' ;;
'squad list --output') emit squad-list "$dir/squads.json" ;;
'issue get test-issue')
	emit issue-get "$dir/task.json"
	if [[ -n ${PR_WATCH_CALLER-} ]]; then run_hook "after-issue-get-$PR_WATCH_CALLER"; fi
	;;
'issue pull-requests test-issue') cat "$dir/pulls.json" ;;
'agent list --output') cat "$dir/agents.json" ;;
"agent get $3")
 jq --arg id "$3" '.[] | select(.id == $id)' "$dir/agents.json" >"$dir/agent-response.json"
 emit agent-get "$dir/agent-response.json" ;;
'issue runs test-issue') emit issue-runs "$dir/runs.json" ;;
'squad member list') emit squad-member-list "$dir/members.json" ;;
'issue wakeup list')
	run_hook before-wakeup-list
	emit issue-wakeups "$dir/rules.json"
	run_hook after-wakeup-list
	;;
'issue metadata set' | 'issue metadata delete')
	operation=$3
	shift 4
	key= value= type=string
	while (($#)); do
		case $1 in --key) key=$2 ;; --value) value=$2 ;; --type) type=$2 ;; esac
		shift 2
	done
	# 指定した操作とキーの metadata だけを失敗させる（fail-metadata に「set キー」の形で書く）。
	if [[ -f $dir/fail-metadata && "$operation $key" == "$(<"$dir/fail-metadata")" ]]; then
		echo 'CLI mock failure' >&2
		exit 1
	fi
	if [[ $operation == set && $key == pr_link_no_repository_notice ]]; then run_hook before-notice-mark; fi
	if [[ $operation == delete ]]; then
		jq --arg key "$key" 'del(.metadata[$key])' "$dir/task.json" >"$dir/metadata-updated.json"
	elif [[ $type == number ]]; then
		jq --arg key "$key" --argjson value "$value" '.metadata[$key] = $value' "$dir/task.json" >"$dir/metadata-updated.json"
	else
		jq --arg key "$key" --arg value "$value" '.metadata[$key] = $value' "$dir/task.json" >"$dir/metadata-updated.json"
	fi
	mv "$dir/metadata-updated.json" "$dir/task.json"
	echo '{}'
	;;
'issue wakeup delete')
	if [[ -f $dir/strict-wakeup-delete ]] && ! jq -e --arg id "$5" 'any(.[]; .id == $id)' "$dir/rules.json" >/dev/null; then
		echo 'wakeup not found' >&2
		exit 4
	fi
	jq --arg id "$5" '[.[] | select(.id != $id)]' "$dir/rules.json" >"$dir/rules-updated.json"
	mv "$dir/rules-updated.json" "$dir/rules.json"
	echo '{}'
	;;
'issue wakeup create')
	args=$(jq -cn --args '$ARGS.positional' -- "$@")
	file=$(jq -er 'index("--instruction-file") as $i | .[$i+1]' <<<"$args")
	jq -Rs --argjson args "$args" '{args:$args, body:.}' <"$file" >>"$dir/wakeups.jsonl"
	if [[ $(head -n 1 "$file") == '紐付いていない PR のマージ待ちの見張りで起きました。' ]]; then
		# 登録後に残す規則の返信先を読むため、作成を一覧にも反映する。
		python3 "$PR_WATCH_TEST_ROOT/tests/pr-watch-fixture.py" base issue-wakeups >"$dir/rule-prototype.json"
		jq -n --slurpfile base "$dir/rule-prototype.json" --slurpfile created "$dir/wakeup-prototype.json" \
			--rawfile instruction "$file" --argjson args "$args" '$base[0] + {
			id:$created[0].id, created_at:$created[0].created_at, instruction:$instruction,
			parent_comment_id:($args | index("--parent") as $i | .[$i+1])
		}' >"$dir/created-rule.json"
		jq --slurpfile created "$dir/created-rule.json" '. + [$created[0]]' "$dir/rules.json" >"$dir/updated.json"
		mv "$dir/updated.json" "$dir/rules.json"
	fi
	if [[ -f $dir/wakeup-response.json ]]; then
		emit issue-wakeup-create "$dir/wakeup-response.json"
	else
		emit issue-wakeup-create "$dir/wakeup-prototype.json"
	fi
	# ci-wait の登録後の再読と解除も、実際の状態遷移として検査する。
	if [[ -f $dir/persist-created-rule ]]; then
		python3 "$PR_WATCH_TEST_ROOT/tests/pr-watch-fixture.py" base issue-wakeups >"$dir/rule-prototype.json"
		jq --slurpfile base "$dir/rule-prototype.json" --slurpfile response "$dir/wakeup-prototype.json" --rawfile body "$file" \
			'. + [$base[0] + {id:$response[0].id,agent_id:"orchestrator",mode:"once",enabled:true,
			condition:{type:"pull_request",event:"checks_finished"},instruction:$body}]' "$dir/rules.json" >"$dir/rules-updated.json"
		mv "$dir/rules-updated.json" "$dir/rules.json"
	fi
	;;
'issue comment list')
	thread=''
	since=''
	compact=false
	while (($#)); do
		if [[ $1 == --thread ]]; then thread=$2; fi
		if [[ $1 == --since ]]; then since=$2; fi
		if [[ $1 == --compact ]]; then compact=true; fi
		shift
	done
	jq --arg thread "$thread" --arg since "$since" --argjson compact "$compact" '[.[]
		| select($thread == "" or (.test_thread // "ci-thread") == $thread)
		| select($since == "" or (.created_at | sub("Z$"; "+00:00")) > $since)
		| del(.test_thread)
		| if $compact then del(.source_task_id) else . end]' "$dir/comments.json" >"$dir/comments-response.json"
	emit issue-comments "$dir/comments-response.json"
	run_hook after-comment-list
	;;
'issue comment add')
	comment_prototype=$dir/comment-prototype.json
	args=$(jq -cn --args '$ARGS.positional' -- "$@")
	parent=$(jq -r 'index("--parent") as $i | if $i == null then "" else .[$i+1] end' <<<"$args")
	if [[ $parent != "$(<"$dir/allowed-parent")" ]]; then
		echo "mock reply-scope rejection: parent=$parent" >&2
		exit 1
	fi
	while (($#)); do
		if [[ $1 == --content-file ]]; then
			jq -Rs --argjson args "$args" '{args: $args, body: .}' <"$2" >>"$dir/posted.jsonl"
			# posted-comment-author があるときだけ、書いたコメントに固有の ID・時刻・親・作者を付ける。
			author=
			if [[ -f $dir/posted-comment-author ]]; then author=$(<"$dir/posted-comment-author"); fi
			count=$(jq length "$dir/comments.json")
			jq --slurpfile base "$comment_prototype" --rawfile body "$2" --arg parent "$parent" --arg author "$author" --argjson count "$count" \
				'. + [$base[0] + {author_type: "agent", content: $body, test_thread: $parent}
				+ (if $author == "" then {} else {id: ("posted-\($count)"), parent_id: $parent, author_id: $author,
				created_at: (("2027-01-01T00:00:50Z" | fromdateiso8601) + $count | todateiso8601)} end)]' "$dir/comments.json" >"$dir/updated.json"
			mv "$dir/updated.json" "$dir/comments.json"
			run_hook after-comment-add
			echo '{}'
			exit 0
		fi
		shift
	done
	exit 1
	;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
EOF

cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
stub="$PR_WATCH_TEST_ROOT/tests/cli-stub.py"
if [[ ${1-} == --version ]]; then
	python3 "$stub" none "$PR_WATCH_TEST_DIR" gh gh-calls.jsonl record -- "$@"
	echo 'gh fixture-version'; exit 0
fi
if [[ -f $PR_WATCH_TEST_DIR/expected-pr-url ]]; then expected=$(<"$PR_WATCH_TEST_DIR/expected-pr-url"); else expected=$(jq -r '.metadata.pr_url' "$PR_WATCH_TEST_DIR/task.json"); fi
if [[ "${1-} ${2-} ${3-}" != "pr view $expected" || -f $PR_WATCH_TEST_DIR/fail-gh ]]; then
	python3 "$stub" none "$PR_WATCH_TEST_DIR" gh gh-calls.jsonl record -- "$@"
	[[ "${1-} ${2-} ${3-}" == "pr view $expected" ]] || exit 1
	echo 'gh mock failure' >&2; exit 1
fi
if [[ -f $PR_WATCH_TEST_DIR/pr-after-first.json ]]; then
	cp "$PR_WATCH_TEST_DIR/pr.json" "$PR_WATCH_TEST_DIR/pr-first.json"
	mv "$PR_WATCH_TEST_DIR/pr-after-first.json" "$PR_WATCH_TEST_DIR/pr.json"
	response="$PR_WATCH_TEST_DIR/pr-first.json"
else
	response="$PR_WATCH_TEST_DIR/pr.json"
fi
if [[ ${5-} == state,headRefOid,mergeable ]]; then
	if [[ -f $PR_WATCH_TEST_DIR/fail-conflicts && -f $PR_WATCH_TEST_DIR/mergeable-read ]]; then
		python3 "$stub" none "$PR_WATCH_TEST_DIR" gh gh-calls.jsonl record -- "$@"
		echo 'gh mock failure' >&2; exit 1
	fi
	touch "$PR_WATCH_TEST_DIR/mergeable-read"
	python3 "$stub" pr-watch "$PR_WATCH_TEST_DIR" gh gh-calls.jsonl emit gh-pr-mergeable "$PR_WATCH_TEST_DIR/mergeable.json" -- "$@"
else
	python3 "$stub" pr-watch "$PR_WATCH_TEST_DIR" gh gh-calls.jsonl emit gh-pr-checks "$response" -- "$@"
fi
EOF
chmod +x "$test_dir/bin/multica" "$test_dir/bin/gh"

fixture agent-get | jq '. as $base | [
 $base + {id:"orchestrator",name:"demo-orchestrator-test"},
 $base + {id:"monitor",name:"demo-ci-monitor-test"},
 $base + {id:"fixer",name:"demo-codex-fixer-test"},
 $base + {id:"implementer",name:"demo-codex-implementer-test"}
]' >"$test_dir/agents.base.json"
fixture issue-wakeup-create >"$test_dir/wakeup-prototype.json"

reset_fixture() {
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/gh-calls.jsonl"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/wakeups.jsonl"
	printf '[]' >"$test_dir/rules.json"
	printf '[]' >"$test_dir/comments.json"
	printf '[]' >"$test_dir/runs.json"
	printf '[]' >"$test_dir/members.json"
	printf 'ci-thread' >"$test_dir/allowed-parent"
	cp "$test_dir/agents.base.json" "$test_dir/agents.json"
	rm -f "$test_dir/fail-metadata" "$test_dir/posted-comment-author" "$test_dir/allow-missing-fields" "$test_dir/wakeup-response.json" "$test_dir/fail" "$test_dir/fail-gh" "$test_dir/pr-after-first.json" "$test_dir/persist-created-rule" "$test_dir/fail-conflicts" "$test_dir/mergeable-read" "$test_dir/expected-pr-url"
	jq '.[0]' "$root/tests/fixtures/cli/issue-pull-requests.json" >"$test_dir/pulls.json"
	fixture gh-pr-mergeable | jq '.state = "OPEN" | .headRefOid = "abcdef0123456789" | .mergeable = "MERGEABLE"' >"$test_dir/mergeable.json"
	fixture squad-list | jq '[. + {id:"test-squad",name:"Demo",leader_id:"orchestrator",archived_at:null}]' >"$test_dir/squads.json"
	jq '[.[] | select(.metadata | has("repository") and has("pr_url"))] | first' "$root/tests/fixtures/cli/issue-get.json" | jq '. + {id:"test-issue",status:"in_progress",status_category:"in_progress",assignee_type:"squad",assignee_id:"test-squad",metadata:(.metadata + {repository:"example/repo",pr_url:"https://github.com/example/repo/pull/67",ci_watch_thread:"ci-thread"})}' >"$test_dir/task.json"
	fixture gh-pr-checks | jq '. as $pr | .statusCheckRollup[0] as $check |
		$pr + {state:"OPEN",headRefOid:"abcdef0123456789",statusCheckRollup:[
		 $check + {status:"COMPLETED",conclusion:"FAILURE",workflowName:"CI",name:"test"},
		 {__typename:"StatusContext",state:"ERROR",context:"external"},
		 $check + {status:"IN_PROGRESS",conclusion:null,name:"lint"},
		 $check + {status:"COMPLETED",conclusion:"CANCELLED",name:"cancelled"}
		]}' >"$test_dir/pr.json"
}

check_output() {
	local expected=$1 output
	shift
	output=$(cd "$test_dir" && bash "$script" "$@")
	[[ $output == "$expected" ]] || {
		printf '期待した出力:\n%s\n実際の出力:\n%s\n' "$expected" "$output" >&2
		exit 1
	}
}

assert_jq() { jq -e "$@" >/dev/null; }
check_ci() {
	printf 'ci-thread' >"$test_dir/allowed-parent"
	check_output "$1" ci-check test-issue orchestrator monitor
}
check_held() {
	printf '%s' "${2:-handoff-comment}" >"$test_dir/allowed-parent"
	check_output "$1" ci-held test-issue "${2:-handoff-comment}"
}
hold_fixture() {
	jq --slurpfile base "$test_dir/comment-prototype.json" -n --arg content $'/note\nCI abcdef0: 失敗あり（demo-codex-fixer-test の作業中なので保留）\n' \
		'[$base[0] + {author_type: "agent", content: $content}]' >"$test_dir/comments.json"
}

# 作業先なしの知らせの検査に使う共通の準備。
no_repository_mark=pr_link_no_repository_notice
no_repository_heading='PR の作業先（repository）がありません。'
no_repository_next='リーダーが作業先を決めて記録し、紐付けを再確認します。決められない場合は人間に確認します。'
no_repository_pr=https://github.com/example/repo/pull/67
no_repository_line="紐付け: 作業先なし pr: $no_repository_pr"
# 作業先のないタスクと、起点にするコメント 1 件を用意する。書いたコメントには固有の ID・時刻・作者（リーダー）が付く。
no_repository_fixture() {
	reset_fixture
	jq 'del(.metadata.repository) | .status = "in_review"' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
	jq -n --slurpfile base "$test_dir/comment-prototype.json" '[$base[0] + {id:"origin-0",created_at:"2026-11-10T12:00:00Z",parent_id:null}]' >"$test_dir/comments.json"
	printf orchestrator >"$test_dir/posted-comment-author"
}
no_repository_unlinked_fixture() {
	no_repository_fixture
	local mark='紐付いていない PR のマージ待ちの見張りで起きました。'
	fixture issue-wakeups | jq --arg mark "$mark" '. as $base | [$base + {id:"mine",instruction:($mark + "\n確認")},
		$base + {id:"other",instruction:"PR の CI が終わりました。"}]' >"$test_dir/rules.json"
}
posted_count() { jq -s 'length' "$test_dir/posted.jsonl"; }
set_repository() {
	jq '.metadata.repository = "example/repo"' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}
add_comment() { # <ID> <作者の種類> <作者の ID> <親> <時刻> <本文>
	jq --slurpfile base "$test_dir/comment-prototype.json" --arg id "$1" --arg type "$2" --arg author "$3" --arg parent "$4" --arg at "$5" --arg body "$6" \
		'. + [$base[0] + {id:$id,author_type:$type,author_id:$author,parent_id:$parent,created_at:$at,content:$body}]' "$test_dir/comments.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/comments.json"
}
# 印を書く呼び出しが、知らせを書く呼び出しより先であることを確認する。
assert_mark_before_notice() {
	assert_jq -s '[.[] | .[0:3]] as $c
		| ($c | map(. == ["issue","metadata","set"]) | index(true)) as $mark
		| ($c | map(. == ["issue","comment","add"]) | index(true)) as $notice
		| $mark != null and $notice != null and $mark < $notice' "$test_dir/calls.jsonl"
}
