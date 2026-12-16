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

answer_setup near 7200
: >"$test_dir/calls.jsonl"
for bad in '' 'planner' 'planner 待つ' 'planner 中くらい ans1' 'review 待つ ans1' 'planner 待つ ans1 余分'; do
	status=0
	# shellcheck disable=SC2086
	(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash monitor/squad-usage-wait answer test-issue $bad) >"$test_dir/out" 2>"$test_dir/err" || status=$?
	expect_status 1
	grep -qF '使い方: squad-usage-wait' "$test_dir/err"
done
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS usage-wait answer: 工程・判断・引数が不正なら、CLI を呼ばずに終了 1'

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
