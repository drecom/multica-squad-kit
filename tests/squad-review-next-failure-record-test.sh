#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-failure-lib.sh"
export MULTICA_AGENT_ID=orchestrator
reset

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
