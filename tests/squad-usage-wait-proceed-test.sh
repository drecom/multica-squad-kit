#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

proceed_dual 0 "$near_out"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run implement 小さい
expect_status 0
expect_out "ロール: codex-implementer
振り分け: Codex（Claude は週の使用率が 80% 以上、Claude は 5 時間の枠が 80% 以上、Codex は週の使用率が 80% 以上。両方のランタイムが上限に近いので、人間の答えで選んだ）。Claude 週 85%・5 時間 90%、Codex 週 82%。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: implement"
[[ $(dispatch_calls) == 'implement 小さい|implement 小さい --allow-near' && $(wakeup_count) == 0 ]]
proceed_dual 0 $'ロール: claude-fixer\n振り分け: Claude（両方のランタイムが上限に近いので、人間の答えで選んだ）。Claude 週 85%・5 時間 90%、Codex 週 82%\n'
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run fix
expect_status 0
grep -qxF "ロール: claude-fixer" "$test_dir/out"
grep -qF "。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: fix" "$test_dir/out"
[[ $(dispatch_calls) == 'fix --prefer Codex|fix --prefer Codex --allow-near' && $(wakeup_count) == 0 ]]
proceed_dual 0 "$near_out"
set_marked test-issue:DEMO-4
add_comment agent orchestrator rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run implement 小さい
expect_status 0
grep -qF "。$(proceed_note_line $((now + 5000)) DEMO-4)。工程: implement" "$test_dir/out"
echo 'PASS usage-wait pick: 両ランタイムが上限に近くても「進める」が効いていれば、--allow-near で呼び直したロールを選び、答えの 1 文を足す。待たず、再開の予約を置かない'

proceed_dual 2 ''
usage 100 $((now + 18000)) 90 $((now + 3600)) 100 $((now + 10800)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 100%・5 時間 90%、Codex 週 100%')"
run implement 小さい
expect_status 3
expect_out "$(proceed_wait_line implement $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$both_near")"
[[ $(dispatch_calls) == 'implement 小さい|implement 小さい --allow-near' && $(wakeup_count) == 1 ]]
expect_wake_at $((now + 5000))
proceed_dual 2 ''
usage 100 $((now + 3000)) 90 $((now + 1000)) 100 $((now + 2000)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 100%・5 時間 90%、Codex 週 100%')"
run implement 小さい
expect_status 3
expect_wake_at $((now + 2000))
proceed_dual 2 ''
usage 100 $((now + 100000)) 90 $((now + 3600)) 100 $((now + 100000)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 100%・5 時間 90%、Codex 週 100%')"
run implement 小さい
expect_status 3
expect_wake_at $((now + 5000))
echo 'PASS usage-wait pick: 「進める」が効いていても、どのランタイムも上限に達していれば「待つ」と同じに待ち、末尾に頼めるランタイムがない文を出し、人間を呼ばない'

proceed_dual 0 "$near_out"
usage 85 $((now + 100000)) 90 $((now + 3600)) 82 $((now + 100000)) true
put_record rec1 $((now - 2000)) "$(answer_line 進める $((now - 5000)) $((now - 100)) "$both_near")"
run implement 小さい
expect_status 4
[[ $(dispatch_calls) == 'implement 小さい' && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 期限を過ぎた「進める」の記録は効かず、--allow-near で呼び直さない'

proceed_dual 0 "$near_out"
jq 'map(if .id == "claude-implementer" then .model = "claude-fable-5-2" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
put_page claude-implementer 1 "$(make_task r1 claude-implementer $((now - 3600)) "You've reached your Fable limit. Switch to another model to continue.")"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
jq --arg at "$(iso $((now + 7200)))" '.claude.models = {Fable: {used_percent: 85, resets_at: $at}}' "$test_dir/usage.json" >"$test_dir/usage.tmp"
mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
fable_args="--claude-model Fable --claude-limit-until $(iso $((now + 7200)))"
[[ $(dispatch_calls) == "implement 小さい $fable_args|implement 小さい $fable_args --allow-near" ]] || fail "dispatch の引数: $(dispatch_calls)"
jq 'map(if .id == "claude-implementer" then .model = "claude-sonnet-5-5" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
echo 'PASS usage-wait pick: 記録があるときの --allow-near の呼び直しにも、--claude-model と --claude-limit-until を同じ値で渡す'

switch_records() {
	proceed_dual 0 "$near_out"
	set_marked task-old:DEMO-1 task-new:DEMO-2
	add_task_comment comments-task-old.json agent orchestrator old1 $((now - 800)) "$(answer_line "$1" $((now - 1000)) $((now + 5000)) "$both_near")"
	add_task_comment comments-task-new.json agent orchestrator new1 $((now - 300)) "$(answer_line "$2" $((now - 500)) $((now + 4000)) "$both_near")"
}
switch_records 待つ 進める
run implement 小さい
expect_status 0
grep -qF "。$(proceed_note_line $((now + 4000)) DEMO-2)。工程: implement" "$test_dir/out"
[[ $(wakeup_count) == 0 ]]
switch_records 進める 待つ
run implement 小さい
expect_status 3
expect_out "$(wait_answer_line implement $((now + 4000)) "$now" $((now + 4000)) DEMO-2 "$both_near")"
[[ $(dispatch_calls) == 'implement 小さい' ]]
echo 'PASS usage-wait pick: 「待つ」と「進める」は、答えた時刻が新しい記録に切り替わる'

reset
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
touch "$test_dir/issue-list-fail"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%。工程: implement'
[[ $(dispatch_calls) == 'implement 小さい' ]]
echo 'PASS usage-wait pick: 使用率が 80% 未満なら、「進める」の記録を読まず、今のとおり選ぶ'

wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
run planner
expect_status 0
expect_out "ロール: planner
振り分け: Claude（片ランタイムの構成）。Claude 週 90%・5 時間 10%。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: planner"
[[ $(wakeup_count) == 0 ]]
jq 'map(if .id == "planner" then .model = "claude-fable-5-2" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
run planner
expect_status 0
expect_out "ロール: planner
振り分け: Claude（片ランタイムの構成）。Claude 週 90%・5 時間 10%。Fable の週の枠の行がなかった。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: planner"
jq 'map(if .id == "planner" then .model = "claude-opus-5-5" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
echo 'PASS usage-wait pick: Fable のロールで Fable の行がないまま「進める」で選ぶとき、注記を進める注記の前に足す'
reset
set_roster planner
usage 90 $((now + 100000)) 100 $((now + 3600)) 10 $((now + 100000)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 90%・5 時間 100%')"
run planner
expect_status 3
expect_out "$(proceed_wait_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 '上限に近い枠: Claude 週 90%・5 時間 100%')"
expect_wake_at $((now + 5000))
reset
set_roster designer
usage 10 $((now + 100000)) 10 $((now + 100000)) 90 $((now + 100000)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Codex 週 90%')"
run designer
expect_status 0
expect_out "ロール: designer
振り分け: Codex（片ランタイムの構成）。Codex 週 90%。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: designer"
usage 10 $((now + 100000)) 10 $((now + 100000)) 82 $((now + 100000)) false
run designer
expect_status 3
expect_out "$(proceed_wait_line designer $((now + 5000)) "$now" $((now + 5000)) DEMO-1 '上限に近い枠: Codex 週 82%・利用不可')"
reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
run implement 小さい
expect_status 0
grep -qF "。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: implement" "$test_dir/out"
reset
set_roster planner
usage 90 $((now + 18000)) 10 $((now + 100000)) 10 $((now + 100000)) true
put_record rec1 $((now - 2000)) "$(answer_line 進める $((now - 5000)) $((now - 100)))"
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。$claude90"
echo 'PASS usage-wait pick: 片ランタイムの構成と planner・designer は、「進める」が効いていて上限に達していなければ選び、達していれば「待つ」と同じに待つ'

proceed_dual 0 "$near_out"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
touch "$test_dir/comments-fail-task-old"
run implement 小さい
expect_status 1
grep -qF '使用率の答えの記録を読めない' "$test_dir/err"
[[ ! -s $test_dir/out && $(wakeup_count) == 0 && $(dispatch_calls) == 'implement 小さい' ]]
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)))"
touch "$test_dir/issue-list-fail"
run planner
expect_status 1
[[ ! -s $test_dir/out && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 答えの記録を読めなければ、「進める」の判断でも終了 1。ロールを選ばず、再開の予約も置かない'

decide_call_comment() {
	add_comment agent orchestrator call1 $((now - 900)) "$(printf '人間の判断が要ります。\n前の回: round-7\n使用率の待ち: implement は %s まで待つと通算 24 時間を超える。待ち始め: %s。%s' "$(iso $((now + 100000)))" "$(iso $((now - 900)))" "$both_near")"
}
proceed_dual 0 "$near_out"
decide_call_comment
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run implement 小さい
expect_status 0
if grep -q '^回: ' "$test_dir/out"; then fail '出力に回の行がある'; fi
[[ $(wakeup_count) == 0 ]]
proceed_dual 0 "$near_out"
decide_call_comment
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)) "$both_near")"
run implement 小さい
expect_status 3
expect_out "$(wait_answer_line implement $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$both_near")"
assert_jq '(.instruction | contains("回:") | not) and (.instruction | contains("squad-review-next decide") | not)' "$test_dir/wakeups.jsonl"
echo 'PASS usage-wait pick: --round なしの pick は、「進める」なら終了 0、「待つ」なら終了 3 で、待ちの再開の予約に回と decide の再実行を書かない'

proceed_dual 0 "$near_out"
jq 'map(if .id == "claude-implementer" then .model = "claude-fable-5-2" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run implement 小さい
expect_status 0
[[ $(dispatch_calls) == 'implement 小さい --claude-model Fable|implement 小さい --claude-model Fable --allow-near' && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: Claude のロールが Fable なら、--allow-near で呼び直すときも --claude-model Fable を渡す'

proceed_dual 0 $'ロール: claude-planner\n振り分け: Claude（両方のランタイムが上限に近いので、人間の答えで選んだ）。Claude 週 85%・5 時間 90%、Codex 週 82%\n'
set_roster claude-planner codex-planner orchestrator
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
run planner
expect_status 0
grep -qxF 'ロール: claude-planner' "$test_dir/out"
grep -qF "。$(proceed_note_line $((now + 5000)) DEMO-1)。工程: planner" "$test_dir/out"
[[ $(dispatch_calls) == 'planner --claude-model Fable|planner --claude-model Fable --allow-near' && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 両方の planner でも「進める」が効いていれば、--allow-near で呼び直したロールを選ぶ'
