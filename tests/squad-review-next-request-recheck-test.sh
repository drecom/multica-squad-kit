#!/usr/bin/env bash
source "$(dirname "$0")/review-next-test-lib.sh"
add_comment() {
	local base
	base=$(fixture issue-comments agent)
	jq --argjson base "$base" --arg id "$1" --arg at "$2" --arg text "$3" --arg author "${4:-orchestrator}" \
		'. + [$base + {id: $id, author_id: $author, created_at: $at, content: $text}]' \
		"$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}
reason='変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
reason_redo='2 回目から選び直した。前の回が ❌・⚠️・読めない・返事なし: code-reviewer'
reason_diff='2 回目から選び直した。直しの差分が対応に当たるか、差分を読めない: code-reviewer'
expect_state_calls() {
	[[ $(<"$test_dir/state-calls") == "$1" ]] || fail "state-calls が違う。期待: $1 実際: $(<"$test_dir/state-calls")"
}
reset
add_comment fix-latest 2026-11-10T12:02:00Z $'/note 修正の依頼: 2 回目\r\n頼む範囲: 種類単位（src/cart/Badge.tsx:formatCount）\r\n頼む範囲: 種類単位（src/別の箇所.ts:規則 A）'
add_comment fix-old 2026-11-10T12:01:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（古い箇所）'
run
expect_request code-reviewer "$reason" $'列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/別の箇所.ts:規則 A' 再確認
add_comment fix-next 2026-11-10T12:03:00Z '修正の依頼: 3 回目'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
reset
add_comment note 2026-11-10T12:01:00Z $'頼む範囲: 種類単位（箇所）\n```text\n修正の依頼: 1 回目\n```'
add_comment other-role 2026-11-10T12:02:00Z '修正の依頼: 1 回目' qa
run
expect_request code-reviewer "$reason"
reset
add_comment leader-fix 2026-11-10T12:01:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（リーダーの箇所）'
add_comment qa-note 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（QA の箇所）' qa
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: リーダーの箇所' 再確認
reset
add_comment qa-note 2026-11-10T12:02:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（QA の箇所）' qa
run
expect_request code-reviewer "$reason"
reset
add_comment fix 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（箇所）'
add_comment review-old 2026-11-10T12:01:00Z '返事を待つロール: reviewer'
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: 箇所' 再確認
add_comment review-new 2026-11-10T12:03:00Z '返事を待つロール: reviewer'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
echo 'PASS review-next: 最新の修正の依頼の範囲を同じ順で写し、範囲なし・依頼なし・再確認済みでは足さない'

reset
add_comment fix 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（箇所）'
add_comment review-former 2026-11-10T12:03:00Z "$(jq -nr '"\u8fd4\u4e8b\u3092\u5f85\u3064\u5f79: reviewer"')"
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: 箇所' 再確認
echo 'PASS review-next: 前の名前の回の行は、行がないコメントと同じに扱う'

reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@qa](mention://agent/qa)\n観点: qa（テスト）'
add_comment decide 2026-11-10T12:02:00Z '返事の待ち: 次の依頼を決めます' qa
add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: review' qa
run
expect_request 'code-reviewer、qa' '2 回目から選び直した。前の回が ❌・⚠️・読めない・返事なし: qa。前の回で選ばなかった観点が PR 全体の対応に当たる: code-reviewer' '' 再確認
echo 'PASS review-next: 頼まれた回の決める実行が書いた修正の依頼も再確認にする'
prev_sha=fedcba9876543210fedcba9876543210fedcba98
add_review_round() { add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'; }
review_result=$'/note\n✅ code-reviewer: 指摘なし\n設計への指摘: なし\n返事の回: review\n確認したコミット: '
add_review_result() { add_comment review-result "${1:-2026-11-10T12:02:00Z}" "$review_result$prev_sha" code-reviewer; }
add_fix_round() { add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: '"${1:-review}"; }
for state in ahead identical; do
	reset
	add_review_round
	add_review_result
	add_fix_round
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run
	expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
	[[ $(<"$test_dir/compare-calls") == "${prev_sha}...${sha}"$'\n'"${prev_sha}...${sha}" ]] || fail "比べる範囲が違う: $(<"$test_dir/compare-calls")"
done
reset
add_review_round
add_review_result
add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: review\n頼む範囲: 種類単位（箇所）'
run
expect_request code-reviewer "$reason_diff" '列挙を頼む箇所: 箇所' 再確認 "見る範囲: ${prev_sha}..${sha}"
reset
add_review_round
add_review_result
add_fix_round
set_files web/run.tsx
run
expect_status 0
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^見る範囲: ') == 0 ]] || fail '前の回にいない qa を含む再確認に見る範囲がある'
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^読む範囲:') == 0 ]] || fail 'qa を含む依頼に読む範囲の行がある'
reset
add_review_round
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_review_round
add_review_result 2026-11-10T12:00:00Z
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）' code-reviewer
add_review_result
add_fix_round
run
expect_request code-reviewer "$reason" '' 再確認
for correction in "$review_result$sha" "$review_result$prev_sha"$'\n未実行: 検証スキルが未記入' \
	"${review_result/✅/結果}$prev_sha"; do
	reset
	add_review_round
	add_review_result
	add_comment correction 2026-11-10T12:02:30Z "$correction" code-reviewer
	add_fix_round
	run
	expect_request code-reviewer "$reason_redo" '' 再確認
done
reset
add_review_round
add_comment old-result 2026-11-10T12:01:30Z "$review_result$sha" code-reviewer
add_comment review-result 2026-11-10T12:02:00Z "$review_result$prev_sha"$'\n> 修正の依頼: 前に頼まれた箇所' code-reviewer
add_fix_round
run
expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
for state in diverged behind; do
	reset
	add_review_round
	add_review_result
	add_fix_round
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run
	expect_request code-reviewer "$reason_diff" '' 再確認
done
reset
add_review_round
add_review_result
add_fix_round
touch "$test_dir/compare-fail"
run
expect_request code-reviewer "$reason_diff" '' 再確認
reset
add_review_round
add_fix_round gone
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n観点: code-reviewer（テスト）'
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: 不明\n観点: code-reviewer（テスト）'
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'見直しの種類: 最終レビュー\n返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"
add_fix_round
run
expect_request code-reviewer "$reason" '' 再確認
add_comment fix-noprev 2026-11-10T12:04:00Z '修正の依頼: 2 回目'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
[[ ! -s $test_dir/compare-calls ]] || fail "前の回を決められないのに比べた: $(<"$test_dir/compare-calls")"
reset
add_review_round
run
expect_request code-reviewer "$reason_redo"
[[ ! -s $test_dir/compare-calls ]] || fail '初回で比べた'
echo 'PASS review-next: 再確認は前の回のコミットが祖先のときだけ見る範囲と再確認の読む範囲を置き、祖先でない・見つからない・読めないときは置かない'

old_sha=89abcdef0123456789abcdef0123456789abcdef
add_old_round() {
	add_comment review-old 2026-11-10T11:59:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$old_sha"$'\n観点: code-reviewer（テスト）'
	add_comment review-old-result 2026-11-10T12:00:00Z "${review_result/返事の回: review/返事の回: review-old}$old_sha" code-reviewer
}
add_reviewed_rounds() {
	reset
	add_old_round
	add_review_round
	add_review_result
}
add_noprev_fix() { add_comment fix 2026-11-10T12:03:00Z '修正の依頼: 1 回目'; }
expect_from_latest_round() {
	run
	expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
	[[ $(<"$test_dir/compare-calls") != *"$old_sha"* ]] || fail "古い回と比べた: $(<"$test_dir/compare-calls")"
}
add_reviewed_rounds
add_noprev_fix
expect_from_latest_round
echo 'PASS review-next: 前の回: のない修正の依頼は、その前の最新のレビューの回を起点にする'

reviewer_line='返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)'
for pointed in $'見直しの種類: 最終レビュー\n'"$reviewer_line" 'マージの前の CI の待ち: 開始' \
	$'見直しの種類: 診断\n'"$reviewer_line" $'見直しの種類: 設計の見直し\n'"$reviewer_line"; do
	add_reviewed_rounds
	add_comment pointed 2026-11-10T12:02:30Z "$pointed"$'\n確認するコミット: '"$sha"
	add_fix_round pointed
	expect_from_latest_round
done
for unreadable in gone なし 'review review-old'; do
	add_reviewed_rounds
	add_fix_round "$unreadable"
	expect_from_latest_round
done
echo 'PASS review-next: 前の回: が最終レビュー・CI・診断・設計の回を指すか、読めないときも、最新のレビューの回を起点にする'

add_reviewed_rounds
add_fix_round review-old
run
expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${old_sha}..${sha}"
echo 'PASS review-next: 前の回: がレビューの回を指すときは、より新しいレビューの回があっても指した回を起点にする'

reset
add_old_round
add_review_round
add_noprev_fix
run
expect_request code-reviewer "$reason_redo" '' 再確認
[[ ! -s $test_dir/compare-calls ]] || fail "最新の回を覆わないのに比べた: $(<"$test_dir/compare-calls")"
reset
add_old_round
add_comment review 2026-11-10T12:01:00Z "$reviewer_line"$'\n観点: code-reviewer（テスト）'
add_noprev_fix
run
expect_request code-reviewer "$reason_redo" '' 再確認
[[ ! -s $test_dir/compare-calls ]] || fail "最新の回のコミットが読めないのに比べた: $(<"$test_dir/compare-calls")"
add_reviewed_rounds
add_noprev_fix
fixture gh-compare | jq '.status = "diverged"' >"$test_dir/compare.json"
run
expect_request code-reviewer "$reason_diff" '' 再確認
echo 'PASS review-next: 起点の回を今回のロールの結果が覆わない・コミットが読めない・diverged のときは、見る範囲を置かず、さらに前へたどらない'

add_reviewed_rounds
add_comment other-review 2026-11-10T12:02:20Z "$reviewer_line"$'\n確認するコミット: '"$old_sha"$'\n観点: code-reviewer（テスト）' other-leader
add_comment other-result 2026-11-10T12:02:40Z "${review_result/返事の回: review/返事の回: other-review}$old_sha" code-reviewer
add_noprev_fix
run
expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
echo 'PASS review-next: ほかのスクワッドのリーダーの回が間にあっても、同じリーダーの回を起点にする'
