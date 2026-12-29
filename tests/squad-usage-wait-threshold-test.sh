#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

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

