#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset

list_reads() { cat "$test_dir"/list-reads-* 2>/dev/null | wc -l | tr -d ' '; }
list_offsets() { jq -sc '[.[] | select(.[0] == "issue" and .[1] == "list" and index("--limit") and (index("--metadata") | not)) | .[index("--offset") + 1]]' "$test_dir/calls.jsonl"; }

answer_setup near 7200
set_all task-old:DEMO-1:$now
run_answer planner 進める ans1
expect_status 0
assert_jq -s '[.[] | select(.[0] == "issue" and .[1] == "list")] | length > 0 and all(.[]; . as $c | ($c | index("--sort")) as $s | ($c | index("--direction")) as $d | $s != null and $c[$s + 1] == "created_at" and $d != null and $c[$d + 1] == "asc")' "$test_dir/calls.jsonl"
echo 'PASS usage-wait list: 一覧を、作成順（--sort created_at --direction asc）で読む'

answer_setup near 7200
page1=()
page2=()
for i in $(seq 1 100); do page1+=("task-$i:DEMO-$i:$now"); done
for i in $(seq 100 102); do page2+=("task-$i:DEMO-$i:$now"); done
list_total=102
set_all_page 0 true "${page1[@]}"
set_all_page 99 false "${page2[@]}"
unset list_total
head -c 12000 /dev/zero | tr '\0' a >"$test_dir/pad.txt"
jq --rawfile pad "$test_dir/pad.txt" '.issues |= map(.description = $pad)' "$test_dir/issue-list-all-0.json" >"$test_dir/pad.tmp"
mv "$test_dir/pad.tmp" "$test_dir/issue-list-all-0.json"
[[ $(wc -c <"$test_dir/issue-list-all-0.json") -gt 1048576 ]]
head -c 140000 /dev/zero | tr '\0' b >"$test_dir/bigbody.txt"
add_task_comment comments-task-50.json agent orchestrator old1 $((answer_t - 1000)) "$(answer_line 待つ $((answer_t - 1000)) $((now + 5000)))"
jq --rawfile big "$test_dir/bigbody.txt" '.[0].content += "\n" + $big' "$test_dir/comments-task-50.json" >"$test_dir/pad.tmp"
mv "$test_dir/pad.tmp" "$test_dir/comments-task-50.json"
[[ $(wc -c <"$test_dir/comments-task-50.json") -gt 131072 ]]
run_answer planner 進める ans1
expect_status 0
[[ $(list_offsets) == '["0","99","0","99"]' ]]
assert_jq -s '[.[] | select(.[0] == "issue" and .[1] == "comment" and .[2] == "list" and .[3] != "test-issue") | .[3]] as $ids | ($ids | length) == 204 and ($ids | unique | length) == 102' "$test_dir/calls.jsonl"
assert_jq -s '[.[] | select(.issue != "test-issue") | .issue] == ["task-50"]' "$test_dir/posted-comments.jsonl"
assert_no_rejected_calls
echo 'PASS usage-wait list: 102 件を offset 0 と 99 で 1 件重ねて読み、重なった 1 件を 1 度だけ数える。1MB を超えるページと 131,072 バイト以上の記録も、引数に渡さずに読む'

paged_setup() {
	answer_setup near 7200
	list_total=3
	set_all_page 0 true task-a:DEMO-1:$now task-b:DEMO-2:$now
	set_all_page 1 false task-b:DEMO-2:$now task-c:DEMO-3:$now
	unset list_total
}
paged_bad() {
	local suffix=$1 more=$2 total=$3
	shift 3
	list_total=$total
	write_all "$test_dir/issue-list-all-$suffix.json" "$more" "$@"
	unset list_total
}
paged_setup
paged_bad 1-1 false 3 task-x:DEMO-9:$now task-c:DEMO-3:$now
run_answer planner 進める ans1
expect_status 0
[[ $(list_reads) == 6 ]]
paged_setup
paged_bad 1-1 false 3 task-b:DEMO-2:$now task-a:DEMO-1:$now
run_answer planner 進める ans1
expect_status 0
[[ $(list_reads) == 6 ]]
paged_setup
paged_bad 1-1 false 4 task-b:DEMO-2:$now task-c:DEMO-3:$now
run_answer planner 進める ans1
expect_status 0
[[ $(list_reads) == 6 ]]
paged_setup
list_total=3
write_all "$test_dir/issue-list-all-0-1.json" true task-a:DEMO-1:$now
unset list_total
run_answer planner 進める ans1
expect_status 0
[[ $(list_reads) == 5 ]]
echo 'PASS usage-wait list: 境目の ID・重複・total・2 件未満のずれは、捨てて読み直し、そろえば進む'

answer_setup near 7200
list_total=9
set_all task-a:DEMO-1:$now
unset list_total
run_answer planner 進める ans1
expect_status 1
expect_no_write
[[ $(list_reads) == 3 ]]
grep -qF 'タスクの一覧を 3 回読んでも、そろわなかった' "$test_dir/err"
echo 'PASS usage-wait list: 3 回読んでもそろわなければ、何も書かずに終了 1'

wait_setup 100000
set_marked task-old:DEMO-1
jq '.total = 5' "$test_dir/issue-list.json" >"$test_dir/pad.tmp"
mv "$test_dir/pad.tmp" "$test_dir/issue-list.json"
run planner
expect_status 1
[[ $(wakeup_count) == 0 ]]
grep -qF 'タスクの一覧を 3 回読んでも、そろわなかった' "$test_dir/err"
assert_jq -s '[.[] | select(.[0] == "issue" and .[1] == "list" and index("--metadata"))] | length == 3' "$test_dir/calls.jsonl"
echo 'PASS usage-wait list: pick が読むマークのある一覧がそろわなければ、再開の予約を置かずに終了 1'
