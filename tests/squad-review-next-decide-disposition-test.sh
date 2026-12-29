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
warn_run() {
	two_roles_round
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$1"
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
expect_posted 修正 "$(printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: 1 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: code-reviewer（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention claude-fixer)" "$pr_url")"
expect_no_calls status-calls
echo 'PASS review-next-decide: 扱い: 直す を含む ❌ の結果は、修正の依頼を書き、マージの依頼を書かない'

item='推奨: a.js:3。影響: 値がずれる'
for treatment in '' '。扱い: 直す' "。扱い: 直さない（基準と食い違う: 設計の 3 章）" "。扱い: 直さない（直すと悪くなる: 読みやすさが下がる）" "。扱い: 直さない（要件の外: 別のタスク）"; do
	text="推奨: a.js:3${treatment}。影響: 値がずれる"
	warn_run "$(printf '指摘の一覧: 1 件\n- 1. %s' "$text")"
	expect_merges
	expect_recorded 1 'コード 1'
	[[ $(posted_body) != *'a.js:3'* && $(posted_body) != *'data-squad-card="list"'* ]] || fail "記録のみの指摘が並んだ: $(posted_body)"
done
echo 'PASS review-next-decide: 更新の前の「推奨」の項目は、扱いの値によらず並べず件数だけ出し、修正の依頼を書かない'

warn_run $'指摘の一覧: 7 件\n- 1. 修正対象: a.js。影響: x\n- 2. 記録のみ: b.js。影響: x\n- 3. 中（QA で再現）： c.js。影響: x\n- 4. 低(表示): d.js。影響: x\n- 5. 高: e.js。影響: x\n- 6. 高負荷で遅い f.js。影響: x\n- 7. 必須: g.js。影響: x'
expect_merges
for place in a c e g; do expect_merge_detail "$place.js。影響: x"; done
for place in b d f; do [[ $(merge_card_text) != *"$place.js"* ]] || fail "記録のみの指摘が並んだ: $place.js"; done
[[ $(posted_body) == *'指摘 4 件（下の 1・3・5・7）'* ]] || fail '残した項目の番号が表と合わない'
expect_recorded 3 'コード 3'
echo 'PASS review-next-decide: ⚠️ に混ざった修正対象の語の項目は並べ、記録のみの語と読めない語の項目は件数にする'

for listing in '' '指摘の一覧: 0 件' '指摘の一覧: 多い 件' $'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x' 	$'指摘の一覧: 1 件\n- 1. 推奨: a.js。影響: x\n- 2. 推奨: b.js。影響: y' 	$'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x\n- 1. 推奨: b.js。影響: y' 	$'指摘の一覧: 2 件\n- 1. 推奨: a.js。影響: x\n- <b>html</b>' 	$'指摘の一覧: 1 件\n- 1. x\n\n指摘の一覧: 1 件\n- 1. y'; do
	warn_run "$listing"
	expect_leader '指摘の一覧を読めない（code-reviewer:'
done
echo 'PASS review-next-decide: 明細がない ⚠️、件数や番号が合わない一覧は依頼を出さずに止まる'

long=$(printf 'あ%.0s' $(seq 250))
warn_run "$(printf '指摘の一覧: 2 件\n- 1. 中: %s\n- 5. 中: 長い文。影響: %s' "$item" "$long")"
expect_merges
expect_merge_detail "中: 長い文。影響: $long"
[[ $(posted_body) == *'指摘 2 件（下の 1・5）'* ]] || fail '一覧の番号が表と合わない'

design_review_round() {
	two_roles_round
	set_roster orchestrator code-reviewer qa security-reviewer
	add design-round orchestrator $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer security-reviewer)"
	result design-round code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 1 件\n- 1. 中: 設計の表。影響: 表がずれる'
	if [[ -n $1 ]]; then result design-round security-reviewer ⚠️ "$sha" あり 設計 "$1"; fi
	add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った code-reviewer、security-reviewer 0123456789ab' ""
	printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 中: 通常のコード。影響: 値がずれる'
	result round-1 qa ✅ "$sha" なし
}
design_review_round $'指摘の一覧: 1 件\n- 1. 中: 設計の入力。影響: 語が違う'
run round-1
expect_merges
for name in 'コード' '設計・コード' '設計・セキュリティ'; do
	[[ $(posted_body) == *"<th scope=\"row\">$name</th><td>指摘 1 件（下の 1）</td>"* ]] ||
		fail "判断表の群と番号が合わない: $name"
	[[ $(posted_body) == *"<td>$name</td><td class=\"item-number\">1</td>"* ]] ||
		fail "一覧の群と番号が判断表と合わない: $name"
done
expect_merge_detail '中: 設計の表。影響: 表がずれる'
expect_merge_detail '中: 設計の入力。影響: 語が違う'
expect_merge_detail '中: 通常のコード。影響: 値がずれる'
echo 'PASS review-next-decide: 設計の確認 2 ロールと通常のコードレビューは、別の 3 群でそれぞれの番号が合う'

for listing in '' 指摘なしの文 $'指摘の一覧: 2 件\n- 1. 推奨: 設計の入力。影響: 語が違う'; do
	design_review_round "$listing"
	run round-1
	expect_leader '設計の確認の指摘を読めない（'
done
echo 'PASS review-next-decide: 設計の確認の結果がないか指摘を読めないときは、投稿せずに止まる'

jq '. + [map(select(.id == "designer"))[0] + {id: "codex-designer", name: "demo-codex-designer-test", model: "gpt-5.5"}]' "$test_dir/agents.base.json" >"$test_dir/agents.new"
mv "$test_dir/agents.new" "$test_dir/agents.base.json"
sha2=89abcdef0123456789abcdef0123456789abcdef
flagged='推奨: a.js:3。扱い: 直さない（要件の外: 別のタスクで扱う）。影響: 値がずれる'
for order in '変えない 設計を変える' '設計を変える 変えない'; do
	read -r first last <<<"$order"
	reset
	set_roster orchestrator designer codex-designer code-reviewer qa
	base_round
	result round-1 code-reviewer ⚠️ "$sha" あり 結果 $'指摘の一覧: 1 件\n- 1. '"$flagged"
	result round-1 qa ✅ "$sha" なし
	reply=$(jq -r '[.[] | select(.author_id == "code-reviewer" and (.content | contains("返事の回: round-1\n")))][0].id' "$test_dir/comments.json")
	add bundle-request orchestrator "$(printf '設計への指摘のまとめ: 依頼 1 件\n- 指摘 1: code-reviewer https://example.test/issue#comment-%s（結果の 1 番）' "$reply")"
	add bundle-handled designer "設計への指摘の扱い: 1 $first"
	add bundle-handled-codex codex-designer "設計への指摘の扱い: 1 $last"
	add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
	review_round round-2 "$sha2" code-reviewer qa
	jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
	all_ok round-2 "$sha2" code-reviewer qa
	run round-2
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
	if [[ $last == 変えない ]]; then
		expect_merge_detail "$flagged"
	else
		[[ $(posted_body) != *"$flagged"* ]] || fail 'Codex の設計のロールが設計を変えると決めた指摘が一覧に残る'
	fi
done
echo 'PASS review-next-decide: Codex の設計のロールの扱いも数え、2 体の扱いは新しいコメントを使う'
