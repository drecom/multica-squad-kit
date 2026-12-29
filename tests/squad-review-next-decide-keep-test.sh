#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

last_id() { jq -r '.[-1].id' "$test_dir/comments.json"; }
keep_final_body() {
	local body line
	body=$(final_request_body 'PR の差分全体')
	for line in "$@"; do
		body=${body/$'前の回: round-1\n'/$'前の回: round-1\n'"$line"$'\n'}
	done
	printf '%s' "$body"
}
human_instruction() { add "$1" human-1 'この指摘は直さず残してください'; }
keep_line() { add "$1" orchestrator "残す指摘: $2 指示: $3"; }
code_findings=$'指摘の一覧: 2 件\n- 1. 必須: a.js:3 値がずれる\n- 2. 必須: b.js:9 落ちる'


reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
expect_calls pick-calls 'pick test-issue principal 最終レビュー --round round-1'
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator claude-principal'
echo 'PASS review-next-decide-keep: 回の ❌ がすべて残した ❌ なら、前の回つきの最終レビューの依頼に残した ❌ の行を置く'

conf_line="コンフリクト: MERGEABLE head: $sha"

reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok


run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '❌ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
expect_no_calls pick-calls
echo 'PASS review-next-decide-keep: 最上位のロールのいないロールの一覧では、残した ❌ だけの回からマージの依頼を書く'

reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: c.js:1 名前。扱い: 直さない（要件の外: 別のタスクで扱う）。影響: なし'
qa=$(last_id)
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
keep_line keep-2 "$qa" human-1-ok
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '❌ demo-code-reviewer-test: 結果' '⚠️ demo-qa-test: 結果')"
expect_merge_detail '人間の指示で ❌ を残した'
expect_merge_detail '人間の指示で ⚠️ を残した'
expect_merge_numbered_detail 1 '必須: a.js:3 値がずれる'
expect_merge_numbered_detail 2 '必須: b.js:9 落ちる'
expect_merge_numbered_detail 1 '推奨: c.js:1 名前。扱い: 直さない（要件の外: 別のタスクで扱う）。影響: なし'
[[ $(posted_body) == *'指摘 2 件（下の 1〜2）'* && $(posted_body) == *'指摘 1 件（下の 1）'* ]] || fail '指摘の数と番号が表にない'
echo 'PASS review-next-decide-keep: 人間が残した ❌ の明細 2 件と ⚠️ の明細 1 件を一覧に置く'

fix_body() {
	printf '%s PR の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$1" "$2" "$3" "$pr_url"
}
warn_round() {
	reset
	base_round
	result round-1 code-reviewer ✅ "$sha" なし
	result round-1 qa ⚠️ "$sha" なし 結果 "${1-$'指摘の一覧: 1 件\n- 1. 推奨: c.js:1 名前。影響: なし'}"
	qa=$(last_id)
}

warn_round
run round-1
expect_posted 修正 "$(fix_body "$(mention claude-fixer)" 1 'qa')"
warn_round
human_instruction human-1-ok
add by-reviewer code-reviewer "残す指摘: $qa 指示: human-1-ok"
run round-1
expect_posted 修正 "$(fix_body "$(mention claude-fixer)" 1 'qa')"
warn_round
add agent-instruction code-reviewer '直さず残してください'
keep_line keep-1 "$qa" agent-instruction
run round-1
expect_leader '残す指摘: の指示が、このタスクの人間のコメントでない（qa: agent-instruction）'
echo 'PASS review-next-decide-keep: ⚠️ は、リーダーの行と人間のコメントの指示がそろわなければ残さない'

warn_round 明細なし
human_instruction human-1-ok
keep_line keep-1 "$qa" human-1-ok
run round-1
expect_leader "指摘の一覧を読めない（qa: ${qa}）"
echo 'PASS review-next-decide-keep: 残した ⚠️ の明細を読めなければ止まる'

reset
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ⚠️ "$sha" なし
fr=$(last_id)
human_instruction human-1-ok
keep_line keep-1 "$fr" human-1-ok
run round-1
expect_leader '⚠️ の結果がある'
echo 'PASS review-next-decide-keep: 最終レビューの ⚠️ は行で外せない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ⚠️ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
add final-1 orchestrator "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正\n依頼: posted-comment' && $(posted_body) == *'直す指摘: qa（'* ]] || fail "残していない ⚠️ を修正へ回していない: $(<"$test_dir/out")"
echo 'PASS review-next-decide-keep: 最終レビューの依頼の後でも、残していない ⚠️ は修正へ回す'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-ok "$cr" human-1-ok
keep_line keep-stray orchestrator-target human-1-ok
add keep-self orchestrator '残す指摘: 書き方が違う'
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
for stray in keep-stray keep-self; do
	grep -qxF "効かない行: $stray 残す指摘: 回の最新の ❌・⚠️ の結果を指さない" "$test_dir/err" || fail "$stray の効かない行の知らせがない: $(<"$test_dir/err")"
done
! grep -q '効かない行: keep-ok' "$test_dir/err" || fail "効いた行に知らせを出している: $(<"$test_dir/err")"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
keep_line keep-old "$cr" human-1-ok
result round-1 code-reviewer ❌ "$sha" なし 結果
newest=$(last_id)
run round-1
expect_leader "残した ❌ の照合を待つ（code-reviewer: ${newest}）"
grep -qxF '効かない行: keep-old 残す指摘: 回の最新の ❌・⚠️ の結果を指さない' "$test_dir/err" || fail "前の結果を指す行の知らせがない: $(<"$test_dir/err")"
echo 'PASS review-next-decide-keep: 前の結果を指す行があれば人間の指示との照合を待つ'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ❌ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正\n依頼: posted-comment' ]] || fail "一部だけ残した回で修正を頼んでいない: $(<"$test_dir/out")"
body=$(posted_body)
[[ $body == *'直す指摘: qa（'* && $body != *'直す指摘: code-reviewer'* && $body != *'残した ❌:'* ]] || fail "修正の依頼が残していない ❌ だけを指していない: $body"
expect_calls pick-calls 'pick test-issue fix --round round-1'
echo 'PASS review-next-decide-keep: 一部だけ残した回は、残していない ❌ だけで修正を頼み、最終レビューもマージの依頼も書かない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
add by-reviewer code-reviewer "残す指摘: $cr 指示: human-1-ok"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正\n依頼: posted-comment' ]] || fail "リーダー以外の行が効いている: $(<"$test_dir/out")"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
add quoted orchestrator "> 残す指摘: $cr 指示: human-1-ok"
add fenced orchestrator $'```\n'"残す指摘: $cr 指示: human-1-ok"$'\n```'
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正\n依頼: posted-comment' ]] || fail "引用や囲みの中の行が効いている: $(<"$test_dir/out")"
echo 'PASS review-next-decide-keep: リーダー以外の作者の行と、引用や囲みの中の行は読まず、❌ は今までどおり扱う'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
add agent-instruction code-reviewer '直さず残してください'
keep_line keep-1 "$cr" agent-instruction
run round-1
expect_leader "残す指摘: の指示が、このタスクの人間のコメントでない（code-reviewer: agent-instruction）"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
keep_line keep-1 "$cr" no-such-comment
run round-1
expect_leader "残す指摘: の指示が、このタスクの人間のコメントでない（code-reviewer: no-such-comment）"
human_instruction human-1-ok
keep_line keep-good "$cr" human-1-ok
keep_line keep-latest "$cr" no-such-comment
run round-1
expect_leader "残す指摘: の指示が、このタスクの人間のコメントでない（code-reviewer: no-such-comment）"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
add agent-instruction code-reviewer '直さず残してください'
keep_line keep-bad "$cr" agent-instruction
human_instruction human-1-ok
keep_line keep-good "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
echo 'PASS review-next-decide-keep: 同じ結果への最新の行を照合する。無効な指示で止まり、あとから正しい指示に訂正できる'

reset
set_merge_roster
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
kept_line="残した ❌: $cr 指示: human-1-ok"
add final-1 orchestrator "$(keep_final_body "$kept_line")"
result final-1 claude-principal ✅ "$old" なし
run final-1
expect_status 0
grep -qxF "$kept_line" <<<"$(posted_body)" || fail '頼み直しに残した ❌ の行がない'
add retry-1 orchestrator "$(posted_body)"
: >"$test_dir/posted.jsonl"
result retry-1 claude-principal ✅ "$sha" なし
human_instruction human-2-ok
keep_line keep-2 "$cr" human-2-ok


run retry-1
expect_merge_posted "$(merge_body retry-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 結果' '❌ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" retry-1
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
: >"$test_dir/status-calls"
result round-1 code-reviewer ❌ "$sha" なし 新しい結果
keep_line keep-new "$(last_id)" human-2-ok
run retry-1
expect_leader '最終レビューの依頼と残した ❌ が合わない'
echo 'PASS review-next-decide-keep: 頼み直しとマージは最終レビューの依頼にある指示を引き継ぐ。あとから結果が入れ替わるとマージの依頼を書かない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" あり 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
reset
base_round
result round-1 code-reviewer ❌ "$sha" あり 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
add path orchestrator 'フロー: 短縮'
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_leader '設計への指摘: あり'
echo 'PASS review-next-decide-keep: 残した ❌ は設計への指摘: あり の止まりから外れ、短縮フローの止まりは変わらない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
run round-1
expect_leader '修正の依頼が 2 回目から'
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
echo 'PASS review-next-decide-keep: 残した ❌ は修正の依頼の数えから外れ、2 回目からの止まりに掛からない'

reset
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ❌ "$sha" なし
fr=$(last_id)
human_instruction human-1-ok
keep_line keep-1 "$fr" human-1-ok
run round-1
expect_leader '❌ の結果がある'
echo 'PASS review-next-decide-keep: 最終レビューの ❌ は行で外せない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
add final-1 orchestrator "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
result final-1 claude-principal ✅ "$sha" なし
result round-1 code-reviewer ❌ "$sha" なし 差し替えた結果
review_round round-2 "$sha" code-reviewer qa
result round-2 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr2=$(last_id)
result round-2 qa ✅ "$sha" なし
human_instruction human-2-ok
keep_line keep-2 "$cr2" human-2-ok
run round-2
expect_status 0
body=$(posted_body)
[[ $body == *$'前の回: round-2\n'* && $body == *"残した ❌: $cr2 指示: human-2-ok"* && $body != *'マージの依頼:'* ]] || fail "同じ SHA の新しい回で、古い最終レビューを選んでいる: $body"
echo 'PASS review-next-decide-keep: 同じ SHA で結果が差し替わった新しい回は、古い回の最終レビューを使わず、新しい回を指す最終レビューの依頼を書く'

reset
set_merge_roster
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
add final-1 orchestrator "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
result final-1 claude-principal ✅ "$sha" なし
add final-2 orchestrator "$(keep_final_body)"
result final-2 claude-principal ❌ "$sha" なし
add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"観点: qa（テスト）"$'\n'"前の回: round-1"$'\n'"対象の PR: ${pr_url}"
result round-2 qa ✅ "$sha" なし
run round-2
expect_leader '同じコミットの最終レビューが済んでいない'
echo 'PASS review-next-decide-keep: 同じ SHA で最終レビュー ✅ のあとに残した ❌ を変えた最終レビュー ❌ があれば、古い ✅ でマージの依頼を書かず止まる'

old_final_scenario() {
	reset
	set_merge_roster
	base_round
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
	cr=$(last_id)
	result round-1 qa ✅ "$sha" なし
	set_principal_pick claude-principal
	human_instruction human-1-ok
	keep_line keep-1 "$cr" human-1-ok
	kept_line="残した ❌: $cr 指示: human-1-ok"
	good=$(keep_final_body "$kept_line")
	case $1 in
	missing) bad=${good/$'前の回: round-1\n'/} ;;
	absent) bad=${good/$'前の回: round-1\n'/$'前の回: no-such-round\n'} ;;
	esac
}
for kind in missing absent; do
	old_final_scenario $kind
	add final-old orchestrator "$bad"
	result final-old claude-principal ✅ "$sha" なし
	add final-1 orchestrator "$good"
	result final-1 claude-principal ✅ "$sha" なし


	run final-1
	expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 結果' '❌ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" final-1
	echo "PASS review-next-decide-keep: 同じ SHA の古い最終レビューの前の回が誤記（${kind}）でも、新しい正しい最終レビューが ✅ ならマージの依頼を書く"

	old_final_scenario $kind
	add final-1 orchestrator "$good"
	result final-1 claude-principal ✅ "$sha" なし
	add final-new orchestrator "$bad"
	result final-new claude-principal ✅ "$sha" なし
	run final-new
	expect_leader '最終レビューを認められない'
	echo "PASS review-next-decide-keep: 同じ SHA の最新の最終レビューの前の回が誤記（${kind}）なら、古い正しい最終レビューがあっても止まる"
done

save_merge() {
	add merge-written orchestrator "$(posted_body)" "$1"
	: >"$test_dir/posted.jsonl"
}

for principal in present absent; do
	reset
	if [[ $principal == absent ]]; then set_roster orchestrator code-reviewer qa; fi
	base_round
	result round-1 code-reviewer ❌ "$sha" なし '明細なし'
	cr=$(last_id)
	result round-1 qa ✅ "$sha" なし
	human_instruction human-1-ok
	keep_line original-keep "$cr" human-1-ok
	run round-1
	expect_leader "残した ❌ の明細がない（code-reviewer: ${cr}）"
	result round-1 code-reviewer ❌ "$sha" なし 再報告 "$code_findings"
	newest=$(last_id)
	run round-1
	expect_leader "残した ❌ の照合を待つ（code-reviewer: ${newest}）"
	keep_line keep-new "$newest" human-1-ok
	target=round-1
	if [[ $principal == present ]]; then
		set_principal_pick claude-principal
		run round-1
		expect_posted 最終レビュー "$(keep_final_body "残した ❌: $newest 指示: human-1-ok")"
		add final-1 orchestrator "$(posted_body)" round-1
		: >"$test_dir/posted.jsonl"
		in_scope=$(cd "$test_dir" && MULTICA_AGENT_ID=claude-principal bash "$root/common/monitor/squad-review-wait" scope test-issue final-1)
		grep -qxF "照合した ❌: $newest 指示: human-1-ok" <<<"$in_scope" || fail "scope が新しい結果を指さない: $in_scope"
		result final-1 claude-principal ✅ "$sha" なし
		target=final-1
	fi
	run "$target"
	expect_merge_posted "$(merge_body "$target" "$sha" "$conf_line" '❌ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" "$target"
	expect_merge_numbered_detail 1 '必須: a.js:3 値がずれる'
	expect_merge_numbered_detail 2 '必須: b.js:9 落ちる'
	save_merge "$target"
	run "$target"
	expect_status 0
	[[ $(<"$test_dir/out") == '次の依頼: 書き済み' && ! -s $test_dir/posted.jsonl ]] || fail "マージの依頼が増えた: $(<"$test_dir/out")"
done
echo 'PASS review-next-decide-keep: 同じ履歴で明細の再報告、照合、scope、マージの依頼の再実行までを確認する'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$code_findings"
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
keep_line keep-old "$cr" human-1-ok
add final-old orchestrator "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")" round-1
result final-old claude-principal ✅ "$sha" なし
result round-1 code-reviewer ❌ "$sha" なし 再報告 "$code_findings"
newest=$(last_id)
run final-old
expect_leader '最終レビューの依頼と残した ❌ が合わない'
keep_line keep-new "$newest" human-1-ok
add final-new orchestrator "$(keep_final_body "残した ❌: $newest 指示: human-1-ok")" round-1
in_scope=$(cd "$test_dir" && MULTICA_AGENT_ID=claude-principal bash "$root/common/monitor/squad-review-wait" scope test-issue final-new)
grep -qxF "照合した ❌: $newest 指示: human-1-ok" <<<"$in_scope" || fail "scope が新しい結果を指さない: $in_scope"
result final-new claude-principal ✅ "$sha" なし
run final-new
expect_merge_posted "$(merge_body final-new "$sha" "$conf_line" '❌ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" final-new
expect_merge_numbered_detail 1 '必須: a.js:3 値がずれる'
expect_merge_numbered_detail 2 '必須: b.js:9 落ちる'
save_merge final-new
: >"$test_dir/status-calls"
run final-old
expect_leader '最終レビューの依頼と残した ❌ が合わない'
run final-new
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' && ! -s $test_dir/posted.jsonl ]] || fail "マージの依頼が増えた: $(<"$test_dir/out")"
echo 'PASS review-next-decide-keep: 前の最終レビューの ✅ は使わず、新しい ID を照合した回がマージを一度だけ頼む'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし '必須 1 件' $'指摘の一覧: 1 件\n- 1. 必須: a.js。影響: 表示のずれ'
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
add instruction human-1 '表示のずれを残す'
keep_line keep-old "$cr" instruction
result round-1 code-reviewer ❌ "$sha" なし '必須 1 件' $'指摘の一覧: 1 件\n- 1. 必須: b.js。影響: 入力消失'
newest=$(last_id)
run round-1
expect_leader "残した ❌ の照合を待つ（code-reviewer: ${newest}）"
echo 'PASS review-next-decide-keep: 同じ必須の件数でも指摘が変わると前の指示は移らない'

warn_findings=$'指摘の一覧: 1 件\n- 1. 推奨: c.js:1 名前。影響: なし'
inherited_round() {
	add "$1" orchestrator "確認するコミット: ${sha}${nl}返事を待つロール: $(mention "$2")${nl}観点: $2（テスト）${nl}頼み直さない観点: $3${nl}対象の PR: ${pr_url}${nl}レビューの回: 再確認"
}
inherited_keep() {
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$old" code-reviewer qa
	result round-1 code-reviewer "$1" "$old" なし 結果 "$warn_findings"
	cr=$(last_id)
	result round-1 qa ✅ "$old" なし
	human_instruction human-1-ok
	keep_line keep-1 "$cr" human-1-ok
	inherited_round round-2 qa "code-reviewer ${old}"
	result round-2 qa ✅ "$sha" なし
}
asked_again() {
	inherited_round round-3 code-reviewer "qa ${sha}"
	result round-3 code-reviewer "$1" "$sha" なし 結果 "$warn_findings"
	cr=$(last_id)
	keep_line keep-2 "$cr" human-1-ok
}

for case_spec in 'principal ❌' 'none ⚠️'; do
	read -r roster mark <<<"$case_spec"
	reset
	if [[ $roster == none ]]; then
		set_roster orchestrator code-reviewer qa
	else
		set_principal_pick claude-principal
	fi
	inherited_keep "$mark"
	run round-2
	expect_leader "残した指摘が前のコミットの結果（code-reviewer: ${cr}）"
	expect_no_calls pick-calls
	asked_again "$mark"
	run round-3
	expect_status 0
	if [[ $roster == none ]]; then
		[[ $(head -n 1 "$test_dir/out") == '次の依頼: マージの依頼' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
	else
		[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "最終レビューの依頼でない: $(<"$test_dir/out")"
	fi
done
echo 'PASS review-next-decide-keep: 前のコミットから引き継いだ結果を残すと止まり、今のコミットの結果を残すと進む'
