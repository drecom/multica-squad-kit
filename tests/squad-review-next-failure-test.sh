#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
export MULTICA_AGENT_ID=orchestrator
reset

failure() {
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next failure test-issue "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
history() {
	local line i=0
	for line; do
		i=$((i + 1))
		add "history-$i-$n" orchestrator "$line"
	done
}
conflicting() { printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"; }
failed_ci() {
	fixture gh-pr-checks | jq --arg sha "$sha" '.headRefOid = $sha | .statusCheckRollup = [.statusCheckRollup[0] + {__typename: "CheckRun", workflowName: "CI", name: "test", status: "COMPLETED", conclusion: "FAILURE"}]' >"$test_dir/checks.json"
}
passed_ci() {
	failed_ci
	jq '.statusCheckRollup[0].conclusion = "SUCCESS"' "$test_dir/checks.json" >"$test_dir/checks.new" && mv "$test_dir/checks.new" "$test_dir/checks.json"
}
role_run() {
	local id=$1 role=$2 trigger=$3 state=$4
	fixture issue-runs comment | jq --arg id "$id" --arg role "$role" --arg trigger "$trigger" --arg state "$state" \
		'. + {id: $id, agent_id: $role, status: $state, trigger_comment_id: $trigger, delivered_comment_ids: [], created_at: "2026-11-10T12:30:00Z"}' |
		jq -s '.' >"$test_dir/runs.json"
}
fail_run() {
	jq --arg reason "$1" --arg error "${2-stopped}" 'map(. + {failure_reason: $reason, error: $error})' "$test_dir/runs.json" >"$test_dir/runs.new"
	mv "$test_dir/runs.new" "$test_dir/runs.json"
}
asked() {
	add ask-1 orchestrator "$(mention claude-implementer) テストを実行してください。" ""
}
test_reply() {
	add reply-1 claude-implementer "$1" ask-1
	jq 'map(if .id == "reply-1" then .source_task_id = "run-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	role_run run-1 claude-implementer ask-1 completed
}
expect_diagnosis() {
	local parent=$1 target=$2
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "診断の依頼でない: $(<"$test_dir/out") / $(<"$test_dir/err")"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	jq -e --arg parent "$parent" '.args | index("--parent") as $i | .[$i + 1] == $parent' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "返信先が違う: $(<"$test_dir/posted.jsonl")"
	local body
	body=$(posted_body)
	[[ $body == *"見直しの種類: 診断"* && $body == *"確認するコミット: $sha"* ]] || fail "診断の依頼の本文が違う: $body"
	grep -qxF "診断の依頼: 1 回目。失敗: 同じ誤り $target" <<<"$body" || fail "診断の依頼の行がない: $body"
	[[ $body != *'前の回:'* ]] || fail "きっかけは回でないので 前の回: を書かない: $body"
}
expect_lines() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 数えの行を置いて頼む\n'"$1" ]] || fail "数えの行が違う: $(<"$test_dir/out") / $(<"$test_dir/err")"
	expect_nothing_written
}
expect_uncounted() {
	expect_leader "数えない（$1"
}

conflict_case() {
	reset
	base_round
	history "$@"
	add trigger-1 claude-fixer "取り込みました。" ""
	conflicting
	failure trigger-1 --kind conflict
}
conflict_case
expect_lines $'直す失敗: コンフリクト\n修正の依頼: 1 回目'
conflict_case '直す失敗: コンフリクト'
expect_lines $'同じ誤り: コンフリクト 1 回目\n修正の依頼: 1 回目'
conflict_case '直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
expect_diagnosis trigger-1 コンフリクト
conflict_case '直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
reset
base_round
add trigger-1 claude-fixer "取り込みました。" ""
failure trigger-1 --kind conflict
expect_uncounted 'PR にコンフリクトがない'
echo 'PASS failure: コンフリクトは 2 回の再発のあと、1 回の実行で診断の依頼が出る'

ci_case() {
	reset
	base_round
	history "$@"
	add trigger-1 ci-monitor "CI が失敗しました。" ""
	failed_ci
	failure trigger-1 --kind ci
}
ci_case
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 1 回目'
ci_case '直す失敗: CI の CI / test'
expect_diagnosis trigger-1 'CI の CI / test'
ci_case '直す失敗: CI の CI / other'
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 1 回目'
reset
base_round
add trigger-1 ci-monitor "CI が失敗しました。" ""
passed_ci
failure trigger-1 --kind ci
expect_uncounted 'PR の head に失敗した CI のジョブがない'
echo 'PASS failure: 同じ CI のジョブの再発は、1 回の実行で診断の依頼が出る'

test_case() {
	local reply=$1
	shift
	reset
	base_round
	history "$@"
	asked
	test_reply "$reply"
	failure reply-1 --kind test
}
test_case '失敗したテスト: tests/a-test.sh'
expect_lines $'直す失敗: テスト tests/a-test.sh\n修正の依頼: 1 回目'
test_case '失敗したテスト: tests/a-test.sh' '直す失敗: テスト tests/a-test.sh'
expect_diagnosis reply-1 'テスト tests/a-test.sh'
test_case '落ちました。' '直す失敗: テスト tests/a-test.sh'
expect_uncounted 'きっかけに 失敗したテスト: の行がない'
reset
base_round
add reply-1 claude-implementer '失敗したテスト: tests/a-test.sh' ""
failure reply-1 --kind test
expect_uncounted 'きっかけが、同じタスクの依頼へのロールの返しでない'
reset
base_round
add note-1 human-1 '失敗したテスト: tests/a-test.sh' ""
failure note-1 --kind test
expect_uncounted 'きっかけの作者がスクワッドのロールでない'
echo 'PASS failure: 同じテストの再発は診断の依頼が出て、依頼への返しでなければ数えない'

run_case() {
	local reason=$1 error=$2
	shift 2
	reset
	base_round
	history "$@"
	asked
	role_run run-1 claude-implementer ask-1 failed
	fail_run "$reason" "$error"
	failure ask-1 --kind run
}
run_case timeout stopped
expect_lines '直す失敗: 実行 timeout'
run_case timeout stopped '直す失敗: 実行 timeout'
expect_diagnosis ask-1 '実行 timeout'
run_case agent_error.provider_quota_limit stopped '直す失敗: 実行 agent_error.provider_quota_limit'
expect_uncounted '使用上限'
run_case agent_error.unknown "You've hit your weekly limit · resets Nov 12"
expect_uncounted '使用上限'
run_case agent_error.provider_auth_or_access stopped
expect_uncounted '認証・権限'
run_case '' stopped
expect_uncounted '失敗の理由の記録がない'
reset
base_round
asked
role_run run-1 claude-implementer ask-1 completed
failure ask-1 --kind run
expect_uncounted 'きっかけの依頼に、失敗した実行がない'
reset
base_round
history '直す失敗: 実行 timeout'
asked
add cut-1 claude-implementer $'区切り: 1\n次に読む場所: テスト' ask-1
jq 'map(if .id == "cut-1" then .source_task_id = "run-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
role_run run-1 claude-implementer ask-1 completed
jq '. + [.[0] + {id: "run-2", status: "failed", failure_reason: "timeout", error: "stopped", kind: "direct", created_at: "2026-11-10T13:00:00Z"} | del(.trigger_comment_id) | .attribution.evidence = {kind: "issue_wakeup", ref_id: "wake-1"}]' "$test_dir/runs.json" >"$test_dir/runs.new"
mv "$test_dir/runs.new" "$test_dir/runs.json"
fixture issue-wakeups | jq '[. + {id: "wake-1", agent_id: "claude-implementer", instruction: "区切りの続きで起きました。 cut-1\n"}]' >"$test_dir/wakeups.json"
[[ $(cd "$test_dir" && bash monitor/squad-run-cut request-state test-issue ask-1 claude-implementer orchestrator) == '実行の状態: 続きが失敗 run-2 cut-1' ]] || fail '区切りの続きが失敗した見本になっていない'
failure ask-1 --kind run
expect_uncounted 'きっかけの依頼に、失敗した実行がない'
echo 'PASS failure: 同じ実行の失敗の再発は診断の依頼が出て、使用上限・認証・理由なし・区切りの続きの失敗は数えない'

make_checkout() {
	local path=$1 branch=$2 origin=$3
	git init --quiet -b "$branch" "$path"
	git -C "$path" remote add origin "$origin"
	git -C "$path" -c user.name=Fixture -c user.email=fixture@example.com commit --allow-empty -qm "$branch"
}

pre_pr_run() {
	local failed_dir=$1 second_dir=${2-}
	reset
	base_round
	history '直す失敗: 実行 timeout'
	if [[ -n $second_dir ]]; then
		add ask-1 orchestrator "$(mention claude-implementer) $(mention codex-implementer) テストを実行してください。" ""
	else
		asked
	fi
	role_run run-1 claude-implementer ask-1 failed
	fail_run timeout
	jq 'del(.metadata.pr_url, .metadata.branch)' "$test_dir/issue.json" >"$test_dir/issue.new"
	mv "$test_dir/issue.new" "$test_dir/issue.json"
	jq --arg failed "$failed_dir" --arg leader "$leader_dir" --arg second "$second_dir" '
		(.[0] | .started_at = .created_at) as $failed_run
		| [(if $failed == "" then $failed_run | del(.work_dir) else $failed_run + {work_dir: $failed} end),
			($failed_run + {id: "leader-run", kind: "direct", agent_id: "orchestrator", status: "running",
				created_at: "2026-11-10T12:29:00Z", started_at: "2026-11-10T12:30:00.000000001Z", work_dir: $leader}
				| del(.trigger_comment_id, .failure_reason)),
			($failed_run + {id: "queued-run", kind: "direct", agent_id: "orchestrator", status: "queued",
				created_at: "2026-11-10T12:31:00Z", started_at: null, work_dir: $failed}
				| del(.trigger_comment_id, .failure_reason)),
			(if $second == "" then empty else $failed_run + {id: "run-2", agent_id: "codex-implementer", work_dir: $second} end)]' \
		"$test_dir/runs.json" >"$test_dir/runs.new"
	mv "$test_dir/runs.new" "$test_dir/runs.json"
}

failed_dir=$test_dir/failed-work
leader_dir=$test_dir/leader-work
make_checkout "$failed_dir/project" phase-work git@github.com:demo/project.git
make_checkout "$leader_dir/project" leader-work https://github.com/demo/project.git
failed_sha=$(git -C "$failed_dir/project" rev-parse HEAD)
[[ $failed_sha != "$(git -C "$leader_dir/project" rev-parse HEAD)" ]] || fail '作業ツリーの head が同じ見本になっている'

pre_pr_run "$failed_dir"
set_metadata branch phase-work
failure ask-1 --kind run
(sha=$failed_sha; expect_diagnosis ask-1 '実行 timeout')
grep -qxF '失敗した実行: run-1' "$test_dir/posted-evidence.txt" || fail '診断の根拠に失敗した実行がない'
grep -qxF '失敗した実行のブランチ: phase-work' "$test_dir/posted-evidence.txt" || fail '診断の根拠にブランチがない'
[[ ! -s $test_dir/calls-gh.jsonl ]] || fail 'PR 作成前の診断で GitHub を読んでいる'
add posted-comment orchestrator "$(posted_body)" ask-1
mv "$failed_dir/project" "$test_dir/replay-project"
: >"$test_dir/watch-calls"
failure ask-1 --kind run
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "診断を依頼済みの実行を照合できない: $(<"$test_dir/out")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail '診断の依頼が重なっている'
expect_no_calls watch-calls
mv "$test_dir/replay-project" "$failed_dir/project"

second_dir=$test_dir/second-work
git clone -q "$failed_dir/project" "$second_dir/project"
git -C "$second_dir/project" remote set-url origin https://github.com/demo/project.git
pre_pr_run "$failed_dir" "$second_dir"
failure ask-1 --kind run
(sha=$failed_sha; expect_diagnosis ask-1 '実行 timeout')
grep -qxF '失敗した実行: run-1' "$test_dir/posted-evidence.txt" || fail '診断の根拠に 1 件目の失敗した実行がない'
grep -qxF '失敗した実行: run-2' "$test_dir/posted-evidence.txt" || fail '診断の根拠に 2 件目の失敗した実行がない'

pre_pr_run ''
failure ask-1 --kind run
expect_leader '記録に work_dir がない'
pre_pr_run "$test_dir/absent-work"
failure ask-1 --kind run
expect_leader 'work_dir がこのホストにない'
mkdir -p "$test_dir/empty-work"
pre_pr_run "$test_dir/empty-work"
failure ask-1 --kind run
expect_leader 'repository と合う checkout がない'
pre_pr_run "$leader_dir"
failure ask-1 --kind run
expect_leader '同じ work_dir で後の実行が始まっている'
pre_pr_run "$failed_dir"
set_metadata branch leader-work
failure ask-1 --kind run
expect_leader 'metadata の branch と違う'
pre_pr_run "$failed_dir"
make_checkout "$failed_dir/second" another ssh://git@github.com/demo/project.git
failure ask-1 --kind run
expect_leader '2 つ以上ある'
mv "$failed_dir/second" "$test_dir/second"
pre_pr_run "$failed_dir"
set_metadata pr_link_pending "$pr_url"
failure ask-1 --kind run
expect_diagnosis ask-1 '実行 timeout'
pre_pr_run "$failed_dir"
jq --arg url "$pr_url" '.pull_requests = [{html_url: $url}]' "$test_dir/issue-pull-requests.json" >"$test_dir/issue-pull-requests.new"
mv "$test_dir/issue-pull-requests.new" "$test_dir/issue-pull-requests.json"
printf 'null\n' >"$test_dir/checks.json"
failure ask-1 --kind run
expect_status 1
expect_nothing_written
grep -qF 'PR の CI の結果を読めない' "$test_dir/err" || fail 'PR を読めない理由がない'
pre_pr_run "$failed_dir"
printf '%s\n' "$failed_dir/project" >"$test_dir/watch-move-head"
failure ask-1 --kind run
expect_status 3
[[ ! -s $test_dir/posted.jsonl ]] || fail 'head が変わった作業ツリーの診断を投稿している'
grep -qF 'head が投稿の前に変わった' "$test_dir/out" || fail "head が変わった理由がない: $(<"$test_dir/out")"
grep -qxF 'unwatch test-issue' "$test_dir/watch-calls" || fail '投稿しなかった診断の監視を取り消していない'
echo 'PASS failure: PR 作成前は失敗した実行の checkout を診断し、作業ツリーや PR を確定できない場合は投稿しない'

conflict_case '直す失敗: コンフリクト'
add history-after orchestrator '同じ誤り: コンフリクト 1 回目' ""
: >"$test_dir/posted.jsonl"
failure trigger-1 --kind conflict
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "行を置いたあとは書き済み: $(<"$test_dir/out")"
expect_nothing_written
reset
base_round
history '直す失敗: CI の CI / test'
add trigger-1 ci-monitor "CI が失敗しました。" ""
failed_ci
echo orchestrator >"$test_dir/report-author"
failure trigger-1 --kind ci
expect_status 0
: >"$test_dir/watch-calls"
failure trigger-1 --kind ci
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "診断の返事を待つあいだは書き済み: $(<"$test_dir/out") / $(<"$test_dir/err")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "診断の依頼は 1 件: $(<"$test_dir/posted.jsonl")"
expect_no_calls watch-calls
echo 'PASS failure: 同じきっかけの再実行は、行も診断の依頼も重ねない'

record_case() {
	local phase=$1 run_status=$2 gap other_phase i=0
	shift 2
	reset
	base_round
	add old-gap orchestrator "$(mention claude-implementer) 組み直してください。"$'\n組み直し: フェーズ 9\n記録の欠け: フェーズ 9'
	add design designer $'設計の版: abcdef000000\n\n| 番号 | 受け入れ条件 | 成功の条件 | 確認の方法 | 確認する人 | フェーズ |\n| --- | --- | --- | --- | --- | --- |\n| 2-6 | 2 | 条件 | 検査 | 実装のロール | 9、10 |\n| 2-8 | 2 | 条件 | 検査 | 実装のロール | 9 |'
	add design-changed designer $'設計の版: abcdef123456\n条件の変更: なし'
	add approved orchestrator '設計の確認: 通った claude-principal abcdef123456'
	for gap; do
		i=$((i + 1))
		other_phase=${gap##* }
		add "retry-$i" orchestrator "$(mention claude-implementer) 組み直してください。"$'\n'"組み直し: フェーズ $other_phase"$'\n'"$gap"
	done
	add ask-1 orchestrator "$(mention claude-implementer) 組み直してください。"$'\n'"組み直し: フェーズ $phase"
	role_run run-1 claude-implementer ask-1 "$run_status"
}
record_case 9 completed '記録の欠け: フェーズ 10'
failure ask-1 --kind record
expect_lines '記録の欠け: フェーズ 9 組み直しの記録:'
record_case 9 completed '記録の欠け: フェーズ 9'
failure ask-1 --kind record
expect_diagnosis ask-1 '組み直しの記録 フェーズ 9'
record_case 9 failed '記録の欠け: フェーズ 9'
failure ask-1 --kind record
expect_uncounted '組み直しの依頼の実行の状態: 失敗'
record_case 9 completed
add reply-other claude-implementer $'組み直しの記録: フェーズ 9 依頼 old-ask\n組み直しのテスト: 2-6 tests/test.sh\n組み直しのテスト: 2-8 tests/test.sh\n残した前のコード: なし'
add reply-1 claude-implementer $'組み直しの記録: フェーズ 9 依頼 ask-1\n組み直しのテスト: 2-6 tests/test.sh\n組み直しのテスト: 2-8\n残した前のコード: なし' different-thread
failure ask-1 --kind record
expect_lines '記録の欠け: フェーズ 9 組み直しのテスト: 2-8'
add reply-2 claude-implementer $'組み直しの記録: フェーズ 9 依頼 ask-1\n組み直しのテスト: 2-6 tests/test.sh\n組み直しのテスト: 2-8 tests/test.sh\n残した前のコード: なし' different-thread
failure ask-1 --kind record
expect_status 0
grep -qxF '数え直し: 同じ誤り 組み直しの記録 フェーズ 9。理由: 直った（記録の 3 つがそろった）' "$test_dir/out" || fail '記録がそろったときの数え直しがない'
expect_nothing_written
record_case 9 completed '記録の欠け: フェーズ 9'
echo orchestrator >"$test_dir/report-author"
failure ask-1 --kind record
expect_status 0
result posted-1 claude-principal ❌ "$sha" なし 結果 $'診断: 直せる\n直すロール: 修正のロール'
jq '.[-1].created_at = "2026-11-10T13:05:00Z"' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
failure ask-1 --kind record
expect_lines $'同じ誤り: 組み直しの記録 フェーズ 9 1 回目\n組み直し: フェーズ 9\n修正の依頼: 1 回目'
record_case 9 completed
add old-diagnosis orchestrator '診断の依頼: 1 回目。失敗: 同じ誤り 組み直しの記録 フェーズ 9'
jq '.[-1].created_at = "2026-11-10T11:58:00Z"' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
failure ask-1 --kind record
expect_leader '組み直しの記録 フェーズ 9 2 回目: 見直し'
add rework-review orchestrator $'見直しの種類: 設計と PR の見直し\n'"確認するコミット: $sha"$'\n'"返事を待つロール: $(mention claude-principal)" ask-1
result rework-review claude-principal ✅ "$sha" なし
failure ask-1 --kind record
expect_lines $'同じ誤り: 組み直しの記録 フェーズ 9 2 回目\n組み直し: フェーズ 9\n修正の依頼: 1 回目'
record_case '9、10' completed '記録の欠け: フェーズ 10'
add reply-1 claude-implementer $'組み直しの記録: フェーズ 9 依頼 ask-1\n組み直しのテスト: 2-6 tests/test.sh\n組み直しのテスト: 2-8 tests/test.sh\n残した前のコード: なし'
failure ask-1 --kind record
expect_status 0
grep -qxF '次の依頼: 診断' "$test_dir/out" || fail '欠けたフェーズの診断がない'
grep -qxF '数え直し: 同じ誤り 組み直しの記録 フェーズ 9。理由: 直った（記録の 3 つがそろった）' "$test_dir/out" || fail 'そろったフェーズの数え直しがない'
grep -qxF '診断の依頼: 1 回目。失敗: 同じ誤り 組み直しの記録 フェーズ 10' <<<"$(posted_body)" || fail '診断の対象が違う'
echo 'PASS failure: 判定になった依頼の記録をフェーズごとに照合し、欠けの再発は診断し、そろったら数え直す'

fix_history() {
	local i
	for i in 1 2 3; do add "fix-$i" orchestrator "修正の依頼: $i 回目"; done
}
fourth_case() {
	reset
	base_round
	fix_history
	add trigger-1 ci-monitor 'CI が失敗しました。'
	failed_ci
}
fourth_case
failure trigger-1 --kind ci
expect_leader '修正の依頼 4 回目: 見直し'
add seen orchestrator '手戻りの見直し: 頼まない。兆候: 修正の依頼が 4 回目。理由: 確認済み'
failure trigger-1 --kind ci
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 4 回目'
fourth_case
add prior orchestrator $'見直しの種類: 設計の見直し\n'"確認するコミット: $sha"$'\n'"返事を待つロール: $(mention claude-principal)"
result prior claude-principal ✅ "$sha" なし
failure trigger-1 --kind ci
expect_lines $'直す失敗: CI の CI / test\n手戻りの見直し: 頼まない。兆候: 修正の依頼が 4 回目。理由: 最上位の見直しの結果がある\n修正の依頼: 4 回目'
fourth_case
set_issue_labels label-imp
failure trigger-1 --kind ci
expect_diagnosis trigger-1 '修正の依頼の回数（4 回目）'
echo 'PASS failure: 修正の依頼の 4 回目は重要、リーダーの見直しの記録、最上位の見直しの結果で行き先が変わる'

fourth_case
for i in 4 5 6; do add "fix-$i" orchestrator "修正の依頼: $i 回目"; done
failure trigger-1 --kind ci
expect_leader '修正の依頼 7 回目: 見直し'
add review-7 orchestrator $'見直しの種類: 設計と PR の見直し\n'"確認するコミット: $sha"$'\n'"返事を待つロール: $(mention claude-principal)" trigger-1
result review-7 code-reviewer ✅ "$sha" なし
failure trigger-1 --kind ci
expect_leader '修正の依頼 7 回目: 見直し'
result review-7 claude-principal ❌ "$sha" なし 'コードの修正対象あり'
failure trigger-1 --kind ci
expect_lines $'直す失敗: CI の CI / test\n修正の依頼: 7 回目'
echo 'PASS failure: 7 回目を見直した最上位の結果を受けると、同じきっかけで修正の行を返す'

for repair in '修正のロール' '設計のロール' 'なし'; do
	reset
	base_round
	history '直す失敗: CI の CI / test'
	add trigger-1 ci-monitor 'CI が失敗しました。'
	add reply-parent orchestrator '結果の返事の先'
	failed_ci
	echo orchestrator >"$test_dir/report-author"
	failure trigger-1 --kind ci --parent reply-parent
	expect_status 0
	diagnosis=直せる design=なし
	[[ $repair != '設計のロール' ]] || design=あり
	[[ $repair != なし ]] || diagnosis='人間の判断が要る'
	result posted-1 claude-principal ❌ "$sha" "$design" 結果 "診断: $diagnosis"$'\n'"直すロール: $repair"
	jq '.[-1].created_at = "2026-11-10T13:05:00Z"' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/watch-calls"
	failure trigger-1 --kind ci
	case $repair in
	'修正のロール')
		expect_lines $'同じ誤り: CI の CI / test 1 回目\n修正の依頼: 1 回目'
		add trigger-2 ci-monitor 'CI の失敗が再発しました。'
		jq 'map(if .id == "trigger-2" then .created_at = "2026-11-10T13:10:00Z" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
		mv "$test_dir/comments.new" "$test_dir/comments.json"
		failure trigger-2 --kind ci
		expect_leader '見直し'
		;;
	'設計のロール')
		expect_status 0
		[[ $(<"$test_dir/out") == '次の依頼: 修正の依頼は要らない' ]] || fail "修正への行を返した: $(<"$test_dir/out")"
		expect_nothing_written
		;;
	'なし') expect_leader '診断の直すロールを確認する' ;;
	esac
done
echo 'PASS failure: 同じきっかけで診断結果を使い、別のきっかけでは再発を見直しへ回す'

finding_list() {
	printf '指摘の一覧: 2 件\n- 1. 修正対象: 場所。影響: 失敗する\n- 2. 記録のみ: 場所。影響: 小さい\n\n指摘の箇所: 1 a.js:total 新しい'
}
review_case() {
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	history "$@"
	review_round round-1 "$sha" code-reviewer qa
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding_list)"
	result round-1 qa ✅ "$sha" なし
	found=$(jq -r '[.[] | select(.id | startswith("res-code-reviewer"))][0].id' "$test_dir/comments.json")
}
three_requests=('修正の依頼: 1 回目' '修正の依頼: 2 回目' '修正の依頼: 3 回目')
rework='手戻りの見直し: 続ける。兆候: 修正の依頼が 4 回目。理由: テスト'
posted_request() {
	add "$1" orchestrator "$2"
}

review_case "${three_requests[@]}" "$rework"
run round-1
expect_status 3
grep -qF '修正の依頼が 3 回に達している' "$test_dir/out" || fail "decide が 3 回で止まらない: $(<"$test_dir/out") / $(<"$test_dir/err")"
: >"$test_dir/posted.jsonl"
failure round-1 --kind review
expect_lines $'前の回: round-1\n同じ箇所: a.js:total 1 回目\n修正の依頼: 4 回目'
posted_request fix-4 $'前の回: round-1\n同じ箇所: a.js:total 1 回目\n修正の依頼: 4 回目'
failure round-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "review が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
review_case "${three_requests[@]}"
failure round-1 --kind review
expect_leader '数えの行き先が修正でない（修正の依頼 4 回目: 見直し）'
review_case "${three_requests[@]}" "$rework"
set_issue_labels label-imp
failure round-1 --kind review
expect_leader 'マークがあり、最上位のロールの結果がタスクにない'
review_case "${three_requests[@]}" "$rework" '同じ箇所: a.js:total 1 回目' '同じ箇所: a.js:total 2 回目'
set_issue_labels label-imp
failure round-1 --kind review
expect_status 3
grep -qF '次の依頼を決められません: マークがあり、最上位のロールの結果がタスクにない' "$test_dir/out" || fail "止まりの理由が違う: $(<"$test_dir/out")"
grep -q '^重なった診断: squad-review-next diagnose test-issue auto ' "$test_dir/out" || fail "重なった診断の行がない: $(<"$test_dir/out")"
expect_nothing_written
reset
base_round
all_ok round-1 "$sha" code-reviewer qa
failure round-1 --kind review
expect_uncounted 'この回は decide で修正の依頼にならない'
review_case
failure pr-made --kind review
expect_leader '回を認められない'
echo 'PASS failure: 3 回で止まった回は数えの行を返し、依頼のあとは書き済みになる'

item_case() {
	review_case "$@"
	add order-1 human-1 '1 と 2 を直してください。' ""
	set_human_members human-1
}
set_human_members() {
	jq --args '. as $members | . + [$ARGS.positional[] | $members[0] + {member_id: ., member_type: "member"}]' -- "$@" <"$test_dir/members.json" >"$test_dir/members.new"
	mv "$test_dir/members.new" "$test_dir/members.json"
}
item_case
failure order-1 --kind item --item "$found#1" --item "$found#2"
expect_lines $'直す指摘: 2 件（指示: order-1）\n同じ箇所: a.js:total 1 回目\n修正の依頼: 1 回目'
item_case
failure order-1 --kind item --item "$found#2"
expect_lines $'直す指摘: 1 件（指示: order-1）\n修正の依頼: 1 回目'
item_case
posted_request fix-item "直す指摘: 1 件（指示: order-1）"$'\n'"同じ箇所: a.js:total 1 回目"$'\n'"修正の依頼: 1 回目"$'\n'"- code-reviewer 1. 修正対象: 場所。影響: 失敗する（結果: [$found](#comment-$found)）"
failure order-1 --kind item --item "$found#1"
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "item が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
add order-2 human-1 '1 を直してください。' ""
failure order-2 --kind item --item "$found#1"
expect_lines $'直す指摘: 1 件（指示: order-2）\n修正の依頼: 2 回目'
item_case "${three_requests[@]}"
set_issue_labels label-imp
failure order-1 --kind item --item "$found#1"
expect_diagnosis order-1 '修正の依頼の回数（4 回目）'
evidence="$test_dir/posted-evidence.txt"
[[ $(<"$evidence") != *'1 と 2 を直してください。'* ]] || fail "診断の根拠に人間の文がある: $(<"$evidence")"
grep -qxF -- '- 1. 修正対象: 場所。影響: 失敗する' "$evidence" || fail "診断の根拠に指定の結果がない: $(<"$evidence")"
[[ $(<"$evidence") == *$'診断のあとの修正の依頼に含める指摘（直すロール: code-reviewer）:\n- 同じ箇所 a.js:total 1 回目: 修正'* ]] || fail "診断の根拠に残りの指摘がない: $(<"$evidence")"
item_case
failure order-1 --kind item --item "$found#3"
expect_uncounted "番号の指摘が実在しない: $found#3"
item_case
failure order-1 --kind item --item round-1#1
expect_uncounted '番号の指摘が実在しない: round-1#1'
item_case
set_roster orchestrator "${agent_roles[@]}"
failure order-1 --kind item --item "$found#1"
expect_uncounted 'きっかけの書き手がスクワッドの人間のメンバーでない'
item_case
add order-agent claude-fixer '1 を直してください。' ""
failure order-agent --kind item --item "$found#1"
expect_uncounted 'きっかけの書き手がスクワッドの人間のメンバーでない'
echo 'PASS failure: 番号の指定はスクワッドの人間だけを数え、実在しない番号は数えない'

diff_line='設計との差の扱い: a.js 戻す'
diff_case() {
	review_case "$@"
	add back-1 designer "$diff_line"$'\n'"戻してください。" ""
}
diff_case '同じ箇所: a.js:total 2 回目'
failure back-1 --kind diff
expect_lines $'戻す差: back-1\n修正の依頼: 1 回目'
posted_request fix-diff $'戻す差: back-1\n修正の依頼: 1 回目'
failure back-1 --kind diff
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "diff が書き済みでない: $(<"$test_dir/out")"
expect_nothing_written
diff_case
add back-2 claude-fixer "$diff_line" ""
failure back-2 --kind diff
expect_uncounted 'きっかけの書き手が設計のロールでない'
reset
base_round
add back-3 designer '設計との差の扱い: a.js 表に載せる' ""
failure back-3 --kind diff
expect_uncounted 'きっかけに 設計との差の扱い: … 戻す の行がない'
echo 'PASS failure: 戻す差は修正の依頼だけを数え、設計のロール以外の返事は数えない'

for args in 'trigger-1 --kind other' 'trigger-1 conflict' 'trigger-1 --kind' \
	'trigger-1 --kind item' 'trigger-1 --kind item --item res-1' 'trigger-1 --kind item --item res-1#0' \
	'trigger-1 --kind review --item res-1#1'; do
	reset
	read -r -a argv <<<"$args"
	failure "${argv[@]}"
	expect_status 2
	expect_nothing_written
done
echo 'PASS failure: 引数の誤りは終了 2 で何も書かない'

reset_case() {
	local head=$1
	shift
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	history "$head"
	"$@"
	review_round round-1 "$sha" code-reviewer qa
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
}
expect_reset() {
	expect_status 0
	grep -qxF "数え直し: 同じ誤り $1。理由: 直った（$2）" <<<"$(posted_body)" || fail "数え直しの行がない: $1 / $(posted_body) / $(<"$test_dir/err")"
}
expect_no_reset() {
	expect_status 0
	[[ $(posted_body) != *'数え直し:'* ]] || fail "数え直しの行を置かない: $(posted_body)"
}
passed_line() { add passed-1 claude-implementer "通ったテスト: tests/a-test.sh" ""; }
request_done() {
	asked
	role_run run-1 claude-implementer ask-1 completed
}

reset_case '直す失敗: コンフリクト' true
expect_no_reset
reset_case '直す失敗: CI の CI / test' passed_ci
expect_reset 'CI の CI / test' '同じジョブが通った'
reset_case '直す失敗: CI の CI / test' failed_ci
expect_no_reset
reset_case '直す失敗: テスト tests/a-test.sh' passed_line
expect_reset 'テスト tests/a-test.sh' '同じテストが通った'
reset_case '直す失敗: テスト tests/a-test.sh' true
expect_no_reset
reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add ask-1 orchestrator "直す失敗: 実行 timeout"$'\n'"$(mention claude-implementer) 続けてください。" ""
role_run run-1 claude-implementer ask-1 completed
review_round round-1 "$sha" code-reviewer qa
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_reset '実行 timeout' '同じ実行が成功した'
echo 'PASS failure: 直ったことを機械が確認した対象だけに、数え直し: の行を置く'
