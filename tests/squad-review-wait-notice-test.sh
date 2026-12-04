#!/usr/bin/env bash
# 読めない制御記録の知らせの確認。コメントと名簿は CLI のスタブから読む。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

candidate="返事を待つ役: [@qa](mention://agent/$b)"
saved_result=$'/note\n確認の結果\n返事の回: 未定（読めない依頼 bad-record）'
notice_body=$'[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（bad-record 99 行目: 投稿時の理由）。\n読めない制御記録: bad-record 99 行目: 投稿時の理由\n保存した結果: saved'

reset_calls
build_comments \
	| with_raw bad-record orchestrator agent 5 "$candidate"$'\n  字下げ' \
	| with_raw saved "$b" agent 6 "$saved_result" \
	| with_raw trigger "$b" agent 7 "$notice_body" run-saved \
	| with_raw other "$a" agent 8 "$saved_result" \
	| with_raw different "$a" agent 9 $'/note\n返事の回: 未定（読めない依頼 different-record）' \
	>"$test_dir/notice-base.json"

run_notice() { # 終了コード タスクとコメントの引数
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
confirmed=$'知らせ: 確認した\n読めない制御記録: bad-record 2 行目: 行頭の空白\n保存した結果: saved\nほかの保存した結果: other'
run_notice 0 test-issue trigger
check_output "$confirmed"
# スクワッドの担当でない場合も、認める最新の回から同じ宛先を決める。
set_assignee member human
run_notice 0 test-issue trigger
check_output "$confirmed"
echo 'PASS notice: 候補の行と理由・保存した結果・同じ候補へのほかの結果をタスクのコメントから出す'

reset_calls
jq --arg body "$candidate" 'map(if .id == "bad-record" then .content = $body else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'

with_raw newer-round orchestrator agent 10 "$candidate" <"$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'
echo 'PASS notice: 同じ依頼を直したときや、指すコメントが最新の回の候補から外れたときは解消済みを返す'

# 候補が一覧にないときは、保存結果の回の行か返信先でたどれることが必要。
jq 'map(select(.id != "bad-record"))' "$test_dir/notice-base.json" >"$test_dir/comments.json"
run_notice 0 test-issue trigger
check_output '知らせ: 解消済み'
jq 'map(select(.id != "bad-record") | if .id == "saved" then .content = "返事の回: round" else . end
	| if .id == "saved" or .id == "trigger" then .parent_id = null else . end)' \
	"$test_dir/notice-base.json" >"$test_dir/no-trace.json"
for reply in trigger saved; do
	jq --arg reply "$reply" 'map(if .id == $reply then .parent_id = "bad-record" else . end)' \
		"$test_dir/no-trace.json" >"$test_dir/comments.json"
	run_notice 0 test-issue trigger
	check_output '知らせ: 解消済み'
done
cp "$test_dir/no-trace.json" "$test_dir/comments.json"
run_notice 3 test-issue trigger
check_output '知らせ: 確認できない（候補がない）'
echo 'PASS notice: 一覧にない候補は保存結果か返信先に跡があれば解消済み、なければ終了 3'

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

# 欄が null・空文字列・空白だけでも、欠けたときと同じに、結果を実行に結び付けず終了 3 にする。
for value in null '""' '"  "'; do
	for id in trigger saved; do
		jq --arg id "$id" --argjson value "$value" 'map(if .id == $id then .source_task_id = $value else . end)' \
			"$test_dir/notice-base.json" >"$test_dir/comments.json"
		run_notice 3 test-issue trigger
		check_output "$execution_error"
	done
done
echo 'PASS notice: 通知か結果の実行 ID が null・空文字列・空白だけでも、欠けたときと同じ終了 3'

reject_notice() { # 1 つの条件を外す jq の式
	reset_calls
	jq "$1" "$test_dir/notice-base.json" >"$test_dir/comments.json"
	run_notice 3 test-issue trigger
	[[ $(<"$test_dir/output") == '知らせ: 確認できない（'*'）' && ! -s $test_dir/error ]]
}
reject_notice 'map(if .id == "trigger" then .author_type = "member" else . end)'
reject_notice 'map(if .id == "trigger" then .author_id = "orchestrator" else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n返事の回: round" else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n  字下げ" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("squad/squad-test"; "squad/other") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("読めない制御記録で止まりました"; "返事がそろいました") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n読めない制御記録:"; "\n> 読めない制御記録:") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("\n保存した結果:"; "\n```\n保存した結果:") | .content += "\n```" else . end)'
reject_notice 'map(if .id == "trigger" then .content += "\n保存した結果: saved" else . end)'
reject_notice 'map(if .id == "trigger" then .created_at = "2026-01-01T00:00:00Z" else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("読めない制御記録: bad-record"; "読めない制御記録: round") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("保存した結果: saved"; "保存した結果: foreign-id") else . end)'
reject_notice 'map(if .id == "trigger" then .content |= sub("保存した結果: saved"; "保存した結果: other") else . end)'
reject_notice 'map(if .id == "saved" then .content = "結果の行がない本文" else . end)'
reject_notice 'map(if .id == "saved" then .created_at = "2026-01-01T00:00:00Z" else . end)'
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
