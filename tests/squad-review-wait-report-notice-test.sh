#!/usr/bin/env bash
# 数えない行のある依頼（字下げした返事を待つ役: など）に役が返したとき、report が結果を P に付けて、候補ごとの名乗りと知らせを書くことを確認する。
# 場面は docs/comment-line-reading.md の「結果を付ける回」「知らせの形」「名乗りと待ちの期限」「入力と信頼の表」と場面のテスト。
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"

printf '/note\nqa result\n' >"$test_dir/result.md"
both='result:a:r1:3'

# 初めの依頼だけが読めない: 結果は P に付いて 1 回だけ書かれ、どの回も完了しない。名乗りは見えて、知らせを書く。待ちは 1 回、決める流れには進まない。
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
expect_no_decide
[[ $(slept) == 20 && $(list_count) == 3 ]] || { printf '待ちは 20 秒を 1 回、読み直しは 3 回: %s %s\n' "$(slept)" "$(list_count)" >&2; exit 1; }
echo 'PASS report: 初めの依頼が読めなければ、結果を P に付けて保存し、名乗りと知らせを書いて終了 0 になる'

# 未完の前の回があり、新しい依頼が読めない: 結果は P に付いて 1 回だけ書かれる。前の回の返事の組と status の判定は変わらない。
reset_calls
build_comments $both | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
before=$(bash "$script" status test-issue 2>/dev/null)
echo 0 >"$test_dir/list-count"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
expect_no_decide
# 結果を足した一覧でも、前の回の status は変わらない（結果は前の回の返事に数えない）。
jq --slurpfile posted <(jq -s '.' "$test_dir/posted.jsonl") --slurpfile comments "$test_dir/comments.json" -n '$comments[0]' >/dev/null
with_raw posted-1 "$b" agent 11 $'/note\nqa result\n\n返事の回: bad-record\n' <"$test_dir/comments.json" >"$test_dir/comments.json.new"
mv "$test_dir/comments.json.new" "$test_dir/comments.json"
after=$(bash "$script" status test-issue 2>/dev/null)
[[ $before == "$after" ]] || { printf 'status が変わった:\n%s\n%s\n' "$before" "$after" >&2; exit 1; }
echo 'PASS report: 未完の前の回があっても、読めない新しい依頼 P に結果を付け、前の回の判定は変わらない'

# 前の回への遅れた返事: 結果はその回に付き、decide は流れず、終了 0。
reset_calls
build_comments $both | with_raw round2 orchestrator agent 20 "返事を待つ役: [@qa](mention://agent/$b)" >"$test_dir/comments.json"
run_report round
expect_exit 0
assert_jq -s 'length == 1 and .[0].body == "/note\nqa result\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
expect_no_decide
[[ $(<"$test_dir/error") == *'前の回（round）に付けて保存しました'* && $(<"$test_dir/error") == *round2* ]] || { echo '前の回への案内がない' >&2; exit 1; }
echo 'PASS report: 前の回への遅れた返事は、その回に付けて保存し、decide は流さず終了 0 になる'

# 結果のファイルに閉じない囲みがある: 書かずに終了 1 にし、行と理由を出す。
reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n結果\n```\nfoo\n' >"$test_dir/result.md"
run_report round
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && $(<"$test_dir/error") == *'6 行目'* && $(<"$test_dir/error") == *閉じない囲み* ]] || { printf '書かずに行と理由を出す: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: 結果に閉じない囲みがあれば、書かずに終了 1 で行と理由を出す'

# 結果の頭が、正式な行と引用の両方にある: 書く。
reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n確認したコミット: abc\n> 確認したコミット: def\n' >"$test_dir/result.md"
run_report round
expect_exit 0
assert_jq -s '.[0].body == "/note\n確認したコミット: abc\n> 確認したコミット: def\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
printf '/note\nqa result\n' >"$test_dir/result.md"
echo 'PASS report: 結果の頭が正式な行と引用の両方にあっても、結果を書く'

# 15-1: 人間のコメント、役の結果、確認するコミット: だけが字下げの依頼の 3 件とも、ID・行・理由が標準エラーに出る。知らせは 3 件目だけ。
reset_calls
build_comments $both |
	with_raw human-note member-x member 5 "  返事を待つ役: [@qa](mention://agent/$b)" |
	with_raw role-result agent-a agent 6 $'/note\n結果\n  確認したコミット: abc\n返事の回: round' |
	with_raw round3 orchestrator agent 10 "返事を待つ役: [@qa](mention://agent/$b)
  確認するコミット: abc" >"$test_dir/comments.json"
nominated_at_3 round3 round3
run_report round3
expect_exit 0
for row in "human-note 1 行目: ${reason}" "role-result 3 行目: ${reason}" "round3 2 行目: ${reason}"; do
	[[ $(<"$test_dir/error") == *"数えない行: ${row}"* ]] || { printf '標準エラーに「%s」がない: %s\n' "$row" "$(<"$test_dir/error")" >&2; exit 1; }
done
expect_notice_posts round3 round3 "2:${reason}"
echo 'PASS report: 人間のコメント・役の結果・字下げの依頼の数えない行を標準エラーに出し、知らせは 3 件目だけに書く'

# 15-2: 1 つのコメントに理由の違う数えない行が 2 つあり、2 つの役が同時に返す。知らせは 1 つで、2 つの行が 1 回ずつ載る。
two_body="${bad_body}
> 返事を待つ役: [@qa](mention://agent/$b)"
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$two_body" >"$test_dir/comments.json"
quote_reason=$(jq -r '.[] | select(.line == 3) | .reason' <<<"$(bash "$script" status test-issue 2>&1 >/dev/null | sed -n 's/^数えない行: bad-record 3 行目: \(.*\)$/[{"line":3,"reason":"\1"}]/p' | head -n 1)")
[[ -n $quote_reason && $quote_reason != "$reason" ]] || { echo '2 行目と 3 行目の理由が違う' >&2; exit 1; }
echo 0 >"$test_dir/list-count"
# a が先に名乗って知らせを書き、b は読み直しでそれを見て書かない。
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" |
	with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.3.json"
notice_var bad-record a-result "2:${reason}" "3:${quote_reason}"
with_raw a-notice "$a" agent 13 "$notice_value" run-a-result <"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
run_report bad-record
expect_exit 0
assert_jq -s 'length == 2 and .[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n"' "$test_dir/posted.jsonl"
# a の知らせが候補の今の行の一部しか載せていなければ、知らせ済みにしない。b が引き継いで、2 つの行を 1 回ずつ載せた知らせを書く。
reset_calls
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" |
	with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.3.json"
notice_var bad-record a-result "2:${reason}"
with_raw a-notice "$a" agent 13 "$notice_value" run-a-result <"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
cp "$test_dir/comments.4.json" "$test_dir/comments.5.json"
cp "$test_dir/comments.4.json" "$test_dir/comments.json.late"
run_report bad-record
expect_exit 0
notice_var bad-record posted-1 "2:${reason}" "3:${quote_reason}"
assert_jq -s --arg notice "$notice_value" 'length == 3 and .[2].body == $notice' "$test_dir/posted.jsonl"
echo 'PASS report: 理由の違う 2 つの行を持つ候補の知らせは 1 つで、各行が 1 回ずつ載る。一部の行だけの知らせは知らせ済みにしない'

# 15-3: 最後の役の結果のあと、読み直しの前に足された候補にも知らせが書かれ、notice が 知らせ: 確認した と ID・行・理由を出す。
reset_calls
build_comments $both >"$test_dir/comments.1.json"
build_comments $both | with_raw late orchestrator agent 15 "$bad_body" >"$test_dir/comments.2.json"
cp "$test_dir/comments.2.json" "$test_dir/comments.json"
nominated_at_3 late round "$test_dir/comments.2.json" 17
run_report round
expect_exit 0
expect_notice_posts round late "${bad_line}:${reason}"
notice_var late posted-1 "${bad_line}:${reason}"
with_raw n-late "$b" agent 18 "$notice_value" run-posted-1 <"$test_dir/comments.3.json" >"$test_dir/comments.json"
confirmed=$(bash "$script" notice test-issue n-late)
[[ $confirmed == $'知らせ: 確認した\n'"数えない行: late ${bad_line} 行目: ${reason}"$'\n保存した結果: posted-1' ]] || { printf 'notice の出力が違う: %s\n' "$confirmed" >&2; exit 1; }
echo 'PASS report: 結果のあと読み直しの前に足された候補にも知らせを書き、notice が確認した・ID・行・理由を出す'

# 知らせ済みの候補には書かない。今の行をすべて載せた知らせが、同じ実行の結果を指して候補より後にあるとき。
reset_calls
notice_var bad-record a-result "${bad_line}:${reason}"
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" |
	with_result a-result "$a" 11 | with_raw a-notice "$a" agent 12 "$notice_value" run-a-result >"$test_dir/comments.json"
run_report bad-record
expect_exit 0
assert_jq -s 'length == 1 and .[0].body == "/note\nqa result\n\n返事の回: bad-record\n"' "$test_dir/posted.jsonl"
[[ -z $(slept) ]] || { echo '知らせ済みなら待たない' >&2; exit 1; }
# 名乗りがあるだけでは、知らせ済みにしない。
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" | with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
assert_jq -s 'length == 3 and (.[2].body | startswith("[@demo-squad]"))' "$test_dir/posted.jsonl"
echo 'PASS report: 知らせ済みの候補には書かず、名乗りがあるだけでは知らせ済みにしない'

# 知らせるスクワッド: 担当がスクワッドならそのスクワッド。そうでなければ P か数える最新の回から決め、決まらなければ何も書かず終了 1。
other_squad() {
	jq '. + [.[0] + {id: "squad-other", name: "other-squad", leader_id: "other-leader", archived_at: null}]' "$test_dir/squads.base.json" >"$test_dir/squads.json"
}
reset_calls
other_squad
set_assignee squad squad-other
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
with_claim posted-2 "$b" 12 bad-record squad-other posted-1 <"$test_dir/comments.json" >"$test_dir/comments.3.json"
run_report bad-record
expect_exit 0
assert_jq -s '.[1].body == "/note\n数えない行の知らせ: bad-record squad-other\n" and (.[2].body | startswith("[@other-squad](mention://squad/squad-other) 数えない行があります（bad-record、1 行）。\n"))' "$test_dir/posted.jsonl"
# 担当がスクワッドでないときは、P の作者をリーダーとするスクワッドに知らせる。
reset_calls
set_assignee agent agent-a
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
# P の作者がどのスクワッドのリーダーでもなく、数える回もなければ、何も書かず終了 1 になる。
reset_calls
set_assignee agent agent-a
printf '[]\n' | with_raw bad-record stranger agent 10 "$bad_body" >"$test_dir/comments.json"
run_report bad-record
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && -z $(slept) ]] || { printf '知らせる先が決まらなければ何も書かない: %s\n' "$(<"$test_dir/posted.jsonl")" >&2; exit 1; }
echo 'PASS report: 知らせるスクワッドは、担当がスクワッドならそのスクワッド、そうでなければ P から決め、決まらなければ何も書かず終了 1 になる'

# 書いた実行が不明な知らせは、候補と結果が合っていても知らせ済みと数えない。
for value in null '""' '"  "'; do
	reset_calls
	notice_var bad-record a-result "${bad_line}:${reason}"
	printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" |
		with_result a-result "$a" 11 | with_raw a-notice "$a" agent 12 "$notice_value" run-a-result |
		jq --argjson value "$value" 'map(if .id == "a-notice" then .source_task_id = $value else . end)' >"$test_dir/comments.json"
	nominated_at_3 bad-record bad-record
	run_report bad-record
	expect_exit 0
	expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
	expect_no_decide
done
echo 'PASS report: 前の知らせの実行 ID が null・空文字列・空白だけでも、止まらずに新しい知らせを書く'
