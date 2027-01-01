#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-failure-lib.sh"
export MULTICA_AGENT_ID=orchestrator
reset

common4_leader() {
	jq 'map(if .id == "orchestrator" then .instructions += "\n\n## 重要の基準\n\n4. 共通 4: 手戻りが起きた" else . end)' \
		"$test_dir/agents.json" >"$test_dir/agents.new" && mv "$test_dir/agents.new" "$test_dir/agents.json"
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

conflict_case '修正の依頼: 1 回目' '修正の依頼: 2 回目' '修正の依頼: 3 回目' \
	'直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail '見直しを兼ねる診断の依頼が出ない'
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail '見直しと診断の依頼が 1 件でない'
body=$(posted_body)
for line in '見直しの種類: 設計と PR の見直し' '診断の依頼: 1 回目。失敗: 同じ誤り コンフリクト' \
	'手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目。理由: 修正の依頼の回数が 4 回目になる'; do
	grep -qxF "$line" <<<"$body" || fail "見直しを兼ねる診断に $line がない"
done
grep -qxF -- '- 修正の依頼 4 回目: 見直し' "$test_dir/posted-evidence.txt" || fail '4 回目の見直しの根拠がない'
grep -qxF -- '- 同じ誤り コンフリクト 2 回目: 診断' "$test_dir/posted-evidence.txt" || fail '診断の根拠がない'
add posted-comment orchestrator "$body" trigger-1
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
failure trigger-1 --kind conflict
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail '結果を待つ間に同じきっかけを処理した'
expect_nothing_written
result posted-comment claude-principal ❌ "$sha" なし 結果 $'診断: 直せる\n直すロール: 修正のロール'
failure trigger-1 --kind conflict
expect_lines $'同じ誤り: コンフリクト 1 回目\n修正の依頼: 4 回目'
echo 'PASS failure: 4 回目の見直しと診断が 1 件になり、最上位の返事のあとに同じきっかけで再開する'

reset
base_round
history '修正の依頼: 1 回目' '修正の依頼: 2 回目' '修正の依頼: 3 回目' \
	'直す失敗: コンフリクト' '同じ誤り: コンフリクト 1 回目'
add trigger-1 claude-fixer "取り込みました。" ""
conflicting
common4_leader
failure trigger-1 --kind conflict
expect_status 3
[[ ! -s $test_dir/posted.jsonl ]] || fail '共通 4 を持つ指示で、見直しと診断の依頼を自動で出した'
overlap=$(sed -n 's/^重なった診断: squad-review-next //p' "$test_dir/out")
[[ $overlap == *" --with-design-review sign '修正の依頼が 4 回目' "* ]] || fail "重なった診断の行が違う: $(<"$test_dir/out")"
eval "set -- ${overlap/sign \'修正の依頼が 4 回目\'/mark \'共通 4（修正の依頼が 4 回目）\'}"
status=0
(cd "$test_dir" && bash monitor/squad-review-next "$@") >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 0
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail '共通 4 の見直しと診断の依頼が 1 件でない'
body=$(posted_body)
for line in '見直しの種類: 設計と PR の見直し' '診断の依頼: 1 回目。失敗: 同じ誤り コンフリクト' \
	'重要のマーク: 付けた。基準: 共通 4（修正の依頼が 4 回目）。理由: 修正の依頼の回数が 4 回目になる'; do
	grep -qxF "$line" <<<"$body" || fail "共通 4 の見直しを兼ねる診断に $line がない: $body"
done
[[ $body != *'手戻りの見直し:'* ]] || fail '共通 4 を持つ指示で 手戻りの見直し: を書いた'
set_issue_labels label-imp
add posted-comment orchestrator "$body" trigger-1
result posted-comment claude-principal ❌ "$sha" なし 結果 $'診断: 直せる\n直すロール: 修正のロール'
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
failure trigger-1 --kind conflict
expect_lines $'同じ誤り: コンフリクト 1 回目\n修正の依頼: 4 回目'
echo 'PASS failure: 共通 4 を持つ指示の 4 回目は依頼が 1 件だけ出て、返事のあとに診断を重ねて頼まない'

reset
base_round
history '修正の依頼: 1 回目' '修正の依頼: 2 回目' '修正の依頼: 3 回目' \
	'直す失敗: テスト tests/a-test.sh'
asked
test_reply '失敗したテスト: tests/a-test.sh'
common4_leader
failure reply-1 --kind test
expect_status 3
grep -qF "重なった診断: squad-review-next diagnose test-issue auto $sha auto auto " "$test_dir/out" \
	|| fail "重なった診断の行に head のコミットがない: $(<"$test_dir/out")"
echo 'PASS failure: コミットを持たない種類の重なった診断の行は、head のコミットを持つ'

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

ci_test_case() {
	reset
	base_round
	history "$@"
	add trigger-1 ci-monitor 'CI が失敗しました。' ""
}
ci_job() {
	local id=$1 name=$2 conclusion=$3
	local url=https://github.com/demo/project/actions/runs/50/job/$id
	fixture gh-pr-checks | jq -c --arg name "$name" --arg conclusion "$conclusion" --arg url "$url" '
		.statusCheckRollup[0] + {name: $name, workflowName: "CI", status: "COMPLETED", conclusion: ($conclusion | ascii_upcase), detailsUrl: $url}' \
		>"$test_dir/check.new"
	jq --slurpfile check "$test_dir/check.new" '.statusCheckRollup += $check' "$test_dir/checks.json" >"$test_dir/checks.new"
	mv "$test_dir/checks.new" "$test_dir/checks.json"
	jq -n --arg sha "$sha" --arg name "$name" --arg conclusion "$conclusion" --argjson id "$id" '
		{id: $id, run_id: 50, run_attempt: 2, head_sha: $sha, name: $name, workflow_name: "CI",
			status: "completed", conclusion: $conclusion, steps: [
				{number: 1, name: "Setup", status: "completed", conclusion: "success", started_at: "2026-11-10T12:00:00Z", completed_at: "2026-11-10T12:01:00Z"},
				{number: 2, name: "Tests", status: "completed", conclusion: $conclusion, started_at: "2026-11-10T12:01:00Z", completed_at: "2026-11-10T12:02:00Z"}]}' \
		>"$test_dir/job-$id.json"
}
ci_log() {
	local id=$1 name=$2 step=$3 time=$4
	shift 4
	printf '%s\n' "$@" | awk -v job="$name" -v step="$step" -v time="$time" '{ print job "\t" step "\t" time " " $0 }' >"$test_dir/job-$id.log"
}
replace_job() {
	local id=$1 filter=$2
	jq "$filter" "$test_dir/job-$id.json" >"$test_dir/job.new"
	mv "$test_dir/job.new" "$test_dir/job-$id.json"
}

ci_test_case '直す失敗: テスト ./tests/a-test.sh'
ci_job 70 test failure
ci_log 70 test Tests 2026-11-10T12:01:45.6781234Z 'FAIL suite: 1 本が失敗: ./tests/a-test.sh' 'ログだけの文字列'
failure trigger-1 --kind ci
expect_diagnosis trigger-1 'テスト tests/a-test.sh'
grep -Fq 'https://github.com/demo/project/actions/runs/50/job/70' "$test_dir/posted-evidence.txt" || fail '診断にチェックへのリンクがない'
! grep -Fq 'ログだけの文字列' "$test_dir/posted-evidence.txt" || fail 'ログ本文を診断に写した'

ci_test_case
ci_job 70 test failure
ci_log 70 test 'UNKNOWN STEP' 2026-11-10T12:01:45.6781234Z 'FAIL suite: 1 本が失敗: tests/a-test.sh'
failure trigger-1 --kind ci
expect_lines $'直す失敗: テスト tests/a-test.sh\n修正の依頼: 1 回目'
history '直す失敗: テスト tests/a-test.sh'
asked
test_reply '失敗したテスト: ./tests/a-test.sh'
failure reply-1 --kind test
expect_diagnosis reply-1 'テスト tests/a-test.sh'

ci_test_case '直す失敗: テスト tests/a-test.sh'
ci_job 70 test failure
ci_log 70 test 'UNKNOWN STEP' 2026-11-10T12:01:45.6781234Z \
	'==== PASS ./tests/a-test.sh（1 秒）' 'FAIL suite: 1 本が失敗: tests/b-test.sh'
failure trigger-1 --kind ci
reset_a='数え直し: 同じ誤り テスト tests/a-test.sh。理由: 直った（同じテストが通った）'
expect_lines "$reset_a"$'\n直す失敗: テスト tests/b-test.sh\n修正の依頼: 1 回目'
history "$reset_a"
asked
test_reply '失敗したテスト: tests/a-test.sh'
failure reply-1 --kind test
expect_lines $'直す失敗: テスト tests/a-test.sh\n修正の依頼: 1 回目'

ci_test_case '直す失敗: テスト tests/a-test.sh'
ci_job 70 test failure
ci_log 70 test Tests 2026-11-10T12:01:45Z 'FAIL suite: 1 本が失敗: tests/a-test.sh'
ci_job 71 'other test' failure
ci_log 71 'other test' Tests 2026-11-10T12:01:46Z 'FAIL suite: 1 本が失敗: ./tests/a-test.sh'
ci_job 72 'third test' success
ci_log 72 'third test' Tests 2026-11-10T12:01:47Z '通ったテスト: tests/a-test.sh'
failure trigger-1 --kind ci
expect_diagnosis trigger-1 'テスト tests/a-test.sh'
[[ $(grep -c '^診断の依頼: ' <<<"$(posted_body)") == 1 ]] || fail '同じテストの診断が重なっている'
! grep -q '^数え直し:' "$test_dir/out" || fail '同じテストに失敗がある場合に数え直した'

ci_test_case '直す失敗: テスト tests/a-test.sh'
ci_job 70 test success
ci_log 70 test Tests 2026-11-10T12:01:45Z '通ったテスト: ./tests/a-test.sh'
failure trigger-1 --kind ci
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 数え直し\n'"$reset_a" ]] || fail "成功したテストの数え直しが違う: $(<"$test_dir/out")"
expect_nothing_written

ci_test_case '直す失敗: テスト tests/a-test.sh'
ci_job 70 ambiguous failure
ci_log 70 ambiguous 'UNKNOWN STEP' 2026-11-10T12:01:00Z 'FAIL suite: 1 本が失敗: tests/a-test.sh'
ci_job 71 stale failure
ci_log 71 stale Tests 2026-11-10T12:01:45Z 'FAIL suite: 1 本が失敗: tests/a-test.sh'
replace_job 71 '.head_sha = "9999999999999999999999999999999999999999"'
ci_job 72 foreign failure
ci_log 72 'wrong job' Tests 2026-11-10T12:01:45Z 'FAIL suite: 1 本が失敗: tests/a-test.sh'
ci_job 73 malformed failure
ci_log 73 malformed Tests 2026-11-10T12:01:45Z '==== PASS tests/a-test.sh（1 秒）' 'FAIL suite: 2 本が失敗: tests/b-test.sh'
failure trigger-1 --kind ci
expect_lines $'直す失敗: CI の CI / ambiguous\n直す失敗: CI の CI / foreign\n直す失敗: CI の CI / malformed\n直す失敗: CI の CI / stale\n修正の依頼: 1 回目'

ci_test_case '直す失敗: テスト tests/a-test.sh'
ci_job 70 mixed failure
ci_log 70 mixed 'Unit tests' 2026-11-10T12:01:45Z '失敗したテスト: tests/b-test.sh'
replace_job 70 '.steps[0].conclusion = "failure" | .steps[1].name = "Unit tests"'
failure trigger-1 --kind ci
expect_lines $'直す失敗: テスト tests/b-test.sh\n直す失敗: CI の CI / mixed\n修正の依頼: 1 回目'
jq '.headRefOid = "9999999999999999999999999999999999999999"' "$test_dir/checks.json" >"$test_dir/checks-next.json"
failure trigger-1 --kind ci
expect_leader 'CI の明細を読んだあとの PR の head とチェックを照合できない'
echo 'PASS failure: CI と手元のテスト名を照合し、同じテストだけを診断・数え直しの対象にする'

defined_gate() {
	set_unfilled_skill
	jq '.content |= gsub("\\[記入: [^]]+\\]"; "対象外")' "$test_dir/skill.json" >"$test_dir/skill.new"
	mv "$test_dir/skill.new" "$test_dir/skill.json"
	jq --arg head "$sha" '.headRefOid = $head' "$test_dir/branch-state.json" >"$test_dir/branch-state.new"
	mv "$test_dir/branch-state.new" "$test_dir/branch-state.json"
	add verify-impl claude-implementer "確認したコミット: $sha"
}
verification_reply() {
	local id=$1 request=$2
	add "$id" claude-implementer '検証の結果を返しました。' "$request"
	role_run "run-$id" claude-implementer "$request" completed
	jq --arg id "$id" 'map(if .id == $id then .source_task_id = ("run-" + $id) else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}

reset
ok_round
defined_gate
run round-1
expect_gate_stop "確認するコミットの結果がない（${sha}）"
verify_output=$(<"$test_dir/out")
notice=$(
	source "$root/tests/review-wait-test-lib.sh"
	round_ts=$((now - 120))
	round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
	reset_calls
	build_comments result:a:r1:5 result:b:r2:6 >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments result:a:r1:5 result:b:r2:6 decide:a:posted-2:90 >"$test_dir/comments.json"
	printf '%s\n' "$verify_output" >"$test_dir/decide-out"
	echo 6 >"$test_dir/decide-status"
	bash "$script" report test-issue round "$test_dir/result.md" >/dev/null || exit $?
	jq -sr '.[2].body' "$test_dir/posted.jsonl"
)
marker=$(grep '^検証の停止:' <<<"$notice")
read -r _ first commit <<<"$marker"
[[ $commit == "$sha" ]] || fail '知らせに確認するコミットがない'
failure "$first" --kind verify --commit "$commit"
expect_status 0
retry=$(grep '^検証のやり直し:' "$test_dir/out")
[[ $retry == "検証のやり直し: 7 $sha no-result $first" ]] || fail "やり直しの行が違う: $retry"
target=$(grep '^対象の PR:' "$test_dir/out")
[[ $target == "対象の PR: $pr_url" ]] || fail 'やり直しの対象の PR が違う'
grep -qxF "回す先: $(mention claude-implementer)" "$test_dir/out" || fail 'コミットを引き継いだロールを選べない'
expect_nothing_written
add verify-retry orchestrator "$(mention claude-implementer)"$'\n'"$target"$'\n'"$retry" "$first"
failure "$first" --kind verify --commit "$commit"
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail '同じ停止でやり直しを重ねた'
expect_nothing_written
verification_reply retry-return verify-retry
run round-1
expect_status 6
grep -qxF "検証の停止: retry-return $sha" "$test_dir/out" || fail 'やり直しの返しが次の停止のきっかけにない'
expect_nothing_written
failure retry-return --kind verify --commit "$sha"
expect_diagnosis retry-return "検証 $pr_url no-result"
add verify-diagnosis orchestrator "$(posted_body)" retry-return
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
failure retry-return --kind verify --commit "$sha"
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail '同じ停止で診断を重ねた'
expect_nothing_written
add unlinked code-reviewer '検証が止まりました。'
failure unlinked --kind verify --commit "$sha"
expect_status 0
retry=$(grep '^検証のやり直し:' "$test_dir/out")
[[ $retry == "検証のやり直し: 7 $sha no-result unlinked" ]] || fail '依頼への返し以外を再発と数えた'
expect_nothing_written
add verify-retry-after-diagnosis orchestrator "$(mention claude-implementer)"$'\n'"$target"$'\n'"$retry" unlinked
verification_reply retry-after-diagnosis verify-retry-after-diagnosis
failure retry-after-diagnosis --kind verify --commit "$sha"
expect_leader '診断の検証待ちの失敗が再発したため見直し'
expect_nothing_written

reset
ok_round
defined_gate
first=$(jq -r '.[-1].id' "$test_dir/comments.json")
add verify-retry code-reviewer "$(mention claude-implementer)"$'\n'"$target"$'\n'"検証のやり直し: 7 $sha no-result $first" "$first"
verification_reply retry-return verify-retry
failure retry-return --kind verify --commit "$sha"
expect_status 0
grep -qxF "検証のやり直し: 7 $sha no-result retry-return" "$test_dir/out" || fail '別の作者のやり直しを数えた'
expect_nothing_written

reset
ok_round
defined_gate
first=$(jq -r '.[-1].id' "$test_dir/comments.json")
add verify-retry orchestrator "$(mention claude-implementer)"$'\n'"$target"$'\n'"検証のやり直し: 7 $sha no-result $first" "$first"
verification_reply retry-return verify-retry
add handoff-verify claude-implementer 'レビュー前の検証: 失敗 見本'
failure retry-return --kind verify --commit "$sha"
expect_status 0
grep -qxF "検証のやり直し: 7 $sha unreadable-result retry-return" "$test_dir/out" || fail '違う理由が新しい試行にならない'
expect_nothing_written
failure retry-return --kind verify --commit "$old"
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 今の head でレビューの依頼をやり直す\n'"確認するコミット: $sha" ]] || fail '古い SHA の停止を数えた'
expect_nothing_written
echo 'PASS failure: 通知とやり直しの返しから同じ検証の停止を診断し、別の理由・古い head・再実行・別の作者では診断しない'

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
