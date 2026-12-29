#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
new=1111111111111111111111111111111111111111
newer=2222222222222222222222222222222222222222
judge_line() { printf '軽微の判定: 軽微 起点: %s head: %s 種類: %s' "$1" "$2" "$3"; }
setup_final() {
	set_merge_roster
	set_changed_files README.md
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
minor_round() {
	local round=$1 head=$2 line=$3
	review_round "$round" "$head" code-reviewer
	result "$round" code-reviewer ✅ "$head" なし 結果 "$line"
	printf '{"headRefOid": "%s"}\n' "$head" >"$test_dir/head.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$head" >"$test_dir/conf-out"
}
expect_final_requested() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー'* ]] || fail "最終レビューを頼んでいない: $(<"$test_dir/out")"
}

reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
run round-2
expect_status 0
body=$(posted_body)
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼へ進んでいない: $(<"$test_dir/out")"
[[ $body == *$'\nマージの依頼: '"$new"$'\n前の回: round-2\n'* ]] || fail "マージの依頼の頭が違う: $body"
[[ $body == *$'\n最終レビューの省略: 起点: '"$sha"' head: '"$new"$' 種類: コメント 判定: demo-code-reviewer-test\n'* ]] || fail "省略の行がない: $body"
[[ $(grep -c '^最終レビューの省略: ' <<<"$body") == 1 ]] || fail "省略の行が 1 つでない: $body"
[[ $body != *'最終レビューなし'* ]] || fail "短縮フローの行がある: $body"
expect_call_has compare-calls "${sha}...${new}"
echo 'PASS review-next-decide-final-skip: 軽微の判定があれば、最終レビューを頼まずに、省略の行を添えてマージを依頼する'

reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" 人が読む文書、コメント、OpenAPI\ の説明)"
run round-2
expect_status 0
[[ $(posted_body) == *' 種類: 人が読む文書、コメント、OpenAPI の説明 判定: '* ]] || fail "種類が写っていない: $(posted_body)"
echo 'PASS review-next-decide-final-skip: 種類は 3 つの語の組み合わせを写す'

not_skipped() {
	local name=$1
	expect_final_requested
	[[ $(posted_body) != *'最終レビューの省略:'* ]] || fail "${name}: 省略の行がある"
	[[ $(posted_body) == *"確認するコミット: ${2}"* ]] || fail "${name}: 最終レビューの確認するコミットが違う: $(posted_body)"
}
for case_name in 軽微でない 行なし 形が違う 別の起点 '別の head' 種類が違う 種類の重複 '行が 2 つ' 別のロール 最新でない 重要 '最後の最終が ❌' '最後の最終が ⚠️'; do
	reset
	setup_final
	case $case_name in
	軽微でない) minor_round round-2 "$new" "軽微の判定: 軽微でない 起点: $sha head: $new" ;;
	行なし) minor_round round-2 "$new" '' ;;
	形が違う) minor_round round-2 "$new" "軽微の判定: 軽微 起点: ${sha:0:7} head: $new 種類: コメント" ;;
	別の起点) minor_round round-2 "$new" "$(judge_line "$old" "$new" コメント)" ;;
	'別の head') minor_round round-2 "$new" "$(judge_line "$sha" "$newer" コメント)" ;;
	種類が違う) minor_round round-2 "$new" "$(judge_line "$sha" "$new" コード)" ;;
	種類の重複) minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント、コメント)" ;;
	'行が 2 つ') minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"$'\n'"$(judge_line "$sha" "$new" コメント)" ;;
	別のロール)
		review_round round-2 "$new" code-reviewer qa
		result round-2 code-reviewer ✅ "$new" なし 結果
		result round-2 qa ✅ "$new" なし 結果 "$(judge_line "$sha" "$new" コメント)"
		printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json" ;;
	最新でない)
		minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
		minor_round round-3 "$newer" ''
		new=$newer ;;
	重要)
		minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
		set_issue_labels label-imp ;;
	'最後の最終が ❌')
		reset
		set_merge_roster
		ok_round
		final_round final-1 "$sha" round-1
		result final-1 claude-principal ❌ "$sha" あり
		minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)" ;;
	'最後の最終が ⚠️')
		reset
		set_merge_roster
		ok_round
		final_round final-1 "$sha" round-1
		result final-1 claude-principal ⚠️ "$sha" なし
		minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)" ;;
	esac
	run round-2
	[[ $case_name != 最新でない ]] || run round-3
	not_skipped "$case_name" "$new"
	[[ $case_name != 最新でない ]] || new=1111111111111111111111111111111111111111
done
echo 'PASS review-next-decide-final-skip: 軽微でない・行がない・形が違う・起点か head が違う・別のロール・最新でない・重要・最後の最終が ❌ か ⚠️ のとき、最終レビューを頼む'

reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
touch "$test_dir/compare-fail"
run round-2
not_skipped '比較を読めない' "$new"
reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
fixture gh-compare | jq '.status = "diverged"' >"$test_dir/compare.json"
run round-2
not_skipped '祖先でない' "$new"
echo 'PASS review-next-decide-final-skip: 起点が head の祖先でない、または比較を読めないときは、最終レビューを頼む'

reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
minor_round round-3 "$newer" "$(judge_line "$sha" "$newer" コメント、人が読む文書)"
run round-3
expect_status 0
[[ $(posted_body) == *$'\n最終レビューの省略: 起点: '"$sha"' head: '"$newer"$' 種類: コメント、人が読む文書 判定: '* ]] || fail "2 回目の軽微の push が最初の起点を使っていない: $(posted_body)"
echo 'PASS review-next-decide-final-skip: 軽微な push が続いても、起点は最初の最終レビューのコミットのまま'

reset
setup_final
minor_round round-2 "$new" "$(judge_line "$sha" "$new" コメント)"
printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
printf 'head の取り込み: base の取り込みだけ（確認したコミット %s から 1 回、PR の差分は同じ） PR: %s head: %s\n' "$new" "$pr_url" "$old" >"$test_dir/baseonly-out"
run round-2
expect_status 0
body=$(posted_body)
[[ $body == *'最終レビューの省略: 起点: '"$sha"' head: '"$old"' '* ]] || fail "取り込みのあとの head で省略していない: $body"
[[ $body == *'head の取り込み:'* ]] || fail "head の取り込みの行がない: $body"
echo 'PASS review-next-decide-final-skip: head が動いたときは、base の取り込みだけなら省略のまま、取り込みの行を添える'

reset
setup_final
set_changed_files src/cart/Badge.tsx
review_round round-2 "$new" code-reviewer qa
result round-2 code-reviewer ✅ "$new" なし 結果 "$(judge_line "$sha" "$new" コメント)"
result round-2 qa ✅ "$sha" なし
add round-3 orchestrator "確認するコミット: ${new}"$'\n'"返事を待つロール: $(mention qa)"$'\n'"コミットが合わず頼み直すロール: qa"$'\n'"前の回: round-2"$'\n'"対象の PR: ${pr_url}"
result round-3 qa ✅ "$new" なし
printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json"
printf 'コンフリクト: MERGEABLE head: %s\n' "$new" >"$test_dir/conf-out"
run round-3
expect_status 0
[[ $(posted_body) == *$'\n最終レビューの省略: 起点: '"$sha"' head: '"$new"$' 種類: コメント 判定: demo-code-reviewer-test\n'* ]] || fail "頼み直した回で、元の回のコードレビューの判定を読んでいない: $(<"$test_dir/out") $(posted_body)"
echo 'PASS review-next-decide-final-skip: コードレビュー以外を頼み直した回は、前の回のコードレビューの判定を読む'

reset
setup_final
review_round round-2 "$new" code-reviewer qa
result round-2 code-reviewer ✅ "$new" なし 結果 "$(judge_line "$sha" "$new" コメント)"
result round-2 qa ❌ "$new" なし 結果 $'指摘の一覧: 1 件\n- 1. 必須: 表示。影響: 入力が消える'
qa_ng=$(jq -r '.[-1].id' "$test_dir/comments.json")
add human-keep human-1 'この指摘は直さず残してください'
add keep-1 orchestrator "残す指摘: ${qa_ng} 指示: human-keep"
printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json"
printf 'コンフリクト: MERGEABLE head: %s\n' "$new" >"$test_dir/conf-out"
run round-2
not_skipped '起点の回の指摘の記録と違う' "$new"
echo 'PASS review-next-decide-final-skip: 起点の回が残した指摘の記録と今の回の記録が違うときは、最終レビューを頼む'

reset
setup_final
review_round round-2 "$new" code-reviewer qa
result round-2 code-reviewer ✅ "$new" なし 結果 "$(judge_line "$sha" "$newer" コメント)"
result round-2 qa ✅ "$new" なし
add round-3 orchestrator "確認するコミット: ${newer}"$'\n'"返事を待つロール: $(mention qa)"$'\n'"観点: qa（テスト）"$'\n'"前の回: round-2"$'\n'"対象の PR: ${pr_url}"
result round-3 qa ✅ "$newer" なし
printf '{"headRefOid": "%s"}\n' "$newer" >"$test_dir/head.json"
printf 'コンフリクト: MERGEABLE head: %s\n' "$newer" >"$test_dir/conf-out"
run round-3
not_skipped '判定のある回のコミットが今の回と違う' "$newer"
echo 'PASS review-next-decide-final-skip: コードレビューの結果がある回の確認するコミットが今の回と違うときは、最終レビューを頼む'
