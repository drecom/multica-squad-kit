#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%。工程: implement'
[[ $(dispatch_calls) == 'implement 小さい' && ! -s $test_dir/usage-reads && $(wakeup_count) == 0 ]]
run implement 大きい
expect_status 0
[[ $(dispatch_calls) == 'implement 大きい' ]]
run fix
expect_status 0
[[ $(dispatch_calls) == 'fix --prefer Codex' ]]
grep -qxF '振り分け: Claude（理由）。Claude 週 20%。工程: fix' "$test_dir/out"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
grep -qxF '振り分け: Claude（理由）。Claude 週 20%。工程: principal' "$test_dir/out"
echo 'PASS usage-wait: 両ランタイムの構成では squad-dispatch-pick の選んだロールと振り分けを、工程のマークを足して返す'
fix_call() {
	reset
	printf 'ロール: claude-fixer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
	[[ $# -eq 0 ]] || set_runs "$@"
}
fix_call claude-implementer:completed claude-fixer:completed codex-fixer:completed codex-implementer:failed
run fix
expect_status 0
[[ $(dispatch_calls) == 'fix --prefer Claude' ]] || fail "実装した側を渡していない: $(dispatch_calls)"
fix_call codex-implementer:completed codex-fixer:completed claude-fixer:completed
run fix
expect_status 0
[[ $(dispatch_calls) == 'fix --prefer Codex' ]] || fail "実装した側を渡していない: $(dispatch_calls)"
fix_call claude-implementer:completed codex-fixer:completed
run fix
expect_status 0
[[ $(dispatch_calls) == fix ]] || fail "側が決まらないのに渡している: $(dispatch_calls)"
! grep -qF '実装した側を読めなかった' "$test_dir/out"
fix_call claude-implementer:completed
touch "$test_dir/runs-fail"
run fix
expect_status 0
[[ $(dispatch_calls) == fix ]] || fail "読めないのに側を渡している: $(dispatch_calls)"
expect_out $'ロール: claude-fixer\n振り分け: Claude（理由）。Claude 週 20%。実装した側を読めなかった。工程: fix'
fix_call claude-implementer:completed
touch "$test_dir/runs-fail"
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 85 $((now + 18000)) 90 $((now + 3600)) 82 $((now + 10800)) true
run fix
expect_status 3
expect_out "使用率の待ち: fix を $(iso $((now + 10800))) まで待つ。待ち始め: $(iso "$now")。${both_near}。実装した側を読めなかった"
echo 'PASS usage-wait: fix は実装した側を --prefer に渡す。側が決まらなければ渡さず、読めなければ振り分けと待ちの行に書く（4-1）'

designers=(designer codex-designer orchestrator)
for role in designer codex-designer; do
	reset
	set_model designer claude-opus-5-5
	set_roster "${designers[@]}"
	printf 'ロール: %s\n振り分け: 選んだ（理由）。Claude 週 20%%\n' "$role" >"$test_dir/dispatch-out"
	run designer
	expect_status 0
	expect_out "ロール: ${role}"$'\n振り分け: 選んだ（理由）。Claude 週 20%。工程: designer'
	[[ $(dispatch_calls) == designer && ! -s $test_dir/usage-reads && $(wakeup_count) == 0 ]]
done
reset
set_roster "${designers[@]}"
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 85 $((now + 18000)) 90 $((now + 3600)) 82 $((now + 10800)) true
run designer
expect_status 3
expect_out "使用率の待ち: designer を $(iso $((now + 10800))) まで待つ。待ち始め: $(iso "$now")。${both_near}"
assert_jq '.instruction | split("\n") | any(. == "工程: designer")' "$test_dir/wakeups.jsonl"
set_model designer gpt-6.2-sol
echo 'PASS usage-wait: 両方の designer があれば squad-dispatch-pick に designer の種類で選ばせ、両方が上限に近ければ待つ（6-1）'

planners=(claude-planner codex-planner orchestrator)
for role in claude-planner codex-planner; do
	reset
	set_roster "${planners[@]}"
	printf 'ロール: %s\n振り分け: 選んだ（理由）。Claude 週 20%%\n' "$role" >"$test_dir/dispatch-out"
	run planner
	expect_status 0
	expect_out "ロール: ${role}"$'\n振り分け: 選んだ（理由）。Claude 週 20%。工程: planner'
	[[ $(dispatch_calls) == 'planner --claude-model Fable' && ! -s $test_dir/usage-reads && $(wakeup_count) == 0 ]]
done
reset
set_roster "${planners[@]}"
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 85 $((now + 18000)) 90 $((now + 3600)) 82 $((now + 10800)) true
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 10800))) まで待つ。待ち始め: $(iso "$now")。${both_near}"
[[ $(wakeup_count) == 1 ]]
assert_jq '.instruction | split("\n") | any(. == "工程: planner")' "$test_dir/wakeups.jsonl"
reset
set_roster "${planners[@]}"
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 85 $((now + 100000)) 10 $((now + 3600)) 82 $((now + 100000)) true
run planner
expect_status 4
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: 両方の planner があれば squad-dispatch-pick に planner の種類で選ばせ、両方が上限に近ければ待ち、24 時間を超えるなら終了 4'
unreadable_pick() {
	reset
	printf '%s振り分け: Claude（理由）。Claude 週 20%%\n' "$1" >"$test_dir/dispatch-out"
	run implement 小さい
	expect_status 1
	[[ ! -s $test_dir/out ]] || fail "読めない出力で結果を返した: $(<"$test_dir/out")"
}
unreadable_pick ''
plain_err=$(<"$test_dir/err")
unreadable_pick "$(jq -nr '"\u5f79: claude-implementer"')"$'\n'
[[ $(<"$test_dir/err") == "$plain_err" ]] || fail "前の名前の行で結果が変わった: $(<"$test_dir/err")"
echo 'PASS usage-wait: 前の名前の行は、行がない振り分けの出力と同じに読めないとして止まる'
reset
lineage_error="principal にはランタイムを渡さない。場面を渡す（最終レビュー、設計の見直し、'設計と PR の見直し'、診断。空白を含む場面名は引用符で囲む）"
for arg in Claude Codex; do
	run principal "$arg"
	expect_status 1
	[[ $(<"$test_dir/err") == "$lineage_error" && -z $(dispatch_calls) && ! -s $test_dir/out ]] || fail "ランタイムの引数を断っていない（${arg}）: $(<"$test_dir/err")"
done
run principal
expect_status 1
[[ $(<"$test_dir/err") == 使い方:* && -z $(dispatch_calls) ]]
echo 'PASS usage-wait: principal にランタイムを渡すと、場面を渡すよう添えて終了 1。場面がなくても終了 1'

scene_call() {
	reset
	printf 'ロール: claude-principal\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
	[[ $# -eq 0 ]] || set_runs "$@"
}
scene_call claude-implementer:completed claude-fixer:completed codex-fixer:completed claude-implementer:failed codex-implementer:failed
run principal 最終レビュー
expect_status 0
[[ $(dispatch_calls) == 'principal Claude --claude-model Fable' ]]
scene_call claude-implementer:completed
set_roster claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal orchestrator
jq '.[0] as $run | [range(500) | $run + {id: ("run-" + (tostring)), trigger_comment_id: ("result-" + (tostring)),
	delivered_comment_ids: [range(14) | ("delivered-comment-" + (tostring))]}]' \
	"$test_dir/runs.json" >"$test_dir/large-runs.json"
mv "$test_dir/large-runs.json" "$test_dir/runs.json"
[[ $(wc -c <"$test_dir/runs.json") -gt 131072 ]]
run principal 最終レビュー
expect_status 0
[[ $(dispatch_calls) == 'principal Claude --claude-model Fable' ]]
assert_no_rejected_calls
set_runs
run principal 最終レビュー
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
scene_call codex-implementer:completed codex-fixer:completed claude-fixer:completed
run principal 最終レビュー
[[ $(dispatch_calls) == 'principal Codex --claude-model Fable' ]]
scene_call claude-implementer:completed codex-fixer:completed
run principal 最終レビュー
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
scene_call
run principal 最終レビュー
[[ $(dispatch_calls) == 'principal Codex --claude-model Fable' ]]
scene_call
cp "$test_dir/agents.json" "$test_dir/agents.keep"
jq 'map(if .id == "designer" then .model = "claude-opus-5-5" else . end)' "$test_dir/agents.keep" >"$test_dir/agents.json"
run principal 最終レビュー
[[ $(dispatch_calls) == 'principal Claude --claude-model Fable' ]]
mv "$test_dir/agents.keep" "$test_dir/agents.json"
scene_call claude-implementer:completed
touch "$test_dir/runs-fail"
run principal 最終レビュー
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
for scene in 設計の見直し '設計と PR の見直し' 診断; do
	scene_call claude-implementer:completed claude-fixer:completed
	run principal "$scene"
	expect_status 0
	[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
done
scene_call
run principal 見直し
expect_status 1
echo 'PASS usage-wait: principal の場面が最終レビューのときだけ、実装したランタイムを実行の数から決めて、違うランタイムを優先する'

reset
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
cp "$test_dir/issue.json" "$test_dir/issue.saved.json"
cp "$test_dir/issue-member.json" "$test_dir/issue.json"
status=0
(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash monitor/squad-usage-wait pick test-issue implement 小さい) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%。工程: implement'
[[ $(dispatch_calls) == 'implement 小さい' ]]
status=0
(cd "$test_dir" && MULTICA_AGENT_ID=someone-else bash monitor/squad-usage-wait pick test-issue implement 小さい) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
grep -qF 'タスクの担当がスクワッドではない' "$test_dir/err"
status=0
(cd "$test_dir" && env -u MULTICA_AGENT_ID bash monitor/squad-usage-wait pick test-issue implement 小さい) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
grep -qF 'タスクの担当がスクワッドではない' "$test_dir/err"
cp "$test_dir/issue.saved.json" "$test_dir/issue.json"
reset
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
run implement 小さい
expect_status 0
echo 'PASS usage-wait: 担当がメンバーのタスクでも、呼び出したリーダーのスクワッドのロールの一覧で選び、リーダーを決められなければ担当のスクワッドへ戻る'

echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 85 $((now + 18000)) 90 $((now + 3600)) 82 $((now + 10800)) true
run implement 小さい
expect_status 3
resume=$((now + 10800))
expect_out "使用率の待ち: implement を $(iso "$resume") まで待つ。待ち始め: $(iso "$now")。${both_near}"
[[ $(wakeup_count) == 1 ]]
assert_jq --arg at "$(iso "$resume")" --arg mark "$mark" '
	.args[0:4] == ["issue", "wakeup", "create", "test-issue"] and
	(.args | index("--kind") as $k | .[$k + 1]) == "at" and
	(.args | index("--at") as $k | .[$k + 1]) == $at and
	(.args | index("--agent-id") as $k | .[$k + 1]) == "orchestrator" and
	(.instruction | startswith($mark + "\n")) and (.instruction | split("\n") | any(. == "工程: implement"))
	and (.instruction | contains("回:") | not)' "$test_dir/wakeups.jsonl"
echo 'PASS usage-wait: 両ランタイムが上限に近いときだけ待ち、ランタイムごとの再開の時刻の早い方を使う。再開の予約はリーダーへ、工程つきの指示で置く'

reset
set_roster claude-implementer
usage 85 $((now + 3600)) 90 $((now + 7200)) 10 $((now + 100000)) true
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 85%・5 時間 90%"
[[ -z $(dispatch_calls) ]]
reset
set_roster claude-implementer
usage 85 $((now + 9000)) 90 $((now + 7200)) 10 $((now + 100000)) true
run implement 小さい
expect_out "使用率の待ち: implement を $(iso $((now + 9000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 85%・5 時間 90%"
echo 'PASS usage-wait: 複数の枠が上限に近ければ、遅い方のリセット時刻まで待つ'

reset
set_roster claude-implementer
usage 20 $((now + 100000)) 90 $((now + 5400)) 10 $((now + 100000)) true
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 5400))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 5 時間 90%"
[[ -z $(dispatch_calls) ]]
echo 'PASS usage-wait: 5 時間の枠だけが上限に近ければ、その枠のリセット時刻まで待つ'

reset
set_roster codex-implementer
usage 10 $((now + 100000)) 10 $((now + 10000)) 50 $((now + 36000)) false
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 3600))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Codex は利用不可（週 50%）"
reset
set_roster codex-implementer
usage 10 $((now + 100000)) 10 $((now + 10000)) 50 $((now + 1200)) false
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 1200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Codex は利用不可（週 50%）"
reset
set_roster codex-implementer
usage 10 $((now + 100000)) 10 $((now + 10000)) 90 $((now + 36000)) false
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 36000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Codex 週 90%・利用不可"
echo 'PASS usage-wait: Codex が利用不可で週が 80% 未満なら 60 分後と週のリセットの早い方、週が 80% 以上なら週のリセットまで待つ'

pick_wait() {
	reset
	echo 2 >"$test_dir/dispatch-status"
	: >"$test_dir/dispatch-out"
}
expect_pick_wait() {
	expect_status 3
	expect_out "使用率の待ち: $1 を $(iso "$2") まで待つ。待ち始め: $(iso "$now")。両ランタイムが上限に近い: $pick_none"
	[[ -z $(<"$test_dir/usage-reads") && $(wakeup_count) == 1 ]]
	expect_wake_at "$2"
}
pick_wait
echo $((now + 5000)) >"$test_dir/dispatch-resume"
echo 1 >"$test_dir/usage-status"
: >"$test_dir/usage.json"
run fix
expect_pick_wait fix $((now + 5000))
pick_wait
usage 85 $((now + 9000)) 10 $((now + 100000)) 10 $((now + 100000)) true
echo $((now + 7000)) >"$test_dir/dispatch-resume"
run implement 小さい
expect_pick_wait implement $((now + 7000))
pick_wait
echo $((now + 7000)) >"$test_dir/dispatch-resume"
jq '.claude = {error: "claude が見つからない"}' "$test_dir/usage.base.json" >"$test_dir/usage.json"
run implement 小さい
expect_pick_wait implement $((now + 7000))
pick_wait
echo $((now - 100)) >"$test_dir/dispatch-resume"
run implement 小さい
expect_pick_wait implement $((now + 3600))
echo 'PASS usage-wait: pick が終了 2 のときは、読み直さず、squad-dispatch-pick の 再開: の行の時刻で待つ。待ちが読んだ使用率が Claude を読めない・Codex が近くないときも同じ時刻で、60 分後にしない。時刻が過ぎていれば 60 分後'

pick_wait
rm -f "$test_dir/dispatch-resume"
run implement 小さい
expect_status 1
[[ $(wakeup_count) == 0 && -z $(<"$test_dir/usage-reads") ]]
grep -qF 'squad-dispatch-pick の出力を読めなかった' "$test_dir/err"
for bad in '' abc 12x '-5' '1.5'; do
	pick_wait
	printf '%s\n' "$bad" >"$test_dir/dispatch-resume"
	run implement 小さい
	expect_status 1
	[[ $(wakeup_count) == 0 ]]
	grep -qF 'squad-dispatch-pick の出力を読めなかった' "$test_dir/err"
done
echo 'PASS usage-wait: pick が終了 2 で 再開: の行がない、または数でないときは、待たずに終了 1'

reset
set_roster claude-implementer
usage 85 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
jq '.claude.session = null' "$test_dir/usage.json" >"$test_dir/usage.tmp" && mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 85%"
reset
set_roster claude-implementer
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
jq '.claude.session = null' "$test_dir/usage.json" >"$test_dir/usage.tmp" && mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%。工程: implement'
echo 'PASS usage-wait: Claude の session が null なら週の枠だけで判定し、要約に 5 時間を出さない'

reset
set_roster claude-implementer
usage 20 $((now + 100000)) 95 $((now - 20)) 10 $((now + 100000)) true
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 0%。工程: implement'
[[ $(wakeup_count) == 0 ]]
reset
set_roster claude-implementer
usage 95 $((now - 20)) 10 $((now + 100000)) 10 $((now + 100000)) true
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 0%・5 時間 10%。工程: implement'
reset
set_roster claude-implementer
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
jq '.claude.week.used_percent = 0 | .claude.week.resets_at = null' "$test_dir/usage.json" >"$test_dir/usage.tmp" && mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 0%・5 時間 10%。工程: implement'
echo 'PASS usage-wait: Claude のリセット時刻が now 以前の枠は使用率 0 とみなし、待たない'

reset
set_roster claude-implementer
usage 20 $((now + 100000)) 90 $((now + 100000)) 10 $((now + 100000)) true
jq '.claude.session.resets_at = null' "$test_dir/usage.json" >"$test_dir/usage.tmp" && mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（使用率を読めないため、片ランタイムの構成のそのランタイムに固定した。Claude: 使用率・リセット時刻を読めなかった）。工程: implement'
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: Claude の 80% 以上の枠にリセット時刻がなければ、60 分後に待たず、読めなかったものとして扱う'

reset
echo 1 >"$test_dir/dispatch-status"
run implement 小さい
expect_status 1
[[ $(wakeup_count) == 0 ]]
grep -qF 'squad-dispatch-pick が失敗した（終了 1）' "$test_dir/err"
echo 'PASS usage-wait: squad-dispatch-pick が失敗したら、待たずに終了 1'

reset
set_roster claude-implementer
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: implement'
[[ -z $(dispatch_calls) && $(wakeup_count) == 0 ]]
reset
set_roster codex-fixer
run fix
expect_status 0
expect_out $'ロール: codex-fixer\n振り分け: Codex（片ランタイムの構成）。Codex 週 10%。工程: fix'
usage 90 $((now + 3600)) 90 $((now + 3600)) 10 $((now + 100000)) true
run fix
expect_status 0
reset
set_roster claude-principal
usage 10 $((now + 100000)) 10 $((now + 10000)) 95 $((now + 3600)) false
run principal 最終レビュー
expect_status 0
expect_out $'ロール: claude-principal\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。Fable の週の枠の行がなかった。工程: principal'
[[ -z $(dispatch_calls) ]]
echo 'PASS usage-wait: 片ランタイムの構成では、そのランタイムの使用率だけを見て、上限に近くなければそのロールを選ぶ'

reset
set_roster codex-principal
usage 10 $((now + 100000)) 10 $((now + 10000)) 90 $((now + 7200)) true
run principal 診断
expect_status 3
expect_out "使用率の待ち: principal を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Codex 週 90%"
[[ $(wakeup_count) == 1 && -z $(dispatch_calls) ]]
assert_jq '.instruction | split("\n") | any(. == "場面: 診断")' "$test_dir/wakeups.jsonl"
run principal '設計と PR の見直し'
expect_status 3
assert_jq '.instruction | split("\n") | any(. == "場面: 設計と PR の見直し")' "$test_dir/wakeups.jsonl"
echo 'PASS usage-wait: 片ランタイムの構成で上限に近ければ待つ'

reset
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
run designer
expect_status 0
expect_out $'ロール: designer\n振り分け: Codex（片ランタイムの構成）。Codex 週 10%。工程: designer'
reset
usage 10 $((now + 100000)) 10 $((now + 100000)) 90 $((now + 5400)) true
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: planner'
run designer
expect_status 3
expect_out "使用率の待ち: designer を $(iso $((now + 5400))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Codex 週 90%"
[[ -z $(dispatch_calls) ]]
echo 'PASS usage-wait: planner と designer は、ロールの一覧のロールのモデルのランタイムが上限に近いときだけ待つ。dispatch-pick は使わない'

for role in claude-planner codex-planner; do
	reset
	set_roster "$role" orchestrator
	run planner
	expect_status 0
	grep -qxF "ロール: ${role}" "$test_dir/out"
	grep -qF '（片ランタイムの構成）' "$test_dir/out"
	grep -qF '。工程: planner' "$test_dir/out"
	[[ -z $(dispatch_calls) && $(wakeup_count) == 0 ]]
	usage 90 $((now + 7200)) 10 $((now + 100000)) 90 $((now + 7200)) true
	run planner
	expect_status 3
	grep -qF "使用率の待ち: planner を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。" "$test_dir/out"
	[[ -z $(dispatch_calls) && $(wakeup_count) == 1 ]]
done
echo 'PASS usage-wait: 片方の planner だけなら、そのランタイムの使用率だけを見る今の経路で、ロールの名前だけが claude-planner か codex-planner になる'

answer_setup free
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: planner'
[[ -z $(dispatch_calls) && $(wakeup_count) == 0 ]]
answer_setup near
run_answer planner 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)))"
echo 'PASS usage-wait: planner だけの一覧では、pick と answer が今の経路のまま planner を扱う'

reset
set_roster claude-implementer
echo 1 >"$test_dir/usage-status"
echo 'not json' >"$test_dir/usage.json"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（使用率を読めないため、片ランタイムの構成のそのランタイムに固定した。使用率の出力を JSON として読めなかった）。工程: implement'
[[ $(wakeup_count) == 0 ]]
reset
set_roster codex-implementer
jq -n --arg read "$(iso "$now")" '{read_at: $read, claude: {error: "no claude"}, codex: {error: "no codex"}}' >"$test_dir/usage.json"
run implement 小さい
expect_status 0
grep -qF '振り分け: Codex（使用率を読めないため、片ランタイムの構成のそのランタイムに固定した。Codex: no codex）。工程: implement' "$test_dir/out"
set_roster claude-implementer
usage 10 $((now + 100000)) 10 $((now + 10000)) 10 $((now + 100000)) true
jq --arg read "$(iso "$now")" '.claude = {error: "no claude"}' "$test_dir/usage.json" >"$test_dir/usage.tmp"
mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
grep -qF 'Claude: no claude' "$test_dir/out"
reset
set_roster claude-implementer
usage 95 $((now + 7200)) 95 $((now + 7200)) 10 $((now + 100000)) true
jq --arg read "$(iso $((now - 2000)))" '.read_at = $read' "$test_dir/usage.json" >"$test_dir/usage.tmp"
mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run implement 小さい
expect_status 0
grep -qF '使用率が 30 分より古い' "$test_dir/out"
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: 使用率を読めないとき、片ランタイムの構成はそのランタイムに固定して理由を書き、待たない'

reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
add_rule other-process true "$mark"$'\n工程: fix\n再開の時刻: 2026-01-01T00:00:00Z'
add_rule disabled false "$mark"$'\n工程: implement\n再開の時刻: 2026-01-01T00:00:00Z'
add_rule same-process true "$mark"$'\n工程: implement\n再開の時刻: 2026-01-02T03:04:05Z'
run implement 小さい
expect_status 3
expect_out "使用率の待ち: implement を 2026-01-02T03:04:05Z まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
[[ $(wakeup_count) == 0 ]]
reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
add_rule other-process true "$mark"$'\n工程: fix\n再開の時刻: 2026-01-01T00:00:00Z'
add_rule disabled false "$mark"$'\n工程: implement\n再開の時刻: 2026-01-01T00:00:00Z'
run implement 小さい
expect_status 3
[[ $(wakeup_count) == 1 ]]
run implement 小さい
[[ $(wakeup_count) == 1 ]]
echo 'PASS usage-wait: 同じ工程の有効な再開の予約があれば置き直さず、その時刻を使う。ほかの工程や無効な再開の予約は数えない'

reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
add_comment agent orchestrator round-7 $((now - 600)) '観点: qa（テスト）'
cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
status=0
(cd "$test_dir" && bash monitor/squad-usage-wait pick test-issue implement 小さい --round round-7) >"$test_dir/out" 2>"$test_dir/err" || status=$?
assert_jq '.instruction | split("\n") | any(. == "回: round-7") and any(contains("squad-review-next decide test-issue round-7"))' "$test_dir/wakeups.jsonl"
reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
add_comment agent someone-else round-7 $((now - 600)) '観点: qa（テスト）'
status=0
(cd "$test_dir" && bash monitor/squad-usage-wait pick test-issue implement 小さい --round round-7) >"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ $status == 1 ]] || fail "回のスクワッドを決められないのに失敗しない: $status"
[[ $(wakeup_count) == 0 ]] || fail "再開の予約を置いてはいけない"
echo 'PASS usage-wait: --round で呼ぶと、再開の予約の指示に回のコメントと decide の再実行を書く'

instructions=()
for strip in no yes; do
	reset
	set_roster claude-implementer
	usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
	add_comment agent orchestrator round-7 $((now - 600)) '観点: qa（テスト）'
	if [[ $strip == yes ]]; then
		jq 'map(del(.source_task_id))' "$test_dir/comments.json" >"$test_dir/comments.tmp" && mv "$test_dir/comments.tmp" "$test_dir/comments.json"
		jq -e 'all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null || fail '欄を消せていません'
	else
		jq -e 'all(.[]; has("source_task_id"))' "$test_dir/comments.json" >/dev/null || fail '見本に欄がありません'
	fi
	cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
	status=0
	(cd "$test_dir" && bash monitor/squad-usage-wait pick test-issue implement 小さい --round round-7) >"$test_dir/out" 2>"$test_dir/err" || status=$?
	expect_status 3
	[[ $(wakeup_count) == 1 ]] || fail "再開の予約が 1 件でない（欄を消した: $strip）"
	instructions+=("$(jq -r '.instruction' "$test_dir/wakeups.jsonl")")
done
[[ ${instructions[0]} == "${instructions[1]}" ]] || fail "欄のないコメントで再開の予約の指示が変わった: ${instructions[1]}"
echo 'PASS usage-wait: source_task_id のないエージェントのコメントでも、pick は欄のあるときと同じ再開の予約を置く'

fable_planner
set_models "$(fable_row 85 $((now + 7200)))"
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude Fable 週 85%"
[[ $(wakeup_count) == 1 && -z $(dispatch_calls) ]]
expect_wake_at $((now + 7200))
fable_planner
usage 90 $((now + 3600)) 10 $((now + 100000)) 10 $((now + 100000)) true
set_models "$(fable_row 85 $((now + 9000)))"
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 9000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%・Fable 週 85%"
fable_planner
set_models "$(fable_row 85 $((now + 100000)))"
run planner
expect_status 4
grep -qF '上限に近い枠: Claude Fable 週 85%' "$test_dir/out"
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: Fable のロールは、Fable の週が 80% 以上なら待ち、そのリセット時刻を使う。24 時間を超えるなら終了 4'

fable_planner
set_models "$(fable_row 79 $((now + 7200)))"
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 10%・Fable 週 79%。工程: planner'
[[ $(wakeup_count) == 0 ]]
fable_planner
set_models "$(fable_row 85 $((now - 20)))"
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 10%・Fable 週 0%。工程: planner'
echo 'PASS usage-wait: Fable の週が 80% 未満、またはリセット済みなら待たずに選び、要約に Fable の週を出す'

fable_planner
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 10%。Fable の週の枠の行がなかった。工程: planner'
fable_planner
set_models '{"Opus": {"used_percent": 10, "resets_at": "2026-12-20T00:00:00Z"}}'
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 10%。Fable の週の枠の行がなかった。工程: planner'
fable_planner
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
echo 'PASS usage-wait: Fable の行がなければ全モデルの週と 5 時間だけで決め、選ぶときの振り分けの行に注記を足す'

reset
set_model planner claude-opus-5-5
set_roster planner
set_models "$(fable_row 95 $((now + 7200)))"
run planner
expect_status 0
expect_out $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: planner'
reset
set_model designer claude-sonnet-5-5
set_roster designer
set_models "$(fable_row 95 $((now + 7200)))"
run designer
expect_status 0
expect_out $'ロール: designer\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: designer'
reset
set_model designer gpt-6.2-sol
set_roster designer
usage 10 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
set_models "$(fable_row 95 $((now + 7200)))"
run designer
expect_status 0
expect_out $'ロール: designer\n振り分け: Codex（片ランタイムの構成）。Codex 週 10%。工程: designer'
echo 'PASS usage-wait: Opus・Sonnet・Codex のロールは、Fable の行があっても、行がなくても、今のとおり決め、注記も足さない'

reset
set_roster claude-principal
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
set_models "$(fable_row 85 $((now + 7200)))"
run principal 診断
expect_status 3
expect_out "使用率の待ち: principal を $(iso $((now + 7200))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude Fable 週 85%"
reset
set_roster claude-principal
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
set_models "$(fable_row 79 $((now + 7200)))"
run principal 診断
expect_status 0
expect_out $'ロール: claude-principal\n振り分け: Claude（片ランタイムの構成）。Claude 週 20%・5 時間 10%・Fable 週 79%。工程: principal'
reset
set_roster claude-principal
run principal 診断
expect_status 0
expect_out $'ロール: claude-principal\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。Fable の週の枠の行がなかった。工程: principal'
reset
set_roster claude-implementer
set_models "$(fable_row 95 $((now + 7200)))"
run implement 小さい
expect_status 0
expect_out $'ロール: claude-implementer\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%・5 時間 10%。工程: implement'
echo 'PASS usage-wait: 片ランタイムの構成でも、ロールのモデルが Fable なら Fable の週を見て、行がなければ注記を足す。Sonnet のロールは見ない'

reset
set_model claude-implementer claude-fable-5-2
set_roster claude-implementer codex-implementer orchestrator
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
run implement 小さい
expect_status 0
[[ $(dispatch_calls) == 'implement 小さい --claude-model Fable' ]]
reset
set_model claude-fixer claude-fable-5-2
set_roster claude-fixer codex-fixer orchestrator
printf 'ロール: claude-fixer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
run fix
expect_status 0
[[ $(dispatch_calls) == 'fix --claude-model Fable' ]]
reset
set_model claude-implementer claude-opus-5-5
set_roster claude-implementer codex-implementer orchestrator
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
run implement 大きい
expect_status 0
[[ $(dispatch_calls) == 'implement 大きい' ]]
reset
set_model claude-implementer claude-fable-5-2
set_roster claude-implementer codex-implementer orchestrator
echo 2 >"$test_dir/dispatch-status"
: >"$test_dir/dispatch-out"
usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
echo $((now + 20000)) >"$test_dir/dispatch-resume"
run implement 小さい
expect_status 3
[[ $(dispatch_calls) == 'implement 小さい --claude-model Fable' ]]
expect_wake_at $((now + 20000))
echo 'PASS usage-wait: 両ランタイムの構成で、Claude のロールのモデルが Fable なら --claude-model Fable を渡し、待つ再開の時刻は squad-dispatch-pick の値を使う。Fable でなければ渡さない'

limit_roles='[{"id":"claude-principal","model":"claude-fable-5-2"},{"id":"orchestrator","model":"claude-fable-5-2"},{"id":"planner","model":"claude-opus-5-5"}]'
limit_run() {
	(cd "$test_dir" && bash -c 'source monitor/squad-usage-wait; limit_records "$@"' _ "$limit_roles" squad-test claude-fable-5-2 Fable "$now") >"$test_dir/limit.json" 2>"$test_dir/limit.err" \
		|| fail "limit_records が失敗した: $(<"$test_dir/limit.err")"
}
expect_limit() {
	[[ $(jq -c .records "$test_dir/limit.json") == "$1" && $(jq -c .notes "$test_dir/limit.json") == "$2" ]] \
		|| { printf '期待: %s / %s\n実際: %s\n' "$1" "$2" "$(<"$test_dir/limit.json")" >&2; exit 1; }
}
limit_pages() { count_lines_of "$test_dir/tasks-calls-$1"; }
count_lines_of() { [[ -f $1 ]] && wc -l <"$1" | tr -d ' ' || echo 0; }
hit_error="You've hit your Fable limit · resets 3pm (UTC). Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=fable_limit, to continue."
record_json() { printf '[{"agent":"claude-principal","run":"%s","f":%s,"reset":%s}]' "$1" "${3:-$f_at}" "${2:-null}"; }
reset_3pm=$((now + 54000))

reset
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r1)" '[]'
[[ $(limit_pages claude-principal) == 1 && $(limit_pages orchestrator) == 1 && $(limit_pages planner) == 0 ]]
reset
put_page orchestrator 1 "$(make_task r2 orchestrator "$f_at" "$hit_error")"
limit_run
expect_limit "[{\"agent\":\"orchestrator\",\"run\":\"r2\",\"f\":$f_at,\"reset\":$reset_3pm}]" '[]'
reset
put_page claude-principal 1 "$(make_task r3 claude-principal "$f_at" "  ${hit_error%%. Switch*}  ")"
limit_run
expect_limit "$(record_json r3 "$reset_3pm")" '[]'
reset
put_page claude-principal 1 "$(make_task r4 claude-principal "$f_at" "${reached_error/Fable/FABLE}")"
limit_run
expect_limit "$(record_json r4)" '[]'
echo 'PASS usage-wait: 上限のエラーの記録を、同じモデルのロールごとに読み、2 つの形の error から記録を見つける（再開の時刻は読めたものを使う）'

reset
limit_run
expect_limit '[]' '[]'
[[ $(limit_pages claude-principal) == 1 && $(<"$test_dir/tasks-calls-claude-principal") == '' ]]
echo 'PASS usage-wait: 記録がなければ、案内のない 1 ページだけ読んで、記録も注記もない'

page_guide() {
	local agent=$1 page=$2
	put_guide "$agent" "$page" "$(guide_for "$((now - 1000 * page))" "page-$page")"
}
reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 1000)))"
page_guide claude-principal 1
put_page claude-principal 2 "$(make_task r5 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r5)" '[]'
[[ $(limit_pages claude-principal) == 2 ]]
[[ $(sed -n 2p "$test_dir/tasks-calls-claude-principal") == "$(guide_for $((now - 1000)) page-1)" ]] || fail "案内の値をそのまま --before に渡していない: $(<"$test_dir/tasks-calls-claude-principal")"
reset
for page in 1 2 3 4 5 6 7 8 9 10; do
	put_page claude-principal "$page" "$(quiet_task "q$page" claude-principal $((now - 1000 * page)))"
	page_guide claude-principal "$page"
done
put_page claude-principal 11 "$(make_task r6 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r6)" '[]'
[[ $(limit_pages claude-principal) == 11 ]]
echo 'PASS usage-wait: 記録が 2 ページ目にあっても 11 ページ目にあっても、ページの数の上限なしに案内をたどって見つけ、注記はない'

reset
put_page claude-principal 1 "$(make_task r7 claude-principal "$f_at" "$reached_error")"
put_guide claude-principal 1 "$(guide_for $((now - 1000)) page-1)"
put_page claude-principal 2 "$(quiet_task q2 claude-principal $((now - 2000)))"
put_guide claude-principal 2 "$(guide_for $((now - 1000)) page-1)"
limit_run
expect_limit "$(record_json r7)" '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 2 ]]
reset
put_page claude-principal 1 "$(make_task r8 claude-principal "$f_at" "$reached_error")"
put_guide claude-principal 1 "$(guide_for $((now - 1000)) page-1)"
put_page claude-principal 2 "$(quiet_task q2 claude-principal $((now - 2000)))"
put_guide claude-principal 2 "$(guide_for $((now - 500)) page-2)"
limit_run
expect_limit "$(record_json r8)" '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 2 ]]
reset
for page in 1 2; do
	put_page claude-principal "$page" "$(quiet_task "q$page" claude-principal $((now - 1000 * page)))"
	page_guide claude-principal "$page"
done
: >"$test_dir/tasks-claude-principal-3.fail"
put_page claude-principal 4 "$(make_task r9 claude-principal "$f_at" "$reached_error")"
put_page orchestrator 1 "$(make_task r10 orchestrator "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"orchestrator","run":"r10","f":'"$f_at"',"reset":null}]' '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 3 ]]
echo 'PASS usage-wait: 案内が進まない、または途中のページが読めないときは、そこで止め、読めた分で決めて「一部読めなかった」を添える'

reset
: >"$test_dir/tasks-claude-principal-1.fail"
limit_run
expect_limit '[]' '["上限のエラーの記録を読めなかった"]'
[[ $(limit_pages claude-principal) == 1 ]]
echo 'PASS usage-wait: 1 ページ目が読めなければ記録なしとして「読めなかった」を添える'

reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 10 * 86400)))"
put_guide claude-principal 1 "$(guide_for $((now - 10 * 86400)) page-1)"
put_page claude-principal 2 "$(make_task r12 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit '[]' '[]'
[[ $(limit_pages claude-principal) == 1 ]]
reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 8 * 86400 - 3600)))"
put_guide claude-principal 1 "$(guide_for $((now - 8 * 86400 - 3600)) page-1)"
put_page claude-principal 2 "$(make_task r13 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r13)" '[]'
[[ $(limit_pages claude-principal) == 2 ]]
echo 'PASS usage-wait: 9 日より古いページに着いたら、案内が続いていても読み終えとして止める'

source_case() {
	reset
	put_page claude-principal 1 "$(make_task r1 claude-principal "${3:-$f_at}" "${4:-$reached_error}" | jq -c "$2")"
	[[ -z ${5-} ]] || : >"$test_dir/$5"
	limit_run
	expect_limit "$6" "$7"
}
no_record='[]'
no_notes='[]'
source_note='["上限のエラーの出所を確認できなかった"]'
source_case '他のスクワッド' '.squad_id = "squad-other"' '' '' '' "$no_record" "$no_notes"
source_case 'スクワッドが null' '.squad_id = null' '' '' '' "$no_record" "$no_notes"
source_case 'スクワッドがない' 'del(.squad_id)' '' '' '' "$no_record" "$no_notes"
source_case 'Codex のランタイム' '.runtime_id = "rt-codex"' '' '' '' "$no_record" "$no_notes"
source_case '失敗でない実行' '.status = "completed"' '' '' '' "$no_record" "$no_notes"
echo 'PASS usage-wait: 他のスクワッド、スクワッドが null かない実行、Claude でないランタイム、失敗でない実行は、注記なしで記録に数えない'

source_case 'ランタイムの一覧が読めない' '.' '' '' runtimes-fail "$no_record" "$source_note"
source_case '一覧にないランタイム' '.runtime_id = "rt-missing"' '' '' '' "$no_record" "$source_note"
source_case '理由が agent_error でない' '.failure_reason = "timeout"' '' '' '' "$no_record" "$source_note"
source_case '理由が null' '.failure_reason = null' '' '' '' "$no_record" "$source_note"
source_case '理由がない' 'del(.failure_reason)' '' '' '' "$no_record" "$source_note"
source_case 'usage が空' '.usage = []' '' '' '' "$no_record" "$source_note"
source_case 'usage が null' '.usage = null' '' '' '' "$no_record" "$source_note"
source_case 'usage にロールのモデルがない' '.usage[0].model = "claude-haiku-5-5"' '' '' '' "$no_record" "$source_note"
source_case 'usage のプロバイダが違う' '.usage[0].provider = "codex"' '' '' '' "$no_record" "$source_note"
echo 'PASS usage-wait: ランタイムの一覧、失敗の理由、usage のどれかで出所を確認できなければ、記録に数えず「出所を確認できなかった」を添える'

source_case '理由が provider_quota_limit' '.failure_reason = "agent_error.provider_quota_limit"' '' '' '' "$(record_json r1)" "$no_notes"
source_case '理由が別の agent_error' '.failure_reason = "agent_error.other_kind"' '' '' '' "$(record_json r1)" "$no_notes"
source_case 'usage に 2 つのモデル' '.usage += [(.usage[0] + {model: "claude-haiku-5-5"})] | .usage |= reverse' '' '' '' "$(record_json r1)" "$no_notes"
echo 'PASS usage-wait: agent_error. で始まる理由はどれも数え、usage に別のモデルが混じっていてもロールのモデルがあれば数える'

source_case 'error の前に文がある' '.' '' "claude exited with error: $reached_error" '' "$no_record" "$no_notes"
source_case 'error の後ろに文がある' '.' '' "$reached_error See the log." '' "$no_record" "$no_notes"
source_case '別のモデルの上限' '.' '' "${reached_error/Fable/Opus}" '' "$no_record" "$no_notes"
source_case '時刻が読めない' '.' '' "You've hit your Fable limit · resets soon" '' "$no_record" "$no_notes"
source_case '上限と関係のない error' '.' '' 'API Error: 500' '' "$no_record" "$no_notes"
source_case '8 日より前の完了' '.' "$((now - 8 * 86400 - 10))" '' '' "$no_record" "$no_notes"
source_case 'これからの完了' '.' "$((now + 60))" '' '' "$no_record" "$no_notes"
source_case '曲がった引用符' '.' '' "You’ve reached your Fable limit. Switch to another model to continue." '' "$(record_json r1)" "$no_notes"
echo 'PASS usage-wait: error は全体が 2 つの形のどちらかのときだけ数える。前後に文がある、別のモデル、時刻が読めない、8 日より前、これから、は記録にしない'

reset
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error" | jq -c '.status = "completed"')" "$(make_task r2 claude-principal "$f_at" "$reached_error" | jq -c '.runtime_id = "rt-missing"')"
put_page orchestrator 1 "$(make_task r3 orchestrator "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"orchestrator","run":"r3","f":'"$f_at"',"reset":null}]' "$source_note"
echo 'PASS usage-wait: 出所の注記は、ほかに記録が見つかっても添える'

reset
limit_roles_before=$limit_roles
limit_roles='[{"id":"claude-principal","model":"claude-fable-5-2"},{"id":"fable-next","model":"claude-fable-5-3"},{"id":"fable-prefix","model":"claude-fablex-1"},{"id":"planner","model":"claude-opus-5-5"}]'
put_page fable-next 1 "$(make_task r20 fable-next "$f_at" "$reached_error")"
put_page fable-prefix 1 "$(make_task r21 fable-prefix "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"fable-next","run":"r20","f":'"$f_at"',"reset":null}]' '[]'
[[ $(limit_pages claude-principal) == 1 && $(limit_pages fable-next) == 1 && $(limit_pages fable-prefix) == 0 && $(limit_pages planner) == 0 ]]
limit_roles=$limit_roles_before
echo 'PASS usage-wait: 読むロールは、選ぶロールと同じモデル名のものすべて（claude-fable-5-3 も含み、claude-fablex は含まない）。usage の照合は選ぶロールの model のまま'

source_case '12/15 に導入先で出た時刻つきの全文' '.' '' "You've hit your Fable limit · resets Dec 17 at 11am (Asia/Tokyo). Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=cc_cli_limit_message, to continue." '' \
	"$(record_json r1 "$(jq -nr '"2026-12-17T02:00:00Z" | fromdateiso8601')")" "$no_notes"
echo 'PASS usage-wait: 日付つきの時刻と ?from=cc_cli_limit_message のついた全文から、再開の時刻を読む'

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
