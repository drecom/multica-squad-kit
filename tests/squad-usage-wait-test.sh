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
[[ $(dispatch_calls) == 'fix' ]]
grep -qxF '振り分け: Claude（理由）。Claude 週 20%。工程: fix' "$test_dir/out"
run principal 診断
expect_status 0
[[ $(dispatch_calls) == 'principal --claude-model Fable' ]]
grep -qxF '振り分け: Claude（理由）。Claude 週 20%。工程: principal' "$test_dir/out"
echo 'PASS usage-wait: 両ランタイムの構成では squad-dispatch-pick の選んだロールと振り分けを、工程のマークを足して返す'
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

set_models() {
	jq --argjson models "$1" '.claude.models = $models' "$test_dir/usage.json" >"$test_dir/usage.tmp"
	mv "$test_dir/usage.tmp" "$test_dir/usage.json"
}
fable_row() {
	jq -n --argjson used "$1" --arg at "$(iso "$2")" '{Fable: {used_percent: $used, resets_at: $at}}'
}
set_model() {
	jq --arg id "$1" --arg model "$2" 'map(if .id == $id then .model = $model else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp"
	mv "$test_dir/agents.tmp" "$test_dir/agents.json"
}
fable_planner() {
	reset
	set_model planner claude-fable-5-2
	set_roster planner
	usage 20 $((now + 100000)) 10 $((now + 100000)) 10 $((now + 100000)) true
}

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
