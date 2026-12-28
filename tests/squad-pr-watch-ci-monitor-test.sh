#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export MULTICA_AGENT_ID=orchestrator

change() {
	jq "$2" "$test_dir/$1.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/$1.json"
}

for situation in assigned wrong archived absent one none multiple unreadable; do
	reset_fixture
	expected_status=3
	case $situation in
	assigned) change squads '.[0] as $base | . + [$base + {id:"second"}]'; expected_status=0 ;;
	wrong) change squads '.[0].leader_id = "other"'; expected='担当のスクワッドのリーダーと違う' ;;
	archived) change squads '.[0].archived_at = "2026-11-10T00:00:00Z"'; expected='担当のスクワッドがアーカイブ済み' ;;
	absent) change squads '[]'; expected='担当のスクワッドがアーカイブ済み' ;;
	one | none | multiple)
		change task '.assignee_type = "member"'
		case $situation in
		one) change squads '.[0] as $base | . + [$base + {id:"archived",archived_at:"2026-11-10T00:00:00Z"}]'; expected_status=0 ;;
		none) change squads '[]'; expected='スクワッドを 1 件に決められない: 0 件' ;;
		multiple) change squads '.[0] as $base | . + [$base + {id:"second"}]'; expected='スクワッドを 1 件に決められない: 2 件' ;;
		esac ;;
	unreadable) printf 'squad list --output' >"$test_dir/fail"; expected_status=1; expected='' ;;
	esac
	status=0
	out=$(squad_cli_squad_for_task "$(<"$test_dir/task.json")" orchestrator 2>"$test_dir/error") || status=$?
	[[ $status == "$expected_status" ]]
	if ((status == 0)); then
		[[ $(jq -r .id <<<"$out") == test-squad ]]
	else
		[[ $out == "$expected" ]]
	fi
done
echo 'PASS 入口: 担当とリーダーからスクワッドを決め、取得失敗と決められない理由を分ける'

for action in ci unlinked ci-now; do
	for situation in id owner name archived conflicting absent bad-leader unreadable; do
		reset_fixture
		fixture issue-wakeups | jq '[.]' >"$test_dir/rules.json"
		change task 'del(.metadata.ci_watch_thread)'
		cp "$test_dir/task.json" "$test_dir/task.before"
		cp "$test_dir/rules.json" "$test_dir/rules.before"
		monitor=monitor leader=orchestrator expected_status=3
		case $situation in
		id) monitor=fixer; reason='渡された ID が指示の監視ロールと違う' ;;
		owner) change agents 'map(if .id == "monitor" then .owner_id = "other" else . end)'; reason='所有者が合わない' ;;
		name) change agents 'map(if .id == "monitor" then .name = "demo-fixer-test" else . end)'; reason='監視ロールの名前が合わない' ;;
		archived) change agents 'map(if .id == "monitor" then .archived_at = "2026-11-10T00:00:00Z" else . end)'; reason='監視ロールがアーカイブ済み' ;;
		conflicting)
			change agents 'map(if .id == "orchestrator" then .instructions += "\n## このプロジェクトの値\n- ci-monitor の ID: other" else . end)'
			reason='値の行と食い違う' ;;
		absent)
			change agents 'map(if .id == "orchestrator" then .instructions = "" else . end)'
			reason='リーダーの指示に行がない' ;;
		bad-leader) leader=other; reason='担当のスクワッドのリーダーと違う' ;;
		unreadable) printf 'agent get monitor' >"$test_dir/fail"; expected_status=1 ;;
		esac
		case $action in
		ci) args=(ci test-issue "$monitor" trigger-comment --leader "$leader") ;;
		unlinked) args=(unlinked test-issue trigger-comment "$monitor" --leader "$leader") ;;
		ci-now) args=(ci-now test-issue "$leader" trigger-comment "$monitor") ;;
		esac
		status=0
		(cd "$test_dir" && bash "$script" "${args[@]}") >"$test_dir/output" 2>"$test_dir/error" || status=$?
		[[ $status == "$expected_status" ]] || { printf 'FAIL %s %s: 終了 %s\n' "$action" "$situation" "$status" >&2; cat "$test_dir/output" "$test_dir/error" >&2; exit 1; }
		if ((status == 3)); then
			[[ $(<"$test_dir/output") == "CI の監視ロールを決められない（${reason}）" ]]
			[[ $(wc -l <"$test_dir/output") -eq 1 ]]
		else
			[[ ! -s $test_dir/output && $(tail -1 "$test_dir/error") == 'CI の監視ロールを読めない' ]]
		fi
		cmp "$test_dir/task.before" "$test_dir/task.json"
		cmp "$test_dir/rules.before" "$test_dir/rules.json"
		[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl && ! -s $test_dir/gh-calls.jsonl ]]
	done
	echo "PASS $action: 照合に合わない場合と取得失敗では、読み取りと書き込みを保留する"
done

for source in caller option; do
	reset_fixture
	if [[ $source == caller ]]; then
		(cd "$test_dir" && bash "$script" ci test-issue monitor trigger-comment) >"$test_dir/output"
	else
		(cd "$test_dir" && MULTICA_AGENT_ID=fixer bash "$script" ci --leader orchestrator test-issue monitor trigger-comment) >"$test_dir/output"
	fi
	assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "monitor")' "$test_dir/wakeups.jsonl"
done
echo 'PASS ci: 実行のエージェントと --leader のどちらからもリーダーを照合できる'

reason='CI の監視ロールを決められない（渡された ID が指示の監視ロールと違う）'
reset_fixture
fixture issue-runs direct | jq '[. + {agent_id:"monitor",status:"running"}, . + {agent_id:"fixer",status:"running"}]' >"$test_dir/runs.json"
MULTICA_AGENT_ID=monitor check_output "$(printf '/note\nCI abcdef0: 失敗あり（demo-codex-fixer-test の作業中なので保留）\n%s' "$reason")" ci-check test-issue orchestrator fixer
[[ ! -s $test_dir/posted.jsonl ]]
change runs 'map(select(.agent_id != "fixer"))'
MULTICA_AGENT_ID=monitor check_output "$(printf '/note\nCI abcdef0: 失敗をリーダーに知らせた\n%s' "$reason")" ci-check test-issue orchestrator fixer
MULTICA_AGENT_ID=monitor check_output "$(printf '/note\nCI abcdef0: 失敗は知らせ済み\n%s' "$reason")" ci-check test-issue orchestrator fixer
assert_jq -s --arg reason "$reason" 'length == 1 and (.[0].body | contains("mention://squad/test-squad)\n" + $reason + "\nセットアップの再実行"))
	and (.[0].body | contains("mention://agent/fixer") | not)' "$test_dir/posted.jsonl"
echo 'PASS ci-check: 実行中のエージェントだけを監視ロールとして除き、失敗と復旧を一度知らせる'

reset_fixture
printf 'squad list --output' >"$test_dir/fail"
check_output $'/note\nCI abcdef0: 失敗をリーダーに知らせた\nCI の監視ロールを読めない' ci-check test-issue orchestrator fixer
assert_jq -s 'length == 1 and (.[0].body | contains("mention://agent/orchestrator)\nCI の監視ロールを読めない\nセットアップの再実行"))' "$test_dir/posted.jsonl"
echo 'PASS ci-check: スクワッドの読み取りに失敗しても、復旧の理由を付けてリーダーに知らせる'

for situation in conflict link; do
	reset_fixture
	change task '.status = "in_review"'
	if [[ $situation == conflict ]]; then
		printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
		change mergeable '.mergeable = "CONFLICTING"'
		expected_posts=2
	else
		printf '{"pull_requests":[{"html_url":"https://github.com/example/repo/pull/68"}]}\n' >"$test_dir/pulls.json"
		expected_posts=1
	fi
	for attempt in 1 2; do
		(cd "$test_dir" && MULTICA_AGENT_ID=monitor bash "$script" unlinked-check test-issue orchestrator fixer) >"$test_dir/output"
		[[ $(grep -xcF "$reason" "$test_dir/output") == 1 ]]
	done
	assert_jq -s --arg reason "$reason" --argjson count "$expected_posts" 'length == $count
		and all(.[]; (.body | contains("mention://squad/test-squad)\n" + $reason + "\nセットアップの再実行"))
			and (.body | contains("mention://agent/fixer") | not))' "$test_dir/posted.jsonl"
	[[ ! -s $test_dir/wakeups.jsonl ]]
done
echo 'PASS unlinked-check: 紐付け、CI、コンフリクトの知らせに復旧の理由を足し、同じ知らせを重ねない'

for situation in unreadable mismatch missing-squad; do
	for missing in pr_url ci_watch_thread link-notice-thread; do
		reset_fixture
		change task '.status = "in_review"'
		printf '{"pull_requests":[]}' >"$test_dir/pulls.json"
		monitor=monitor
		case $situation in
		unreadable)
			printf 'agent get monitor' >"$test_dir/fail"
			expected='CI の監視ロールを読めない' ;;
		mismatch) monitor=fixer; expected=$reason ;;
		missing-squad)
			change squads '[]'
			expected='CI の監視ロールを決められない（担当のスクワッドがアーカイブ済み）' ;;
		esac
		case $missing in
		pr_url)
			change task 'del(.metadata.pr_url)'
			error='metadata に pr_url がない' ;;
		ci_watch_thread | link-notice-thread)
			change task 'del(.metadata.ci_watch_thread)'
			error='metadata に ci_watch_thread がありません。マージ待ちの監視を登録し直してください。'
			if [[ $missing == link-notice-thread ]]; then
				change task '.metadata.pr_url = "https://github.com/other/repo/pull/67"'
			fi ;;
		esac
		status=0
		(cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator "$monitor") >"$test_dir/output" 2>"$test_dir/error" || status=$?
		[[ $status == 1 && $(<"$test_dir/output") == "$expected" ]]
		grep -qxF "$error" "$test_dir/error"
		[[ ! -s $test_dir/posted.jsonl ]]
	done
done
echo 'PASS unlinked-check: URL または通知の返信先が欠けても、取得失敗・照合不成立・一覧欠落の理由を出す'

for action in ci-check unlinked-check; do
	reset_fixture
	change task '.status = "in_review"'
	change squads '[]'
	change mergeable '.mergeable = "CONFLICTING"'
	printf '{"pull_requests":[]}' >"$test_dir/pulls.json"
	printf 'agent get fixer' >"$test_dir/fail"
	expected_posts=1
	if [[ $action == unlinked-check ]]; then expected_posts=2; fi
	for attempt in 1 2; do
		(cd "$test_dir" && MULTICA_AGENT_ID=monitor bash "$script" "$action" test-issue fixer monitor) >"$test_dir/output" 2>"$test_dir/error"
		grep -qFx 'CI の監視ロールを決められない（担当のスクワッドがアーカイブ済み）' "$test_dir/output"
		if [[ $attempt == 1 ]]; then grep -qFx 'CI abcdef0: 失敗を記録した' "$test_dir/output"; fi
	done
	assert_jq -s --argjson count "$expected_posts" 'length == $count
		and (.[0].body | contains("CI の失敗を検出しました。"))
		and all(.[]; (.body | contains("セットアップの再実行"))
			and (.body | contains("mention://") | not)
			and (.args | index("--parent") as $i | .[$i+1] == "ci-thread"))' "$test_dir/posted.jsonl"
done
echo 'PASS ci-check と unlinked-check: リーダーを読めなくても、メンションを付けずに失敗と復旧理由を記録する'

reset_fixture
change task '.status = "in_review"'
change pr '.statusCheckRollup[0].name = ("failed-check-" + ("long" * 100))'
(cd "$test_dir" && MULTICA_AGENT_ID=monitor bash "$script" ci-check test-issue orchestrator monitor) >"$test_dir/output"
assert_jq -s 'length == 1 and (.[0].body | contains("成果物: 添付 ci-monitor-failed-checks.txt") and contains("mention://squad/test-squad"))' "$test_dir/posted.jsonl"
jq -sj '.[0].body' "$test_dir/posted.jsonl" | "$root/common/monitor/squad-card" count -
grep -qF "$(jq -r '.statusCheckRollup[0].name' "$test_dir/pr.json")" "$test_dir/posted-attachment.txt"
echo 'PASS ci-check: 長いチェックの名前を切らずに添付し、300 字以内でリーダーを呼ぶ'
