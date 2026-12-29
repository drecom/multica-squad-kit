#!/usr/bin/env bash
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/usage-wait-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export USAGE_WAIT_TEST_DIR=$test_dir USAGE_WAIT_TEST_ROOT=$root REVIEW_WAIT_TEST_DIR=$test_dir
unset MULTICA_AGENT_ID
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"
fixture() { python3 "$root/tests/review-wait-fixture.py" base "$@"; }

mkdir -p "$test_dir/monitor" "$test_dir/bin"
cp "$root/common/monitor/squad-usage-wait" "$root/common/monitor/squad-cli-lib" "$root/common/monitor/squad-usage-lib" "$root/common/monitor/squad-ctype-lib" "$test_dir/monitor/"
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
export PATH="$test_dir/bin:$PATH"

cat >"$test_dir/monitor/squad-dispatch-pick" <<'EOF'
#!/usr/bin/env bash
dir=$USAGE_WAIT_TEST_DIR
printf '%s\n' "$*" >>"$dir/dispatch-calls"
code=$(<"$dir/dispatch-status")
out=$dir/dispatch-out
if [[ ${!#} == --allow-near && -f $dir/dispatch-near-status ]]; then
	code=$(<"$dir/dispatch-near-status")
	out=$dir/dispatch-near-out
fi
cat "$out" 2>/dev/null || true
if [[ $code == 2 ]]; then
	printf 'ロール: なし\n振り分け: %s\n' "$(<"$dir/dispatch-none-line")"
	[[ ! -f $dir/dispatch-resume ]] || printf '再開: %s\n' "$(<"$dir/dispatch-resume")"
fi
exit "$code"
EOF
cat >"$test_dir/monitor/squad-usage-read" <<'EOF'
#!/usr/bin/env bash
dir=$USAGE_WAIT_TEST_DIR
echo x >>"$dir/usage-reads"
cat "$dir/usage.json"
exit "$(<"$dir/usage-status")"
EOF
cat >"$test_dir/monitor/squad-task-id" <<'TASKID'
#!/usr/bin/env bash
[[ -n ${MULTICA_TASK_ID-} ]] || exit 1
printf '%s\n' "$MULTICA_TASK_ID"
TASKID
chmod +x "$test_dir/monitor/squad-dispatch-pick" "$test_dir/monitor/squad-usage-read" "$test_dir/monitor/squad-task-id"

now=1793059200
cat >"$test_dir/bin/date" <<'EOF'
#!/usr/bin/env bash
[[ $# == 1 && $1 == +%s ]] || exit 1
printf '%s\n' "$USAGE_WAIT_TEST_NOW"
EOF
chmod +x "$test_dir/bin/date"
export USAGE_WAIT_TEST_NOW=$now

cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$USAGE_WAIT_TEST_DIR
stub_args=("$@")
stub() { python3 "$USAGE_WAIT_TEST_ROOT/tests/cli-stub.py" review-wait "$dir" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
opt() {
	local name=$1 i j
	for ((i = 1; i <= ${#stub_args[@]}; i++)); do
		if [[ ${stub_args[i - 1]} == "$name" ]]; then j=$i; printf '%s' "${stub_args[j]}"; return; fi
	done
	return 1
}
json_args() {
	local out='' a
	for a in "${stub_args[@]}"; do a=${a//\\/\\\\}; a=${a//\"/\\\"}; out+=${out:+,}\"$a\"; done
	printf '[%s]' "$out"
}
count_lines() { local n=0; [[ ! -f $1 ]] || n=$(wc -l <"$1"); printf '%s' "$((n))"; }
case "${1-} ${2-} ${3-}" in
'version  ') echo 'multica fixture-version' ;;
'issue get test-issue') stub emit issue-get "$dir/issue.json" ;;
'issue runs test-issue')
	[[ ! -f $dir/runs-fail ]] || { echo 'issue runs failed' >&2; exit 1; }
	stub emit issue-runs "$dir/runs.json" ;;
'squad list --output') stub emit squad-list "$dir/squads.json" ;;
'squad member list') stub emit squad-member-list "$dir/members.json" ;;
'agent tasks '*)
	agent=$3
	page=$(($(count_lines "$dir/tasks-calls-$agent") + 1))
	printf '%s\n' "$(opt --before || true)" >>"$dir/tasks-calls-$agent"
	[[ ! -f $dir/tasks-$agent-$page.fail ]] || { echo 'agent tasks failed' >&2; exit 1; }
	[[ ! -f $dir/tasks-$agent-$page.guide ]] || printf 'More runs available; use --before "%s" to fetch the next page.\n' "$(<"$dir/tasks-$agent-$page.guide")" >&2
	file=$dir/tasks-$agent-$page.json
	[[ -f $file ]] || echo '[]' >"$file"
	stub emit agent-tasks "$file" ;;
'runtime list --output')
	[[ ! -f $dir/runtimes-fail ]] || { echo 'runtime list failed' >&2; exit 1; }
	stub emit runtime-list "$dir/runtimes.json" ;;
"agent get $3")
	jq --arg id "$3" '.[] | select(.id == $id)' "$dir/agents.json" >"$dir/agent-response.json"
	stub emit agent-get "$dir/agent-response.json" ;;
'issue comment list')
	if [[ -f $dir/comments-fail-$4 ]]; then echo 'comment list failed' >&2; exit 1; fi
	file=$dir/comments-$4.json
	[[ -f $file ]] || file=$dir/comments.json
	stub emit issue-comments "$file" ;;
'issue comment add')
	if [[ -f $dir/comment-add-fail-$4 ]]; then echo 'comment add failed' >&2; exit 1; fi
	if [[ -f $dir/comment-add-reject-$4 ]]; then cat "$dir/comment-add-reject-$4" >&2; exit 1; fi
	file=$(opt --content-file)
	parent=$(opt --parent || true)
	new_id=comment-new
	if [[ -f $dir/apply-writes ]]; then
		new_id=written-$(($(count_lines "$dir/posted-comments.jsonl") + 1))
		target=$dir/comments-$4.json
		[[ -f $target ]] || target=$dir/comments.json
		{ IFS= read -r posted; IFS= read -r updated; } < <(jq -c --slurpfile p "$dir/comment-agent.json" --arg id "$new_id" --arg issue "$4" --arg parent "$parent" --argjson now "$USAGE_WAIT_TEST_NOW" --rawfile content "$file" \
			'{issue: $issue, parent: $parent, content: $content}, (. + [$p[0] + {id: $id, author_id: "orchestrator", created_at: ($now | todateiso8601), parent_id: $parent, content: $content}])' "$target")
		printf '%s\n' "$posted" >>"$dir/posted-comments.jsonl"
		printf '%s\n' "$updated" >"$target"
	else
		jq -cn --arg issue "$4" --arg parent "$parent" --rawfile content "$file" '{issue: $issue, parent: $parent, content: $content}' >>"$dir/posted-comments.jsonl"
	fi
	stub posted issue-comment-add "$new_id" ;;
'issue list --metadata')
	if [[ -f $dir/issue-list-fail ]]; then echo 'issue list failed' >&2; exit 1; fi
	stub emit issue-list "$dir/issue-list.json" ;;
'issue list --limit')
	if [[ -f $dir/issue-list-fail ]]; then echo 'issue list failed' >&2; exit 1; fi
	offset=$(opt --offset)
	echo x >>"$dir/list-reads-$offset"
	file=$dir/issue-list-all-$offset-$(count_lines "$dir/list-reads-$offset").json
	[[ -f $file ]] || file=$dir/issue-list-all-$offset.json
	[[ -f $file ]] || file=$dir/issue-list-all.json
	stub emit issue-list-all "$file" ;;
'issue metadata set')
	if [[ -f $dir/metadata-set-fail ]]; then echo 'metadata set failed' >&2; exit 1; fi
	printf '%s\n' "$(json_args)" >>"$dir/metadata-calls.jsonl"
	if [[ ! -f $dir/metadata-set-noop ]]; then
		jq --slurpfile item "$dir/issue-list-item.json" --arg id "$4" \
			'if any(.issues[]; .id == $id) then . else .issues += [$item[0] + {id: $id, identifier: $id}] end | .total = (.issues | length)' \
			"$dir/issue-list.json" >"$dir/issue-list.tmp"
		mv "$dir/issue-list.tmp" "$dir/issue-list.json"
	fi
	echo '{}' ;;
'issue metadata delete')
	if [[ -f $dir/metadata-delete-fail ]]; then echo 'metadata delete failed' >&2; exit 1; fi
	printf '%s\n' "$(json_args)" >>"$dir/metadata-calls.jsonl"
	jq --arg id "$4" '.issues |= map(select(.id != $id)) | .total = (.issues | length)' "$dir/issue-list.json" >"$dir/issue-list.tmp"
	mv "$dir/issue-list.tmp" "$dir/issue-list.json"
	if [[ -f $dir/reveal-on-delete-$4 ]]; then cp "$dir/reveal-on-delete-$4" "$dir/comments-$4.json"; fi
	if [[ -f $dir/fail-comments-on-delete-$4 ]]; then : >"$dir/comments-fail-$4"; fi
	if [[ -f $dir/fail-set-on-delete ]]; then : >"$dir/metadata-set-fail"; fi
	echo '{}' ;;
'issue wakeup list')
	if [[ -f $dir/wakeup-list-fail ]]; then
		allowed=$(<"$dir/wakeup-list-fail")
		reads=$(count_lines "$dir/wakeup-list-reads")
		echo x >>"$dir/wakeup-list-reads"
		if ((reads >= ${allowed:-0})); then echo 'wakeup list failed' >&2; exit 1; fi
	fi
	stub emit issue-wakeups "$dir/rules.json" ;;
'issue wakeup create')
	if [[ -f $dir/wakeup-create-fail ]]; then echo 'wakeup create failed' >&2; exit 1; fi
	file=$(opt --instruction-file)
	stub record none
	{ IFS= read -r posted; IFS= read -r updated; } < <(jq -c --argjson args "$(json_args)" --arg agent "$(opt --agent-id)" --arg id "created-$(($(count_lines "$dir/wakeups.jsonl") + 1))" --rawfile instruction "$file" \
		'{args: $args, instruction: $instruction}, (. + [(.[0] + {id: $id, enabled: true, agent_id: $agent, instruction: $instruction})])' "$dir/rules.json")
	printf '%s\n' "$posted" >>"$dir/wakeups.jsonl"
	printf '%s\n' "$updated" >"$dir/rules.json"
	stub posted issue-wakeup-create wakeup-created ;;
'issue wakeup delete')
	stub record none
	echo "$5" >>"$dir/wakeup-deletes"
	for fail in "$dir/wakeup-delete-fail-$5" "$dir/wakeup-delete-fail"; do
		if [[ -f $fail ]]; then
			jq --arg id "$5" --arg how "$(<"$fail")" \
				'if $how == "gone" then map(select(.id != $id)) elif $how == "disabled" then map(if .id == $id then .enabled = false else . end) else . end' \
				"$dir/rules.json" >"$dir/rules.tmp"
			mv "$dir/rules.tmp" "$dir/rules.json"
			echo 'wakeup delete failed' >&2
			exit 1
		fi
	done
	jq --arg id "$5" 'map(select(.id != $id))' "$dir/rules.json" >"$dir/rules.tmp"
	mv "$dir/rules.tmp" "$dir/rules.json"
	echo '{}' ;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/multica"

iso() { jq -nr --argjson epoch "$1" '$epoch | todateiso8601'; }
fail() { printf '%s\n' "$*" >&2; exit 1; }
assert_jq() { jq -e "$@" >/dev/null; }
mark='使用率の待ちの再開の予約で起きました。'

fixture issue-get | jq '. + {assignee_type: "squad", assignee_id: "squad-test"}' >"$test_dir/issue.json"
fixture issue-get | jq '. + {assignee_type: "member", assignee_id: "member-test"}' >"$test_dir/issue-member.json"
fixture squad-list | jq '[. + {id: "squad-test", name: "DEMO-TEST", leader_id: "orchestrator", archived_at: null}]' >"$test_dir/squads.json"
fixture agent-get | jq '. as $base | [
	["claude-implementer", "claude-sonnet-5-5"], ["codex-implementer", "gpt-6.2-sol"],
	["claude-fixer", "claude-sonnet-5-5"], ["codex-fixer", "gpt-6.2-sol"],
	["claude-principal", "claude-fable-5-2"], ["codex-principal", "gpt-6.2-sol"],
	["planner", "claude-opus-5-5"], ["designer", "gpt-6.2-sol"], ["codex-designer", "gpt-6.2-sol"],
	["claude-planner", "claude-fable-5-2"], ["codex-planner", "gpt-6.2-sol"]
	| . as [$role, $model] | $base + {id: $role, name: ("demo-" + $role + "-test"), model: $model, archived_at: null}
] + [
	$base + {id: "archived-codex-implementer", name: "demo-codex-implementer-test", model: "gpt-6.2-sol", archived_at: "2026-01-01T00:00:00Z"},
	$base + {id: "other-codex-fixer", name: "other-codex-fixer-test", model: "gpt-6.2-sol", archived_at: null},
	$base + {id: "orchestrator", name: "demo-orchestrator-test", model: "claude-fable-5-2", archived_at: null}
]' >"$test_dir/agents.json"
run_item=$(fixture issue-runs)
set_runs() {
	jq -n --argjson base "$run_item" --args '[$ARGS.positional[] | split(":") as $p | $base + {agent_id: $p[0], status: $p[1]}]' -- "$@" >"$test_dir/runs.json"
}
set_roster() {
	fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$@" >"$test_dir/members.json"
}
add_human_member() {
	jq --arg id "$1" --arg squad "${2:-squad-test}" '. + [(first + {member_id: $id, squad_id: $squad, member_type: "member", role: "member"})]' "$test_dir/members.json" >"$test_dir/members.tmp"
	mv "$test_dir/members.tmp" "$test_dir/members.json"
}
dual=(claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal planner designer orchestrator)
fixture runtime-list | jq '[. + {id: "rt-claude", provider: "claude"}, . + {id: "rt-codex", provider: "codex"}]' >"$test_dir/runtimes.base.json"
task_base=$(fixture agent-tasks)
make_task() {
	local id=$1 agent=$2 at=$3 error=$4
	jq -cn --argjson base "$task_base" --arg id "$id" --arg agent "$agent" --arg at "$(iso "$at")" --arg created "$(iso "$((at - 60))")" --arg error "$error" \
		'$base + {id: $id, agent_id: $agent, status: "failed", error: $error, created_at: $created, completed_at: $at, squad_id: "squad-test", runtime_id: "rt-claude",
			failure_reason: "agent_error.unknown", usage: [($base.usage[0] + {provider: "claude", model: "claude-fable-5-2"})]}'
}
quiet_task() {
	jq -cn --argjson base "$task_base" --arg id "$1" --arg agent "$2" --arg created "$(iso "$3")" \
		'$base + {id: $id, agent_id: $agent, status: "completed", error: null, created_at: $created, completed_at: $created, squad_id: "squad-test", runtime_id: "rt-claude", failure_reason: null}'
}
put_page() {
	local agent=$1 page=$2
	shift 2
	printf '%s\n' "$@" | jq -s . >"$test_dir/tasks-$agent-$page.json"
}
put_guide() { printf '%s' "$3" >"$test_dir/tasks-$1-$2.guide"; }
guide_for() { printf '%s|%s' "$(iso "$1" | sed 's/Z$/.482319Z/')" "$2"; }

fixture issue-wakeups | jq '. as $base | [$base + {id: "ci", enabled: true, agent_id: "orchestrator", instruction: "PR の CI が終わりました。"}]' >"$test_dir/rules.base.json"
fixture issue-comments agent >"$test_dir/comment-agent.json"
fixture issue-comments member >"$test_dir/comment-member.json"
echo '[]' >"$test_dir/comments.json"
add_comment() {
	local proto=$test_dir/comment-$1.json
	jq --slurpfile p "$proto" --arg who "$2" --arg id "$3" --arg time "$(iso "$4")" --arg content "$5" \
		'. + [$p[0] + {id: $id, author_id: $who, created_at: $time, content: $content}]' "$test_dir/comments.json" >"$test_dir/comments.tmp"
	mv "$test_dir/comments.tmp" "$test_dir/comments.json"
}
add_rule() {
	jq --arg id "$1" --argjson enabled "$2" --arg instruction "$3" --arg agent "${4:-orchestrator}" \
		'. + [(.[0] + {id: $id, enabled: $enabled, agent_id: $agent, instruction: $instruction})]' "$test_dir/rules.json" >"$test_dir/rules.tmp"
	mv "$test_dir/rules.tmp" "$test_dir/rules.json"
}

usage() {
	jq -n --arg read "$(iso "$now")" --argjson cw "$1" --arg cwr "$(iso "$2")" --argjson cs "$3" --arg csr "$(iso "$4")" \
		--argjson xw "$5" --arg xwr "$(iso "$6")" --argjson xa "$7" \
		'{read_at: $read, claude: {week: {used_percent: $cw, resets_at: $cwr}, session: {used_percent: $cs, resets_at: $csr}},
			codex: {week: {used_percent: $xw, resets_at: $xwr}, allowed: $xa}}' >"$test_dir/usage.json"
	echo 0 >"$test_dir/usage-status"
	jq -r --argjson now "$now" '
		[(.claude | [.week, .session | select(. != null and .used_percent >= 80) | .resets_at | fromdateiso8601] | max),
			(.codex | if .week.used_percent >= 80 then (.week.resets_at | fromdateiso8601)
				elif .allowed == false then ([$now + 3600, (.week.resets_at | fromdateiso8601)] | min) else null end)]
		| map(select(. != null)) | if length > 0 then min else empty end' "$test_dir/usage.json" >"$test_dir/dispatch-resume"
	[[ -s $test_dir/dispatch-resume ]] || rm -f "$test_dir/dispatch-resume"
}

fixture issue-list | jq '.issues = [] | .has_more = false | .total = 0' >"$test_dir/issue-list.base.json"
fixture issue-list | jq '.issues[0]' >"$test_dir/issue-list-item.json"
set_marked() {
	jq --slurpfile item "$test_dir/issue-list-item.json" --args \
		'[$ARGS.positional[] | split(":") as [$id, $identifier] | $item[0] + {id: $id, identifier: $identifier}] as $items | .issues = $items | .total = ($items | length)' \
		-- "$@" <"$test_dir/issue-list.base.json" >"$test_dir/issue-list.json"
	set_all "${@/%/:$now}"
}
fixture issue-list-all | jq '.issues = [] | .has_more = false | .total = 0' >"$test_dir/issue-list-all.base.json"
fixture issue-list-all | jq '.issues[0]' >"$test_dir/all-list-item.json"
write_all() {
	local out=$1 more=$2
	shift 2
	jq --slurpfile item "$test_dir/all-list-item.json" --argjson more "$more" --argjson total "${list_total:-null}" --args \
		'[$ARGS.positional[] | split(":") as [$id, $identifier, $t]
			| $item[0] + {id: $id, identifier: $identifier, last_activity_at: (if $t == "none" then null elif $t == "bad" then "日付ではない" else ($t | tonumber | todateiso8601) end)}] as $items
			| .issues = $items | .has_more = $more | .total = ($total // ($items | length))' \
		-- "$@" <"$test_dir/issue-list-all.base.json" >"$out"
}
set_all() { write_all "$test_dir/issue-list-all.json" false "$@"; }
set_all_page() { local offset=$1 more=$2; shift 2; write_all "$test_dir/issue-list-all-$offset.json" "$more" "$@"; }
set_parent() {
	jq --arg id "$2" --arg parent "$3" 'map(if .id == $id then .parent_id = $parent else . end)' "$test_dir/$1" >"$test_dir/$1.tmp"
	mv "$test_dir/$1.tmp" "$test_dir/$1"
}
add_task_comment() {
	local file=$test_dir/$1
	[[ -f $file ]] || echo '[]' >"$file"
	jq --slurpfile p "$test_dir/comment-$2.json" --arg who "$3" --arg id "$4" --arg time "$(iso "$5")" --arg content "$6" \
		'. + [$p[0] + {id: $id, author_id: $who, created_at: $time, content: $content}]' "$file" >"$file.tmp"
	mv "$file.tmp" "$file"
}

set_roster "${dual[@]}"
cp "$test_dir/members.json" "$test_dir/members.base.json"
usage 10 $((now + 100000)) 10 $((now + 10000)) 10 $((now + 100000)) true
cp "$test_dir/usage.json" "$test_dir/usage.base.json"

status=0
reset() {
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/posted-comments.jsonl"
	: >"$test_dir/metadata-calls.jsonl"
	rm -f "$test_dir"/comments-*.json "$test_dir"/comments-fail-* "$test_dir"/comment-add-fail-* "$test_dir"/comment-add-reject-* "$test_dir"/issue-list-all-*.json "$test_dir"/list-reads-* "$test_dir/metadata-set-fail" "$test_dir/metadata-delete-fail" "$test_dir/issue-list-fail" "$test_dir/apply-writes" "$test_dir/metadata-set-noop" "$test_dir"/reveal-on-delete-* "$test_dir"/fail-comments-on-delete-* "$test_dir/fail-set-on-delete" \
		"$test_dir"/wakeup-delete-fail* "$test_dir/wakeup-list-fail" "$test_dir/wakeup-list-reads" "$test_dir/wakeup-create-fail" "$test_dir/wakeup-deletes"
	cp "$test_dir/issue-list.base.json" "$test_dir/issue-list.json"
	cp "$test_dir/issue-list-all.base.json" "$test_dir/issue-list-all.json"
	: >"$test_dir/wakeups.jsonl"
	: >"$test_dir/dispatch-calls"
	: >"$test_dir/usage-reads"
	cp "$test_dir/rules.base.json" "$test_dir/rules.json"
	echo '[]' >"$test_dir/comments.json"
	echo '[]' >"$test_dir/runs.json"
	rm -f "$test_dir/runs-fail" "$test_dir"/tasks-* "$test_dir/runtimes-fail"
	cp "$test_dir/runtimes.base.json" "$test_dir/runtimes.json"
	cp "$test_dir/issue.json" "$test_dir/issue.current.json"
	cp "$test_dir/members.base.json" "$test_dir/members.json"
	cp "$test_dir/usage.base.json" "$test_dir/usage.json"
	echo 0 >"$test_dir/usage-status"
	echo 0 >"$test_dir/dispatch-status"
	rm -f "$test_dir/dispatch-out" "$test_dir/dispatch-near-out" "$test_dir/dispatch-near-status" "$test_dir/dispatch-resume"
}
run() {
	status=0
	: >"$test_dir/dispatch-calls"
	: >"$test_dir/usage-reads"
	rm -f "$test_dir"/tasks-calls-*
	(cd "$test_dir" && bash monitor/squad-usage-wait pick test-issue "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
expect_status() {
	[[ $status == "$1" ]] || { printf '終了コード %s を期待したが %s\n出力:\n%s\n標準エラー:\n%s\n' "$1" "$status" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
}
expect_out() {
	[[ $(<"$test_dir/out") == "$1" ]] || { printf '期待した出力:\n%s\n実際の出力:\n%s\n標準エラー:\n%s\n' "$1" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
}
wakeup_count() { jq -s length "$test_dir/wakeups.jsonl"; }
wakeup_ids() { jq -r '.[].id' "$test_dir/rules.json" | tr '\n' ' '; }
dispatch_calls() { paste -sd'|' "$test_dir/dispatch-calls"; }

wait_setup() {
	reset
	set_roster planner
	usage 90 $((now + $1)) 10 $((now + 100000)) 10 $((now + 100000)) true
}
wait_line() {
	printf '使用率の待ち: %s を %s まで待つ。待ち始め: %s。上限に近い枠: Claude 週 90%%' "$1" "$(iso "$2")" "$(iso "$3")"
}
old_exceeded_line() { printf '使用率の待ち: planner の待ちが通算 24 時間を超える。待ち始め: %s' "$(iso "$1")"; }
exceeded_line() { printf '使用率の待ち: planner は %s まで待つと通算 24 時間を超える。待ち始め: %s。上限に近い枠: Claude 週 90%%' "$(iso "$2")" "$(iso "$1")"; }

answer_t=$((now - 600))
run_answer() {
	status=0
	rm -f "$test_dir"/tasks-calls-*
	: >"$test_dir/usage-reads"
	: >"$test_dir/posted-comments.jsonl"
	: >"$test_dir/metadata-calls.jsonl"
	(cd "$test_dir" && MULTICA_TASK_ID=${answer_run:-} MULTICA_AGENT_ID=${answer_caller:-orchestrator} bash monitor/squad-usage-wait answer test-issue "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
set_answer_run() {
	jq -n --argjson base "$run_item" --arg trigger "$1" --args '[$base + {id: "run-1", trigger_comment_id: $trigger, coalesced_comment_ids: $ARGS.positional, status: "running"}]' -- "${@:2}" >"$test_dir/runs.json"
	answer_run=run-1
}
answer_setup() {
	answer_run=''
	reset
	set_roster planner orchestrator
	if [[ $1 == near ]]; then
		usage 90 $((now + ${2:-7200})) 10 $((now + 100000)) 10 $((now + 100000)) true
	fi
	add_comment member member-test ans1 "$answer_t" '待つ'
}
answer_line() {
	printf '使用率の答え: %s。答えた時刻: %s。期限: %s。スクワッド: squad-test。%s' "$1" "$(iso "$2")" "$(iso "$3")" "${4:-上限に近い枠: Claude 週 90%}"
}
posted_count() { jq -s length "$test_dir/posted-comments.jsonl"; }
metadata_count() { jq -s length "$test_dir/metadata-calls.jsonl"; }
expect_no_write() {
	[[ $(posted_count) == 0 && $(metadata_count) == 0 ]] || { echo '書かないはずが、コメントかマークを書いた' >&2; cat "$test_dir/posted-comments.jsonl" "$test_dir/metadata-calls.jsonl" >&2; exit 1; }
}
expect_none_line() {
	expect_status 0
	[[ $(<"$test_dir/out") == '使用率の答え: 記録なし。'* ]] || { printf '記録なしの行を期待したが:\n%s\n' "$(<"$test_dir/out")" >&2; exit 1; }
	[[ $(wc -l <"$test_dir/out" | tr -d ' ') == 1 ]]
}
expect_none() {
	expect_none_line
	expect_no_write
}

this_task=$(jq -r .identifier "$test_dir/issue.json")
cancel_body() {
	printf '使用率の答えの取り消し: %s。新しい答えのタスク: %s\n' "$1" "$this_task"
}

claude90='上限に近い枠: Claude 週 90%'
wait_answer_line() {
	printf '使用率の待ち: %s を %s まで待つ。待ち始め: %s。%s。人間の答えで待つ（期限 %s、答えのタスク %s）' "$1" "$(iso "$2")" "$(iso "$3")" "$6" "$(iso "$4")" "$5"
}
proceed_wait_line() {
	printf '使用率の待ち: %s を %s まで待つ。待ち始め: %s。%s。人間の答えで進めるが、頼めるランタイムがないので待つ（期限 %s、答えのタスク %s）' "$1" "$(iso "$2")" "$(iso "$3")" "$6" "$(iso "$4")" "$5"
}
put_record() {
	set_marked task-old:DEMO-1
	add_task_comment comments-task-old.json agent orchestrator "$1" "$2" "$3"
}
expect_wake_at() {
	assert_jq --arg at "$(iso "$1")" '(.args | index("--at") as $k | .[$k + 1]) == $at' "$test_dir/wakeups.jsonl"
}

proceed_dual() {
	reset
	echo 2 >"$test_dir/dispatch-status"
	: >"$test_dir/dispatch-out"
	echo "$1" >"$test_dir/dispatch-near-status"
	printf '%s' "$2" >"$test_dir/dispatch-near-out"
	usage 85 $((now + 18000)) 90 $((now + 3600)) 82 $((now + 10800)) true
}
near_out=$'ロール: codex-implementer\n振り分け: Codex（Claude は週の使用率が 80% 以上、Claude は 5 時間の枠が 80% 以上、Codex は週の使用率が 80% 以上。両方のランタイムが上限に近いので、人間の答えで選んだ）。Claude 週 85%・5 時間 90%、Codex 週 82%\n'
proceed_note_line() {
	printf '人間の答えで進める（期限 %s、答えのタスク %s）' "$(iso "$1")" "$2"
}
pick_none='なし（Claude は週の使用率が 80% 以上、Claude は 5 時間の枠が 80% 以上。Codex は週の使用率が 80% 以上）。Claude 週 85%（使ってよい量 40%）・5 時間 90%、Codex 週 82%（使ってよい量 40%）'
printf '%s' "$pick_none" >"$test_dir/dispatch-none-line"
both_near="両ランタイムが上限に近い: $pick_none"
set_models() {
	jq --argjson models "$1" '.claude.models = $models' "$test_dir/usage.json" >"$test_dir/usage.tmp"
	mv "$test_dir/usage.tmp" "$test_dir/usage.json"
}
fable_row() {
	jq -n --argjson used "$1" --arg at "$(iso "$2")" '{Fable: {used_percent: $used, resets_at: $at}}'
}
set_model() {
	jq --arg id "$1" --arg model "$2" 'map(if .id == $id then .model = $model else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
	mv "$test_dir/agents.tmp" "$test_dir/agents.json"
}
fable_planner() {
	reset
	set_model planner claude-fable-5-2
	set_roster planner
	usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
}
reached_error="You've reached your Fable limit. Switch to another model to continue."
f_at=$((now - 3600))
full_error="You've hit your Fable limit · resets Dec 17 at 11am (Asia/Tokyo). Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=cc_cli_limit_message, to continue."
t_default=$((f_at + 604800))
r_t=$((now + 7200))
lp_setup() {
	fable_planner
	if [[ -n ${lp_roster-} ]]; then
		set_roster "${dual[@]}"
		printf 'ロール: codex-principal\n振り分け: Codex（理由）。Codex 週 10%%\n' >"$test_dir/dispatch-out"
	fi
	[[ -z ${1-} ]] || put_page planner 1 "$(make_task r1 planner "${lp_f:-$f_at}" "$1")"
	case ${2-85} in
	unreadable) unread_usage ;;
	norow) ;;
	*) set_models "$(fable_row "${2-85}" "${lp_r:-$((now + 7200))}")" ;;
	esac
}
unread_usage() {
	echo 1 >"$test_dir/usage-status"
	: >"$test_dir/usage.json"
}
lp_text() { printf '上限のエラーの記録: Fable は %s まで' "$(iso "$1")"; }
t_line() { printf '上限のエラーの期限: 実行: %s。モデル: Fable。失敗の時刻: %s。期限: %s。スクワッド: squad-test。\n' "$1" "$(iso "$2")" "$(iso "$3")"; }

expect_t_line() {
	[[ $(posted_count) == 1 && $(metadata_count) == 1 ]] || fail "期限の行を 1 件だけ書くはずが、コメント $(posted_count) 件・マーク $(metadata_count) 件"
	[[ $(jq -r '.content' "$test_dir/posted-comments.jsonl") == "$(t_line "$1" "$2" "$3")" ]] || fail "期限の行が違う: $(jq -r '.content' "$test_dir/posted-comments.jsonl")"
	assert_jq -s '.[0] | .issue == "test-issue" and .parent == ""' "$test_dir/posted-comments.jsonl"
	assert_jq -s '.[0] | . as $a | ["issue", "metadata", "set", "test-issue", "--key", "usage_answer_squad", "--value", "squad-test", "--type", "string", "--output", "json"] | . == $a' "$test_dir/metadata-calls.jsonl"
}
same_as_none() {
	local out_before code_before=$status
	out_before=$(<"$test_dir/out")
	rm -f "$test_dir"/tasks-*
	run "$@"
	[[ $status == "$code_before" && $(<"$test_dir/out") == "$out_before" ]] || { printf '記録なしと同じはずが違う\n記録あり(%s): %s\n記録なし(%s): %s\n' "$code_before" "$out_before" "$status" "$(<"$test_dir/out")" >&2; exit 1; }
}
