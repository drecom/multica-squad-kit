#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

answer_setup near 7200
run_answer planner 待つ ans1
expect_status 0
line=$(answer_line 待つ "$answer_t" $((now + 7200)))
expect_out "$line"
[[ $(posted_count) == 1 && $(metadata_count) == 1 ]]
assert_jq --arg line "$line" '.issue == "test-issue" and .parent == "ans1" and .content == ($line + "\n")' "$test_dir/posted-comments.jsonl"
assert_jq '. == ["issue", "metadata", "set", "test-issue", "--key", "usage_answer_squad", "--value", "squad-test", "--type", "string", "--output", "json"]' "$test_dir/metadata-calls.jsonl"
if [[ $line == 使用率の待ち:* || $line == *'24 時間を超える'* ]]; then echo '記録の行が待ちの行の形をしている' >&2; exit 1; fi
add_comment agent orchestrator rec1 "$now" "$line"
set_marked test-issue:DEMO-4
run_answer planner 待つ ans1
expect_none
answer_setup near 7200
run_answer planner 進める ans1
expect_status 0
expect_out "$(answer_line 進める "$answer_t" $((now + 7200)))"
answer_setup near -100
run_answer planner 待つ ans1
expect_none
answer_setup near
set_roster codex-implementer orchestrator
usage 10 $((now + 100000)) 10 $((now + 100000)) 90 $((now - 100)) true
run_answer implement 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 3600)) '上限に近い枠: Codex 週 90%')"
answer_setup near
set_roster "${dual[@]}"
usage 90 $((now + 7200)) 10 $((now + 100000)) 90 $((now + 3000)) true
run_answer implement 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 3000)) '上限に近い枠: Claude 週 90%、Codex 週 90%')"
usage 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
run_answer implement 待つ ans1
expect_none
echo 'PASS usage-wait answer: 上限に近いとき、答えのコメントへの返信に記録の行を書き、マークを置く。期限は pick と同じ再開の時刻'

for role in claude-planner codex-planner; do
	answer_setup near
	set_roster "$role" orchestrator
	usage 90 $((now + 7200)) 10 $((now + 100000)) 90 $((now + 7200)) true
	run_answer planner 待つ ans1
	expect_status 0
	[[ $(posted_count) == 1 ]]
done
answer_setup near
set_roster claude-planner codex-planner orchestrator
usage 90 $((now + 7200)) 10 $((now + 100000)) 90 $((now + 3000)) true
run_answer planner 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 3000)) '上限に近い枠: Claude 週 90%、Codex 週 90%')"
echo 'PASS usage-wait answer: 片方だけの planner でも両方の planner があっても、planner の答えを記録する'

answer_setup near 7200
touch "$test_dir/apply-writes"
set_all task-a:DEMO-1:$now task-b:DEMO-2:none
for task in task-a task-b; do
	add_task_comment "comments-$task.json" agent other-agent "$task-agent" $((answer_t - 100)) '調べました'
	fixture issue-comments system | jq --slurpfile c "$test_dir/comments-$task.json" '$c[0] + [. + {id: "'"$task"'-system"}]' >"$test_dir/comments.tmp"
	jq 'map(del(.source_task_id))' "$test_dir/comments.tmp" >"$test_dir/comments-$task.json"
	assert_jq 'length == 2 and all(.[]; has("source_task_id") | not)' "$test_dir/comments-$task.json"
done
run_answer planner 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)))"
[[ $(posted_count) == 1 && $(metadata_count) == 1 ]]
echo 'PASS usage-wait answer: 範囲のタスクに source_task_id のないエージェント・システムのコメントがあっても、記録を書く'

answer_setup free
run_answer planner 待つ ans1
expect_none
grep -qF '空きが戻っている' "$test_dir/out"
answer_setup free
touch "$test_dir/apply-writes"
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
run_answer planner 進める ans1
expect_status 0
[[ $(<"$test_dir/out") == "使用率の答え: 進める。答えた時刻: $(iso "$answer_t")。期限: $(iso $((now + 5000)))。スクワッド: squad-test。"*'。前の答えの期限を引き継いだ' ]] || { cat "$test_dir/out" >&2; exit 1; }
[[ $(posted_count) == 2 && $(metadata_count) == 2 ]]
assert_jq -s '[.[] | .[2:4]] == [["set", "test-issue"], ["delete", "task-old"]]' "$test_dir/metadata-calls.jsonl"
set_all task-old:DEMO-1:$now test-issue:DEMO-4:$now
run_answer planner 待つ ans1
expect_none
answer_setup free
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now - 10)))"
run_answer planner 進める ans1
expect_none
answer_setup near 7200
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
run_answer planner 待つ ans1
expect_none
run_answer planner 進める ans1
expect_status 0
expect_out "$(answer_line 進める "$answer_t" $((now + 7200)))"
echo 'PASS usage-wait answer: 空きが戻っていれば、違う答えのときだけ効いている記録の期限を引き継ぐ。同じ答えと期限切れの記録では書かない'

answer_setup near 7200
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator new1 $((answer_t + 10)) "$(answer_line 進める "$answer_t" $((now + 5000)))"
run_answer planner 待つ ans1
expect_none
answer_setup near 7200
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent other-codex-fixer forged1 $((answer_t + 10)) "$(answer_line 進める $((answer_t + 10)) $((now + 5000)))"
add_task_comment comments-task-old.json agent orchestrator other-squad $((answer_t + 10)) "$(answer_line 進める $((answer_t + 10)) $((now + 5000)) | sed 's/スクワッド: squad-test/スクワッド: squad-other/')"
run_answer planner 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)))"
echo 'PASS usage-wait answer: 新しい答えの記録があれば書かない。リーダー以外の作者と別のスクワッドの記録は数えない'

answer_setup near 7200
set_marked task-old:DEMO-1 task-none:DEMO-2 task-forged:DEMO-3 test-issue:DEMO-4
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now - 10)))"
add_task_comment comments-task-none.json member member-test c1 $((answer_t - 1000)) 'コメント'
add_task_comment comments-task-forged.json agent other-codex-fixer forged1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
run_answer planner 待つ ans1
expect_status 0
[[ $(posted_count) == 1 && $(metadata_count) == 2 ]]
assert_jq -s 'map(select(.[2] == "delete")) | length == 1 and .[0] == ["issue", "metadata", "delete", "task-old", "--key", "usage_answer_squad", "--output", "json"]' "$test_dir/metadata-calls.jsonl"
set_marked task-old:DEMO-1 task-none:DEMO-2 task-forged:DEMO-3 test-issue:DEMO-4
touch "$test_dir/metadata-delete-fail"
run_answer planner 待つ ans1
expect_status 0
grep -qF '古いマークを外せなかった: task-old' "$test_dir/err"
[[ $(posted_count) == 1 ]]
echo 'PASS usage-wait answer: 効いている記録のないタスクのマークだけ外す。記録のないタスクのマークは外さず、外せなくても失敗にしない'

answer_setup near 7200
echo 1 >"$test_dir/usage-status"
echo 'not json' >"$test_dir/usage.json"
run_answer planner 待つ ans1
expect_status 1
grep -qF '使用率を読めないため、答えを記録していない' "$test_dir/err"
grep -qF 'もう一度返事すれば' "$test_dir/err"
expect_no_write
answer_setup near 7200
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
echo 1 >"$test_dir/usage-status"
echo 'not json' >"$test_dir/usage.json"
run_answer planner 進める ans1
expect_status 1
grep -qF '使用率を読めないため、答えを記録していない' "$test_dir/err"
expect_no_write
answer_setup free
set_roster "${dual[@]}"
jq '.claude = {error: "no claude"}' "$test_dir/usage.json" >"$test_dir/usage.tmp"
mv "$test_dir/usage.tmp" "$test_dir/usage.json"
run_answer implement 待つ ans1
expect_status 1
expect_no_write
answer_setup near 7200
touch "$test_dir/metadata-set-fail" "$test_dir/apply-writes"
run_answer planner 待つ ans1
expect_status 1
grep -qF '記録は書いたが、マーク（usage_answer_squad）を書けなかった' "$test_dir/err"
grep -qF 'もう一度返事すれば' "$test_dir/err"
[[ $(posted_count) == 1 && $(metadata_count) == 0 ]]
assert_jq -s '.[0].issue == "test-issue" and .[0].parent == "ans1"' "$test_dir/posted-comments.jsonl"
rm -f "$test_dir/metadata-set-fail"
set_all test-issue:DEMO-9:$now
run_answer planner 待つ ans1
expect_status 0
expect_out '使用率の答え: 記録なし。答えのコメントの時刻以後の答えた時刻を持つ記録がある'
[[ $(posted_count) == 0 && $(metadata_count) == 1 ]]
echo 'PASS usage-wait answer: 使用率を読めないときは、記録を書かずに終了 1。マークを置けないときは、記録を書いたまま終了 1 とし、再実行はマークだけを置く'

answer_setup near 7200
answer_caller=someone-else run_answer planner 待つ ans1
expect_status 1
grep -qF 'リーダーではない' "$test_dir/err"
expect_no_write
status=0
(cd "$test_dir" && env -u MULTICA_AGENT_ID bash monitor/squad-usage-wait answer test-issue planner 待つ ans1) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
grep -qF 'MULTICA_AGENT_ID がなく' "$test_dir/err"
run_answer planner 待つ no-such-comment
expect_status 1
grep -qF '答えのコメントがこのタスクにない' "$test_dir/err"
expect_no_write
add_comment agent orchestrator agent-answer "$answer_t" '待つ'
run_answer planner 待つ agent-answer
expect_status 1
grep -qF '作者がメンバーではない' "$test_dir/err"
expect_no_write
echo 'PASS usage-wait answer: リーダーでない実行、タスクにない答えのコメント、メンバーでない作者は、何も書かずに終了 1'

designer_answer() {
	answer_setup none
	set_model designer claude-opus-5-5
	set_roster designer codex-designer orchestrator
	usage "$@"
	run_answer designer 待つ ans1
}
designer_answer 90 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
expect_none_line
grep -qF '空きが戻っている' "$test_dir/out"
designer_answer 90 $((now + 7200)) 10 $((now + 100000)) 85 $((now + 9000)) true
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)) '上限に近い枠: Claude 週 90%、Codex 週 85%')"
set_model designer gpt-6.2-sol
echo 'PASS usage-wait answer: 両方の designer があれば、両方が上限に近いときだけ記録する（6-1）'

answer_setup near 7200
: >"$test_dir/calls.jsonl"
for bad in '' 'planner' 'planner 待つ' 'planner 中くらい ans1' 'merge 待つ ans1' 'planner 待つ ans1 余分'; do
	status=0
	# shellcheck disable=SC2086
	(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash monitor/squad-usage-wait answer test-issue $bad) >"$test_dir/out" 2>"$test_dir/err" || status=$?
	expect_status 1
	grep -qF '使い方: squad-usage-wait' "$test_dir/err"
done
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS usage-wait answer: 工程・判断・引数が不正なら、CLI を呼ばずに終了 1'

answer_setup near 7200
run_answer review 待つ ans1
expect_none_line
grep -qF '空きが戻っている' "$test_dir/out"
answer_setup none
usage 100 $((now + 7200)) 10 $((now + 100000)) 10 $((now + 100000)) true
run_answer review 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)) '上限に達した枠: Claude 週 100%')"
echo 'PASS usage-wait answer: 工程 review は、上限に達した枠があるときだけ記録し、80% 台では記録しない'

trig=$(printf '%s-%s-%s-%s-%s' 0123abcd 4567 89ef 0123 456789abcdef)
shown=$(printf '%s-%s-%s-%s-%s' 9f8e7d6c 5b4a 3210 fedc ba9876543210)
reject_text() { printf 'Error: 409 parent_id x is not a comment this task may reply under; set parent_id (--parent) to %s or a coalesced comment id' "$1"; }

answer_setup near 7200
set_answer_run "$trig"
run_answer planner 待つ ans1
expect_status 5
expect_out "返信先: 合わない 親: ans1 きっかけ: $trig まとめて届いた: なし"
expect_no_write
run_answer planner 待つ ans1 --parent "$shown"
expect_status 5
expect_out "返信先: 合わない 親: $shown きっかけ: $trig まとめて届いた: なし"
expect_no_write
[[ ! -s $test_dir/wakeups.jsonl ]]
echo 'PASS usage-wait answer reply parent: 親がきっかけと合わなければ 5 で、記録もマークも取り消しも整理も書かない'

answer_setup near 7200
set_answer_run "$trig"
run_answer planner 待つ ans1 --parent "$trig"
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 7200)))"
[[ $(posted_count) == 1 && $(metadata_count) == 1 ]]
assert_jq -s --arg t "$trig" '.[0].issue == "test-issue" and .[0].parent == $t' "$test_dir/posted-comments.jsonl"
answer_setup near 7200
set_answer_run "$trig" ans1
run_answer planner 待つ ans1
expect_status 0
assert_jq -s '.[0].parent == "ans1"' "$test_dir/posted-comments.jsonl"
answer_setup near 7200
echo '[]' >"$test_dir/runs.json"
set_answer_run "$trig"
touch "$test_dir/runs-fail"
run_answer planner 待つ ans1
expect_status 0
assert_jq -s '.[0].parent == "ans1"' "$test_dir/posted-comments.jsonl"
echo 'PASS usage-wait answer reply parent: --parent は投稿の親になる。省けば答えのコメントが親になり、まとめて届いた親も通る。実行を読めなければ照らさない'

answer_setup near 7200
set_marked task-old:DEMO-1 task-new:DEMO-2
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 2000)) "$(answer_line 待つ $((answer_t - 2000)) $((now + 5000)))"
add_task_comment comments-task-new.json agent orchestrator old2 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 4000)))"
set_answer_run "$trig"
run_answer planner 進める ans1 --parent "$trig"
expect_status 0
[[ $(posted_count) == 3 ]]
assert_jq -s --arg t "$trig" '.[0].issue == "test-issue" and .[0].parent == $t and ([.[1:][] | {issue, parent}] | sort_by(.issue)) == [{issue: "task-new", parent: "old2"}, {issue: "task-old", parent: "old1"}]' "$test_dir/posted-comments.jsonl"
echo 'PASS usage-wait answer reply parent: 他のタスクの取り消しは、その記録の親の下に書く'

answer_setup near 7200
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
set_answer_run "$trig"
reject_text "$shown" >"$test_dir/comment-add-reject-test-issue"
run_answer planner 進める ans1 --parent "$trig"
expect_status 5
expect_out "返信先: 拒否 親: $trig 示された親: $shown"
expect_no_write
rm -f "$test_dir/comment-add-reject-test-issue"
set_answer_run "$shown"
run_answer planner 進める ans1 --parent "$shown"
expect_status 0
[[ $(posted_count) == 2 ]]
assert_jq -s --arg s "$shown" '.[0].issue == "test-issue" and .[0].parent == $s and .[1].issue == "task-old"' "$test_dir/posted-comments.jsonl"
answer_setup near 7200
touch "$test_dir/comment-add-fail-test-issue"
run_answer planner 待つ ans1
expect_status 1
expect_no_write
echo 'PASS usage-wait answer reply parent: 記録の投稿が拒否されたら 5 で何も書かず、示された親で同じ答えを返事すれば記録を 1 件書く。拒否でない失敗は 1'

answer_setup near 7200
for bad in '--parent' '--parent x y' '--other x'; do
	status=0
	# shellcheck disable=SC2086
	(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash monitor/squad-usage-wait answer test-issue planner 待つ ans1 $bad) >"$test_dir/out" 2>"$test_dir/err" || status=$?
	expect_status 1
	grep -qF '使い方: squad-usage-wait' "$test_dir/err"
done
status=0
(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash monitor/squad-usage-wait answer test-issue planner 待つ ans1 --parent '') >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
grep -qF '使い方: squad-usage-wait' "$test_dir/err"
echo 'PASS usage-wait answer reply parent: --parent の形が不正なら、使い方を出して終了 1'

ans_limit() {
	lp_setup "$@"
	add_comment member member-test ans1 "$answer_t" '待つ'
}
expect_answer_row() {
	expect_status 0
	expect_out "$(answer_line "$1" "$answer_t" "$2" "$3")"
	[[ $(posted_count) == 1 && $(metadata_count) == 1 ]] || fail "答えの記録だけを書くはずが、コメント $(posted_count) 件・マーク $(metadata_count) 件"
	[[ $(jq -r '.content' "$test_dir/posted-comments.jsonl") == '使用率の答え: '* ]] || fail '答えの記録の行ではないコメントを書いた'
}
unread_text="上限に近い枠: Claude の$(lp_text "$t_default")"
ans_limit "$reached_error" unreadable
run_answer planner 待つ ans1
expect_answer_row 待つ "$t_default" "$unread_text"
set_marked test-issue:DEMO-4
add_comment agent orchestrator rec1 "$now" "$(<"$test_dir/out")"
run planner
expect_status 3
grep -qF '人間の答えで待つ' "$test_dir/out"
expect_wake_at "$t_default"
ans_limit "$reached_error" unreadable
run_answer planner 進める ans1
expect_answer_row 進める "$t_default" "$unread_text"
echo 'PASS usage-wait answer: 上限のエラーの記録があり、表示を読めないときは、答えの「待つ」「進める」を期限 T で記録し、次の pick は終了 3'

ans_limit "$reached_error" 85
run_answer planner 待つ ans1
expect_answer_row 待つ "$r_t" "上限に近い枠: Claude Fable 週 85%。$(lp_text "$r_t")"
ans_limit '' 85
run_answer planner 待つ ans1
expect_answer_row 待つ "$r_t" '上限に近い枠: Claude Fable 週 85%'
ans_limit '' 79
run_answer planner 待つ ans1
expect_none
grep -qF '空きが戻っている' "$test_dir/out"
echo 'PASS usage-wait answer: Fable の行が 80% 以上なら上限に近いとみなし、期限は表示のリセット。記録は期限の行を書かず、空きなら記録は要らない'

real_now=$now
now=$((1797472800 - 6 * 3600))
export USAGE_WAIT_TEST_NOW=$now
answer_t=$((now - 600))
f12=$((now - 3600))
t12=1797472800
for display in 79 unreadable; do
	lp_setup '' "$display"
	put_page planner 1 "$(make_task r1 planner "$f12" "$full_error" | jq -c '.failure_reason = "agent_error.provider_quota_limit"')"
	add_comment member member-test ans1 "$answer_t" '待つ'
	run_answer planner 待つ ans1
	expect_answer_row 待つ "$t12" "上限に近い枠: Claude の$(lp_text "$t12")"
done
now=$real_now
export USAGE_WAIT_TEST_NOW=$now
answer_t=$((now - 600))
echo 'PASS usage-wait answer: error に時刻があれば、表示に空きがあっても記録の時刻まで上限に近いとみなし、答えを記録する'

big=$((now + 100000))
lp_roster=dual ans_limit "$reached_error" 85
usage 20 "$big" 10 "$big" 90 $((now + 3000)) true
set_models "$(fable_row 85 "$r_t")"
run_answer principal 待つ ans1
expect_answer_row 待つ $((now + 3000)) "上限に近い枠: Claude Fable 週 85%。$(lp_text "$r_t")、Codex 週 90%"
lp_roster=dual ans_limit "$reached_error" 85
run_answer principal 待つ ans1
expect_none
grep -qF '空きが戻っている' "$test_dir/out"
lp_roster=dual ans_limit "$reached_error" unreadable
run_answer principal 待つ ans1
expect_status 1
expect_no_write
grep -qF '使用率を読めないため' "$test_dir/err"
echo 'PASS usage-wait answer: 両ランタイムの構成では、記録のある Claude 側を近いとして、Codex と今までどおりに合わせる（両方近いと早い方、Codex が空きなら記録は要らない、読めないなら 1）'

ans_limit '' unreadable
set_roster claude-principal
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error")"
run_answer principal 待つ ans1
expect_answer_row 待つ "$t_default" "$unread_text"
ans_limit '' 85
set_roster claude-principal
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error")"
run_answer principal 進める ans1
expect_answer_row 進める "$r_t" "上限に近い枠: Claude Fable 週 85%。$(lp_text "$r_t")"
echo 'PASS usage-wait answer: 片方のランタイムだけの構成でも、その側の記録を近いとして答えを記録する'

tidy_task() {
	ans_limit "$reached_error" unreadable
	touch "$test_dir/apply-writes"
	set_marked task-old:DEMO-1
	add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now - 10)))"
}
tidy_task
add_task_comment comments-task-old.json agent orchestrator l1 $((now - 300)) "$(t_line r1 "$f_at" $((now + 4000)))"
run_answer planner 待つ ans1
expect_answer_row 待つ $((now + 4000)) "上限に近い枠: Claude の$(lp_text $((now + 4000)))"
assert_jq -s 'all(.[]; .[2] != "delete")' "$test_dir/metadata-calls.jsonl"
tidy_task
run_answer planner 待つ ans1
expect_status 0
assert_jq -s 'any(.[]; .[2] == "delete" and .[3] == "task-old")' "$test_dir/metadata-calls.jsonl"
echo 'PASS usage-wait answer: 効いている期限の行を持つタスクのマークは外さず、期限の行がなければ今までどおり外す'
tidy_task
add_task_comment comments-task-old.json agent orchestrator tu1 $((now - 300)) "$(printf '使用率の答え: 利用枠を足した。答えた時刻: %s。期限: %s。スクワッド: squad-test。承認した人: member-test。' "$(iso $((now - 400)))" "$(iso $((now + 600000)))")"
run_answer planner 待つ ans1
assert_jq -s 'all(.[]; .[2] != "delete")' "$test_dir/metadata-calls.jsonl"
echo 'PASS usage-wait answer: 効いている「利用枠を足した」の行を持つタスクのマークは外さない'
only_line_task() {
	ans_limit '' 85
	touch "$test_dir/apply-writes"
	set_marked task-old:DEMO-1
}
only_line_task
add_task_comment comments-task-old.json agent orchestrator l1 $((now - 5000)) "$(t_line r1 "$f_at" $((now - 100)))"
run_answer planner 待つ ans1
assert_jq -s 'any(.[]; .[2] == "delete" and .[3] == "task-old")' "$test_dir/metadata-calls.jsonl"
echo 'PASS usage-wait answer: 期限を過ぎた上限のエラーの期限の行だけを持つタスクのマークは外す'
only_line_task
add_task_comment comments-task-old.json agent orchestrator tu1 $((now - 5000)) "$(printf '使用率の答え: 利用枠を足した。答えた時刻: %s。期限: %s。スクワッド: squad-test。承認した人: member-test。' "$(iso $((now - 5400)))" "$(iso $((now - 100)))")"
run_answer planner 待つ ans1
assert_jq -s 'any(.[]; .[2] == "delete" and .[3] == "task-old")' "$test_dir/metadata-calls.jsonl"
echo 'PASS usage-wait answer: 期限を過ぎた「利用枠を足した」の行だけを持つタスクのマークは外す'

lp_roster=dual ans_limit "$reached_error" 85
jq '.claude = {error: "表示を読めない"}' "$test_dir/usage.json" >"$test_dir/usage.tmp"
mv "$test_dir/usage.tmp" "$test_dir/usage.json"
set_marked task-old:DEMO-1
add_task_comment comments-task-old.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 進める $((answer_t - 1000)) $((now + 5000)))"
run_answer principal 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 5000)) "$(lp_text "$t_default")、Codex 週 10%。前の答えの期限を引き継いだ")"
echo 'PASS usage-wait answer: 両ランタイムで Claude の表示だけ読めず記録があるとき、空きの文言は記録の文言から始まる'

topup_setup() {
	answer_setup free
	echo '[]' >"$test_dir/comments.json"
	add_human_member member-test
	add_comment "${2:-member}" "${3:-member-test}" ans1 "$answer_t" "$1"
}
topup_line() {
	printf '使用率の答え: 利用枠を足した。答えた時刻: %s。期限: %s。スクワッド: squad-test。承認した人: member-test。' "$(iso "$answer_t")" "$(iso $((answer_t + 691200)))"
}
topup_expect_rejected() {
	expect_status 1
	expect_no_write
	[[ ! -s $test_dir/out ]] || fail "拒否したのに標準出力に行を出した: $(<"$test_dir/out")"
	grep -qF "$1" "$test_dir/err" || fail "拒否の理由が標準エラーにない: $(<"$test_dir/err")"
}

topup_setup '利用枠を足した'
run_answer planner 利用枠を足した ans1
expect_status 0
expect_out "$(topup_line)"
[[ $(posted_count) == 1 && $(metadata_count) == 1 ]] || fail "記録の行だけを書くはずが、コメント $(posted_count) 件・マーク $(metadata_count) 件"
assert_jq --arg line "$(topup_line)" '.issue == "test-issue" and .parent == "ans1" and .content == ($line + "\n")' "$test_dir/posted-comments.jsonl"
assert_jq '. == ["issue", "metadata", "set", "test-issue", "--key", "usage_answer_squad", "--value", "squad-test", "--type", "string", "--output", "json"]' "$test_dir/metadata-calls.jsonl"
[[ ! -s $test_dir/usage-reads ]] || fail '利用枠を足した答えで使用率を読んだ'
echo 'PASS usage-wait answer top-up: 人間のメンバーの「利用枠を足した」の返事は、承認した人を添えた行を答えへの返事に書き、マークを置く。使用率は読まない'

add_comment agent orchestrator rec1 "$now" "$(topup_line)"
set_marked test-issue:DEMO-4
run_answer planner 利用枠を足した ans1
expect_none_line
[[ $(posted_count) == 0 ]] || fail '同じ答えの行を重ねて書いた'
echo 'PASS usage-wait answer top-up: 同じ答えの行が書いてあれば、もう一度書かない'

topup_setup $'[@安藤](mention://member/member-test) 利用枠を足した。'
run_answer planner 利用枠を足した ans1
expect_status 0
expect_out "$(topup_line)"
topup_setup '「利用枠を足しました」'
run_answer planner 利用枠を足した ans1
expect_status 0
expect_out "$(topup_line)"
topup_setup $'[@A](mention://member/a) \n[@B](mention://member/b)\n\n 利用枠を足しました！ '
run_answer planner 利用枠を足した ans1
expect_status 0
expect_out "$(topup_line)"
echo 'PASS usage-wait answer top-up: 宛先のメンションのあとの「利用枠を足した。」と「「利用枠を足しました」」は受け付ける'

topup_setup '利用枠を足した' agent orchestrator
run_answer planner 利用枠を足した ans1
topup_expect_rejected '答えのコメントの作者がメンバーではない'
topup_setup '利用枠を足した' member not-a-member
run_answer planner 利用枠を足した ans1
topup_expect_rejected 'スクワッドの人間のメンバーではない'
topup_setup '利用枠を足した' member other-human
add_human_member other-human other-squad
run_answer planner 利用枠を足した ans1
topup_expect_rejected 'スクワッドの人間のメンバーではない'
echo 'PASS usage-wait answer top-up: 作者がエージェント、メンバーでない人、別のスクワッドのメンバーなら、行を書かず終了 1'

for text in '確認します' 'まだ利用枠を足していない' '> 利用枠を足した' '利用枠を足した？' '利用枠を足したら進めますか' '利用枠を足したら再開して' '明日利用枠を足したら' $'利用枠を足した\nお願いします' '利用枠を足しました、お願いします' '利用枠を足した。。' ''; do
	topup_setup "$text"
	run_answer planner 利用枠を足した ans1
	topup_expect_rejected '肯定の文に丸ごと合わない'
done
echo 'PASS usage-wait answer top-up: 確認・否定・引用・質問・条件付き・複数行・余分な語の返事は、行を書かず終了 1'

jq '. as $all | ($all | map(select(.id == "planner")) | first) as $base | $all + [
	["code-reviewer", "gpt-6.2-sol"], ["ux-reviewer", "claude-fable-5-2"]
	| . as [$role, $model] | $base + {id: $role, name: ("demo-" + $role + "-test"), model: $model}]' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
answer_setup none
set_roster ux-reviewer orchestrator
usage 20 $((now + 100000)) 10 $((now + 3600)) 10 $((now + 100000)) true
set_models "$(fable_row 100 $((now + 5000)))"
run_answer review 待つ ans1
expect_status 0
expect_out "$(answer_line 待つ "$answer_t" $((now + 5000)) '上限に達した枠: Claude Fable 週 100%')"
answer_setup none
set_roster code-reviewer orchestrator
usage 20 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
run_answer review 待つ ans1
expect_status 0
[[ $(<"$test_dir/out") == *'上限に達した枠: Codex は利用不可'* ]] || fail "Codex の利用不可を記録していない: $(<"$test_dir/out")"
echo 'PASS usage-wait answer: 工程 review は、ロールの一覧のロールが使うモデルの週の枠と Codex の利用不可も見る'
