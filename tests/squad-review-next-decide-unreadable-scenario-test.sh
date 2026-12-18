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

reply() { add "$1" "$2" $'/note\n返事の回: round-1\n'"$3"; }
expect_stop() {
	local line expected="次の依頼を決められません: $1"
	shift
	for line; do expected+=$'\n'"$line"; done
	expect_status 3
	[[ $(<"$test_dir/out") == "$expected" ]] || { printf '期待した出力:\n%s\n実際の出力:\n%s\n標準エラー:\n%s\n' "$expected" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
	expect_nothing_written
}
two_unreadable="返事の結果が読めない: qa（欠けた行: マークの行、設計への指摘（あり か なし））、security-reviewer（欠けた行: 確認したコミット）"

reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" code-reviewer qa security-reviewer
reply res-code code-reviewer "確認したコミット: $sha"$'\n✅ demo-code-reviewer-test: 結果\n設計への指摘: なし'
reply res-qa qa "確認したコミット: $sha"
reply res-sec security-reviewer $'✅ demo-security-reviewer-test: 結果\n設計への指摘: なし'
run round-1
expect_stop "$two_unreadable" '返事の一覧:' \
	"- code-reviewer: ✅、確認したコミット ${sha}、コメント res-code" \
	'- qa: 読めない（欠けた行: マークの行、設計への指摘（あり か なし））、コメント res-qa' \
	'- security-reviewer: 読めない（欠けた行: 確認したコミット）、コメント res-sec'
echo 'PASS review-next-decide: 読めない 2 ロールは、理由の行に両方の名前と欠けた行を出す'

mixed_round() {
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	add "$1" orchestrator "${2}確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mentions ux-reviewer security-reviewer qa performance-reviewer code-reviewer)"$'\n'"観点: テスト"$'\n'"対象の PR: ${pr_url}"
}
mixed_replies() {
	add res-sec security-reviewer $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$sha"$'\n❌ demo-security-reviewer-test: 指摘\n設計への指摘: なし' "$1"
	add res-code code-reviewer $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$sha"$'\n⚠️ demo-code-reviewer-test: 指摘\n設計への指摘: なし' "$1"
	add res-qa qa $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$sha" "$1"
	add res-perf performance-reviewer $'/note\n> 返事の回: '"$1"$'\n確認したコミット: '"$sha"$'\n✅ demo-performance-reviewer-test: 結果\n設計への指摘: なし' "$1"
	add res-ux ux-reviewer $'/note\n返事の回: '"$1"$'\n未実行: 検証スキルが未記入' "$1"
}
mixed_rows=(
	'返事の一覧:'
	"- code-reviewer: ⚠️、確認したコミット ${sha}、コメント res-code"
	'- performance-reviewer: 返っていない（数えない位置の 返事の回 の行: コメント res-perf の 2 行目、引用）'
	'- qa: 読めない（欠けた行: マークの行、設計への指摘（あり か なし））、コメント res-qa'
	"- security-reviewer: ❌、確認したコミット ${sha}、コメント res-sec"
	'- ux-reviewer: 未実行、コメント res-ux'
)

reset
mixed_round round-1 ''
mixed_replies round-1
run round-1
expect_stop '検証スキルが未記入で未実行（ux-reviewer）' "${mixed_rows[@]}"

reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" performance-reviewer qa
reply res-qa qa "確認したコミット: $sha"
run round-1
expect_stop '返事の結果が読めない: qa（欠けた行: マークの行、設計への指摘（あり か なし））' '返事の一覧:' \
	'- performance-reviewer: 返っていない' \
	'- qa: 読めない（欠けた行: マークの行、設計への指摘（あり か なし））、コメント res-qa'

reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" performance-reviewer qa
result round-1 qa ✅ "$sha" なし
run round-1
expect_stop '返事の結果がない: performance-reviewer' '返事の一覧:' \
	'- performance-reviewer: 返っていない' \
	"- qa: ✅、確認したコミット ${sha}、コメント res-qa-2"
echo 'PASS review-next-decide: ❌・読めない・返っていない・未実行の混ざった回は、理由の行のあとにロールの名前の順の一覧を出し、読めないロールを理由の行にする'

reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" performance-reviewer qa
result round-1 qa ✅ "$sha" なし
add res-perf performance-reviewer $'/note\n```\n返事の回: round-1\n確認したコミット: '"$sha"$'\n✅ demo-performance-reviewer-test: 結果\n設計への指摘: なし\n```' round-1
run round-1
expect_stop '返事の結果がない: performance-reviewer' '返事の一覧:' \
	'- performance-reviewer: 返っていない（数えない位置の 返事の回 の行: コメント res-perf の 3 行目、囲み）' \
	"- qa: ✅、確認したコミット ${sha}、コメント res-qa-2"
echo 'PASS review-next-decide: 返事の回: を囲みの中に書いたロールは、返っていない の項目にコメントの ID・行・理由を添える'

for case_ in '設計の見直し:設計の見直しの回はリーダーが扱う' '設計と PR の見直し:設計の見直しの回はリーダーが扱う' '診断:診断の回はリーダーが扱う'; do
	reset
	mixed_round round-1 "見直しの種類: ${case_%%:*}"$'\n'
	mixed_replies round-1
	run round-1
	expect_stop "${case_#*:}" "${mixed_rows[@]}"
done
echo 'PASS review-next-decide: 設計の見直しの回と診断の回の止まりにも、一覧を出す'

reset
ok_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: round-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n前の回: round-1'
add fix-3 orchestrator $'修正の依頼: 3 回目\n前の回: round-1'
review_round round-2 "$sha" qa
result round-2 qa ❌ "$sha" なし
run round-2
expect_stop '修正の依頼が 3 回に達している（手戻りの見直しか続行の確認）' '返事の一覧:' \
	"- qa: ❌、確認したコミット ${sha}、コメント res-qa-8"

reset
final_ok
printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"
run final-1
expect_stop "コンフリクト: CONFLICTING head: $sha" '返事の一覧:' \
	"- claude-principal: ✅、確認したコミット ${sha}、コメント res-claude-principal-5"
echo 'PASS review-next-decide: 返事を集計したあとの止まりにも、一覧を出す'

reset
ok_round
add round-9 claude-fixer "確認するコミット: $sha"$'\n'"返事を待つロール: $(mentions qa)"$'\n'"観点: qa（テスト）"$'\n'"前の回: round-1"
run round-9
expect_stop '回を認められない（制御記録の種類を示す行がない）'
echo 'PASS review-next-decide: 回を認める前の止まりには、一覧を出さない'
