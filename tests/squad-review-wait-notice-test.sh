#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

counted_candidate="返事を待つロール: [@qa](mention://agent/$b)"
hidden_candidate="  返事を待つロール: [@qa](mention://agent/$b)"
saved_result=$'/note\n確認の結果\n返事の回: round'
notice_body=$'[@demo-squad](mention://squad/squad-test) 数えない行があります（bad-record、1 行）。\n数えない行: bad-record 1 行目: 行頭の空白か書式文字\n保存した結果: saved\n\n結果は、きっかけの依頼に付けて保存しました。\n返したロール: qa'
old_notice_body=$'[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（bad-record 1 行目: 行頭の空白か書式文字）。\n読めない制御記録: bad-record 1 行目: 行頭の空白か書式文字\n保存した結果: saved'

reset_calls
build_comments \
	| with_raw bad-record orchestrator agent 5 "$hidden_candidate" \
	| with_raw saved "$b" agent 6 "$saved_result" \
	| with_raw trigger "$b" agent 7 "$notice_body" run-saved \
	>"$test_dir/notice-base.json"

run_notice() {
	local expect=$1 code=0
	shift
	bash "$script" notice "$@" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	if [[ $code != "$expect" ]]; then
		printf '終了 %s を期待したが %s\n標準出力: %s\n標準エラー: %s\n' "$expect" "$code" \
			"$(<"$test_dir/output")" "$(<"$test_dir/error")" >&2
		exit 1
	fi
	[[ ! -s $test_dir/posted.jsonl && -z $(slept) ]]
}

check_output() {
	local actual
	actual=$(<"$test_dir/output")
	[[ $actual == "$1" ]] || { printf '期待: %s\n実際: %s\n' "$1" "$actual" >&2; exit 1; }
}

cp "$test_dir/notice-base.json" "$test_dir/comments.json"
confirmed=$'知らせ: 確認した\n数えない行: bad-record 1 行目: 行頭の空白か書式文字\n保存した結果: saved'
run_notice 0 test-issue trigger
check_output "$confirmed"
set_assignee member human
run_notice 0 test-issue trigger
check_output "$confirmed"
echo 'PASS notice: 候補の今の行と理由・保存した結果を、知らせの本文でなくタスクのコメントから出す'

reset_calls
jq 'map(if .id == "trigger" then .content |= sub("bad-record 1 行目: 行頭の空白か書式文字"; "bad-record 77 行目: 別の理由") else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output "$confirmed"
echo 'PASS notice: 知らせの本文に書かれた行番号と理由は写さない'

with_raw late-candidate orchestrator agent 6 "$hidden_candidate" <"$test_dir/notice-base.json" |
	jq 'map(select(.id != "bad-record")) | map(if .id == "trigger" then .content |= gsub("bad-record"; "late-candidate") else . end)' \
	>"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output $'知らせ: 確認した\n数えない行: late-candidate 1 行目: 行頭の空白か書式文字\n保存した結果: saved'
echo 'PASS notice: 候補が結果より後でも、知らせより前なら確認できる'

jq 'map(if .id == "bad-record" then .content = "  返事を待つロール: [@qa](mention://agent/'"$b"')\n  返事を待つロール: [@qa](mention://agent/'"$b"')" else . end)
	| map(if .id == "trigger" then .content |= sub("数えない行: bad-record 1 行目: 行頭の空白か書式文字"; "数えない行: bad-record 1 行目: 行頭の空白か書式文字\n数えない行: bad-record 2 行目: 行頭の空白か書式文字") else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output $'知らせ: 確認した\n数えない行: bad-record 1 行目: 行頭の空白か書式文字\n数えない行: bad-record 2 行目: 行頭の空白か書式文字\n保存した結果: saved'
echo 'PASS notice: 候補の round と record の行を行ごとに出す'

reset_calls
jq --arg body "$counted_candidate" 'map(if .id == "bad-record" then .content = $body else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'

with_raw newer-round orchestrator agent 10 "$counted_candidate" <"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'

jq 'map(select(.id != "bad-record"))' "$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'
echo 'PASS notice: 同じ依頼を直したときや、候補が最新の回の行から外れたとき、候補が一覧にないときは解消済み'

jq --arg body "$old_notice_body" 'map(if .id == "trigger" then .content = $body else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'
jq --arg body "$old_notice_body" 'map(if .id == "trigger" then .content = $body else . end)
	| map(if .id == "bad-record" then .content = "'"$counted_candidate"'" else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'
old_reject() {
	jq --arg body "$old_notice_body" "map(if .id == \"trigger\" then .content = \$body else . end) | $1" \
		"$test_dir/notice-base.json" >"$test_dir/comments.json"
	run_notice 3 test-issue trigger
	[[ $(<"$test_dir/output") == '知らせ: 確認できない（'*'）' && ! -s $test_dir/error ]]
}
old_reject 'map(if .id == "trigger" then .author_type = "member" else . end)'
old_reject 'map(if .id == "trigger" then .author_id = "orchestrator" else . end)'
old_reject 'map(if .id == "trigger" then .content += "\n返事の回: round" else . end)'
old_reject 'map(if .id == "trigger" then .content |= sub("squad/squad-test"; "squad/other") else . end)'
old_reject 'map(if .id == "trigger" then .content |= sub("読めない制御記録で止まりました"; "返事がそろいました") else . end)'
echo 'PASS notice: 前の形の知らせは解消済みを返し、作者・結果・宛先・1 行目が合わなければ終了 3'

execution_error='知らせ: 確認できない（保存した結果を実行に結び付けられない）'
with_result replacement "$b" 6 <"$test_dir/notice-base.json" |
	jq 'map(if .id == "trigger" then .content |= sub("保存した結果: saved"; "保存した結果: replacement") else . end)' \
	>"$test_dir/comments.json"
run_notice 3 test-issue trigger
check_output "$execution_error"
echo 'PASS notice: 同じ作者でも別の実行の結果を指す知らせは終了 3'

with_raw repeated "$b" agent 9 "$saved_result" run-saved <"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 3 test-issue trigger
check_output "$execution_error"
echo 'PASS notice: 同じ実行に結果が 2 件あれば終了 3'

touch "$test_dir/allow-missing-fields"
for id in trigger saved; do
	jq --arg id "$id" 'map(if .id == $id then del(.source_task_id) else . end)' \
		"$test_dir/notice-base.json" >"$test_dir/comments.json"
	run_notice 3 test-issue trigger
	check_output "$execution_error"
done
echo 'PASS notice: 通知か結果の実行 ID がなければ終了 3'

for value in null '""' '"  "'; do
	for id in trigger saved; do
		jq --arg id "$id" --argjson value "$value" 'map(if .id == $id then .source_task_id = $value else . end)' \
			"$test_dir/notice-base.json" >"$test_dir/comments.json"
		run_notice 3 test-issue trigger
		check_output "$execution_error"
	done
done
echo 'PASS notice: 通知か結果の実行 ID が null・空文字列・空白だけでも、欠けたときと同じ終了 3'

reject_notice() {
	reset_calls
	jq "$1" "$test_dir/notice-base.json" >"$test_dir/comments.json"
	run_notice 3 test-issue trigger
	[[ $(<"$test_dir/output") == '知らせ: 確認できない（'*'）' && ! -s $test_dir/error ]]
}
reject_notice 'map(if .id == "trigger" then .author_type = "member" else . end)'
reject_notice 'map(if .id == "trigger" then .author_id = "orchestrator" else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n返事の回: round" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("squad/squad-test"; "squad/other") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("数えない行があります"; "返事がそろいました") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n数えない行:"; "\n> 数えない行:") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n数えない行:"; "\n  数えない行:") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n数えない行: bad-record 1 行目: 行頭の空白か書式文字\n"; "\n") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n保存した結果:"; "\n```\n保存した結果:") | .content += "\n```" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n保存した結果: saved"; "") else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n保存した結果: saved" else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n数えない行: other-record 1 行目: 行頭の空白か書式文字" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("数えない行: bad-record 1 行目: 行頭の空白か書式文字"; "数えない行: bad-record") else . end)'
reject_notice 'map(if .id == "trigger" then .created_at = "2026-01-01T00:00:00Z" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("保存した結果: saved"; "保存した結果: foreign-id") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("保存した結果: saved"; "保存した結果: bad-record") else . end)'
reject_notice 'map(if .id == "saved" then .author_id = "'"$a"'" else . end)'
reject_notice 'map(if .id == "saved" then .content = "結果の行がない本文" else . end)'
reject_notice 'map(if .id == "saved" then .created_at = "2027-01-01T00:00:00Z" else . end)'
reject_notice 'map(select(.id != "trigger"))'
echo 'PASS notice: 作者・本文・宛先・時刻・候補と結果の ID の条件を外すと確認できない'

reset_calls
cp "$test_dir/notice-base.json" "$test_dir/comments.json"
for failure in 'issue comment list' 'squad list --output' 'issue get test-issue'; do
	printf '%s\n' "$failure" >"$test_dir/fail"
	run_notice 1 test-issue trigger
	[[ ! -s $test_dir/output && $(<"$test_dir/error") == 'CLI mock failure' ]]
done
rm "$test_dir/fail"
run_notice 2 test-issue
[[ ! -s $test_dir/output && $(<"$test_dir/error") == *'notice <タスク> <きっかけのコメント>'* ]]
run_notice 2 test-issue trigger extra
run_notice 2 test-issue ''
echo 'PASS notice: 読み取りの失敗は終了 1、使い方の誤りは終了 2'

reset_calls
printf '[]' >"$test_dir/runs.json"
build_comments result:a:r1:5 result:b:r2:6 >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments result:a:r1:5 result:b:r2:6 decide:b:posted-2:90 >"$test_dir/comments.json"
stop_list=$'返事の一覧:\n- code-reviewer: ✅、確認したコミット abc、コメント r1\n- qa: 読めない（欠けた行: マークの行）、コメント r2'
printf '次の依頼を決められません: 返事の結果が読めない: qa（欠けた行: マークの行）\n%s\n' "$stop_list" >"$test_dir/decide-out"
echo 3 >"$test_dir/decide-status"
printf '確認したコミット: abc\n✅ demo-qa-test: 結果です\n設計への指摘: なし' >"$test_dir/result.md"
bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"
stop_notice=$(jq -rs '[.[] | .body | select(startswith("[@"))] | if length == 1 then .[0] else error("知らせが 1 件でない") end' "$test_dir/posted.jsonl")
expected=$'[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: 返事の結果が読めない: qa（欠けた行: マークの行）\n\n成果物: 添付 orchestrator-review-stop.txt'
[[ $stop_notice == "$expected" ]] || { printf '期待した知らせ:\n%s\n実際の知らせ:\n%s\n' "$expected" "$stop_notice" >&2; exit 1; }
tail -n 3 "$test_dir/posted-attachment-3.txt" | diff - <(printf '%s\n' "$stop_list")
echo 'PASS report: 止まった理由を本文の 2 行目に、返事の一覧を添付に置く'

reset_calls
printf '[]' >"$test_dir/runs.json"
round_comments
with_raw res-sec "$a" agent 5 $'/note\n返事の回: round\n確認したコミット: abc\n❌ demo-code-reviewer-test: 指摘\n設計への指摘: なし' <"$test_dir/comments.json" \
	| with_raw hidden "$b" agent 6 $'/note\n```\n返事の回: round\n```' >"$test_dir/list-base.json"
cp "$test_dir/list-base.json" "$test_dir/comments.json"
before=$(bash "$script" status test-issue 2>"$test_dir/status-before")
[[ $before == *$'\n返事の一覧:\n- agent-a: ❌、確認したコミット abc、コメント res-sec\n- agent-b: 返っていない（数えない位置の 返事の回 の行: コメント hidden の 3 行目、囲み）' ]] \
	|| { printf '一覧が違う: %s\n' "$before" >&2; exit 1; }
with_raw noted-status orchestrator agent 20 "$before" <"$test_dir/list-base.json" \
	| with_raw noted-stop orchestrator agent 21 $'/note\n'"$stop_notice" \
	| with_raw noted-list orchestrator agent 22 $'/note\n'"${before#*$'\n\n'}"$'\n- demo-qa-test: 未実行、コメント res-qa' >"$test_dir/comments.json"
after=$(bash "$script" status test-issue 2>"$test_dir/status-after")
[[ $after == "$before" ]] || { printf '投稿で出力が変わった:\n%s\n%s\n' "$before" "$after" >&2; exit 1; }
[[ $(<"$test_dir/status-after") == "$(<"$test_dir/status-before")" && $(<"$test_dir/status-after") != *noted-* ]] \
	|| { printf '投稿した行が数えない行になった: %s\n' "$(<"$test_dir/status-after")" >&2; exit 1; }
state=$(squad_cli_control state "$(<"$test_dir/comments.json")" '["orchestrator"]' null)
jq -e '.returned == ["'"$a"'"] and .next_ids == [] and .claim_ids == [] and all(.uncounted[]; .id == "hidden")' <<<"$state" >/dev/null \
	|| { printf '投稿した行が数える行か数えない行になった: %s\n' "$state" >&2; exit 1; }
echo 'PASS status: status の出力と止まりの知らせを /note で投稿しても、数える行は増えず、数えない行の知らせも出ない'

reset_calls
printf '[]' >"$test_dir/runs.json"
round_comments
with_raw info-result "$a" agent 5 $'/note\n結果\n  確認したコミット: abc\n返事の回: round' <"$test_dir/comments.json" \
	| with_raw bad-round orchestrator agent 6 $'見直しの種類: 診断\n  返事を待つロール: [@qa](mention://agent/'"$b"')' >"$test_dir/info-comments.json"
cp "$test_dir/info-comments.json" "$test_dir/comments.json"
for pass in 1 2; do
	bash "$script" status test-issue >/dev/null 2>"$test_dir/status-$pass"
done
for pass in 1 2; do
	[[ $(<"$test_dir/status-$pass") != *'数えない行: info-result '* ]] \
		|| { printf '%s 回目に info の行が出た: %s\n' "$pass" "$(<"$test_dir/status-$pass")" >&2; exit 1; }
	[[ $(<"$test_dir/status-$pass") == *'数えない行: bad-round 2 行目: '* ]] \
		|| { printf '%s 回目に依頼の行が出ない: %s\n' "$pass" "$(<"$test_dir/status-$pass")" >&2; exit 1; }
done
echo 'PASS status: 結果のコメントの info の数えない行は 2 回実行しても標準エラーに出ず、依頼の行は毎回出る'
