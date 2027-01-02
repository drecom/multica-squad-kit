#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

old=$(printf '%040d' 1)
design_lines="設計の版: 0123456789ab"$'\n'"読む範囲: PR の本文の設計を全体で読む"

for kind in '設計の見直し' '設計と PR の見直し'; do
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	add round-1 orchestrator "見直しの種類: ${kind}"$'\n'"確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mentions claude-principal code-reviewer)"$'\n'"$design_lines"
	result round-1 claude-principal ✅ "$sha" なし
	result round-1 code-reviewer ✅ "$old" なし
	run round-1
	expect_posted 頼み直し "見直しの種類: ${kind}"$'\n'"確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention code-reviewer)"$'\n'"コミットが合わず頼み直すロール: code-reviewer"$'\n'"前の回: round-1"$'\n'"$design_lines"
	expect_no_calls pick-calls

	body=$(posted_body)
	add decide-1 claude-principal '返事の待ち: 次の依頼を決めます' round-1
	add retry-1 claude-principal "$body" round-1
	result retry-1 code-reviewer ✅ "$old" なし
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/watch-calls"
	run retry-1
	expect_status 0
	[[ $(head -n 1 "$test_dir/out") == '次の依頼: 診断' ]] || fail "2 回続けた不一致が診断に進まない: $(<"$test_dir/out") $(<"$test_dir/err")"
done
echo 'PASS review-next-decide: 設計の見直しの回も、確認したコミットが合わないロールへ同じ設計の版で頼み直し、続けて合わなければ不一致の扱いに進む'

reset
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add round-1 orchestrator "見直しの種類: 設計の見直し"$'\n'"確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mentions claude-principal)"$'\n'"$design_lines"
result round-1 claude-principal ❌ "$old" なし 結果 '設計を読んだ範囲: 版が違う 0123456789ab'
run round-1
expect_leader '設計の見直しの回はリーダーが扱う'
echo 'PASS review-next-decide: 設計を読んだ範囲が数えない形の返事は、頼み直さずリーダーに任せる'

reset
set_roster orchestrator designer code-reviewer qa
add pr-made orchestrator "PR を作りました ${pr_url}" ""
add design-1 orchestrator "見直しの種類: 設計と PR の見直し"$'\n'"確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mentions code-reviewer qa)"$'\n'"$design_lines"
result design-1 qa ✅ "$sha" なし
result design-1 code-reviewer ✅ "$old" なし
run design-1
expect_status 0
body=$(posted_body)
add decide-1 qa '返事の待ち: 次の依頼を決めます' design-1
add retry-1 qa "$body" design-1
result retry-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 中: a.js:3。影響: 値がずれる'
review_round round-1 "$sha" code-reviewer qa
all_ok round-1 "$sha" code-reviewer qa
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
run round-1
expect_status 0
[[ $(head -n 1 "$test_dir/out") == '次の依頼: マージの依頼' ]] || fail "マージの依頼でない: $(<"$test_dir/out") $(<"$test_dir/err")"
expect_merge_detail '中: a.js:3。影響: 値がずれる'
echo 'PASS review-next-decide: 頼み直した設計の見直しの回の指摘も、マージの依頼の一覧に残る'
