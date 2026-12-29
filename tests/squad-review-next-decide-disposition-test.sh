#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

conf_line="コンフリクト: MERGEABLE head: $sha"
skip='。扱い: 直さない（要件の外: 別のタスクで扱う）。影響:'
two_roles_round() {
	reset
	set_roster orchestrator code-reviewer qa
	base_round
}
keep_last_result() {
	local target
	target=$(jq -r '.[-1].id' "$test_dir/comments.json")
	add "human-$target" human-1 'この指摘は直さず残してください'
	add "keep-$target" orchestrator "残す指摘: $target 指示: human-$target"
}
warn_run() {
	two_roles_round
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$1"
	keep_last_result
	result round-1 qa ✅ "$sha" なし
	run round-1
}
expect_merges() {
	expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 推奨 "指摘の一覧: 2 件
- 1. 推奨: a.js:3。扱い: 直す。影響: 値がずれる
- 2. 推奨: b.js${skip} 順序が違う"
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 修正 "$(printf '%s PR の指摘を直してください。\n前の回: round-1\n修正の依頼: 1 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: code-reviewer（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention claude-fixer)" "$pr_url")"
expect_no_calls status-calls
echo 'PASS review-next-decide: 扱い: 直す を含む ❌ の結果は、修正の依頼を書き、マージの依頼を書かない'

item='推奨: a.js:3。影響: 値がずれる'
for treatment in '' '。扱い: 直す' "。扱い: 直さない（基準と食い違う: 設計の 3 章）" "。扱い: 直さない（直すと悪くなる: 読みやすさが下がる）" "。扱い: 直さない（要件の外: 別のタスク）"; do
	text="推奨: a.js:3${treatment}。影響: 値がずれる"
	warn_run "$(printf '指摘の一覧: 1 件\n- 1. %s' "$text")"
	expect_merges
	expect_merge_detail "$text"
done
echo 'PASS review-next-decide: 人間が残した ⚠️ の扱いの文と影響を元の番号のまま一覧に残す'

for listing in '' '指摘の一覧: 0 件' '指摘の一覧: 多い 件' $'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x' 	$'指摘の一覧: 1 件\n- 1. 推奨: a.js。影響: x\n- 2. 推奨: b.js。影響: y' 	$'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x\n- 1. 推奨: b.js。影響: y' 	$'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x\n- <b>html</b>' 	$'指摘の一覧: 1 件\n- 1. x\n\n指摘の一覧: 1 件\n- 1. y'; do
	warn_run "$listing"
	expect_leader '指摘の一覧を読めない（code-reviewer:'
done
echo 'PASS review-next-decide: 人間が残した ⚠️ の明細がないか、件数や番号が合わない一覧は依頼を出さずに止まる'

long=$(printf 'あ%.0s' $(seq 250))
warn_run "$(printf '指摘の一覧: 2 件\n- 1. %s\n- 5. 推奨: 長い文。影響: %s' "$item" "$long")"
expect_merges
expect_merge_detail "推奨: 長い文。影響: $long"
[[ $(posted_body) == *'指摘 2 件（下の 1・5）'* ]] || fail '一覧の番号が表と合わない'

sha2=89abcdef0123456789abcdef0123456789abcdef
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 推奨: b.js${skip} 順序が違う"
result round-1 qa ✅ "$sha" なし
review_round round-2 "$sha2" code-reviewer qa
jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
printf '{"headRefOid": "%s"}\n' "$sha2" >"$test_dir/head.json"
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merge_posted "$(merge_body round-2 "$sha2" "コンフリクト: MERGEABLE head: $sha2" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" round-2
body=$(posted_body)
[[ $body != *'data-squad-card="list"'* && $body != *'a.js:3'* && $body != *'b.js'* && $body != *'指摘 2 件'* ]] ||
	fail "直した指摘がマージの依頼に残った: $body"
echo 'PASS review-next-decide: ⚠️ を 2 件直したあとのマージの依頼に、残した指摘の行も直した指摘の中身もない'
