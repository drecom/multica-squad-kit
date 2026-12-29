#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator l1 $((now - 300)) "$(t_line r1 "$f_at" $((now + 4000)))"
run planner
expect_status 3
grep -qF "$(lp_text "$r_t")" "$test_dir/out"
expect_no_write
echo 'PASS usage-wait pick: 表示が 80% 以上のときの期限は表示のリセットで、実行の期限の行があれば書き足さない'

lp_setup "$reached_error" 85
touch "$test_dir/apply-writes"
run planner
expect_status 3
expect_t_line r1 "$f_at" "$r_t"
run planner
expect_status 3
[[ $(posted_count) == 1 ]] || fail '2 回目の pick で期限の行を書き足した'
unread_usage
USAGE_WAIT_TEST_NOW=$((r_t - 1)) run planner
expect_status 3
grep -qF "$(lp_text "$r_t")" "$test_dir/out"
expect_wake_at "$r_t"
[[ $(posted_count) == 1 ]]
USAGE_WAIT_TEST_NOW=$((r_t + 1)) run planner
expect_status 0
grep -qF '使用率を読めないため' "$test_dir/out"
! grep -qF '上限のエラーの記録' "$test_dir/out"
[[ $(posted_count) == 1 ]]
rm -f "$test_dir"/tasks-*
USAGE_WAIT_TEST_NOW=$((r_t + 1)) run planner
expect_status 0
echo 'PASS usage-wait pick: 期限の行は 1 件だけ書き、表示が読めなくなっても、リセット直前は効き、リセット直後は記録なしと同じになる'

lp_setup "$reached_error" 85
touch "$test_dir/comment-add-fail-test-issue"
run planner
expect_status 3
grep -qF '。上限のエラーの期限を残せなかった' "$test_dir/out"
expect_no_write
lp_setup "$reached_error" 85
touch "$test_dir/metadata-set-fail"
run planner
expect_status 3
grep -qF '。上限のエラーの期限を残せなかった' "$test_dir/out"
lp_roster=dual lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
touch "$test_dir/comments-fail-task-old"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == "principal --claude-model Fable --claude-limit-until $(iso "$r_t")" ]] || fail "dispatch の引数: $(dispatch_calls)"
grep -qF '。上限のエラーの期限を読めなかった。工程: principal' "$test_dir/out"
expect_no_write
lp_roster=dual lp_setup "$reached_error" unreadable
set_marked task-old:DEMO-1
touch "$test_dir/comments-fail-task-old"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == "principal --claude-model Fable --claude-limit-until $(iso "$t_default")" ]] || fail "dispatch の引数: $(dispatch_calls)"
grep -qF '。上限のエラーの期限を読めなかった。工程: principal' "$test_dir/out"
expect_no_write
lp_roster=dual lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
touch "$test_dir/comments-fail-task-old"
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 1000)))"
put_guide claude-principal 1 "$(guide_for $((now - 1000)) page-1)"
put_page claude-principal 2 "$(quiet_task q2 claude-principal $((now - 2000)))"
put_guide claude-principal 2 "$(guide_for $((now - 1000)) page-1)"
run principal 診断
expect_status 0
grep -qF '振り分け: Codex（理由）。Codex 週 10%。上限のエラーの記録を一部読めなかった。上限のエラーの期限を読めなかった。工程: principal' "$test_dir/out" || fail "注記が 2 件とも 。 でつながっていない: $(<"$test_dir/out")"
echo 'PASS usage-wait pick: 期限の行を書けない、読めないときは、注記を添え、読めないときは書かず失敗の 7 日後を使う'

lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "上限に近い枠: Claude Fable 週 85%。$(lp_text "$r_t")")"
expect_wake_at $((now + 5000))
lp_r=$((now + 100000)) lp_setup "$reached_error" 85
run planner
expect_status 4
lp_r=$((now + 100000)) lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "上限に近い枠: Claude Fable 週 85%。$(lp_text $((now + 100000)))")"
lp_r=$((now + 100000)) lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
run planner
expect_status 3
expect_out "$(proceed_wait_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "上限に近い枠: Claude Fable 週 85%。$(lp_text $((now + 100000)))")"
echo 'PASS usage-wait pick: 「待つ」「進める」の答えが効いているときは、期限が 24 時間より先でも終了 3 で、再開は答えの期限と上限のエラーの期限の早い方'

lp_setup "$reached_error" unreadable
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
run planner
expect_status 3
grep -qF '人間の答えで進めるが、頼めるランタイムがないので待つ' "$test_dir/out"
expect_wake_at $((now + 5000))
echo 'PASS usage-wait pick: 「進める」の答えでも、上限のエラーの記録は外れない'

real_now=$now
now=$((1797472800 - 6 * 3600))
export USAGE_WAIT_TEST_NOW=$now
f12=$((now - 3600))
t12=1797472800
short_error="You've hit your Fable limit · resets Dec 17 at 11am (Asia/Tokyo)"
for error in "$full_error" "$short_error"; do
	for display in 79 85 unreadable; do
		fable_planner
		put_page planner 1 "$(make_task r1 planner "$f12" "$error" | jq -c '.failure_reason = "agent_error.provider_quota_limit"')"
		if [[ $display == unreadable ]]; then unread_usage; else set_models "$(fable_row "$display" $((now + 7200)))"; fi
		run planner
		expect_status 3
		grep -qF "$(lp_text "$t12")" "$test_dir/out"
		[[ $(iso "$t12") == 2026-12-17T02:00:00Z ]]
		expect_wake_at "$t12"
		expect_no_write
	done
done
now=$real_now
export USAGE_WAIT_TEST_NOW=$now
echo 'PASS usage-wait pick: error に時刻があれば、表示が 79%・85%・読めないのどれでも、その時刻（2026-12-17 11:00 JST）が期限で、期限の行は書かない'

lp_roster=dual lp_setup "$reached_error" 85
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
echo $((now + 20000)) >"$test_dir/dispatch-resume"
run principal 診断
expect_status 3
grep -qF "。$(lp_text "$r_t")" "$test_dir/out"
expect_wake_at $((now + 20000))
[[ $(dispatch_calls) == "principal --claude-model Fable --claude-limit-until $(iso "$r_t")" ]]
echo 'PASS usage-wait pick: 両ランタイムが上限に近いときの待ちの行に、上限のエラーの記録を添える'

lp_roster=dual lp_setup "$reached_error" 79
: >"$test_dir/tasks-claude-principal-1.fail"
printf 'ロール: codex-principal\n振り分け: Codex（理由）。Codex 週 10%%\n' >"$test_dir/dispatch-out"
run principal 診断
expect_status 0
grep -qxF '振り分け: Codex（理由）。Codex 週 10%。上限のエラーの記録を読めなかった。工程: principal' "$test_dir/out"
echo 'PASS usage-wait pick: 両ランタイムの構成でも、記録の注記を振り分けの行に添える'

topup_pick_line() {
	printf '使用率の答え: 利用枠を足した。答えた時刻: %s。期限: %s。スクワッド: %s。承認した人: member-test。\n' "$(iso "$1")" "$(iso $(($1 + 691200)))" "${2:-squad-test}"
}
topup_pick_case() {
	lp_setup "$reached_error" unreadable
	set_marked task-old:DEMO-1
	add_task_comment comments-task-old.json "$2" "$3" tu1 $((now - 300)) "$1"
	run planner
}
topup_pick_case "$(topup_pick_line $((now - 400)))" agent orchestrator
expect_status 0
expect_no_write
same_as_none planner
lp_roster=dual lp_setup "$reached_error" 85
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator tu1 $((now - 300)) "$(topup_pick_line $((now - 400)))"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]] || fail "dispatch の引数: $(dispatch_calls)"
! grep -qF '上限のエラーの記録' "$test_dir/out"
echo 'PASS usage-wait pick: 失敗の後の「利用枠を足した」の行があれば、上限のエラーの記録は外れ、記録がないときと同じに選ぶ（7-1）'

topup_pick_case "$(topup_pick_line $((f_at - 100)))" agent orchestrator
expect_status 4
grep -qF "$(lp_text "$t_default")" "$test_dir/out"
topup_pick_case "$(topup_pick_line $((now - 400)))" agent other-agent
expect_status 4
topup_pick_case "$(topup_pick_line $((now - 400)))" member orchestrator
expect_status 4
topup_pick_case "$(topup_pick_line $((now - 400)) squad-other)" agent orchestrator
expect_status 4
topup_pick_case "$(topup_pick_line $((now - 200)))" agent orchestrator
expect_status 4
topup_pick_case "$(topup_pick_line $((now - 400)) | sed 's/。$//')" agent orchestrator
expect_status 4
echo 'PASS usage-wait pick: 「利用枠を足した」の行は、失敗より前の答えの時刻、リーダー以外の作者、別のスクワッド、答えのコメントより後の答えた時刻、行の形が違うものでは、記録を外さない'
