#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"
source "$test_dir/monitor/squad-cli-lib"

trigger=fixture-id-000013
run_id=fixture-id-000014
other_run=fixture-id-000099
mismatch_line() { printf '返信先: 合わない 親: %s きっかけ: %s まとめて届いた: %s\n' "$1" "$trigger" "$2"; }

check_parent() {
	local expected_status=$1 expected_out=$2 parent=$3 status=0 out
	out=$(squad_cli_reply_parent test-issue "$parent" 2>"$test_dir/parent-err") || status=$?
	[[ $status == "$expected_status" && $out == "$expected_out" ]] || {
		printf '終了 %s・出力「%s」を期待したが、終了 %s・出力「%s」だった\n' "$expected_status" "$expected_out" "$status" "$out" >&2
		exit 1
	}
}

write_runs() {
	{
		run_fixture "$a" running "$round_ts" '' "$trigger" | jq --arg id "$run_id" '.id = $id'
		run_fixture "$a" completed "$round_ts" '' previous | jq --arg id "$other_run" '.id = $id'
	} | jq -s '.' >"$test_dir/runs.json"
}

round_ts=$((now - 120))

reset_calls
write_runs
check_parent 0 '' "$trigger"
check_parent 0 '' unrelated
echo 'PASS reply-parent: 実行の ID がない人の実行は、どの親でも照らさない'

for invalid in 'bad id' '' ; do
	reset_calls
	write_runs
	MULTICA_TASK_ID=$invalid check_parent 0 '' unrelated
done
export MULTICA_TASK_ID=$run_id
echo 'PASS reply-parent: squad-task-id が実行の ID を出せないときは照らさない'

reset_calls
write_runs
echo 'issue runs test-issue' >"$test_dir/fail"
check_parent 0 '' unrelated
rm -f "$test_dir/fail"
echo 'PASS reply-parent: 実行の一覧を読めないときは照らさない'

reset_calls
write_runs
MULTICA_TASK_ID=fixture-id-000077 check_parent 0 '' unrelated
echo 'PASS reply-parent: 一覧に今の実行がないときは照らさない'

reset_calls
write_runs
jq 'map(.trigger_comment_id = null)' "$test_dir/runs.json" >"$test_dir/runs.next.json"
mv "$test_dir/runs.next.json" "$test_dir/runs.json"
check_parent 0 '' unrelated
echo 'PASS reply-parent: きっかけのない実行は照らさない'

for shape in '[1,2]' '"text"' '{"a":"b"}' '["ok",null]'; do
	reset_calls
	write_runs
	jq --argjson shape "$shape" 'map(. + {coalesced_comment_ids: $shape})' "$test_dir/runs.json" >"$test_dir/runs.next.json"
	mv "$test_dir/runs.next.json" "$test_dir/runs.json"
	check_parent 0 '' unrelated
done
echo 'PASS reply-parent: まとめて届いたコメントが文字列の配列でない実行は照らさない'

reset_calls
write_runs
check_parent 0 '' ''
check_parent 0 '' "$trigger"
check_parent 5 "$(mismatch_line unrelated なし)" unrelated
echo 'PASS reply-parent: まとめて届いたコメントの欄がない実行は、空として照らす'

reset_calls
write_runs
jq 'map(. + {coalesced_comment_ids: []})' "$test_dir/runs.json" >"$test_dir/runs.next.json"
mv "$test_dir/runs.next.json" "$test_dir/runs.json"
check_parent 0 '' "$trigger"
check_parent 5 "$(mismatch_line unrelated なし)" unrelated
echo 'PASS reply-parent: まとめて届いたコメントが空の配列の実行は、きっかけだけを通す'

reset_calls
{
	coalesced_run '["merged-1","merged-2"]' "$a" running "$round_ts" '' "$trigger" | jq --arg id "$run_id" '.id = $id'
	run_fixture "$a" completed "$round_ts" '' previous | jq --arg id "$other_run" '.id = $id'
} | jq -s '.' >"$test_dir/runs.json"
check_parent 0 '' "$trigger"
check_parent 0 '' merged-1
check_parent 0 '' merged-2
check_parent 5 "$(mismatch_line unrelated merged-1,merged-2)" unrelated
check_parent 5 "$(mismatch_line previous merged-1,merged-2)" previous
check_parent 0 '' ''
MULTICA_TASK_ID=$other_run check_parent 5 "$(printf '返信先: 合わない 親: unrelated きっかけ: previous まとめて届いた: なし')" unrelated
echo 'PASS reply-parent: きっかけとまとめて届いたコメントを通し、ほかは合わない行を出して 5 を返す'

reject_file="$test_dir/reject.txt"
check_rejected() {
	local expected=$1 text=$2 out status=0
	printf '%s' "$text" >"$reject_file"
	out=$(squad_cli_reply_rejected "$reject_file") || status=$?
	if [[ -z $expected ]]; then
		[[ $status == 1 && -z $out ]] || { printf '拒否と読んではいけない: %s\n' "$text" >&2; exit 1; }
	else
		[[ $status == 0 && $out == "$expected" ]] || { printf '「%s」を期待したが「%s」（終了 %s）: %s\n' "$expected" "$out" "$status" "$text" >&2; exit 1; }
	fi
}
uuid=$(printf '%s-%s-%s-%s-%s' 0123abcd 4567 89ef 0123 456789ABCDEF)
check_rejected "$uuid" "Error: 409 parent_id X is not a comment this task may reply under; set parent_id (--parent) to $uuid or a coalesced comment id"
check_rejected "$uuid" "Error: 409 comment-triggered tasks cannot create top-level comments; set parent_id (--parent) to $uuid or a coalesced comment id"$'\n'
check_rejected "$uuid" $'first line\ncomment-triggered tasks cannot create top-level comments; set parent_id (--parent) to '"$uuid"$'\nlast'
check_rejected "$uuid" "is not a comment this task may reply under; set parent_id (--parent) to $uuid"
check_rejected '' 'squad leader recorded no_action; comments are not allowed for this task'
check_rejected '' 'CLI mock comment add failure'
check_rejected '' ''
check_rejected '' 'is not a comment this task may reply under; set parent_id (--parent) to '
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent) to ${uuid:0:35} or a coalesced comment id"
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent) to ${uuid}0 or a coalesced comment id"
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent) to ${uuid}, or a coalesced comment id"
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent) to 0123abcd-4567-89ef-0123-456789abcdeg or a coalesced comment id"
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent) to $uuid.*"
check_rejected '' "is not a comment this task may reply under; set parent_id (--parent)  to $uuid or a coalesced comment id"
echo 'PASS reply-rejected: 2 つの拒否の文から示された親を UUID の形で取り出し、ほかの失敗や崩れた ID は拒否と読まない'

reset_calls
printf 'body\n' >"$test_dir/post-body.md"
out=$(squad_cli_reply_post test-issue some-parent "$test_dir/post-body.md" --idempotency-key key-1)
[[ $(jq -r .id <<<"$out") == posted-1 ]]
assert_jq -s 'length == 1 and .[0].args[5] == "some-parent" and (.[0].args | index("--idempotency-key") != null)' "$test_dir/posted.jsonl"
echo 'PASS reply-post: 成功は応答をそのまま返し、親と追加の引数を渡す'

reset_calls
printf '%s' "Error: 409 parent_id some-parent is not a comment this task may reply under; set parent_id (--parent) to $uuid or a coalesced comment id" >"$test_dir/reject-add"
status=0
out=$(squad_cli_reply_post test-issue some-parent "$test_dir/post-body.md" 2>"$test_dir/post-err") || status=$?
[[ $status == 5 && $out == "返信先: 拒否 親: some-parent 示された親: $uuid" ]]
[[ $(<"$test_dir/post-err") == *"$uuid"* ]]
[[ $(jq -s length "$test_dir/rejected.jsonl") == 1 && $(jq -s length "$test_dir/posted.jsonl") == 0 ]]
echo 'PASS reply-post: 返信先の拒否は 5 と拒否の行を返し、標準エラーに元の文を残す'

reset_calls
printf '%s' 'squad leader recorded no_action; comments are not allowed for this task' >"$test_dir/reject-add"
status=0
out=$(squad_cli_reply_post test-issue some-parent "$test_dir/post-body.md" 2>"$test_dir/post-err") || status=$?
[[ $status == 1 && -z $out && $(<"$test_dir/post-err") == *'no_action'* ]]
rm -f "$test_dir/reject-add"
echo 'PASS reply-post: 返信先と関係のない失敗は、そのままの終了コードで返す'

reset_calls
echo 'issue comment add' >"$test_dir/fail"
status=0
out=$(squad_cli_reply_post test-issue some-parent "$test_dir/post-body.md" 2>"$test_dir/post-err") || status=$?
[[ $status == 1 && -z $out && $(<"$test_dir/post-err") == 'CLI mock failure' ]]
echo 'PASS reply-post: CLI の失敗の標準エラーを返す'
