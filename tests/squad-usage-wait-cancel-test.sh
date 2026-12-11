#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

cancel_line() {
	printf '使用率の答えの取り消し: %s。新しい答えのタスク: %s' "$1" "$2"
}
for verdict in 待つ 進める; do
	wait_setup 100000
	put_record rec1 $((now - 500)) "$(answer_line "$verdict" $((now - 600)) $((now + 5000)))"
	add_task_comment comments-task-old.json agent orchestrator cancel1 $((now - 400)) "$(cancel_line rec1 DEMO-9)"
	run planner
	expect_status 4
	expect_out "$(exceeded_line "$now" $((now + 100000)))"
	[[ $(wakeup_count) == 0 ]]
done
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_task_comment comments-task-old.json agent orchestrator cancel1 $((now - 400)) "$(cancel_line other-record DEMO-9)"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$claude90")"
for kind in not-leader human bad-format second-line; do
	wait_setup 100000
	put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
	cancel=$(cancel_line rec1 DEMO-9)
	case $kind in
	not-leader) add_task_comment comments-task-old.json agent other-codex-fixer cancel1 $((now - 400)) "$cancel" ;;
	human) add_task_comment comments-task-old.json member member-test cancel1 $((now - 400)) "$cancel" ;;
	bad-format) add_task_comment comments-task-old.json agent orchestrator cancel1 $((now - 400)) "${cancel/。新しい答えのタスク:/。新しい答えは:}" ;;
	second-line) add_task_comment comments-task-old.json agent orchestrator cancel1 $((now - 400)) "$(printf '引用です。\n%s' "$cancel")" ;;
	esac
	run planner
	expect_status 3
	expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$claude90")"
done
wait_setup 100000
set_marked task-old:DEMO-1 task-new:DEMO-2
add_task_comment comments-task-old.json agent orchestrator old1 $((now - 800)) "$(answer_line 待つ $((now - 1000)) $((now + 4000)))"
add_task_comment comments-task-new.json agent orchestrator new1 $((now - 300)) "$(answer_line 待つ $((now - 500)) $((now + 5000)))"
add_task_comment comments-task-new.json agent orchestrator cancel1 $((now - 200)) "$(cancel_line new1 DEMO-9)"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 4000)) "$now" $((now + 4000)) DEMO-1 "$claude90")"
expect_wake_at $((now + 4000))
wait_setup 100000
set_marked task-old:DEMO-1 task-new:DEMO-2
add_task_comment comments-task-old.json agent orchestrator rec1 $((now - 800)) "$(answer_line 待つ $((now - 1000)) $((now + 4000)))"
add_task_comment comments-task-new.json agent orchestrator cancel1 $((now - 200)) "$(cancel_line rec1 DEMO-9)"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 4000)) "$now" $((now + 4000)) DEMO-1 "$claude90")"
echo 'PASS usage-wait pick: 取り消された記録は期限の前でも使わず、取り消しは行の ID で同じタスクの記録に効き、リーダーが書いた形に合う行だけが取り消しになる'

wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now - 500 + 691201)))"
run planner
expect_status 4
[[ $(wakeup_count) == 0 ]]
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now - 500 + 691200)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 100000)) "$now" $((now - 500 + 691200)) DEMO-1 "$claude90")"
wait_setup 100000
set_marked task-old:DEMO-1 task-new:DEMO-2
add_task_comment comments-task-old.json agent orchestrator old1 $((now - 800)) "$(answer_line 待つ $((now - 1000)) $((now + 4000)))"
add_task_comment comments-task-new.json agent orchestrator new1 $((now - 300)) "$(answer_line 待つ $((now - 500)) $((now - 300 + 691201)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 4000)) "$now" $((now + 4000)) DEMO-1 "$claude90")"
echo 'PASS usage-wait pick: 期限が記録のコメントの時刻から 8 日を超える行は記録と読まず、8 日ちょうどは読む'

mark='使用率の待ちの再開の予約で起きました。'
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_rule late true "$mark"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 90000)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$claude90")"
[[ $(wakeup_count) == 1 ]]
expect_wake_at $((now + 5000))
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_rule early true "$mark"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 3000)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 3000)) "$now" $((now + 5000)) DEMO-1 "$claude90")"
[[ $(wakeup_count) == 0 ]]
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_rule late true "$mark"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 90000)))"
add_rule fit true "$mark"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 5000)))"
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 5000)) "$now" $((now + 5000)) DEMO-1 "$claude90")"
[[ $(wakeup_count) == 0 ]]
wait_setup 10000
add_rule late true "$mark"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 9000)))"
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 9000)) "$now")"
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 記録が効いていて再開の予約が期限より遅ければ期限の時刻に置き直し、期限に合う再開の予約があれば増やさず、記録がなければ置いてある再開の予約を使う'

former=$(jq -rn '"\u4f7f\u7528\u7387\u306e\u5f85\u3061\u306e\u8d77\u3053\u3057\u3067\u8d77\u304d\u307e\u3057\u305f\u3002"')
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_rule late true "$former"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 90000)))"
run planner
expect_status 3
[[ $(wakeup_count) == 1 ]]
expect_wake_at $((now + 5000))
assert_jq --arg mark "$mark" 'all(.[]; .id != "late") and all(.[] | select(.id != "ci"); .instruction | startswith($mark + "\n"))' "$test_dir/rules.json"
wait_setup 100000
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)))"
add_rule late true "$former"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 90000)))"
add_rule fit true "$former"$'\n工程: planner\n再開の時刻: '"$(iso $((now + 5000)))"
run planner
expect_status 3
[[ $(wakeup_count) == 0 ]]
assert_jq '[.[].id] == ["ci", "fit"]' "$test_dir/rules.json"
echo 'PASS usage-wait pick: 前の文の予約も新しい文の予約と同じに使い、要らないものは消し、新しい予約は新しい文で置く'

proceed_dual 2 ''
usage 100 $((now + 18000)) 90 $((now + 3600)) 100 $((now + 10800)) true
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 100%・5 時間 90%、Codex 週 100%')"
run implement 小さい
expect_status 3
grep -qF '。人間の答えで進めるが、頼めるランタイムがないので待つ（期限 ' "$test_dir/out"
if grep -qF '人間の答えで待つ（' "$test_dir/out"; then fail '進めるの記録の待ちが「待つ」の文になっている'; fi
proceed_dual 2 ''
usage 100 $((now + 18000)) 90 $((now + 3600)) 100 $((now + 10800)) true
put_record rec1 $((now - 500)) "$(answer_line 待つ $((now - 600)) $((now + 5000)) '上限に近い枠: Claude 週 100%・5 時間 90%、Codex 週 100%')"
run implement 小さい
expect_status 3
grep -qF '。人間の答えで待つ（期限 ' "$test_dir/out"
if grep -qF '頼めるランタイムがない' "$test_dir/out"; then fail '待つの記録の待ちに頼めるランタイムがない文が入っている'; fi
echo 'PASS usage-wait pick: 頼めるランタイムがないときの待つ行は、「進める」の記録なら頼めるランタイムがない文、「待つ」の記録なら人間の答えで待つ文で出す'

swap_setup() {
	wait_setup 100000
	add_task_comment comments-task-old.json agent orchestrator old1 $((now - 2000)) "$(answer_line 進める $((now - 2100)) $((now + 5000)))"
	add_task_comment comments-task-old.json agent orchestrator c-old1 $((now - 900)) "$(cancel_body old1)"
	add_task_comment comments-task-new.json agent orchestrator new1 $((now - 800)) "$(answer_line 待つ $((now - 900)) $((now + 4000)))"
	set_marked "$@"
}
swap_setup task-old:DEMO-1
run planner
[[ $status == 3 || $status == 4 ]] || { printf '終了 3 か 4 を期待したが %s\n出力:\n%s\n' "$status" "$(<"$test_dir/out")" >&2; exit 1; }
expect_out "$(exceeded_line "$now" $((now + 100000)))"
[[ $(wakeup_count) == 0 ]]
swap_setup task-old:DEMO-1 task-new:DEMO-2
run planner
expect_status 3
expect_out "$(wait_answer_line planner $((now + 4000)) "$now" $((now + 4000)) DEMO-2 "$claude90")"
swap_setup
run planner
expect_status 4
expect_out "$(exceeded_line "$now" $((now + 100000)))"
[[ $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 古い記録のタスクのマークだけを残しても、終了 0 にならず今の判定になる。両方にマークがあれば「待つ」に従い、マークをすべて消すと今の判定になる'

wake_text() {
	printf '%s\n工程: %s\n' "$mark" "$1"
	[[ -z ${3:-} ]] || printf '回: %s\n' "$3"
	[[ -z $2 ]] || printf '再開の時刻: %s\n' "$(iso "$2")"
}
wakeup_list_reads() { jq -s '[.[] | select(.[0] == "issue" and .[1] == "wakeup" and .[2] == "list")] | length' "$test_dir/calls.jsonl"; }
expect_ids() { [[ $(wakeup_ids) == "$1" ]] || { printf '再開の予約の ID は %s のはずが %s\n' "$1" "$(wakeup_ids)" >&2; exit 1; }; }
expect_empty_out() { [[ $(<"$test_dir/out") == '' ]] || { printf '出力は空のはずが:\n%s\n' "$(<"$test_dir/out")" >&2; exit 1; }; }

wait_setup 10000
add_rule a true "$(wake_text planner $((now + 9000)))"
add_rule b true "$(wake_text planner $((now + 5000)))"
add_rule c true "$(wake_text planner $((now + 7000)))"
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 5000)) "$now")"
[[ $(wakeup_count) == 0 && $(wakeup_list_reads) == 1 ]]
expect_ids 'ci b '
wait_setup 10000
add_rule a true "$(wake_text planner $((now + 5000)))"
add_rule b true "$(wake_text planner $((now + 5000)))"
run planner
expect_status 3
expect_ids 'ci a '
wait_setup 10000
add_rule u1 true "$(wake_text planner '')"
add_rule u2 true "$mark"$'\n工程: planner\n再開の時刻: 日付ではない'
add_rule ok true "$(wake_text planner $((now + 6000)))"
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 6000)) "$now")"
[[ $(wakeup_count) == 0 ]]
expect_ids 'ci ok '
wait_setup 10000
add_rule u1 true "$(wake_text planner '')"
add_rule u2 true "$mark"$'\n工程: planner\n再開の時刻: 日付ではない'
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 10000)) "$now")"
[[ $(wakeup_count) == 1 && $(wakeup_list_reads) == 1 ]]
expect_ids 'ci created-1 '
assert_jq -s 'map(select(.[0] == "issue" and .[1] == "wakeup") | .[2]) as $c | ($c | index("create")) < ($c | index("delete"))' "$test_dir/calls.jsonl"
reset
set_roster claude-implementer
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
add_comment agent orchestrator round-7 $((now - 600)) '観点: qa（テスト）'
cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
add_rule r7a true "$(wake_text implement $((now + 6000)) round-7)"
add_rule r7b true "$(wake_text implement $((now + 3000)) round-7)"
add_rule r9 true "$(wake_text implement $((now + 3000)) round-9)"
add_rule noround true "$(wake_text implement $((now + 3000)))"
add_rule fix true "$(wake_text fix $((now + 3000)) round-7)"
add_rule other-agent true "$(wake_text implement $((now + 3000)) round-7)" other-codex-fixer
add_rule off false "$(wake_text implement $((now + 3000)) round-7)"
run implement 小さい --round round-7
expect_status 3
expect_ids 'ci r7b r9 noround fix other-agent off '
wait_setup 10000
add_rule plain true "$(wake_text planner $((now + 4000)))"
add_rule plain2 true "$(wake_text planner $((now + 8000)))"
add_rule withround true "$(wake_text planner $((now + 4000)) round-7)"
run planner
expect_status 3
expect_ids 'ci plain withround '
echo 'PASS usage-wait pick: 終了 3 は、工程と回ごとに再開の時刻の最も早い再開の予約 1 件を残し、ほかを消す。読めない時刻の再開の予約は候補にせず、一覧は 1 回だけ読む'

two_targets() {
	add_rule t1 true "$(wake_text "$1" $((now + 4000)))"
	add_rule t2 true "$(wake_text "$1" $((now + 8000)))"
	add_rule other-process true "$(wake_text other $((now + 4000)))"
	add_rule off false "$(wake_text "$1" $((now + 4000)))"
}
reset
printf 'ロール: claude-implementer\n振り分け: Claude（理由）。Claude 週 20%%\n' >"$test_dir/dispatch-out"
two_targets implement
run implement 小さい
expect_status 0
grep -qxF 'ロール: claude-implementer' "$test_dir/out"
expect_ids 'ci other-process off '
[[ $(wakeup_list_reads) == 1 ]]
reset
set_roster claude-implementer
two_targets implement
run implement 小さい
expect_status 0
expect_ids 'ci other-process off '
proceed_dual 0 "$near_out"
put_record rec1 $((now - 500)) "$(answer_line 進める $((now - 600)) $((now + 5000)) "$both_near")"
two_targets implement
run implement 小さい
expect_status 0
expect_ids 'ci other-process off '
reset
set_roster claude-implementer
echo 'not json' >"$test_dir/usage.json"
two_targets implement
run implement 小さい
expect_status 0
expect_ids 'ci other-process off '
reset
set_roster claude-implementer
add_comment agent orchestrator round-7 $((now - 600)) '観点: qa（テスト）'
cp "$test_dir/issue-member.json" "$test_dir/issue.current.json"
add_rule r7 true "$(wake_text implement $((now + 4000)) round-7)"
add_rule r9 true "$(wake_text implement $((now + 4000)) round-9)"
add_rule noround true "$(wake_text implement $((now + 4000)))"
run implement 小さい --round round-7
expect_status 0
expect_ids 'ci r9 noround '
wait_setup 100000
two_targets planner
run planner
expect_status 4
expect_out "$(exceeded_line "$now" $((now + 100000)))"
expect_ids 'ci other-process off '
[[ $(wakeup_list_reads) == 1 && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait pick: 工程が再開する終了 0（5 つの経路）と終了 4 は、対象の再開の予約をすべて消し、ほかの工程と無効な再開の予約には触れない'

reset
set_roster claude-implementer
add_rule t1 true "$(wake_text implement $((now + 4000)))"
touch "$test_dir/wakeup-list-fail"
run implement 小さい
expect_status 1
expect_empty_out
expect_ids 'ci t1 '
wait_setup 10000
touch "$test_dir/wakeup-list-fail"
run planner
expect_status 1
expect_empty_out
[[ $(wakeup_count) == 0 ]]
wait_setup 100000
add_rule t1 true "$(wake_text planner $((now + 4000)))"
touch "$test_dir/wakeup-list-fail"
run planner
expect_status 1
expect_empty_out
expect_ids 'ci t1 '
wait_setup 10000
add_rule t1 true "$(wake_text planner $((now + 4000)))"
add_rule t2 true "$(wake_text planner $((now + 8000)))"
touch "$test_dir/wakeup-delete-fail-t2"
run planner
expect_status 1
expect_empty_out
expect_ids 'ci t1 t2 '
rm -f "$test_dir/wakeup-delete-fail-t2"
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 4000)) "$now")"
expect_ids 'ci t1 '
wait_setup 10000
add_rule t1 true "$(wake_text planner $((now + 4000)))"
add_rule t2 true "$(wake_text planner $((now + 8000)))"
echo gone >"$test_dir/wakeup-delete-fail-t2"
run planner
expect_status 3
expect_ids 'ci t1 '
[[ $(wakeup_list_reads) == 2 ]]
wait_setup 10000
add_rule t1 true "$(wake_text planner $((now + 4000)))"
add_rule t2 true "$(wake_text planner $((now + 8000)))"
echo disabled >"$test_dir/wakeup-delete-fail-t2"
run planner
expect_status 3
expect_ids 'ci t1 t2 '
reset
set_roster claude-implementer
add_rule t1 true "$(wake_text implement $((now + 4000)))"
touch "$test_dir/wakeup-delete-fail"
run implement 小さい
expect_status 1
expect_empty_out
expect_ids 'ci t1 '
wait_setup 10000
add_rule u1 true "$(wake_text planner '')"
touch "$test_dir/wakeup-create-fail"
run planner
expect_status 1
expect_empty_out
expect_ids 'ci u1 '
wait_setup 10000
add_rule u1 true "$(wake_text planner '')"
touch "$test_dir/wakeup-delete-fail-u1"
run planner
expect_status 1
expect_empty_out
expect_ids 'ci u1 created-1 '
rm -f "$test_dir/wakeup-delete-fail-u1"
run planner
expect_status 3
expect_out "$(wait_line planner $((now + 10000)) "$now")"
expect_ids 'ci created-1 '
[[ $(wakeup_count) == 1 ]]
echo 'PASS usage-wait pick: 再開の予約の一覧を読めない・消せない・置けないときは行を出さずに終了 1 にし、消せなかった再開の予約が一覧になければ続ける。置いたあとに消せなければ、再実行して 1 件にする'
