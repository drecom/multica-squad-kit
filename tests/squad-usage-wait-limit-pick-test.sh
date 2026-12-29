#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

lp_setup "$reached_error" 85
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso "$r_t") まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude Fable 週 85%。$(lp_text "$r_t")"
expect_wake_at "$r_t"
expect_t_line r1 "$f_at" "$r_t"
lp_roster=dual lp_setup "$reached_error" 85
printf 'ロール: codex-principal\n振り分け: Codex（理由）。Codex 週 10%%\n' >"$test_dir/dispatch-out"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == "principal --claude-model Fable --claude-limit-until $(iso "$r_t")" ]] || fail "dispatch の引数: $(dispatch_calls)"
grep -qx 'ロール: codex-principal' "$test_dir/out"
expect_t_line r1 "$f_at" "$r_t"
run planner
expect_status 3
echo 'PASS usage-wait pick: 時刻のない上限のエラーのあと、Fable の週が 80% 以上なら期限はその週のリセットで、期限の行を 1 件書く。planner は待ち、principal には --claude-limit-until を渡す'

lp_setup "$reached_error" unreadable
run planner
expect_status 4
grep -qF "$(lp_text "$t_default")" "$test_dir/out"
[[ $(wakeup_count) == 0 ]]
expect_no_write
lp_setup "$reached_error" norow
run planner
expect_status 4
grep -qF "$(lp_text "$t_default")" "$test_dir/out"
expect_no_write
lp_roster=dual lp_setup "$reached_error" unreadable
run principal 診断
[[ $(dispatch_calls) == "principal --claude-model Fable --claude-limit-until $(iso "$t_default")" ]] || fail "dispatch の引数: $(dispatch_calls)"
expect_no_write
echo 'PASS usage-wait pick: 時刻がなく、表示を読めない（または Fable の行だけない）ときは、失敗の 7 日後を期限にして、書かない'

lp_f=$((now - 604800 - 3600)) lp_setup "$reached_error" unreadable
run planner
expect_status 0
grep -qF '使用率を読めないため' "$test_dir/out"
same_as_none planner
lp_roster=dual lp_f=$((now - 604800 - 3600)) lp_setup "$reached_error" unreadable
run principal 診断
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
echo 'PASS usage-wait pick: 期限が過ぎた記録は、記録がないときと同じに選び、--claude-limit-until を渡さない'

lp_f=$((now - 604800 - 3600)) lp_setup "$reached_error" 85
run planner
expect_status 3
! grep -qF '上限のエラーの記録' "$test_dir/out"
expect_no_write
same_as_none planner
lp_setup "$reached_error" 79
run planner
expect_status 0
expect_no_write
same_as_none planner
lp_roster=dual lp_setup "$reached_error" 79
run principal 診断
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
expect_no_write
echo 'PASS usage-wait pick: 失敗が週のリセット前で今の週が 85%（7-3）、または今の週が 79%（11-1）なら、記録がないときと同じで、書かない'

lp_setup '' 85
run planner
expect_status 3
! grep -qF '上限のエラーの記録' "$test_dir/out"
expect_no_write
lp_setup '' unreadable
run planner
expect_status 0
lp_roster=dual lp_setup '' unreadable
run principal 診断
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
lp_setup "$reached_error" unreadable
: >"$test_dir/tasks-planner-1.fail"
run planner
expect_status 0
grep -qF '。上限のエラーの記録を読めなかった' "$test_dir/out"
echo 'PASS usage-wait pick: 記録がない、または記録を読めないときは、これまでどおりで終了 3 にならない'

lp_setup "$reached_error" unreadable
run planner
expect_status 4
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator l1 $((now - 300)) "$(t_line r1 "$f_at" $((now + 4000)))"
run planner
expect_status 3
grep -qF "$(lp_text $((now + 4000)))" "$test_dir/out"
expect_wake_at $((now + 4000))
add_task_comment comments-task-old.json agent orchestrator l0 $((now - 900)) "$(t_line r1 "$f_at" $((now + 3000)))"
: >"$test_dir/wakeups.jsonl"
cp "$test_dir/rules.base.json" "$test_dir/rules.json"
run planner
expect_status 3
expect_wake_at $((now + 3000))
tl_case() {
	lp_setup "$reached_error" unreadable
	set_marked task-old:DEMO-1
	add_task_comment comments-task-old.json "$2" "$3" l1 $((now - 300)) "$1"
	run planner
	expect_status 4
	grep -qF "$(lp_text "$t_default")" "$test_dir/out"
}
tl_case "$(t_line r1 "$f_at" $((now + 4000)))" agent other-agent
tl_case "$(t_line r1 "$f_at" $((now + 4000)))" member orchestrator
tl_case "$(t_line r1 "$f_at" $((now + 4000)) | sed 's/squad-test/squad-other/')" agent orchestrator
tl_case "$(t_line r2 "$f_at" $((now + 4000)))" agent orchestrator
tl_case "$(t_line r1 "$f_at" "$f_at")" agent orchestrator
tl_case "$(t_line r1 "$f_at" $((f_at + 8 * 86400 + 1)))" agent orchestrator
tl_case "$(t_line r1 "$f_at" $((now + 4000)) | sed 's/。$//')" agent orchestrator
echo 'PASS usage-wait pick: 期限の行は、リーダーが書き、実行・スクワッドが合い、期限が失敗の後 8 日以内の行だけを使い、同じ実行では一番古い行を使う'
