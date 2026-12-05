#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

written() {
	expect_status 0
	[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "書き済みを出していない: $(<"$test_dir/out")"
	expect_nothing_written
}
not_written() {
	expect_status 0
	[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "書き済みにしている"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
}

control_case() {
	reset
	ok_round
	add next "$2" "$3"
	run round-1
	echo "case: $1" >"$test_dir/case"
	not_written
}
control_case '前の回: だけ（リーダー）' orchestrator $'次の依頼です\n前の回: round-1'
control_case '前の回: だけ（決める実行の役）' qa $'次の依頼です\n前の回: round-1'
control_case '種類の行だけ' orchestrator '修正の依頼: 直してください'
control_case '逆引用符の囲みの中' orchestrator $'```\n修正の依頼: 直してください\n前の回: round-1\n```'
control_case '4 個の囲みの中の 3 個の囲みの例' orchestrator $'````\n```\n修正の依頼: 直してください\n前の回: round-1\n```\n````'
control_case '4 個の囲みの中の 3 個の囲みのあとの例' qa $'````md\n```\nx\n```\n修正の依頼: 直してください\n前の回: round-1\n````'
control_case '囲みの中の字下げ 4 個の終了風の行の例（リーダー）' orchestrator $'```\n    ```\n修正の依頼: 直してください\n前の回: round-1\n```'
control_case '囲みの中の字下げ 4 個の終了風の行の例（決める実行の役）' qa $'````md\n    ````\n修正の依頼: 直してください\n前の回: round-1\n````'
control_case '役の結果の中（返事の回: あり）' qa $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n✅ demo-qa-test: 結果\n設計への指摘: なし\n修正の依頼: 直してください\n前の回: round-1'
control_case '人間のコメント' human-1 $'修正の依頼: 直してください\n前の回: round-1'
control_case '決める実行の役でもリーダーでもないエージェント' claude-fixer $'修正の依頼: 直してください\n前の回: round-1'
control_case '存在しない回を指す' orchestrator $'修正の依頼: 直してください\n前の回: round-99'
echo 'PASS review-next-decide: 前の回: だけ・囲み（字下げ 4 個の終了風の行を含む）・結果・人間・ほかの役・存在しない回を指すコメントは、書き済みにしない'

for author in orchestrator qa; do
	reset
	ok_round
	add next "$author" $'> 修正の依頼: 直してください\n> 前の回: round-1'
	run round-1
	not_written
done
echo 'PASS review-next-decide: 引用の中の前の回: と種類の行は、数えない行なので書き済みにせず、止めずに次の依頼を書く'

reset
base_round
add early orchestrator $'修正の依頼: 直してください\n前の回: round-1'
jq 'map(if .id == "early" then .created_at = "2026-11-10T11:00:00Z" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
all_ok round-1 "$sha" code-reviewer qa
set_principal_pick claude-principal
run round-1
not_written
echo 'PASS review-next-decide: 回より前に書かれたコメントは、書き済みにしない'

reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
add pre qa $'修正の依頼: 直してください\n前の回: round-1'
result round-1 qa ✅ "$sha" なし
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
set_principal_pick claude-principal
run round-1
not_written
reset
base_round
all_ok round-1 "$sha" code-reviewer qa
add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
add post qa $'修正の依頼: 直してください\n前の回: round-1'
run round-1
written
echo 'PASS review-next-decide: 決める記録より前の決める実行の役のコメントは書き済みにせず、あとのものは書き済みにする'

for kind in 書き済み 次の依頼; do
	reset
	ok_round
	if [[ $kind == 書き済み ]]; then
		add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
		add post qa $'修正の依頼: 直してください\n前の回: round-1'
	fi
	run round-1
	status_with=$status
	out_with=$(<"$test_dir/out")
	reset
	ok_round
	if [[ $kind == 書き済み ]]; then
		add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
		add post qa $'修正の依頼: 直してください\n前の回: round-1'
	fi
	jq 'map(del(.source_task_id))' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	jq -e 'any(.[]; .author_type == "agent") and all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null || fail '欄を消せていません'
	run round-1
	[[ $status == "$status_with" ]] || fail "終了コードが欄のあるときと違う（$kind）: $status と $status_with"
	[[ $(<"$test_dir/out") == "$out_with" ]] || fail "出力が欄のあるときと違う（$kind）: $(<"$test_dir/out")"
	if [[ $kind == 書き済み ]]; then written; else not_written; fi
done
echo 'PASS review-next-decide: source_task_id のないエージェントのコメントでも、欄のあるときと同じ判定になる'
