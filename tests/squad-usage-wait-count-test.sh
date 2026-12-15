#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

wait_setup 86400
run planner
expect_status 3
if grep -qF '通算 24 時間を超える' "$test_dir/out"; then echo '24 時間以内の待ちで人間を呼ぶ行を出した' >&2; exit 1; fi
[[ $(wakeup_count) == 1 ]]
wait_setup 86401
run planner
expect_status 4
expect_out "$(exceeded_line "$now" $((now + 86401)))"
[[ $(wakeup_count) == 0 ]]

start=$((now - 72000))
wait_setup 10800
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 10800))) まで待つ。待ち始め: $(iso "$start")。上限に近い枠: Claude 週 90%"
wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
run planner
expect_status 4
expect_out "$(exceeded_line "$start" $((now + 18000)))"
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: 待ち始めを同じ工程の待ちの行から引き継ぎ、通算 24 時間を超えたら再開の予約を置かず終了 4 にする'

wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment member human q1 $((now - 3000)) '進捗は？'
add_comment agent orchestrator c2 $((now - 2000)) "$(wait_line designer $((now + 3000)) $((now - 2000)))"
add_comment agent designer r1 $((now - 1000)) '設計の結果です。'
run planner
expect_status 4
expect_out "$(exceeded_line "$start" $((now + 18000)))"
add_comment agent orchestrator c3 $((now - 900)) "$(exceeded_line "$start" $((now + 18000)))"
add_comment member human q2 $((now - 800)) '今どうなっていますか。待ちますか？'
run planner
expect_status 4
expect_out "$(exceeded_line "$start" $((now + 18000)))"
echo 'PASS usage-wait: 質問・ほかの工程の待ち・ほかのロールの結果、24 時間を超えたあとの質問では、待ち始めを数え直さない'

wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment agent orchestrator c2 $((now - 3000)) $'ロール: planner\n振り分け: Claude（片ランタイムの構成）。Claude 週 10%。工程: planner'
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment agent orchestrator c2 $((now - 3000)) $'ロール: designer\n振り分け: Codex（片ランタイムの構成）。Codex 週 10%。工程: designer'
run planner
expect_status 4
echo 'PASS usage-wait: その工程の振り分けの行のあとは数え直し、ほかの工程のものでは数え直さない'

wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment agent orchestrator c2 $((now - 3000)) "$(old_exceeded_line "$start")"
add_comment agent orchestrator c3 $((now - 2000)) $'使用率の待ちの延長: planner。決めた人: 利用者'
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
[[ $(wakeup_count) == 1 ]]
add_comment agent orchestrator c4 $((now - 1000)) "$(wait_line planner $((now + 18000)) "$now")"
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
echo 'PASS usage-wait: 24 時間を超えたあとのリーダーの延長の行で数え直し、その後の待ちの行は新しい待ち始めを引き継ぐ'

wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment agent orchestrator c2 $((now - 3000)) "$(exceeded_line "$start" $((now + 18000)))"
add_comment agent orchestrator c3 $((now - 2000)) $'使用率の待ちの延長: planner。決めた人: 利用者'
run planner
expect_status 3
expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
[[ $(wakeup_count) == 1 ]]
echo 'PASS usage-wait: 新しい形の人間を呼ぶ行のあとの延長の行でも数え直す'

for line_kind in old_exceeded_line exceeded_line; do
	wait_setup 18000
	add_comment agent orchestrator c1 $((now - 3000)) "$("$line_kind" "$start" $((now + 18000)))"
	run planner
	expect_status 3
	expect_out "使用率の待ち: planner を $(iso $((now + 18000))) まで待つ。待ち始め: $(iso "$now")。上限に近い枠: Claude 週 90%"
	[[ $(wakeup_count) == 1 ]]
	wait_setup 86401
	add_comment agent orchestrator c1 $((now - 3000)) "$("$line_kind" "$start" $((now + 18000)))"
	run planner
	expect_status 4
	expect_out "$(exceeded_line "$now" $((now + 86401)))"
	[[ $(wakeup_count) == 0 ]]
done
echo 'PASS usage-wait: 古い形・新しい形の人間を呼ぶ行だけが残るタスクで、待ち始めをその行から読まず、終了 1 にならず、今の判定になる'

wait_setup 18000
add_comment agent orchestrator c1 $((now - 72000)) "$(wait_line planner $((now - 70000)) "$start")"
add_comment agent orchestrator c2 $((now - 5000)) $'使用率の待ちの延長: planner。決めた人: 利用者'
add_comment agent orchestrator c3 $((now - 3000)) "$(exceeded_line "$start" $((now + 18000)))"
run planner
expect_status 4
expect_out "$(exceeded_line "$start" $((now + 18000)))"
add_comment agent designer c4 $((now - 2000)) $'使用率の待ちの延長: planner。決めた人: 利用者'
run planner
expect_status 4
add_comment agent orchestrator c5 $((now - 1000)) $'使用率の待ちの延長: designer。決めた人: 利用者'
run planner
expect_status 4
add_comment member human c6 $((now - 500)) $'使用率の待ちの延長: planner。決めた人: 利用者'
run planner
expect_status 4
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: 24 時間を超える前の延長の行、リーダー以外の行、ほかの工程の行、人間のコメントの行では数え直さない'

reset
set_roster claude-implementer archived-codex-implementer
usage 10 $((now + 100000)) 10 $((now + 10000)) 95 $((now + 7200)) false
run implement 小さい
expect_status 0
grep -qxF 'ロール: claude-implementer' "$test_dir/out"
[[ -z $(dispatch_calls) ]]
reset
set_roster claude-fixer other-codex-fixer
run fix
expect_status 0
[[ -z $(dispatch_calls) ]]
grep -qxF 'ロール: claude-fixer' "$test_dir/out"
echo 'PASS usage-wait: アーカイブ済みのエージェントとキーが合わない名前は、ロールの一覧に数えない'

reset
set_roster claude-fixer
run implement 小さい
expect_status 1
grep -qF 'ロールの一覧に工程のロールがない: implement' "$test_dir/err"
reset
set_roster claude-implementer
run planner
expect_status 1
grep -qF 'ロールの一覧に工程のロールがない: planner' "$test_dir/err"
reset
cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
cp "$test_dir/issue.json" "$test_dir/issue.saved.json"
cp "$test_dir/issue-member.json" "$test_dir/issue.json"
run implement 小さい
expect_status 1
grep -qF 'タスクの担当がスクワッドではない' "$test_dir/err"
cp "$test_dir/issue.saved.json" "$test_dir/issue.json"
echo 'PASS usage-wait: 工程のロールがロールの一覧になければ、担当がスクワッドでなければ、終了 1'

codex_setup() {
	reset
	set_roster designer
	usage 10 $((now + 100000)) 10 $((now + 100000)) 90 $((now + $1)) true
}
codex_line() { "$@" | sed -e 's/planner/designer/' -e 's/Claude 週 90%/Codex 週 90%/'; }
codex_setup -100
run designer
expect_status 3
expect_out "$(codex_line wait_line planner $((now + 3600)) "$now")"
[[ $(wakeup_count) == 1 ]]
assert_jq --arg at "$(iso $((now + 3600)))" '(.args | index("--at") as $k | .[$k + 1]) == $at' "$test_dir/wakeups.jsonl"
start=$((now - 82800))
codex_setup -100
add_comment agent orchestrator c1 "$start" "$(codex_line wait_line planner $((now - 100)) "$start")"
run designer
expect_status 3
expect_out "$(codex_line wait_line planner $((now + 3600)) "$start")"
start=$((now - 82900))
codex_setup -100
add_comment agent orchestrator c1 "$start" "$(codex_line wait_line planner $((now - 100)) "$start")"
run designer
expect_status 4
expect_out "$(codex_line exceeded_line "$start" $((now + 3600)))"
[[ $(wakeup_count) == 0 ]]
wait_setup -100
run planner
expect_status 0
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait: Codex がリセットを過ぎても上限に近ければ、60 分後の再確認の時刻に再開の予約を置き、経過を 24 時間の判定に含める。Claude はリセットを過ぎた枠を 0% として待たない'

reset
old_small=$'\xe5\xb0\x8f\xe3\x81\x95\xe3\x81\xaa'
for bad in '' 'review' 'implement 中くらい' "implement $old_small" 'principal 小さい' 'principal Gemini' 'principal 診断 余分' 'fix 小さい' 'planner Claude' 'implement 小さい 余分'; do
	# shellcheck disable=SC2086
	run $bad
	expect_status 1
done
status=0
(cd "$test_dir" && bash monitor/squad-usage-wait) >/dev/null 2>"$test_dir/err" || status=$?
expect_status 1
status=0
(cd "$test_dir" && bash monitor/squad-usage-wait pick test-issue) >/dev/null 2>"$test_dir/err" || status=$?
expect_status 1
grep -qF '使い方: squad-usage-wait pick' "$test_dir/err"
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS usage-wait: 工程や引数が不正なら、CLI を呼ばずに終了 1'
