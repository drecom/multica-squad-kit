#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

conf_line="コンフリクト: MERGEABLE head: $sha"

for with_principal in yes no; do
	reset
	if [[ $with_principal == yes ]]; then set_merge_roster; else set_roster orchestrator code-reviewer qa; fi
	ok_round
	add path orchestrator 'フロー: 短縮'
	run round-1
	expect_merge_posted "$(merge_body round-1 "$sha" '最終レビューなし（短縮フロー）' "$conf_line" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
	expect_no_calls pick-calls
	expect_calls pr-watch-calls $'link-check test-issue round-1\nconflicts-check test-issue\nci-held test-issue round-1\nci test-issue ci-monitor round-1 --leader orchestrator\nci-wait test-issue orchestrator round-1\nconflicts test-issue --leader orchestrator'
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/status-calls"
	printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
	run round-1
	expect_leader "PR の今の head（${old}）が組の確認するコミット（${sha}）と違う"
done
echo 'PASS review-next-decide: 短縮フローは組のコミットと head が合うときだけ進み、最終レビューなしの行を添える'

new_head_pair() {
	review_round round-2 "$old" code-reviewer qa
	all_ok round-2 "$old" code-reviewer qa
	printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$old" >"$test_dir/conf-out"
}
reset
set_merge_roster
ok_round
add path orchestrator 'フロー: 短縮'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" '最終レビューなし（短縮フロー）' "$conf_line" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
notice=$(posted_body)
[[ $notice != *$'\nフロー:'* && $notice != フロー:* ]] || fail "マージの依頼にフロー: で始まる行がある: $notice"
: >"$test_dir/posted.jsonl"
: >"$test_dir/status-calls"
add merge-notice orchestrator "$notice" round-1
new_head_pair
run round-2
expect_merge_posted "$(merge_body round-2 "$old" '最終レビューなし（短縮フロー）' "コンフリクト: MERGEABLE head: $old" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" round-2
expect_no_calls pick-calls
echo 'PASS review-next-decide: 生成したマージの依頼を記録に足しても短縮フローのままで、新しい head の組は最終レビューなしでマージへ進む'
reset
set_merge_roster
ok_round
add path orchestrator 'フロー: 短縮'
add merge-old orchestrator "$(merge_body round-1 "$sha" 'フロー: 短縮（最終レビューなし）' "$conf_line" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" round-1
new_head_pair
run round-2
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー\n依頼: posted-comment' ]] || fail "前の形の行で最終レビューを頼んでいない: $(<"$test_dir/out")"
[[ $(posted_body) == '見直しの種類: 最終レビュー'$'\n''確認するコミット: '"$old"$'\n'* ]] || fail "最終レビューの依頼の本文が違う: $(posted_body)"
echo 'PASS review-next-decide: 前の形のマージの依頼の行は短縮フローを外し、次の組で最終レビューを頼む'

final_without_short_flow() {
	reset
	set_merge_roster
	ok_round
	[[ -z $1 ]] || add path orchestrator "$1"
	run round-1
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 最終レビュー\n依頼: posted-comment' ]] || fail "最終レビューを頼んでいない: $(<"$test_dir/out")"
}
final_without_short_flow ''
plain_out=$(<"$test_dir/out")
plain_body=$(posted_body)
final_without_short_flow "$(jq -nr '"\u9053: \u77ed\u3044"')"
[[ $(<"$test_dir/out") == "$plain_out" && $(posted_body) == "$plain_body" ]] || fail "前の名前の行で出力が変わった: $(<"$test_dir/out") / $(posted_body)"
echo 'PASS review-next-decide: 前の名前の行だけのタスクは、フローの行がないタスクと同じに最終レビューを頼む'
