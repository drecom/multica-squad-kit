#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
unlinked() { printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"; }
conf_line="コンフリクト: MERGEABLE head: $sha"
final_ok() {
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
lines_all=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')
reset
final_ok
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "${lines_all[@]}")" final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator'
expect_calls head-calls $'pr view 7 --repo demo/project --json headRefOid\npr view 7 --repo demo/project --json headRefOid\npr view 7 --repo demo/project --json headRefOid'
echo 'PASS review-next-decide: 紐付いているマージの依頼は、head とコンフリクトを確認し、CI を待ち、コンフリクトの規則を入れてから書く'
expect_calls state-calls $'check マージの判断 マージの判断\nnow test-issue --turn human --human マージの判断 --comment posted-comment --stage マージの判断\nissue status test-issue in_review\nstage test-issue レビュー ✅ 1 回目で通った final-1\nstage test-issue E2E ✅ 通った final-1\nstage test-issue マージの判断 ▶ マージを頼む posted-comment'
echo 'PASS review-next-decide: squad-task-post でマージを頼んでから工程をそろえ、今の状態と工程に依頼へのリンクを置く'

reset
set_merge_roster
set_changed_files README.md
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" code-reviewer
all_ok round-1 "$sha" code-reviewer
set_principal_pick claude-principal
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果')" final-1
expect_call_has state-calls 'stage test-issue E2E ⏭ QA を選ばない変更'
expect_call_lacks state-calls 'stage test-issue E2E ✅'
echo 'PASS review-next-decide: QA を選ばない回は、E2E を ⏭ のままにしてマージを依頼する'
reset
final_ok
echo '本文を読めない' >"$test_dir/state-fail"
run final-1
expect_status 0
expect_merge_content "$(merge_body final-1 "$sha" "$conf_line" "${lines_all[@]}")"
failed='今の状態のセクションを書けない: 本文を読めない'
[[ $(<"$test_dir/out") == "$failed"$'\n'"$failed"$'\n'"$failed"$'\n次の依頼: マージの依頼\n依頼: posted-comment' &&
	$(<"$test_dir/err") == *"$failed"* ]] || fail "セクションを書けないときの出力が違う: $(<"$test_dir/out")"
expect_calls status-calls 'issue status test-issue in_review'
echo 'PASS review-next-decide: セクションを書けなくても、マージの依頼と終了コードは変えず、理由の行を出す'
reset
final_ok
unlinked
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: 成功" "${lines_all[@]}" \
	"紐付いていないので、マージのあとにタスクを \`done\` にしてほしい（または先に紐付けてほしい）。PR: \`${pr_url}\`" \
	'監視: 1 時間おき、2026-11-17 まで')" final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator\nunlinked test-issue final-1 ci-monitor --leader orchestrator'
expect_merge_detail "マージのあとにタスクを done にしてほしい（または先に紐付けてほしい）。PR: $pr_url"
echo 'PASS review-next-decide: 紐付いていないマージの依頼は、ci-wait で CI を待ち、unlinked を入れて、紐付けの案内と監視の行を添える'
reset
final_ok
unlinked
n=0
comments=$(jq 'del(.[] | select(.id == "pr-made"))' "$test_dir/comments.json")
echo "$comments" >"$test_dir/comments.json"
add pr-made claude-implementer "PR を作りました ${pr_url}"$'\n\n紐付けの失敗: PR をタスクに紐付けられなかった。\n404 で待ち切れなかったため、連携を確認してほしい。' ""
run final-1
expect_status 0
body=$(posted_body)
[[ $body == *$'\n紐付けの失敗: PR をタスクに紐付けられなかった。'* ]] || fail "紐付けの失敗の段落がない: $body"
echo 'PASS review-next-decide: 紐付けの失敗の段落を、PR を作ったロールの引き継ぎから写す'
reset
final_ok
unlinked
printf '紐付け: 紐付いていない pr: 不明\n' >"$test_dir/unlinked-out"
run final-1
expect_leader '紐付け: 紐付いていない'
reset
final_ok
unlinked
echo 1 >"$test_dir/unlinked-status"
run final-1
expect_status 0
body=$(posted_body)
[[ $body == *'登録できませんでした。ホストでセットアップを再実行してください。'* ]] || fail "登録できなかった旨がない: $body"
[[ $body != *'監視:'* ]] || fail "監視の行を書いてはいけない: $body"
reset
final_ok
unlinked
printf '{"id": "rule-1"}\n' >"$test_dir/unlinked-out"
run final-1
expect_status 0
[[ $(posted_body) == *'登録できませんでした。ホストでセットアップを再実行してください。'* ]] || fail "監視の行がないのに、登録できなかった旨がない: $(posted_body)"
reset
final_ok
run final-1
expect_status 0
expect_call_lacks pr-watch-calls unlinked
expect_call_lacks pr-watch-calls ci-now
expect_call_lacks pr-watch-calls ci-held
echo 'PASS review-next-decide: unlinked は、紐付け: の行なら止まり、0 以外や行なしなら監視なしで進み、紐付いていれば実行しない'
reset
set_merge_roster
base_round
all_ok round-1 "$sha" code-reviewer qa
jq --arg old "$old" 'map(if .id == "round-1" then .content = (.content | gsub("確認するコミット: [0-9a-f]+"; "確認するコミット: " + $old)) else . end)
	| map(if (.id | startswith("res-")) then .content |= gsub("確認したコミット: [0-9a-f]+"; "確認したコミット: " + $old) else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention code-reviewer)"$'\n'"観点: code-reviewer（テスト）"$'\n'"頼み直さない観点: qa ${old}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
result round-2 code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
final_round final-1 "$sha" round-2
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果' "頼み直さなかった観点: qa ${old}")" final-1
echo 'PASS review-next-decide: 前の回の結果を使った観点は、マージの依頼に頼み直さなかった観点の行として、観点と確認したコミットを並べる（6-1）'
reset
set_merge_roster
base_round
result round-1 code-reviewer ⚠️ "$sha" なし '前からある不具合 2 件' $'指摘の一覧: 2 件\n- 1. 推奨: a.js の名前。影響: なし\n- 2. 推奨: b.js の重複。影響: なし'
result round-1 qa ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: c.js の表示。影響: なし'
set_principal_pick claude-principal
final_round final-1 "$sha" round-1
result final-1 claude-principal ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: d.js の分岐。影響: なし'
record なし
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '⚠️ demo-claude-principal-test: 結果' '⚠️ demo-code-reviewer-test: 前からある不具合 2 件' '⚠️ demo-qa-test: 結果')" final-1
expect_no_findings 'a.js の名前' 'b.js の重複' 'c.js の表示' 'd.js の分岐' 'を直して' '名前と番号で返す'
[[ $(posted_body) == *'すべて通った'* ]] || fail "⚠️ だけの回が通った扱いでない: $(posted_body)"
replies=$(posted_body | grep -o '<kbd>[^<]*</kbd>')
[[ $replies == $'<kbd>マージしてよい</kbd>\n<kbd>直してからマージ</kbd>' ]] || fail "返事の例が違う: $replies"
echo 'PASS review-next-decide: ⚠️ だけの回のマージの依頼は、指摘の文・件数・番号の返事の例を出さず、返事の例は 2 つだけにする'

warn_round() {
	set_merge_roster
	base_round
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: a.js の名前。影響: なし'
	result round-1 qa ✅ "$sha" なし
	set_principal_pick claude-principal
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
expect_separate_lines() {
	expect_status 0
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
	local lines
	lines=$(posted_body | grep '^別タスク:' || true)
	[[ $lines == "$1" ]] || fail "別タスクの行が違う。期待: $1 実際: $lines"
}
warn_lines=('✅ demo-claude-principal-test: 結果' '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')

reset
warn_round
separate_task SHOP-12 todo
record '別タスク SHOP-12'
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "${warn_lines[@]}" "$(separate_line SHOP-12)")" final-1
expect_separate_lines "$(separate_line SHOP-12)"
reset
warn_round
record なし
run final-1
expect_separate_lines ''
reset
final_ok
run final-1
expect_separate_lines ''
for closed in done cancelled; do
	reset
	final_ok
	separate_task SHOP-12 "$closed"
	record '別タスク SHOP-12'
	run final-1
	expect_separate_lines ''
done
reset
final_ok
separate_task SHOP-12 done
jq '.status = "released"' "$test_dir/issue-SHOP-12.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/issue-SHOP-12.json"
record '別タスク SHOP-12'
run final-1
expect_separate_lines ''
reset
final_ok
separate_task SHOP-12 todo someone-else
record '別タスク SHOP-12'
run final-1
expect_separate_lines ''
echo 'PASS review-next-decide: 記録の別タスクは 1 行で依頼に出し、なし・指摘も開いた別タスクもないときは出さない（3-1）'

reset
warn_round
run final-1
expect_leader '残った指摘の扱いを待つ（res-code-reviewer-2）'
reset
warn_round
record なし res-qa-0
run final-1
expect_leader '残った指摘の扱いを待つ（res-code-reviewer-'
reset
warn_round
add record-1 code-reviewer "残った指摘の扱い: なし 結果: $(result_ids)" ""
run final-1
expect_leader '残った指摘の扱いを待つ（res-code-reviewer-'
reset
warn_round
record '別タスク SHOP-12'
run final-1
expect_leader '残った指摘の別タスクを確認できない（SHOP-12 を読めない）'
reset
warn_round
separate_task SHOP-12 todo someone-else
record '別タスク SHOP-12'
run final-1
expect_leader '残った指摘の別タスクを確認できない（SHOP-12 の作成者がリーダーでない）'
reset
warn_round
separate_task SHOP-12 todo orchestrator DEMO-99
record '別タスク SHOP-12'
run final-1
expect_leader '残った指摘の別タスクを確認できない（SHOP-12 の本文の残った指摘の元が合わない）'
reset
warn_round
separate_task SHOP-12 cancelled
record '別タスク SHOP-12'
run final-1
expect_leader '残った指摘の別タスクを確認できない（SHOP-12 は取り消されている）'
for later in '別タスク SHOP-13' なし; do
	reset
	warn_round
	separate_task SHOP-12 todo
	separate_task SHOP-13 todo
	record '別タスク SHOP-12'
	record "$later"
	run final-1
	expect_leader '残った指摘の別タスクを確認できない（前の別タスク SHOP-12 が取り消されていない）'
done
reset
warn_round
separate_task SHOP-12 cancelled
separate_task SHOP-13 todo
record '別タスク SHOP-12'
record '別タスク SHOP-13'
run final-1
expect_separate_lines "$(separate_line SHOP-13)"
echo 'PASS review-next-decide: 記録がない・足りない・別タスクを検証できないときは、依頼を書かず終了 3 にする（3-2）'

reset
warn_round
separate_task SHOP-12 todo
record '別タスク SHOP-12'
run final-1
expect_separate_lines "$(separate_line SHOP-12)"
: >"$test_dir/posted.jsonl"
: >"$test_dir/status-calls"
: >"$test_dir/watch-calls"
review_round round-2 "$sha" code-reviewer qa
all_ok round-2 "$sha" code-reviewer qa
final_round final-2 "$sha" round-2
result final-2 claude-principal ✅ "$sha" なし
run final-2
expect_leader '要らなくなった別タスクが残る（SHOP-12）'
separate_task SHOP-12 cancelled
run final-2
expect_separate_lines ''
echo 'PASS review-next-decide: 残った指摘がなくなって別タスクが開いていれば止まり、取り消すと別タスクの行のない依頼を書く（3-4）'
reset
set_merge_roster
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add design-ask orchestrator $'確認するコミット: '"$sha"$'\n見直しの種類: 設計の見直し\n返事を待つロール: '"$(mentions code-reviewer)"
result design-ask code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: design.md:1 食い違う'
design_reply=$(jq -r '.[-1].id' "$test_dir/comments.json")
add design-ok orchestrator '設計の確認: 通った code-reviewer 0123456789ab' ""
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
echo 0 >"$test_dir/dv-status"
ok_round
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_leader "残った指摘の扱いを待つ（${design_reply}）"
echo 'PASS review-next-decide: 設計の確認の ⚠️ だけが残るときも、扱いを待つ'
