#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
new=1111111111111111111111111111111111111111
judge_line() { printf '軽微の判定: 軽微 起点: %s head: %s 種類: %s' "$1" "$2" "$3"; }
jq '. + [map(select(.id == "codex-code-reviewer"))[0] + {id: "codex-qa", name: "demo-codex-qa-test"}]' "$test_dir/agents.base.json" >"$test_dir/agents.new"
mv "$test_dir/agents.new" "$test_dir/agents.base.json"
for side in claude- codex-; do
	code=${side}code-reviewer
	ux=${side}ux-reviewer
	reset
	set_roster claude-implementer orchestrator qa "$code" "$ux" claude-principal designer ci-monitor
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$old" "$code" "$ux"
	result round-1 "$code" ✅ "$old" なし
	result round-1 "$ux" ✅ "$old" なし
	add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention "$ux")"$'\n'"観点: ux-reviewer（テスト）"$'\n'"頼み直さない観点: code-reviewer ${old}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
	result round-2 "$ux" ✅ "$sha" なし
	set_principal_pick claude-principal
	run round-2
	expect_status 0
	[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "${side}の観点を頼み直さない行を前の回の結果として扱わず、最終レビューへ進まない: $(<"$test_dir/out") $(posted_body)"
	[[ $(posted_body) != *'頼み直すロール'* ]] || fail "頼まなかった観点のコミットが違うことを理由に頼み直した: $(posted_body)"
done
echo 'PASS review-next-decide-viewpoint: 頼み直さない観点は観点の名前から、新しいキーのロールの前の回の結果を指す'

reset
set_roster claude-implementer orchestrator qa claude-code-reviewer claude-principal designer ci-monitor
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$old" claude-code-reviewer qa
result round-1 claude-code-reviewer ✅ "$old" なし
add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention claude-code-reviewer)"$'\n'"観点: code-reviewer（テスト）"$'\n'"頼み直さない観点: qa ${old}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
result round-2 claude-code-reviewer ✅ "$sha" なし
run round-2
expect_status 3
[[ $(head -n 1 "$test_dir/out") == '次の依頼を決められません: '* ]] || fail "前の回に結果がない観点で止まらない: $(<"$test_dir/out")"
expect_nothing_written
echo 'PASS review-next-decide-viewpoint: 前の回に結果がない観点は、新しいキーのロールでも返事なしとして止まる'

reset
set_roster claude-implementer orchestrator qa claude-ux-reviewer claude-principal designer ci-monitor
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$old" claude-ux-reviewer
result round-1 claude-ux-reviewer ✅ "$old" なし
add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention claude-ux-reviewer)"$'\n'"観点: ux-reviewer（テスト）"$'\n'"頼み直さない観点: code-reviewer ${old}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
result round-2 claude-ux-reviewer ✅ "$sha" なし
run round-2
expect_status 3
[[ $(head -n 1 "$test_dir/out") == '次の依頼を決められません: '*'頼み直さない観点のロールがロールの一覧にない'* ]] || fail "一覧にない観点で止まらない: $(<"$test_dir/out")"
expect_nothing_written
echo 'PASS review-next-decide-viewpoint: 頼み直さない観点に当たるロールがロールの一覧になければ止まる'

reset
set_roster claude-implementer orchestrator codex-qa claude-code-reviewer claude-principal designer ci-monitor
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$old" claude-code-reviewer codex-qa
result round-1 claude-code-reviewer ✅ "$old" なし
result round-1 codex-qa ✅ "$old" なし
add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention claude-code-reviewer)"$'\n'"観点: code-reviewer（テスト）"$'\n'"頼み直さない観点: qa ${old}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
result round-2 claude-code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "codex-qa の結果が E2E の結果として数えられない: $(<"$test_dir/out") $(posted_body)"
echo 'PASS review-next-decide-viewpoint: codex-qa の前の回の結果は E2E の観点の結果として数える'

codex_qa_merge() {
	reset
	set_roster orchestrator claude-code-reviewer codex-qa claude-principal
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$sha" claude-code-reviewer "$@"
	all_ok round-1 "$sha" claude-code-reviewer "$@"
	set_principal_pick claude-principal
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
	set_changed_files web/App.tsx
	run final-1
}
codex_qa_merge
expect_leader 'QA が選ばれる変更なのに、組に QA の結果がない'
codex_qa_merge codex-qa
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "codex-qa の結果がある組で止まっている: $(<"$test_dir/out")"
echo 'PASS review-next-decide-viewpoint: 画面に触れる変更は、codex-qa の結果があればマージの依頼へ進み、なければ止まる'

for side in claude- codex-; do
	code=${side}code-reviewer
	reset
	set_roster claude-implementer orchestrator qa "$code" claude-principal designer ci-monitor
	set_changed_files README.md
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$sha" "$code" qa
	result round-1 "$code" ✅ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
	review_round round-2 "$new" "$code"
	result round-2 "$code" ✅ "$new" なし 結果 "$(judge_line "$sha" "$new" コメント)"
	printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$new" >"$test_dir/conf-out"
	run round-2
	expect_status 0
	body=$(posted_body)
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "${side}の軽微の判定でマージの依頼へ進んでいない: $(<"$test_dir/out")"
	[[ $body == *$'\n最終レビューの省略: 起点: '"$sha"' head: '"$new"$' 種類: コメント 判定: demo-'"$code"$'-test\n'* ]] || fail "省略の行がない: $body"
done
echo 'PASS review-next-decide-viewpoint: 軽微の判定は、新しいキーの code-reviewer のロールの結果から読む'

switch_roster() {
	reset
	set_roster claude-implementer claude-fixer orchestrator qa codex-qa claude-code-reviewer codex-code-reviewer claude-principal designer ci-monitor
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
}
switch_roster
review_round round-1 "$sha" codex-code-reviewer codex-qa
result round-1 codex-code-reviewer ✅ "$old" なし
result round-1 codex-qa ✅ "$old" なし
printf 'ロール: code-reviewer claude-code-reviewer\nロール: qa qa\n前の結果: qa [res-x](#comment-res-x)\n振り分け: code-reviewer Claude に余裕がある。工程: review\n振り分け: qa Claude に余裕がある。工程: review\n使用率の確認: review は待たない（頼むロール: code-reviewer、qa）。上限に達した枠はない\n' >"$test_dir/review-pick-out"
run round-1
expect_posted 頼み直し "$(printf '確認するコミット: %s\n返事を待つロール: %s\nコミットが合わず頼み直すロール: claude-code-reviewer、qa\n前の回: round-1\n前の結果: qa [res-x](#comment-res-x)\n振り分け: code-reviewer Claude に余裕がある。工程: review\n振り分け: qa Claude に余裕がある。工程: review\n対象の PR: %s\nレビュー前の検証: 定義なし' "$sha" "$(mentions claude-code-reviewer qa)" "$pr_url")"
expect_calls watch-calls 'watch test-issue round-1 --agent-id orchestrator claude-code-reviewer qa'
echo 'PASS review-next-decide-viewpoint: 頼み直しは、使用率の確認が選んだロールを宛先と監視先にし、振り分けと前の結果の行を写す'

switched_round() {
	switch_roster
	review_round round-1 "$sha" claude-code-reviewer codex-qa
	result round-1 claude-code-reviewer ✅ "$sha" なし
	result round-1 codex-qa ✅ "$old" なし
	add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: round-1"$'\n'"対象の PR: ${pr_url}"
}
switched_round
result round-2 qa ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "担当を替えた ✅ のあとで最終レビューへ進まない: $(<"$test_dir/out") $(posted_body)"
switched_round
result round-2 qa ❌ "$sha" なし
run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "担当を替えた ❌ のあとで修正へ進まない: $(<"$test_dir/out") $(posted_body)"
grep -q '直す指摘: qa（' <<<"$(posted_body)" || fail "直す指摘が qa でない: $(posted_body)"
echo 'PASS review-next-decide-viewpoint: 担当を替えて頼み直した観点は、前の担当の結果を拾わない'
