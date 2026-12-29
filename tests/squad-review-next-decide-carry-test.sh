#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
conf_line="コンフリクト: MERGEABLE head: $sha"
first_round() {
	local qa_commit=${1:-$old} qa_mark=${2:-✅}
	set_merge_roster
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$old" code-reviewer qa
	result round-1 code-reviewer ✅ "$old" なし
	result round-1 qa "$qa_mark" "$qa_commit" なし
}
second_round() {
	add round-2 orchestrator "確認するコミット: ${sha}"$'\n'"返事を待つロール: $(mention code-reviewer)"$'\n'"観点: code-reviewer（テスト）"$'\n'"${1-頼み直さない観点: qa ${old}}"$'\n'"対象の PR: ${pr_url}"$'\n'"レビューの回: 再確認"
}
reset
first_round
second_round
result round-2 code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "前の回の結果を使う観点があるのに、最終レビューを頼まない: $(posted_body)"
[[ $(posted_body) != *'頼み直すロール'* ]] || fail "頼まなかった観点のコミットが違うことを理由に頼み直した: $(posted_body)"
echo 'PASS review-next-decide: 頼み直さない観点は前の回の結果を今の回の結果として扱い、頼んだ観点だけをコミットで照合する'

reset
first_round
second_round ''
result round-2 code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "行がない回は、頼んだ観点だけで次へ進む: $(posted_body)"
reset
first_round "$sha"
second_round $'```text\n'"頼み直さない観点: qa ${old}"$'\n```'
result round-2 code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(posted_body) == '見直しの種類: 最終レビュー'* ]] || fail "囲みの中の頼み直さない観点の行を数えた: $(posted_body)"
echo 'PASS review-next-decide: 囲みの中の頼み直さない観点の行は、数えない'

reset
first_round
second_round "頼み直さない観点: qa ${old:0:12}"
result round-2 code-reviewer ✅ "$sha" なし
run round-2
expect_status 3
[[ $(head -n 1 "$test_dir/out") == '次の依頼を決められません: '* ]] || fail "不正な行で止まらない: $(<"$test_dir/out")"
expect_nothing_written
echo 'PASS review-next-decide: 頼み直さない観点の行が壊れていれば、リーダーに止まって返す'

reset
first_round "$sha"
second_round
result round-2 code-reviewer ✅ "$sha" なし
run round-2
expect_status 3
expect_nothing_written
echo 'PASS review-next-decide: 頼み直さない観点の前の回の結果が行のコミットと合わなければ、その観点を返事なしとして止まる'

reset
first_round "$old" ⚠️
second_round
result round-2 code-reviewer ✅ "$sha" なし
set_principal_pick claude-principal
run round-2
expect_status 0
[[ $(posted_body) == *'PR の指摘を直してください。'* ]] || fail "頼み直さない観点の ⚠️ があるのに、修正を頼まない: $(posted_body)"
[[ $(posted_body) != *'見直しの種類: 最終レビュー'* ]] || fail "頼み直さない観点の ⚠️ があるのに、最終レビューを頼んだ: $(posted_body)"
echo 'PASS review-next-decide: 頼み直さない観点の ⚠️ は直していない指摘として修正へ回し、最終レビューへ進まない'
