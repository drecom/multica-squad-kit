#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-failure-lib.sh"
reset

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし' "$sha" "$(mention qa)" "$pr_url")"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator qa'
expect_no_calls pick-calls
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
set_metadata ci_wait_head "$sha"
set_unfilled_skill
run round-1
expect_gate_stop 'レビュー前の検証の欄が未記入（demo/project）'
expect_no_calls pick-calls
expect_call_lacks pr-watch-calls ci-wait-clear
reset
ok_round
final_round final-1 "$sha" round-1 "$old..$sha"
result final-1 claude-principal ✅ "$old" なし
set_metadata ci_wait_head "$sha"
set_unfilled_skill
run final-1
expect_gate_stop 'レビュー前の検証の欄が未記入（demo/project）'
expect_no_calls pick-calls
expect_call_lacks pr-watch-calls ci-wait-clear
echo 'PASS review-next-decide: 頼み直しは、レビュー前の検証を確認し直し、止まるときは投稿も監視も CI の待ちの解除もしない'
for review_round in 初回 再確認; do
	reset
	base_round
	jq --arg line "レビューの回: $review_round" 'map(if .id == "round-1" then .content += "\n" + $line else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	result round-1 code-reviewer ✅ "$sha" なし
	result round-1 qa ✅ "$old" なし
	run round-1
	expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\nレビューの回: %s' "$sha" "$(mention qa)" "$pr_url" "$review_round")"
done
reset
ok_round
final_round final-1 "$sha" round-1 "$old..$sha"
jq 'map(if .id == "final-1" then .content += "\nレビューの回: 初回" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
result final-1 claude-principal ✅ "$old" なし
run final-1
expect_posted 頼み直し "$(printf '見直しの種類: 最終レビュー\n確認するコミット: %s\n見る範囲: %s\n返事を待つロール: %s\n振り分け: Claude で足りる。工程: principal\nコミットが合わず頼み直すロール: claude-principal\n前の回: final-1\n対象の PR: %s\nレビュー前の検証: 定義なし\n%s' "$sha" "$old..$sha" "$(mention claude-principal)" "$pr_url" "$read_range_final")" final-1
echo 'PASS review-next-decide: 頼み直しのレビューの回は通常の依頼にだけ写し、元の行がなければ置かない'
reset
base_round
jq 'map(if .id == "round-1" then .content += "\n列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/cart/CartIcon.tsx:CartIcon" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\n列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/cart/CartIcon.tsx:CartIcon' "$sha" "$(mention qa)" "$pr_url")"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator qa'
expect_no_calls pick-calls
read_range='読む範囲: レビューのロールは、対象の差分か成果物と、それが触れる箇所を読む。タスクと PR のコメントは、この依頼と、成功の条件の表を置いた、設計の確認が通った最新の設計のロールのコメントと、実装・修正のロールの確認の結果と、自分の前の結果と、そのあとの修正の依頼のほかは読まない'
reset
base_round
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: code-reviewer\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\n%s' "$sha" "$(mention code-reviewer)" "$pr_url" "$read_range")"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator code-reviewer'
reset
base_round
jq 'map(if .id == "round-1" then .content += "\nレビューの回: 再確認\n列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/cart/CartIcon.tsx:CartIcon" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: code-reviewer\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\nレビューの回: 再確認\n列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/cart/CartIcon.tsx:CartIcon\n%s' "$sha" "$(mention code-reviewer)" "$pr_url" "$read_range")"
[[ $(posted_body | grep -c '^読む範囲:') == 1 ]] || fail '読む範囲の行が 1 回でない'
reset
base_round
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$old" なし
run round-1
[[ $(posted_body | grep -c '^読む範囲:') == 0 ]] || fail "E2E を含む頼み直しに読む範囲の行がある: $(posted_body)"
echo 'PASS review-next-decide: E2E を含まない頼み直しにだけ、読む範囲の行を前の回の行のあとに 1 回置く'
minor_origin=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
minor_text="軽微の判定の範囲: 起点: ${minor_origin} head: ${sha}"
add_minor_line() {
	jq --arg line "$1" 'map(if .id == "round-1" then .content += "\n" + $line else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}
reset
base_round
add_minor_line "$minor_text"
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: code-reviewer\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\n%s\n%s' "$sha" "$(mention code-reviewer)" "$pr_url" "$minor_text" "$read_range")"
reset
base_round
add_minor_line "レビューの回: 再確認"
add_minor_line "列挙を頼む箇所: src/cart/Badge.tsx:formatCount"
add_minor_line "$minor_text"
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$old" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: code-reviewer、qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし\nレビューの回: 再確認\n列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n%s' "$sha" "$(mention code-reviewer) $(mention qa)" "$pr_url" "$minor_text")"
reset
base_round
add_minor_line "$minor_text"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
run round-1
[[ $(posted_body | grep -c '^軽微の判定の範囲:') == 0 ]] || fail "code-reviewer を頼み直さないのに軽微の判定の範囲を写した: $(posted_body)"
for malformed in "軽微の判定の範囲: 起点: ${minor_origin}" "軽微の判定の範囲: 起点: abc head: ${sha}" "軽微の判定の範囲: 起点: ${minor_origin^^} head: ${sha}"; do
	reset
	base_round
	add_minor_line "$malformed"
	result round-1 code-reviewer ✅ "$old" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	[[ $(posted_body | grep -c '^軽微の判定の範囲:') == 0 ]] || fail "形が違う軽微の判定の範囲を写した: $(posted_body)"
done
reset
ok_round
final_round final-1 "$sha" round-1 "$old..$sha"
jq 'map(if .id == "final-1" then .content += "\n" + $line else . end)' --arg line "$minor_text" "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
result final-1 claude-principal ✅ "$old" なし
run final-1
[[ $(posted_body | grep -c '^軽微の判定の範囲:') == 0 ]] || fail "最終レビューの頼み直しに軽微の判定の範囲を写した: $(posted_body)"
echo 'PASS review-next-decide: 頼み直しは、code-reviewer を頼み直す通常の依頼にだけ、元の回の軽微の判定の範囲の行を写す'
reset
ok_round
result round-1 qa ✅ 0123456789ABCDEF なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "前方一致を合うと読んでいない: $(<"$test_dir/out")"
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ 012345 なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし' "$sha" "$(mention qa)" "$pr_url")"
reset
base_round
result round-1 code-reviewer ✅ "$old" なし
result round-1 qa ✅ "$old" なし
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s %s\nコミットが合わず頼み直すロール: code-reviewer、qa\n前の回: round-1\n対象の PR: %s\nレビュー前の検証: 定義なし' "$sha" "$(mention code-reviewer)" "$(mention qa)" "$pr_url")"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator code-reviewer qa'
echo 'PASS review-next-decide: 確認したコミットが合わないロールだけを、同じコミットの新しい回で頼み直す'

retry_round() {
	add "$1" orchestrator "確認するコミット: $sha"$'\n'"返事を待つロール: $(mention "$2")"$'\n'"コミットが合わず頼み直すロール: $2"$'\n'"前の回: $3"$'\n'"対象の PR: ${pr_url}"
}
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
retry_round round-2 qa round-1
result round-2 qa ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体' | sed 's/前の回: round-1/前の回: round-2/')" round-2
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
retry_round round-2 qa round-1
measures=$'原因: 作業ツリーの head が古かった。\n対策の種類: 機械判定\n実行前に head を照合する。差し替えを防ぐため。'
result round-2 qa ✅ "$old" なし 結果 "$measures"
add deciding qa $'/note\n返事の待ち: 次の依頼を決めます' round-2
MULTICA_AGENT_ID=qa run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "診断の依頼でない: $(<"$test_dir/out")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
for line in '診断の依頼: 1 回目。失敗: 同じ誤り 実行 確認したコミットの不一致（qa）' "返事を待つロール: $(mention claude-principal)" '前の回: round-2'; do
	grep -qxF -- "$line" <<<"$(posted_body)" || fail "診断の依頼に「$line」がない: $(posted_body)"
done
expect_calls pick-calls 'pick test-issue principal 診断 --round round-2'
expect_calls watch-calls 'watch test-issue round-2 --agent-id orchestrator claude-principal'
for line in '原因: 作業ツリーの head が古かった。' '対策の種類: 機械判定' '実行前に head を照合する。差し替えを防ぐため。'; do
	grep -qxF -- "$line" "$test_dir/posted-evidence.txt" || fail "診断の根拠に「$line」がない"
done
add diagnosis-commit qa "$(posted_body)" round-2
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
: >"$test_dir/pick-calls"
expect_commit_diagnosis_pending() {
	MULTICA_AGENT_ID=orchestrator failure round-2 --kind review
	expect_status 0
	[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "診断を待つはずの回: $(<"$test_dir/out") / $(<"$test_dir/err")"
	expect_nothing_written
	expect_no_calls pick-calls
}
expect_commit_diagnosis_pending
commit_diagnosed=$'診断: 直せる\n直すロール: 修正のロール'
result diagnosis-commit claude-principal ❌ "$old" なし 結果 "$commit_diagnosed"
expect_commit_diagnosis_pending
result diagnosis-commit claude-principal ❌ "$sha" なし 結果 "$commit_diagnosed"
MULTICA_AGENT_ID=orchestrator failure round-2 --kind review
expect_lines $'前の回: round-2\n同じ誤り: 実行 確認したコミットの不一致（qa） 1 回目\n修正の依頼: 1 回目'
expect_no_calls pick-calls
posted_request fix-commit $'前の回: round-2\n同じ誤り: 実行 確認したコミットの不一致（qa） 1 回目\n修正の依頼: 1 回目'
expect_commit_diagnosis_pending
echo 'PASS failure: PR のコミット不一致に対する診断を重ねず、合う返事のあとに元の回から修正へ進む'
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
retry_round round-2 qa round-1
result round-2 qa ❌ "$sha" なし
run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "修正の依頼でない: $(<"$test_dir/out")"
grep -q '直す指摘: qa（' <<<"$(posted_body)" || fail "直す指摘が qa でない: $(posted_body)"
reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add round-1 orchestrator "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa) [@ghost](mention://agent/ghost)"$'\n'"観点: qa（テスト）"
result round-1 qa ✅ "$sha" なし
result round-1 ghost ✅ "$old" なし
run round-1
expect_leader 'ロールの一覧にない: ghost'
echo 'PASS review-next-decide: 返事の組は前の回をたどって作り、頼み直した回でも合わなければ診断を頼む'

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ❌ "$sha" あり
run round-1
expect_leader '設計への指摘: あり（qa）'
expect_call_has pr-watch-calls 'link-check test-issue round-1'
reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '設計への指摘: あり（code-reviewer）'
expect_no_calls pick-calls
reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
result round-1 qa ✅ "$sha" なし
echo '紐付け: 別のタスクに紐付いている pr: https://github.com/demo/project/pull/7' >"$test_dir/link-out"
run round-1
expect_leader '紐付け: 別のタスクに紐付いている'
echo 'PASS review-next-decide: 設計への指摘があれば、修正より先にリーダーに任せる'


for reply in '✅ 指摘なし|なし' '❌ 診断の結果|なし' '✅ 設計に指摘|あり'; do
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	add diag-1 orchestrator $'見直しの種類: 診断\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions claude-principal)"$'\n診断の依頼: 1 回目。失敗: テスト foo'
	result diag-1 claude-principal "${reply%%|*}" "$sha" "${reply##*|}"
	run diag-1
	expect_leader '診断の回はリーダーが扱う'
	expect_no_calls pr-watch-calls
	expect_no_calls pick-calls
done
reset
set_issue_labels label-imp
add diag-1 orchestrator $'見直しの種類: 診断\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result diag-1 claude-principal ✅ "$old" なし
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '最上位のロールの結果がタスクにない'
expect_no_calls pick-calls
echo 'PASS review-next-decide: 診断の回は何も書かずにリーダーに任せ、診断の回の結果をマークのあるタスクの最上位のロールの結果に数えない'

reset
add diag orchestrator $'診断の依頼: 1 回目。失敗: 同じ誤り テスト foo\n直すロール: 修正のロール'
add recount orchestrator $'数え直し: 同じ誤り テスト foo。理由: 直った（同じテストが通った）'
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "修正の依頼でない: $(<"$test_dir/out")"
grep -qx '修正の依頼: 1 回目' <<<"$(posted_body)" || fail "診断の依頼が数えられた: $(posted_body)"
echo 'PASS review-next-decide: 診断の依頼を修正の依頼に数えない'

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
printf '使用率の待ち: review を 2026-01-02T03:04:05Z まで待つ。待ち始め: 2026-01-01T00:00:00Z。上限に達した枠: Claude 週 100%%（頼むロール: qa）\n' >"$test_dir/review-pick-out"
echo 3 >"$test_dir/review-pick-status"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 使用率の待ち\n依頼: posted-comment' ]] || fail "待ちの出力が違う: $(<"$test_dir/out")"
[[ $(posted_body) == $'使用率の待ち: review を 2026-01-02T03:04:05Z まで待つ。待ち始め: 2026-01-01T00:00:00Z。上限に達した枠: Claude 週 100%（頼むロール: qa）\n前の回: round-1' ]] || fail "待ちのコメントが違う: $(posted_body)"
[[ $(<"$test_dir/review-pick-calls") == 'pick test-issue review qa --round round-1' ]] || fail "使用率の確認の引数: $(<"$test_dir/review-pick-calls")"
expect_no_calls watch-calls
expect_no_calls pick-calls
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$old" なし
printf '使用率の待ち: review は 2026-01-03T03:04:05Z まで待つと通算 24 時間を超える。待ち始め: 2026-01-01T00:00:00Z。上限に達した枠: Claude 週 100%%（頼むロール: qa）\n' >"$test_dir/review-pick-out"
echo 4 >"$test_dir/review-pick-status"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 人間の確認\n依頼: posted-comment' ]] || fail "人間の呼びの出力が違う: $(<"$test_dir/out")"
expect_calls status-calls 'issue status test-issue in_review'
expect_no_calls watch-calls
reset
ok_round
final_round final-1 "$sha" round-1 "$old..$sha"
result final-1 claude-principal ✅ "$old" なし
echo 3 >"$test_dir/review-pick-status"
run final-1
[[ ! -f $test_dir/review-pick-calls ]] || fail "最終レビューの頼み直しで review の確認をした: $(<"$test_dir/review-pick-calls")"
echo 'PASS review-next-decide: コミットが合わないレビューの頼み直しは、頼むロールが上限に達していれば待ちの行だけを書き、24 時間を超えるなら人間を呼ぶ。最終レビューの頼み直しは確認しない'

export MULTICA_AGENT_ID=orchestrator
zip_hex=$(printf 'ab%.0s' {1..32})
zip_target="app v1.zip $zip_hex"
zip_upper="app v1.zip $(printf 'AB%.0s' {1..32})"
zip_other="app v2.zip $zip_hex"
zip_round() {
	add "$1" orchestrator "確認するコミット: ${2}${nl}返事を待つロール: $(mentions code-reviewer qa)"
}
zip_retry_round() {
	add "$1" orchestrator "確認するコミット: ${2}${nl}返事を待つロール: $(mention code-reviewer)${nl}コミットが合わず頼み直すロール: code-reviewer${nl}前の回: ${3}"
}
zip_case() {
	reset
	history "${@:2}"
	zip_round zip-1 "$zip_target"
	result zip-1 code-reviewer ❌ "$1" なし 結果 "$(finding_list)"
	result zip-1 qa ✅ "$zip_upper" なし
}
expect_no_pr_read() {
	[[ ! -s $test_dir/calls-gh.jsonl ]] || fail "ZIP の回で PR を読んだ: $(<"$test_dir/calls-gh.jsonl")"
}
zip_lines="確認するコミット: ${zip_target}${nl}前の回: zip-1"
zip_case "$zip_upper"
failure zip-1 --kind review
expect_lines "${zip_lines}${nl}同じ箇所: a.js:total 1 回目${nl}修正の依頼: 1 回目"
expect_no_pr_read
posted_request fix-zip "${zip_lines}${nl}同じ箇所: a.js:total 1 回目${nl}修正の依頼: 1 回目"
failure zip-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "ZIP の修正の依頼が重なる: $(<"$test_dir/out") / $(<"$test_dir/err")"
expect_nothing_written
zip_case "$zip_target" '同じ箇所: a.js:total 1 回目' '同じ箇所: a.js:total 2 回目'
failure zip-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "ZIP の診断の依頼でない: $(<"$test_dir/out") / $(<"$test_dir/err")"
body=$(posted_body)
grep -qxF "確認するコミット: $zip_target" <<<"$body" || fail "診断の依頼に ZIP の名前と SHA-256 がない: $body"
[[ $body != *'CI の結果:'* ]] || fail "ZIP の診断で CI を求めた: $body"
expect_no_pr_read
add diag-zip orchestrator "$body" zip-1
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
failure zip-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "ZIP の診断の依頼が重なる: $(<"$test_dir/out") / $(<"$test_dir/err")"
expect_nothing_written
diagnosed=$'診断: 直せる\n直すロール: 修正のロール'
result diag-zip claude-principal ❌ "$zip_other" なし 結果 "$diagnosed"
failure zip-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "違う ZIP の診断の返事を使った: $(<"$test_dir/out") / $(<"$test_dir/err")"
result diag-zip claude-principal ❌ "$zip_upper" なし 結果 "$diagnosed"
failure zip-1 --kind review
expect_lines "${zip_lines}${nl}同じ箇所: a.js:total 3 回目${nl}修正の依頼: 1 回目"
for bad in "$zip_other" "app v1.zip $(printf 'cd%.0s' {1..32})" "app v1.zip ${zip_hex:0:12}" なし; do
	zip_case "$bad"
	failure zip-1 --kind review
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 頼み直し\n確認するコミット: '"$zip_target"$'\nコミットが合わず頼み直すロール: code-reviewer\n前の回: zip-1' ]] \
		|| fail "（$bad）ZIP の頼み直しでない: $(<"$test_dir/out") / $(<"$test_dir/err")"
	expect_nothing_written
	expect_no_pr_read
done
zip_retry_round zip-2 "$zip_target" zip-1
failure zip-1 --kind review
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "ZIP の頼み直しが重なる: $(<"$test_dir/out") / $(<"$test_dir/err")"
result zip-2 code-reviewer ✅ "$zip_other" なし
failure zip-2 --kind review
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "ZIP の 2 回続く不一致が診断でない: $(<"$test_dir/out") / $(<"$test_dir/err")"
body=$(posted_body)
grep -qxF "確認するコミット: $zip_target" <<<"$body" || fail "不一致の診断に ZIP の名前と SHA-256 がない: $body"
expect_no_pr_read
for first in "$zip_target" "$zip_other"; do
	reset
	zip_round zip-1 "$first"
	result zip-1 code-reviewer ✅ なし なし
	result zip-1 qa ❌ "$first" なし 結果 "$(finding_list)"
	zip_retry_round zip-2 "$zip_target" zip-1
	result zip-2 code-reviewer ✅ "$zip_target" なし
	failure zip-2 --kind review
	if [[ $first == "$zip_target" ]]; then
		expect_lines "確認するコミット: ${zip_target}${nl}前の回: zip-2${nl}同じ箇所: a.js:total 1 回目${nl}修正の依頼: 1 回目"
	else
		expect_uncounted 'この回は decide で修正の依頼にならない'
	fi
	expect_no_pr_read
done
for bad in "dir/app.zip $zip_hex" "[@x](mention://agent/qa) $zip_hex" "app"$'\001'".zip $zip_hex" "app.zip ${zip_hex:0:40}"; do
	reset
	zip_round zip-1 "$bad"
	result zip-1 code-reviewer ❌ "$bad" なし 結果 "$(finding_list)"
	result zip-1 qa ✅ "$bad" なし
	failure zip-1 --kind review
	expect_leader '回の種類が分からない'
done
reset
zip_round zip-0 "$zip_target"
add zip-1 code-reviewer "確認するコミット: ${zip_target}${nl}返事を待つロール: $(mentions code-reviewer)${nl}前の回: zip-0"
result zip-1 code-reviewer ❌ "$zip_target" なし 結果 "$(finding_list)"
failure zip-1 --kind review
expect_leader '回を認められない'
zip_case "$zip_target"
result zip-1 code-reviewer ✅ "$zip_target" なし
failure zip-1 --kind review
expect_uncounted 'この回は decide で修正の依頼にならない'
zip_case "$zip_target"
run zip-1
expect_leader '確認するコミット: の行がないか 16 進でない'
expect_no_pr_read
echo 'PASS failure: ZIP の回は名前と SHA-256 で照合し、修正・診断・頼み直しを重ねずに返す'
