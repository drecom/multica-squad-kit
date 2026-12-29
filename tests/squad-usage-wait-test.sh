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

