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
control_case '前の回: だけ（決める実行のロール）' qa $'次の依頼です\n前の回: round-1'
control_case '種類の行だけ' orchestrator '修正の依頼: 直してください'
control_case '逆引用符の囲みの中' orchestrator $'```\n修正の依頼: 直してください\n前の回: round-1\n```'
control_case '4 個の囲みの中の 3 個の囲みの例' orchestrator $'````\n```\n修正の依頼: 直してください\n前の回: round-1\n```\n````'
control_case '4 個の囲みの中の 3 個の囲みのあとの例' qa $'````md\n```\nx\n```\n修正の依頼: 直してください\n前の回: round-1\n````'
control_case '囲みの中の字下げ 4 個の終了風の行の例（リーダー）' orchestrator $'```\n    ```\n修正の依頼: 直してください\n前の回: round-1\n```'
control_case '囲みの中の字下げ 4 個の終了風の行の例（決める実行のロール）' qa $'````md\n    ````\n修正の依頼: 直してください\n前の回: round-1\n````'
control_case 'ロールの結果の中（返事の回: あり）' qa $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n✅ demo-qa-test: 結果\n設計への指摘: なし\n修正の依頼: 直してください\n前の回: round-1'
control_case '人間のコメント' human-1 $'修正の依頼: 直してください\n前の回: round-1'
control_case '決める実行のロールでもリーダーでもないエージェント' claude-fixer $'修正の依頼: 直してください\n前の回: round-1'
control_case '存在しない回を指す' orchestrator $'修正の依頼: 直してください\n前の回: round-99'
echo 'PASS review-next-decide: 前の回: だけ・囲み（字下げ 4 個の終了風の行を含む）・結果・人間・ほかのロール・存在しない回を指すコメントは、書き済みにしない'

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
echo 'PASS review-next-decide: 決める記録より前の決める実行のロールのコメントは書き済みにせず、あとのものは書き済みにする'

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

former_retry_case() {
	reset
	base_round
	[[ -z $1 ]] || jq --arg line "$1" 'map(if .id == "round-1" then .content += "\n" + $line else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	[[ -z $1 ]] || mv "$test_dir/comments.new" "$test_dir/comments.json"
	result round-1 code-reviewer ✅ "$sha" なし
	result round-1 qa ✅ "$old" なし
	run round-1
	expect_status 0
}
former_retry_case ''
plain_out=$(<"$test_dir/out")
plain_body=$(posted_body)
former_retry_case "$(jq -nr '"\u30b3\u30df\u30c3\u30c8\u304c\u5408\u308f\u305a\u983c\u307f\u76f4\u3059\u5f79: qa\n\u5217\u6319\u3092\u983c\u3080\u90e8\u54c1: src/cart/Badge.tsx:formatCount"')"
[[ $(<"$test_dir/out") == "$plain_out" && $(posted_body) == "$plain_body" ]] || fail "前の名前の行で結果が変わった: $(<"$test_dir/out") / $(posted_body)"
echo 'PASS review-next-decide: 前の名前の頼み直しと列挙の行は、行がない回と同じに頼み直す'

former_watch_case() {
	reset
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
	printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
	printf '{"id": "rule-1"}\n%s\n' "$1" >"$test_dir/unlinked-out"
	run final-1
}
former_watch_case ''
plain_status=$status
plain_out=$(<"$test_dir/out")
plain_body=$(posted_body)
former_watch_case "$(jq -nr '"\u898b\u5f35\u308a: 1 \u6642\u9593\u304a\u304d\u30012026-11-17 \u307e\u3067"')"
[[ $status == "$plain_status" && $(<"$test_dir/out") == "$plain_out" && $(posted_body) == "$plain_body" ]] || fail "前の名前の監視の行で結果が変わった: $status / $(<"$test_dir/out") / $(posted_body)"
echo 'PASS review-next-decide: 前の名前の監視の出力は、行がない出力と同じに扱う'
