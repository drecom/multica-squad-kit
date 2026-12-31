set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/review-next-decide-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export REVIEW_NEXT_TEST_DIR=$test_dir REVIEW_NEXT_TEST_ROOT=$root REVIEW_WAIT_TEST_DIR=$test_dir
unset MULTICA_TASK_ID MULTICA_TASK_ENV_FILE
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"
fixture() { python3 "$root/tests/review-wait-fixture.py" base "$@"; }

mkdir -p "$test_dir/monitor" "$test_dir/bin" "$test_dir/guard"
cp "$root/common/monitor/squad-task-post" "$root/common/monitor/squad-card" "$root/common/monitor/squad-review-next" "$root/common/monitor/squad-cli-lib" "$root/common/monitor/squad-task-id" "$root/common/monitor/squad-ctype-lib" "$root/common/monitor/squad-repeat-lib" "$test_dir/monitor/"
cp "$root/common/monitor/squad-run-cut" "$root/common/monitor/squad-run-cut-values" "$root/common/monitor/squad-usage-lib" "$test_dir/monitor/"
cp "$root/common/guard/task_env.py" "$test_dir/guard/"
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
export PATH="$test_dir/bin:$PATH"

cat >"$test_dir/monitor/squad-review-wait" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
printf '%s\n' "$*" >>"$dir/watch-calls"
if [[ $1 == watch && -f $dir/watch-move-head ]]; then
	git -C "$(<"$dir/watch-move-head")" -c user.name=Fixture -c user.email=fixture@example.com commit --allow-empty -qm 'Advance checkout' || exit 1
fi
exit "$(<"$dir/watch-status")"
EOF

cat >"$test_dir/monitor/squad-pr-watch" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
cmd=${1:-}
log=pr-watch-calls
[[ $cmd != update-branch ]] || log=update-calls
[[ $cmd != fold ]] || log=fold-calls
printf '%s\n' "$*" >>"$dir/$log"
count=$(grep -c "^$cmd " "$dir/$log" || true)
file_of() { if [[ -f $dir/$1.$count ]]; then echo "$dir/$1.$count"; else echo "$dir/$1"; fi; }
out_of() { local f; f=$(file_of "$1"); [[ ! -f $f ]] || cat "$f"; }
status_of() { local f; f=$(file_of "$1"); if [[ -f $f ]]; then cat "$f"; else echo 0; fi; }
case $cmd in
link-check) out_of link-out; exit "$(status_of link-status)" ;;
ci-held) out_of held-out; exit "$(status_of held-status)" ;;
ci) out_of ci-out; out_of ci-err >&2; exit "$(status_of ci-status)" ;;
ci-now) out_of cinow-out; exit "$(status_of cinow-status)" ;;
design-version) out_of dv-out; exit "$(status_of dv-status)" ;;
conflicts-check) out_of conf-out; exit "$(status_of conf-status)" ;;
update-branch)
	path=$(file_of updatebranch-out)
	if [[ -f $path ]]; then cat "$path"; else printf '取り込み: 不要（CLEAN） head: %s\n' "$4"; fi
	exit "$(status_of updatebranch-status)" ;;
base-only) out_of baseonly-out; exit "$(status_of baseonly-status)" ;;
ci-wait)
	if [[ -f $(file_of ciwait-out) ]]; then out_of ciwait-out; else printf 'CI %s: 成功\n' "$(jq -r .headRefOid "$dir/head.json")"; fi
	exit "$(status_of ciwait-status)" ;;
ci-wait-clear) exit "$(status_of clear-status)" ;;
conflicts) out_of conflicts-out; exit "$(status_of conflicts-status)" ;;
unlinked) out_of unlinked-out; exit "$(status_of unlinked-status)" ;;
fold) ;;
*) echo "想定外のサブコマンド: $cmd" >&2; exit 1 ;;
esac
EOF

cat >"$test_dir/monitor/squad-usage-wait" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
if [[ ${3-} == review ]]; then
	printf '%s\n' "$*" >>"$dir/review-pick-calls"
	if [[ -f $dir/review-pick-out ]]; then
		cat "$dir/review-pick-out"
	else
		for key in "${@:4}"; do
			[[ $key != --* ]] || break
			printf 'ロール: %s %s\n' "$(sed -E 's/^(claude|codex)-((code|ux|security|performance)-reviewer|qa)$/\2/' <<<"$key")" "$key"
		done
		echo '使用率の確認: review は待たない（頼むロール: テスト）。上限に達した枠はない'
	fi
	exit "$(cat "$dir/review-pick-status" 2>/dev/null || echo 0)"
fi
printf '%s\n' "$*" >>"$dir/pick-calls"
if [[ ${3-} == principal && ${4-} == 診断 ]]; then
	cat "$dir/diagnosis-pick-out"
	exit "$(<"$dir/diagnosis-pick-status")"
fi
cat "$dir/pick-out"
exit "$(<"$dir/pick-status")"
EOF
cat >"$test_dir/monitor/squad-task-state" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_NEXT_TEST_DIR
printf '%s\n' "$*" >>"$dir/state-calls"
if [[ ${1-} == check ]]; then exit 0; fi
if [[ -f $dir/state-fail ]]; then cat "$dir/state-fail" >&2; exit 1; fi
if [[ ${1-} != show ]]; then
	[[ ! -f $dir/state-out ]] || cat "$dir/state-out"
	exit 0
fi
[[ -f $dir/state-show ]] || { echo '今の状態のセクションがない' >&2; exit 1; }
cat "$dir/state-show"
EOF
chmod +x "$test_dir/monitor/squad-review-wait" "$test_dir/monitor/squad-pr-watch" "$test_dir/monitor/squad-usage-wait" "$test_dir/monitor/squad-task-state"

cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$REVIEW_NEXT_TEST_DIR
stub_args=("$@")
stub() { python3 "$REVIEW_NEXT_TEST_ROOT/tests/cli-stub.py" review-wait "$dir" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
opt() {
	local want=$1
	shift
	while (($# > 1)); do
		if [[ $1 == "$want" ]]; then printf '%s' "$2"; return; fi
		shift
	done
}
write_description() {
	[[ ! -f $dir/description-fail ]] || { echo 'CLI mock description write failure' >&2; return 1; }
	jq --rawfile body "$(opt "$1" "${stub_args[@]}")" '.description = $body' "$dir/issue.json" >"$dir/issue.new"
	mv "$dir/issue.new" "$dir/issue.json"
}
case "${1-} ${2-} ${3-}" in
'version  ') echo 'multica fixture-version' ;;
'issue get test-issue')
	jq 'del(.metadata.ci_wait_head, .metadata.pr_link_pending, .description_revision)' "$dir/issue.json" >"$dir/issue-checked.json"
	stub emit issue-get "$dir/issue-checked.json" >/dev/null
	cat "$dir/issue.json" ;;
'issue label list') stub emit issue-labels "$dir/issue-labels.json" ;;
'issue pull-requests test-issue')
	stub record issue-pull-requests
	cat "$dir/issue-pull-requests.json" ;;
'label list --output') stub emit label-list "$dir/labels.json" ;;
'squad list --output') stub emit squad-list "$dir/squads.json" ;;
'squad member list') stub emit squad-member-list "$dir/members.json" ;;
'issue comment list')
	[[ ! -f $dir/comments-fail ]] || { echo 'CLI mock comment list failure' >&2; exit 1; }
	echo x >>"$dir/comment-reads"
	if [[ -f $dir/comments.later.json && $(wc -l <"$dir/comment-reads") -ge 2 ]]; then
		stub emit issue-comments "$dir/comments.later.json"
	else
		stub emit issue-comments "$dir/comments.json"
	fi ;;
'issue runs test-issue')
	[[ ! -f $dir/runs-fail ]] || { echo 'CLI mock runs failure' >&2; exit 1; }
	stub emit issue-runs "$dir/runs.json" ;;
'issue wakeup list') stub emit issue-wakeups "$dir/wakeups.json" ;;
'workspace member list') stub emit member-list "$dir/human-members.json" ;;
'issue status test-issue') printf '%s\n' "$*" | tee -a "$dir/state-calls" >>"$dir/status-calls" ;;
'issue update test-issue') write_description --description-file ;;
'issue edit-description test-issue')
	jq -e --rawfile old "$(opt --old-file "$@")" '.description == $old' "$dir/issue.json" >/dev/null
	write_description --new-file ;;
"agent get $3")
	jq --arg id "$3" '.[] | select(.id == $id)' "$dir/agents.json" >"$dir/agent-response.json"
	stub emit agent-get "$dir/agent-response.json" ;;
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
	attached=$(jq -r 'index("--attachment") as $i | if $i == null then empty else .[$i+1] end' <<<"$args")
	[[ -z $attached ]] || cp "$attached" "$dir/posted-evidence.txt"
	posted_id=posted-comment
	if [[ -f $dir/report-author ]]; then
		count=$(jq -s length "$dir/posted.jsonl")
		posted_id="posted-$count"
		at=$(printf '2026-11-10T13:00:%02dZ' "$count")
		if [[ -f $dir/real-state ]]; then
			posted_id=$(printf 'aaaaaaaa-0000-4000-8000-%012d' "$count")
			at=$(printf '2026-11-10T12:00:%02dZ' "$(jq length "$dir/comments.json")")
		fi
		base=$(python3 "$REVIEW_NEXT_TEST_ROOT/tests/review-wait-fixture.py" base issue-comments agent)
		jq --argjson base "$base" --argjson args "$args" --arg id "$posted_id" --arg author "$(<"$dir/report-author")" \
			--arg at "$at" --rawfile content "$file" \
			'. + [$base + {id: $id, author_id: $author, author_type: "agent", content: $content, created_at: $at, parent_id: ($args | index("--parent") as $i | .[$i + 1])}]' \
			"$dir/comments.json" >"$dir/comments.new"
		mv "$dir/comments.new" "$dir/comments.json"
	fi
	stub posted issue-comment-add "$posted_id" ;;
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
if [[ ${1-} == pr && ${2-} == view && ${3-} == https://github.com/demo/project/pull/7 && ${*: -1} == *statusCheckRollup ]]; then
	checks="$dir/checks.json"
	if [[ -f $dir/checks-next.json ]]; then
		if [[ -f $dir/checks-read ]]; then checks="$dir/checks-next.json"; else : >"$dir/checks-read"; fi
	fi
	stub emit gh-pr-checks "$checks"
elif [[ ${1-} == run && ${2-} == view && ${3-} == --job && ${4-} =~ ^[1-9][0-9]*$ && $5 == --log && $6 == -R && $7 == demo/project ]]; then
	stub record
	cat "$dir/job-$4.log"
elif [[ ${1-} == pr && ${2-} == view && ${3-} == https://github.com/demo/project/pull/7 ]]; then
	echo x >>"$dir/state-reads"
	stub emit gh-pr-branch-state "$dir/branch-state.json"
elif [[ ${1-} == api ]]; then
	case "${2-}" in
	user) stub emit gh-viewer "$dir/viewer.json" ;;
	'repos/demo/project/actions/jobs/'*)
		stub record
		cat "$dir/job-${2##*/}.json" ;;
	'repos/demo/project/issues/7/comments?per_page=100')
		[[ ${3-} == --paginate ]]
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
		echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;;
	*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
	esac
elif [[ ${1-} == pr && ${2-} == view && ${3-} == 7 && ${4-} == --repo && ${5-} == demo/project && ${*: -1} == *baseRefName* ]]; then
	jq '.baseRefName = "release"' <(python3 "$REVIEW_NEXT_TEST_ROOT/tests/review-wait-fixture.py" base gh-dependabot-pr) >"$dir/pr.json"
	stub emit gh-dependabot-pr "$dir/pr.json"
elif [[ ${1-} == pr && ${2-} == view && ${3-} == 7 && ${4-} == --repo && ${5-} == demo/project && ${*: -1} == headRefOid ]]; then
	echo "$*" >>"$dir/head-calls"
	head_n=$(wc -l <"$dir/head-calls" | tr -d ' ')
	[[ ! -f $dir/head-fail && ! -f $dir/head-fail.$head_n ]] || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; }
	head_file="$dir/head.json.$head_n"
	[[ -f $head_file ]] || head_file="$dir/head.json"
	stub emit gh-pr-head "$head_file"
elif [[ ${1-} == pr && ${2-} == view && ${3-} == 7 && ${4-} == --repo && ${5-} == demo/project && ${*: -1} == body ]]; then
	echo "$*" >>"$dir/body-calls"
	[[ ! -f $dir/body-fail ]] || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; }
	stub emit gh-pr-body "$dir/body.json"
else
	echo "Unexpected mock call (書き込みは禁止): $*" >&2
	exit 1
fi
EOF
chmod +x "$test_dir/bin/gh"

fail() { printf '%s\n' "$*" >&2; exit 1; }
sha=0123456789abcdef0123456789abcdef01234567
old=fedcba9876543210fedcba9876543210fedcba98
pr_url=https://github.com/demo/project/pull/7

jq '.[2] + {assignee_type: "squad", assignee_id: "squad-test"}
	| .metadata += {pr_url: "https://github.com/demo/project/pull/7", repository: "demo/project"}' \
	"$root/tests/fixtures/cli/issue-get.json" >"$test_dir/issue.base.json"
fixture squad-list | jq '[. + {id: "squad-test", name: "DEMO-TEST", leader_id: "orchestrator", creator_id: "human-1", archived_at: null}]' >"$test_dir/squads.json"
fixture member-list | jq '[. + {user_id: "human-1", name: "Owner"}]' >"$test_dir/human-members.json"
fixture label-list | jq '. as $base | [
	$base + {id: "label-imp", name: "重要", resource_type: "issue"},
	$base + {id: "label-dev", name: "開発", resource_type: "issue"}
]' >"$test_dir/labels.json"
agent_roles=(code-reviewer ux-reviewer security-reviewer performance-reviewer qa claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal designer)
side_agent_roles=(claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer)
agent_values=$(jq -n --argjson roles "$(printf '%s\n' "${agent_roles[@]}" "${side_agent_roles[@]}" ci-monitor | jq -R . | jq -sc .)" '[$roles[] | {id: ., name: ("demo-" + . + "-test"), model: (if startswith("codex-") then "gpt-5.5" else "claude-sonnet-5-5" end), archived_at: null}
	] + [{id: "orchestrator", name: "demo-orchestrator-test", model: "claude-fable-5-2", archived_at: null}]')
fixture agent-get | jq --argjson values "$agent_values" '. as $base | [$values[] | $base + . + {owner_id: "human-1"}
	| if .id == "claude-implementer" then .skills = [{description: "fixture", enabled: true, id: "skill-demo", name: "demo-verify"}] else . end]' >"$test_dir/agents.base.json"
set_roster() {
	local instructions='CI の監視（`squad-pr-watch ci` の ID）: ci-monitor'
	fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$@" >"$test_dir/members.json"
	jq --arg instructions "$instructions" 'map(if .id == "orchestrator" then .instructions = $instructions else . end)' \
		"$test_dir/agents.json" >"$test_dir/agents.new" && mv "$test_dir/agents.new" "$test_dir/agents.json"
}
set_designer_model() {
	jq --arg model "$1" 'map(if .id == "designer" then .model = $model else . end)' "$test_dir/agents.json" >"$test_dir/agents.new" && mv "$test_dir/agents.new" "$test_dir/agents.json"
}
set_issue_labels() {
	fixture issue-labels | jq --args '. as $base | [$ARGS.positional[] | $base + {id: .}]' -- "$@" >"$test_dir/issue-labels.json"
}
set_metadata() {
	jq --arg key "$1" --arg value "$2" '.metadata[$key] = $value' "$test_dir/issue.json" >"$test_dir/issue.new" && mv "$test_dir/issue.new" "$test_dir/issue.json"
}

comment_base=$(fixture issue-comments agent)
n=0
add_json() {
	local at
	n=$((n + 1))
	at=$(printf '2026-11-10T12:%02d:%02dZ' $((n / 60)) $((n % 60)))
	if [[ -f $test_dir/real-state ]]; then
		at=$(printf '2026-11-10T12:00:%02dZ' "$(jq length "$test_dir/comments.json")")
	fi
	jq --argjson base "$comment_base" --arg id "$1" --arg author "$2" --argjson content "$3" --arg parent "${4-round-0}" \
		--arg at "$at" \
		'. + [$base + {id: $id, author_id: $author, author_type: (if $author == "human-1" then "member" else "agent" end), content: $content, created_at: $at, parent_id: $parent}]' \
		"$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}
add() {
	add_json "$1" "$2" "$(jq -n --arg content "$3" '$content')" "${4-round-0}"
}
mention() { printf '[@demo-%s-test](mention://agent/%s)' "$1" "$1"; }
mentions() { local out='' role; for role; do out+="${out:+ }$(mention "$role")"; done; printf '%s' "$out"; }
review_round() {
	local id=$1 commit=$2
	shift 2
	add "$id" orchestrator "確認するコミット: ${commit}"$'\n'"返事を待つロール: $(mentions "$@")"$'\n'"観点: $*（テスト）"$'\n'"対象の PR: ${pr_url}"
}
nl=$'\n'
result() {
	add "res-$2-$n" "$2" $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$4"$'\n'"$3 demo-$2-test: ${6-結果}"$'\n設計への指摘: '"$5${7:+$nl$7}"
}
all_ok() {
	local round=$1 commit=$2 role
	shift 2
	for role; do result "$round" "$role" ✅ "$commit" なし; done
}
final_round() {
	jq -e --arg id "$3" 'any(.[]; .id == $id)' "$test_dir/comments.json" >/dev/null || review_round "$3" "$2" code-reviewer qa
	add "$1" orchestrator "見直しの種類: 最終レビュー"$'\n'"確認するコミット: $2"$'\n'"見る範囲: ${4-PR の差分全体}"$'\n'"返事を待つロール: $(mentions claude-principal)"$'\n'"$principal_line"$'\n'"前の回: $3"$'\n'"対象の PR: ${pr_url}"
}
link_of() {
	local id
	id=$(jq -r --arg role "$1" '[.[] | select(.author_id == $role and (.id | startswith("res-")))] | last | .id' "$test_dir/comments.json")
	printf '（結果: [%s](#comment-%s)）' "$id" "$id"
}
posted_body() { jq -rs '.[0].body' "$test_dir/posted.jsonl"; }

principal_line='振り分け: Claude で足りる。工程: principal'
status=0
reset() {
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/calls-gh.jsonl"
	: >"$test_dir/watch-calls"
	rm -f "$test_dir/watch-move-head"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/rejected.jsonl"
	rm -f "${test_dir:?}/reject-add"
	unset MULTICA_TASK_ID
	: >"$test_dir/pr-watch-calls"
	: >"$test_dir/update-calls"
	: >"$test_dir/pick-calls"
	rm -f "$test_dir/review-pick-calls" "$test_dir/review-pick-out" "$test_dir/review-pick-status"
	: >"$test_dir/status-calls"
	: >"$test_dir/state-calls"
	rm -f "${test_dir:?}/state-fail" "${test_dir:?}/state-show" "${test_dir:?}/state-out"
	rm -f "$test_dir/description-fail" "$test_dir/real-state"
	rm -f "$test_dir/checks-next.json" "$test_dir/checks-read" "$test_dir"/job-*.json "$test_dir"/job-*.log
	: >"$test_dir/compare-calls"
	: >"$test_dir/head-calls"
	: >"$test_dir/body-calls"
	rm -f "${test_dir:?}/comments.later.json" "${test_dir:?}/comment-reads" "${test_dir:?}/report-author"
	rm -f "${test_dir:?}/post-fail" "${test_dir:?}/comments-fail" "${test_dir:?}/runs-fail" "${test_dir:?}/compare-fail" "${test_dir:?}/head-fail" "${test_dir:?}/body-fail"
	: >"$test_dir/files-fail"
	rm -f "${test_dir:?}"/conflicts-out* "${test_dir:?}"/conflicts-status* "${test_dir:?}"/unlinked-out* "${test_dir:?}"/unlinked-status*
	rm -f "${test_dir:?}"/link-out* "${test_dir:?}"/link-status* "${test_dir:?}"/held-out* "${test_dir:?}"/held-status* "${test_dir:?}"/ci-status*
	rm -f "${test_dir:?}"/ci-out* "${test_dir:?}"/ci-err*
	rm -f "${test_dir:?}"/cinow-out* "${test_dir:?}"/cinow-status* "${test_dir:?}"/conf-out* "${test_dir:?}"/conf-status* "${test_dir:?}"/clear-status*
	rm -f "${test_dir:?}"/ciwait-out* "${test_dir:?}"/ciwait-status* "${test_dir:?}"/baseonly-out* "${test_dir:?}"/baseonly-status*
	rm -f "${test_dir:?}"/updatebranch-out* "${test_dir:?}"/updatebranch-status* "${test_dir:?}"/head.json.* "${test_dir:?}"/head-fail.*
	echo 0 >"$test_dir/watch-status"
	printf '紐付け: 紐付いている pr: %s\n' "$pr_url" >"$test_dir/link-out"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha" >"$test_dir/conf-out"
	printf '{"headRefOid": "%s"}\n' "$sha" >"$test_dir/head.json"




	set_pr_body $'## 概要\n\n変更。\n\n## 注意\n\nなし\n\n## 確認\n\n確認した。'
	printf '{"id": "rule-1"}\n監視: 1 時間おき、2026-11-17 まで\n' >"$test_dir/unlinked-out"
	printf 'ロール: claude-fixer\n振り分け: Claude で足りる。工程: fix\n' >"$test_dir/pick-out"
	echo 0 >"$test_dir/pick-status"
	printf 'ロール: claude-principal\n%s\n' "$principal_line" >"$test_dir/diagnosis-pick-out"
	echo 0 >"$test_dir/diagnosis-pick-status"
	cp "$test_dir/agents.base.json" "$test_dir/agents.json"
	cp "$test_dir/issue.base.json" "$test_dir/issue.json"
	fixture issue-pull-requests >"$test_dir/issue-pull-requests.json"
	fixture skill-get-content | jq '.content = "fixture"' >"$test_dir/skill.json"
	fixture gh-pr-branch-state >"$test_dir/branch-state.json"
	fixture gh-viewer >"$test_dir/viewer.json"
	echo '[]' >"$test_dir/pr-comments.json"
	: >"$test_dir/state-reads"
	rm -f "${test_dir:?}/skill-fail"
	echo '[]' >"$test_dir/comments.json"
	echo '[]' >"$test_dir/runs.json"
	echo '[]' >"$test_dir/wakeups.json"
	fixture gh-pr-checks | jq --arg sha "$sha" '.statusCheckRollup = [] | .headRefOid = $sha' >"$test_dir/checks.json"
	fixture gh-compare | jq '.status = "ahead"' >"$test_dir/compare.json"
	set_roster orchestrator "${agent_roles[@]}"
	set_issue_labels label-dev
	n=0
}
set_changed_files() {
	rm -f "${test_dir:?}/files-fail"
	fixture gh-pr-files | jq --args '. as $base | [$ARGS.positional[] | $base + {filename: ., status: "modified"}]' -- "$@" >"$test_dir/files.json"
}
set_merge_roster() {
	set_roster orchestrator "${agent_roles[@]}"
}
set_ci_merge_roster() {
	set_merge_roster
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
	(cd "$test_dir" && bash monitor/squad-review-next decide test-issue "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
expect_status() {
	[[ $status == "$1" ]] || { printf '終了コード %s を期待したが %s\n出力:\n%s\n標準エラー:\n%s\n' "$1" "$status" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
}
expect_nothing_written() {
	[[ ! -s $test_dir/posted.jsonl ]] || fail "コメントを書いてはいけない: $(<"$test_dir/posted.jsonl")"
	[[ ! -s $test_dir/status-calls ]] || fail "状態を変えてはいけない: $(<"$test_dir/status-calls")"
	[[ ! -s $test_dir/watch-calls ]] || fail "監視を入れてはいけない: $(<"$test_dir/watch-calls")"
}
expect_leader() {
	expect_status 3
	[[ $(head -n 1 "$test_dir/out") == '次の依頼を決められません: '*"$1"* ]] || fail "理由に「$1」がない: $(<"$test_dir/out")"
	[[ -z $(awk 'NR == 2 && $0 != "返事の一覧:" || NR > 2 && !/^- /' "$test_dir/out") ]] || fail "理由の行と返事の一覧のほかの行がある: $(<"$test_dir/out")"
	expect_nothing_written
}
set_unfilled_skill() {
	local table
	table=$(printf '| 種類 | 検査のコマンド | 成功の基準・対象外の理由 | 例外の形と理由 |\n| --- | --- | --- | --- |\n| [記入: 種類] | [記入: 検査のコマンド] | [記入: 基準] | [記入: 例外] |')
	jq --arg content "$(printf '# demo-verify\n\n## `demo/project`\n\n### レビュー前の検証（demo/project）\n\n%s\n' "$table")" '.content = $content' "$test_dir/skill.json" >"$test_dir/skill.new"
	mv "$test_dir/skill.new" "$test_dir/skill.json"
}
expect_gate_stop() {
	expect_status 6
	local trigger
	trigger=$(jq -er '[.[] | select(.id | startswith("res-"))] | last | .id' "$test_dir/comments.json")
	[[ $(<"$test_dir/out") == "レビュー前の検証で止めた: $1"$'\n'"検証の停止: $trigger $sha" ]] || fail "標準出力が違う: $(<"$test_dir/out")"
	[[ ! -s $test_dir/err ]] || fail "標準エラーに出力がある: $(<"$test_dir/err")"
	expect_nothing_written
}
expect_failure() {
	expect_status 1
	[[ $(<"$test_dir/err") == *'次の依頼を書けません: '*"$1"* ]] || fail "標準エラーに「$1」がない: $(<"$test_dir/err")"
	[[ ! -s $test_dir/posted.jsonl ]] || fail "コメントを書いてはいけない: $(<"$test_dir/posted.jsonl")"
}
expect_posted() {
	expect_status 0
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	jq -e --arg parent "${3-round-1}" '.args[0:3] == ["issue", "comment", "add"] and .args[3] == "test-issue" and (.args | index("--parent") as $i | .[$i + 1]) == $parent' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "投稿の引数が違う: $(<"$test_dir/posted.jsonl")"
	local actual
	actual=$(posted_body)
	[[ $actual == "$2" ]] || { printf '期待したコメント:\n%s\n実際のコメント:\n%s\n標準エラー:\n%s\n' "$2" "$actual" "$(<"$test_dir/err")" >&2; exit 1; }
	[[ $(<"$test_dir/out") == $'次の依頼: '"$1"$'\n依頼: posted-comment' ]] || fail "標準出力が違う: $(<"$test_dir/out")"
}
expect_calls() {
	[[ $(<"$test_dir/$1") == "$2" ]] || fail "$1 が違う。期待: $2 実際: $(<"$test_dir/$1")"
}
expect_no_calls() {
	[[ ! -s $test_dir/$1 ]] || fail "$1 に記録があってはいけない: $(<"$test_dir/$1")"
}
expect_call_has() {
	grep -qxF -- "$2" "$test_dir/$1" || fail "$1 に「$2」がない: $(<"$test_dir/$1")"
}
expect_call_lacks() {
	if grep -q -- "^$2" "$test_dir/$1"; then fail "$1 に「$2」があってはいけない: $(<"$test_dir/$1")"; fi
}
base_round() {
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$sha" code-reviewer qa
}
ok_round() {
	base_round
	all_ok round-1 "$sha" code-reviewer qa
	set_principal_pick claude-principal
}
read_range_final='読む範囲: 見る範囲の差分と、確認するコミットでのほかのロールの結果と実行の証拠と、前の最終レビューの結果と、照合した残した ❌ の結果と指示を読む。タスクと PR のコメントは、それらと、この依頼のほかは読まない'
final_request_body() {
	printf '見直しの種類: 最終レビュー\n確認するコミット: %s\n見る範囲: %s\n返事を待つロール: %s\n%s\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\n%s' "$sha" "$1" "$(mention "${2-claude-principal}")" "$principal_line" "$pr_url" "$read_range_final"
}
set_pr_body() { jq -n --arg body "$1" '{body: $body}' >"$test_dir/body.json"; }




merge_body() {
	local round=$1 head=$2 line
	shift 2
	printf '[@Owner](mention://member/human-1) レビューと確認が済んだ PR のマージを判断してください。\nマージの依頼: %s\n前の回: %s\n' "$head" "$round"
	local has_ci=false arg
	for arg in "$@"; do [[ $arg != 'CI '* ]] || has_ci=true; done
	for line in "$@"; do
		case $line in
		'✅ '* | '⚠️ '* | '❌ '*)
			case $line in
			*demo-code-reviewer-test:*) printf 'カードの確認名: コード\n' ;;
			*demo-qa-test:*) printf 'カードの確認名: 実機確認\n' ;;
			*demo-claude-principal-test:*) printf 'カードの確認名: 最終レビュー\n' ;;
			esac
			;;
		'紐付いていないので、'*) printf 'カードの確認名: マージのあと\n' ;;
		*) printf '%s\n' "$line" ;;
		esac
		case $line in
		'コンフリクト: '*) [[ $has_ci == true ]] || printf 'CI %s: 成功\n' "$head" ;;
		esac
	done
}

merge_outside() {
	awk '/^```/ {in_card = !in_card; next} !in_card && NF'
}

merge_card_text() {
	posted_body | python3 -I -c 'from html import unescape; import re, sys; print("".join(unescape(text) for text in re.findall(r"<td class=\"item-text\">(.*?)</td>", sys.stdin.read())))'
}

expect_merge_detail() {
	local text
	text=$(merge_card_text)
	[[ $text == *"$1"* ]] || fail "カードの中身がない: $1 / $text"
}

expect_recorded() {
	[[ $(posted_body) == *"<span class=\"recorded\">記録のみ $1 件（$2）<br/>"* ]] || fail "記録のみの件数がない: $1 $2 / $(posted_body)"
}
expect_merge_numbered_detail() {
	local number=$1 expected=$2
	posted_body | python3 -I -c '
import html
import re
import sys

number, expected = sys.argv[1:]
items = []
for label, text in re.findall(r"<td class=\"item-number\">([^<]*)</td><td class=\"item-text\">(.*?)</td>", sys.stdin.read()):
    if label == number:
        items.append(html.unescape(text))
    elif label == number + " 続き" and items:
        items[-1] += html.unescape(text)
assert expected in items, (number, expected, items)
' "$number" "$expected"
}

expect_merge_content() {
	local expected=$1 actual name
	actual=$(posted_body)
	[[ $(merge_outside <<<"$actual") == "$(awk '!/^カードの確認名: /' <<<"$expected")" ]] ||
		fail "カードの外の行が違う: $actual"
	[[ $(grep -c 'data-squad-card="merge"' <<<"$actual") == 1 ]] || fail '判断の表は 1 枚必要'
	"$root/common/monitor/squad-card" count --human "$actual" || fail '人間へ書けない本文'
	while IFS= read -r name; do
		[[ $actual == *"$name"* ]] || fail "カードの確認名がない: $name"
	done < <(sed -n 's/^カードの確認名: //p' <<<"$expected")
}

expect_merge_posted() {
	expect_status 0
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	expect_merge_content "$1"
	jq -e --arg parent "${2-round-1}" '.args | index("--parent") as $i | .[$i + 1] == $parent' "$test_dir/posted.jsonl" >/dev/null || fail "返信先が違う: $(<"$test_dir/posted.jsonl")"
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "標準出力が違う: $(<"$test_dir/out")"
	expect_calls status-calls 'issue status test-issue in_review'
}
set_principal_pick() { printf 'ロール: %s\n%s\n' "$1" "$principal_line" >"$test_dir/pick-out"; }
