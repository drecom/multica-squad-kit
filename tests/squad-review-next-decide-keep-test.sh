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

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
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

reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ❌ "$sha" なし
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼を書いていない: $(<"$test_dir/out")"
[[ $(posted_body) == *$'マージの依頼: '"$sha"$'\n前の回: round-1\n'* ]] || fail "マージの依頼の形が違う: $(posted_body)"
expect_no_calls pick-calls
echo 'PASS review-next-decide-keep: 最上位の役のいない名簿では、残した ❌ だけの回からマージの依頼を書く'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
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
result round-1 code-reviewer ❌ "$sha" なし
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
result round-1 code-reviewer ❌ "$sha" なし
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
result round-1 code-reviewer ❌ "$sha" なし
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
add agent-instruction code-reviewer '直さず残してください'
keep_line keep-1 "$cr" agent-instruction
run round-1
expect_leader "残す指摘: の指示が、このタスクの人間のコメントでない（code-reviewer: agent-instruction）"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
keep_line keep-1 "$cr" no-such-comment
run round-1
expect_leader "残す指摘: の指示が、このタスクの人間のコメントでない（code-reviewer: no-such-comment）"
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
add agent-instruction code-reviewer '直さず残してください'
keep_line keep-bad "$cr" agent-instruction
human_instruction human-1-ok
keep_line keep-good "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
echo 'PASS review-next-decide-keep: 指示が人間のコメントでない行は、依頼を書かず理由つきで止まる。有効な行が別にあれば、それで残す'

reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_posted 最終レビュー "$(keep_final_body "残した ❌: $cr 指示: human-1-ok")"
reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
cr=$(last_id)
result round-1 qa ✅ "$sha" なし
add path orchestrator '道: 短い'
human_instruction human-1-ok
keep_line keep-1 "$cr" human-1-ok
run round-1
expect_leader '設計への指摘: あり'
echo 'PASS review-next-decide-keep: 残した ❌ は設計への指摘: あり の止まりから外れ、短い道の止まりは変わらない'

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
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
