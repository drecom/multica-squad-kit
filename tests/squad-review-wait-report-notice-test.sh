#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"

printf '/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n' >"$test_dir/result.md"
both='result:a:r1:3'

reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
expect_no_decide
[[ $(slept) == 20 && $(list_count) == 3 ]] || { printf '待ちは 20 秒を 1 回、読み直しは 3 回: %s %s\n' "$(slept)" "$(list_count)" >&2; exit 1; }
echo 'PASS report: 初めの依頼が読めなければ、結果を P に付けて保存し、名乗りと知らせを書いて終了 0 になる'

reset_calls
build_comments $both | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
before=$(bash "$script" status test-issue 2>/dev/null)
echo 0 >"$test_dir/list-count"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
expect_no_decide
jq --slurpfile posted <(jq -s '.' "$test_dir/posted.jsonl") --slurpfile comments "$test_dir/comments.json" -n '$comments[0]' >/dev/null
with_raw posted-1 "$b" agent 11 $'/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: bad-record\n' <"$test_dir/comments.json" >"$test_dir/comments.json.new"
mv "$test_dir/comments.json.new" "$test_dir/comments.json"
after=$(bash "$script" status test-issue 2>/dev/null)
[[ $before == "$after" ]] || { printf 'status が変わった:\n%s\n%s\n' "$before" "$after" >&2; exit 1; }
echo 'PASS report: 未完の前の回があっても、読めない新しい依頼 P に結果を付け、前の回の判定は変わらない'

reset_calls
build_comments $both | with_raw round2 orchestrator agent 20 "返事を待つロール: [@qa](mention://agent/$b)" >"$test_dir/comments.json"
run_report round
expect_exit 0
assert_jq -s 'length == 1 and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
expect_no_decide
[[ $(<"$test_dir/error") == *'前の回（round）に付けて保存しました'* && $(<"$test_dir/error") == *round2* ]] || { echo '前の回への案内がない' >&2; exit 1; }
echo 'PASS report: 前の回への遅れた返事は、その回に付けて保存し、decide は実行せず終了 0 になる'

reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n結果\n```\nfoo\n' >"$test_dir/result.md"
run_report round
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && $(<"$test_dir/error") == *'6 行目'* && $(<"$test_dir/error") == *閉じない囲み* ]] || { printf '書かずに行と理由を出す: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: 結果に閉じない囲みがあれば、書かずに終了 1 で行と理由を出す'

reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n確認したコミット: abc\n✅ demo-qa-test: 結果\n設計への指摘: なし\n> 確認したコミット: def\n' >"$test_dir/result.md"
run_report round
expect_exit 0
assert_jq -s '.[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: 結果\n設計への指摘: なし\n> 確認したコミット: def\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
printf '/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n' >"$test_dir/result.md"
echo 'PASS report: 結果の頭が正式な行と引用の両方にあっても、結果を書く'

reset_calls
build_comments $both |
	with_raw human-note member-x member 5 "  返事を待つロール: [@qa](mention://agent/$b)" |
	with_raw role-result agent-a agent 6 $'/note\n結果\n  確認したコミット: abc\n返事の回: round' |
	with_raw round3 orchestrator agent 10 "返事を待つロール: [@qa](mention://agent/$b)
  確認するコミット: abc" >"$test_dir/comments.json"
nominated_at_3 round3 round3
run_report round3
expect_exit 0
[[ $(<"$test_dir/error") == *"数えない行: round3 2 行目: ${reason}"* ]] || { printf '標準エラーに字下げの依頼の行がない: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
for id in human-note role-result; do
	[[ $(<"$test_dir/error") != *"数えない行: ${id} "* ]] || { printf '標準エラーに info の行 %s がある: %s\n' "$id" "$(<"$test_dir/error")" >&2; exit 1; }
done
expect_notice_posts round3 round3 "2:${reason}"
echo 'PASS report: 字下げの依頼の数えない行だけを標準エラーに出し、人間のコメントとロールの結果の行は出さず、知らせは 3 件目だけに書く'

two_body="${bad_body}
> 返事を待つロール: [@qa](mention://agent/$b)"
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$two_body" >"$test_dir/comments.json"
quote_reason=$(jq -r '.[] | select(.line == 3) | .reason' <<<"$(bash "$script" status test-issue 2>&1 >/dev/null | sed -n 's/^数えない行: bad-record 3 行目: \(.*\)$/[{"line":3,"reason":"\1"}]/p' | head -n 1)")
[[ -n $quote_reason && $quote_reason != "$reason" ]] || { echo '2 行目と 3 行目の理由が違う' >&2; exit 1; }
echo 0 >"$test_dir/list-count"
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" |
	with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.3.json"
notice_var bad-record a-result "2:${reason}" "3:${quote_reason}"
with_raw a-notice "$a" agent 13 "$notice_value" run-a-result <"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
run_report bad-record
expect_exit 0
assert_jq -s 'length == 2 and .[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n"' "$test_dir/posted.jsonl"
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

reset_calls
notice_var bad-record a-result "${bad_line}:${reason}"
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" |
	with_result a-result "$a" 11 | with_raw a-notice "$a" agent 12 "$notice_value" run-a-result >"$test_dir/comments.json"
run_report bad-record
expect_exit 0
assert_jq -s 'length == 1 and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: bad-record\n"' "$test_dir/posted.jsonl"
[[ -z $(slept) ]] || { echo '知らせ済みなら待たない' >&2; exit 1; }
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" | with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
assert_jq -s 'length == 3 and (.[2].body | startswith("[@demo-squad]"))' "$test_dir/posted.jsonl"
echo 'PASS report: 知らせ済みの候補には書かず、名乗りがあるだけでは知らせ済みにしない'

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
reset_calls
set_assignee agent agent-a
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record bad-record
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
reset_calls
set_assignee agent agent-a
printf '[]\n' | with_raw bad-record stranger agent 10 "$bad_body" >"$test_dir/comments.json"
run_report bad-record
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && -z $(slept) ]] || { printf '知らせる先が決まらなければ何も書かない: %s\n' "$(<"$test_dir/posted.jsonl")" >&2; exit 1; }
echo 'PASS report: 知らせるスクワッドは、担当がスクワッドならそのスクワッド、そうでなければ P から決め、決まらなければ何も書かず終了 1 になる'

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

reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n確認したこと: 依頼の範囲を使わず、ロールの指示のとおりに読んだ\n' >"$test_dir/result.md"
run_report round
expect_exit 0
[[ $(<"$test_dir/error") != *'数えない行:'* ]] || { printf '新しい書き方の文が数えない行に挙がった: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: 確認したことに依頼の範囲を使わず読んだと書いた結果は、数えない行に挙がらない'

reset_calls
build_comments $both >"$test_dir/comments.json"
printf '/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n  確認したコミット: 字下げ\n' >"$test_dir/result.md"
build_comments $both | with_raw posted-1 "$b" agent 11 $'/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n  確認したコミット: 字下げ\n\n返事の回: round\n' >"$test_dir/comments.2.json"
cp "$test_dir/comments.2.json" "$test_dir/comments.json"
build_comments $both >"$test_dir/comments.1.json"
nominated_at_3 round round "$test_dir/comments.2.json" 17
run_report round
expect_exit 0
own_lines=$(grep -c '^数えない行: ' "$test_dir/error" || true)
[[ $own_lines == 1 && $(<"$test_dir/error") == *'数えない行: posted-1 '* ]] || { printf '自分が投稿した結果の info の行は 1 回だけ出る: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: 自分が投稿した結果の info の数えない行は、その実行の標準エラーに 1 回だけ出る'
