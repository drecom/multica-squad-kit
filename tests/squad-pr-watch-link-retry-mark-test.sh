#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/pr-watch-link-retry-fixture.sh"

command -v date >"$test_dir/real-date"
cat >"$test_dir/bin/date" <<'MOCK'
#!/usr/bin/env bash
dir=$PR_WATCH_TEST_DIR
if [[ -f $dir/epoch ]]; then
	if [[ $* == +%s ]]; then cat "$dir/epoch"; exit 0; fi
	if [[ $* == '-u +%Y-%m-%dT%H:%M:%SZ' ]]; then
		python3 -c 'import datetime, sys; print(datetime.datetime.fromtimestamp(int(sys.argv[1]), datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))' "$(<"$dir/epoch")"
		exit 0
	fi
fi
exec "$(<"$dir/real-date")" "$@"
MOCK
chmod +x "$test_dir/bin/date"

record=$PR_LINK_STATE_ROOT/project-retry/example/repo
reset_no_integration() {
	reset_retry
	rm -rf -- "$PR_LINK_STATE_ROOT"
	update_task '.project_id = "project-retry"'
	printf '404' >"$test_dir/api-status"
	printf '1764288000' >"$test_dir/epoch"
}
write_record() {
	mkdir -p "${record%/*}"
	printf 'repository: example/repo\npr: %s\ntask: TASK-7\n記録した時刻: 2025-11-28T00:00:00Z\n' "$1" >"$record"
}
set_kind() {
	update_task ".metadata.pr_link_no_integration = \"$1 ${2-$pr}\""
}
no_integration_line="紐付け: 紐付いていない pr: $pr 連携: なし"
lookup_plain="紐付け: 紐付いていない pr: $pr"
linked_line="紐付け: 紐付いている pr: $pr"
mark_is() { assert_jq --arg mark "$1" '.metadata.pr_link_no_integration == $mark' "$test_dir/task.json"; }
mark_gone() { assert_jq '.metadata | has("pr_link_no_integration") | not' "$test_dir/task.json"; }
linked_pulls() { after_urls "$pr"; cp "$test_dir/pulls-after.json" "$test_dir/pulls.json"; }
unset_agent() { (unset MULTICA_AGENT_ID; check_retry "$@"); }
roles=(orchestrator other-leader monitor empty none)
check_as() {
	case $1 in
	none) unset_agent "$2" ;;
	empty) MULTICA_AGENT_ID= check_retry "$2" ;;
	*) MULTICA_AGENT_ID=$1 check_retry "$2" ;;
	esac
}
notice_count() { jq -sr '[.[] | select(.body | startswith("/note\n連携なしの知らせ: "))] | length' "$test_dir/posted.jsonl"; }
call_count() { jq -sr --argjson prefix "$1" '[.[] | select(.[0:($prefix | length)] == $prefix)] | length' "$test_dir/calls.jsonl"; }
expect_count() {
	local label=$1 actual=$2 expected=$3
	[[ $actual == "$expected" ]] || { echo "件数が違う: ${label} は ${expected} のはずが ${actual}" >&2; exit 1; }
}
expect_untouched() {
	expect_count "$1: 知らせの投稿" "$(notice_count)" 0
	expect_count "$1: コメントの消去" "$(call_count '["issue","comment","delete"]')" 0
	expect_count "$1: スクワッド一覧の読み" "$(call_count '["squad","list"]')" 0
}

for who in "${roles[@]}"; do
	for kind in 記録した 記録があった; do
		reset_no_integration
		set_kind "$kind"
		check_as "$who" "$no_integration_line"
		check_as "$who" "$no_integration_line"
		mark_is "$kind $pr"
		expect_untouched "マーク ${kind} のロール ${who}"
	done
done
echo 'PASS link-retry: 有効なマークがあると連携なしを付け、どのロールでも知らせの投稿・消去・スクワッド一覧の読みをしない'

reset_no_integration
set_kind '記録した' "$other"
check_retry "$lookup_plain"
mark_is "記録した $other"
reset_no_integration
update_task 'del(.metadata.pr_link_pending)'
write_record "$pr"
check_retry "$lookup_plain"
mark_gone
assert_jq -s 'all(.[]; .[0:3] != ["issue", "metadata", "set"] or .[5] != "pr_link_no_integration")' "$test_dir/calls.jsonl"
no_api
expect_untouched 'マークの URL が違う・記録だけ'
echo 'PASS link-retry: マークの URL が pr_url と違うときと、記録だけのときは、連携なしを付けず何も書かない'

for who in "${roles[@]}"; do
	reset_no_integration
	write_record "$pr"
	check_as "$who" "$no_integration_line"
	mark_is "記録した $pr"
	check_as "$who" "$no_integration_line"
	mark_is "記録した $pr"
	api_once
	expect_untouched "復旧のロール ${who}"
done
echo 'PASS link-retry: マークがなく pending・pr_url・記録が合うと、どのロールでもマークを戻して連携なしを付け、知らせは出さない'

for state in linked other no-pending mismatch; do
	reset_no_integration
	case $state in
	linked) write_record "$pr"; linked_pulls ;;
	other) write_record "$other" ;;
	no-pending) write_record "$pr"; update_task 'del(.metadata.pr_link_pending)' ;;
	mismatch) update_task ".metadata.pr_link_pending = \"$other\""; write_record "$pr" ;;
	esac
	if [[ $state == linked ]]; then
		check_retry "$linked_line"
		[[ ! -e $record ]]
	elif [[ $state == mismatch ]]; then
		check_retry "紐付け: 紐付いていない pr: $pr"
	else
		check_retry "$lookup_plain"
	fi
	mark_gone
	assert_jq -s 'all(.[]; .[0:3] != ["issue", "metadata", "set"] or .[5] != "pr_link_no_integration")' "$test_dir/calls.jsonl"
	expect_untouched "復旧しない ${state}"
done
echo 'PASS link-retry: 紐付いた PR・別の PR の記録・pending なし・pending の PR 違いでは、マークを戻さず、何も出さない'

reset_no_integration
write_record "$pr"
echo 'issue metadata set' >"$test_dir/fail"
check_retry "$no_integration_line"
mark_gone
expect_untouched '戻せない回'
rm "$test_dir/fail"
check_retry "$no_integration_line"
mark_is "記録した $pr"
expect_untouched '戻した回'
reset_no_integration
write_record "$pr"
echo 'issue metadata set' >"$test_dir/fail"
check_retry "$no_integration_line"
rm "$test_dir/fail"
linked_pulls
check_retry "$linked_line"
mark_gone
[[ ! -e $record ]]
expect_untouched '戻す前に紐付いた回'
echo 'PASS link-retry: マークを戻せない回は連携なしだけを付け、次の回に戻し、戻す前に紐付けば戻さない'

for who in "${roles[@]}"; do
	for kind in 記録した 記録があった; do
		for pending in without with; do
			reset_no_integration
			set_kind "$kind"
			write_record "$pr"
			linked_pulls
			if [[ $pending == without ]]; then update_task 'del(.metadata.pr_link_pending)'; fi
			check_as "$who" "$linked_line"
			mark_gone
			pending_deleted
			[[ ! -e $record ]] || { echo "記録が残った: ${kind} ${who} ${pending}" >&2; exit 1; }
			expect_untouched "紐付いた判定 ${kind} ロール ${who} pending ${pending}"
			check_as "$who" "$linked_line"
			expect_untouched "紐付いた判定の次の回 ${kind} ロール ${who}"
		done
	done
done
echo 'PASS link-retry: 紐付いたと判定した回に、どの種類のマークも・pending も・記録も消し、知らせには触れない'

reset_no_integration
write_record "$pr"
set_kind '記録があった' "$other"
linked_pulls
check_retry "$linked_line"
mark_is "記録があった $other"
[[ ! -e $record ]]
expect_untouched '別の PR のマーク'
echo 'PASS link-retry: 別の PR のマークは、進行中の PR が紐付いても消さない'

for kind in 記録した 記録があった; do
	reset_no_integration
	write_record "$pr"
	set_kind "$kind"
	printf '200' >"$test_dir/api-status"
	after_urls "$pr"
	check_retry "$linked_line"
	api_once
	pending_deleted
	mark_gone
	[[ ! -e $record ]]
	check_record '紐付いた'
	expect_untouched "試み直しで紐付いた ${kind}"
done
echo 'PASS link-retry: 試み直しで紐付いた回に、マーク・pending・記録を消し、試み直しの行を 1 件書く'

for kind in 記録した 記録があった; do
	reset_no_integration
	set_kind "$kind"
	touch "$test_dir/fail-tried"
	check_retry "$no_integration_line"
	no_api
	rm "$test_dir/fail-tried"
	MULTICA_TOKEN='' check_retry "$no_integration_line"
	no_api
	assert_jq '.metadata | has("pr_link_tried_at") | not' "$test_dir/task.json"
	check_retry "$no_integration_line"
	api_once
	assert_jq --arg expected "2025-11-28T00:00:00Z $pr" '.metadata.pr_link_tried_at == $expected' "$test_dir/task.json"
	printf '1764288299' >"$test_dir/epoch"
	check_retry "$no_integration_line"
	api_once
	printf '1764288301' >"$test_dir/epoch"
	check_retry "$no_integration_line"
	assert_jq -s 'length == 2' "$test_dir/curl-calls.jsonl"
	[[ ! -s $test_dir/posted.jsonl ]]
	expect_untouched "試み直し ${kind}"
done
echo 'PASS link-retry: マークがある PR は有効な試みだけ数え、時刻の保存前には呼ばず、紐付かない試み直しは何も書かない'

reset_no_integration
MULTICA_TOKEN='' check_retry "紐付け: 紐付いていない pr: $pr"
no_api
expect_count 'トークンなしの試み直しの行' "$(jq -sr 'length' "$test_dir/posted.jsonl")" 1
expect_untouched 'トークンなし・マークなし'
echo 'PASS link-retry: マークのない回は、トークンがないときの失敗を 1 件書き、知らせには触れない'

reset_no_integration
set_kind '記録した'
write_record "$other"
check_retry "$no_integration_line"
rm -f "$record"
check_retry "$no_integration_line"
mark_is "記録した $pr"
expect_untouched '記録が消えたあと'
echo 'PASS link-retry: 記録が消えても、マークがある限り連携なしを付け、何も出さない'
