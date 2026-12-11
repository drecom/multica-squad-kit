#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

final_ok() {
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
not_stopped() {
	expect_status 0
	[[ $(<"$test_dir/out") != *'制御記録を読めない'* && $(<"$test_dir/out") != *'書く本文を読めない'* ]] || fail "止めている: $(<"$test_dir/out")"
}
wrote_once() {
	expect_status 0
	[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "書き済みにしている"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
}

for author in orchestrator qa; do
	reset
	ok_round
	[[ $author != qa ]] || add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
	add other "$author" $'> 修正の依頼: 直してください\n> 前の回: round-99'
	run round-1
	wrote_once
done
echo 'PASS review-next-decide: 別の回を指す読めない候補は、候補にせず、次の依頼を 1 回だけ書く'

reset
ok_round
add member human-1 $'> 修正の依頼: 直してください\n> 前の回: round-1'
run round-1
wrote_once
reset
ok_round
add member human-1 $'  前の回: round-1\n<div>\n修正の依頼: 直してください'
run round-1
wrote_once
for body in $'> 前の回: round-1' $'  前の回: round-1' $'<div>\n前の回: round-1'; do
	reset
	ok_round
	add res-extra qa $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n✅ demo-qa-test: 結果\n設計への指摘: なし\n\n'"$body"
	run round-1
	wrote_once
done
echo 'PASS review-next-decide: メンバーのコメントとロールの結果（返事の回: あり）の読めない書き方は、候補にせず、次の依頼を 1 回だけ書く'

reset
base_round
jq 'map(if .id == "round-1" then .content += "\n> 引用の行" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
add round-2 qa "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: round-1"$'\n'"対象の PR: ${pr_url}"
result round-2 qa ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
not_stopped

reset
base_round
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
add round-2 qa $'返事を待つロール: '"$(mentions qa)"$'\n> 引用の行\n前の回: round-1'
add round-3 qa $'コミットが合わず頼み直すロール: qa\n返事を待つロール: '"$(mentions qa)"$'\n前の回: round-2'
run round-3
expect_failure 'スクワッドを決められない'
echo 'PASS review-next-decide: 前の回: でたどる途中の回のコメントの引用の行は止めず、引用の続きの前の回: は数えないのでたどれず失敗する'

reset
ok_round
add final-quote orchestrator $'> 見直しの種類: 最終レビュー\n> 確認するコミット: '"$sha"
run round-1
not_stopped
reset
final_ok
add final-quote orchestrator $'> 見直しの種類: 最終レビュー\n> 確認するコミット: '"$sha"
run final-1
not_stopped
echo 'PASS review-next-decide: 同じコミットの最終レビューを引用した行があっても、止まらない'

for case_ in 'indent:行頭の空白:  字下げした行' 'html:HTML:<b>タグの行'; do
	IFS=: read -r _ _ line <<<"$case_"
	reset
	final_ok
	printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
	jq --arg line "$line" 'map(if .id == "pr-made" then .content = "PR を作りました https://github.com/demo/project/pull/7\n\n紐付けの失敗: PR をタスクに紐付けられなかった。\n" + $line else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	run final-1
	not_stopped
done
echo 'PASS review-next-decide: 写す紐付けの失敗: の段落の字下げの行と < の行があっても、止まらず書く'
