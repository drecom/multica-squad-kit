#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

unlinked() { printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"; }
conf_line="コンフリクト: MERGEABLE head: $sha"
final_ok() {
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
lines_all=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')

reset
final_ok
printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
run final-1
expect_leader "PR の今の head（${old}）が最終レビューの確認したコミット（${sha}）と違う"
expect_call_lacks pr-watch-calls 'conflicts test-issue'
reset
final_ok
add res-short claude-principal $'/note\n返事の回: final-1\n確認したコミット: '"${sha:0:7}"$'\n✅ demo-claude-principal-test: 結果\n設計への指摘: なし' final-1
run final-1
expect_status 0
reset
final_ok
echo 1 >"$test_dir/head-fail"
run final-1
expect_failure 'PR の今の head を読めない'
reset
final_ok
printf '{"headRefOid": "short"}\n' >"$test_dir/head.json"
run final-1
expect_failure 'PR の今の head を読めない'
reset
set_roster orchestrator code-reviewer qa
ok_round
printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
run round-1
expect_merge_posted "$(merge_body round-1 "$old" "コンフリクト: MERGEABLE head: $sha" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
echo 'PASS review-next-decide: 最上位のロールがあれば、PR の今の head を最終レビューの確認したコミットと照合し、一致しなければ書かない'

reset
set_merge_roster
base_round_without_qa() {
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$sha" code-reviewer
	all_ok round-1 "$sha" code-reviewer
	set_principal_pick claude-principal
}
base_round_without_qa
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_leader 'QA が選ばれる変更なのに、組に QA の結果がない'
expect_no_calls pr-watch-calls
expect_no_calls head-calls
set_changed_files README.md
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果')" final-1
reset
set_merge_roster
base_round_without_qa
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
set_changed_files web/App.tsx
run final-1
expect_leader 'QA が選ばれる変更なのに、組に QA の結果がない'
reset
set_merge_roster
base_round_without_qa
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
set_changed_files README.md
set_issue_labels label-imp
run final-1
expect_leader 'QA が選ばれる変更なのに、組に QA の結果がない'
reset
set_roster orchestrator code-reviewer claude-principal
add pr-made orchestrator "PR を作りました ${pr_url}" ""
review_round round-1 "$sha" code-reviewer
all_ok round-1 "$sha" code-reviewer
set_principal_pick claude-principal
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "QA のロールがないのに止まっている: $(<"$test_dir/out")"
echo 'PASS review-next-decide: QA が選ばれる変更で組に QA の結果がなければ、確認を実行せずにリーダーに任せる'

reset
final_ok
touch "$test_dir/post-fail"
run final-1
expect_failure 'コメントの投稿に失敗した'
expect_no_calls status-calls
expect_call_lacks state-calls 'stage test-issue'
expect_call_lacks state-calls 'now test-issue'
echo 'PASS review-next-decide: 書けないときはタスクの状態を変えない'

dv_approved() { add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った claude-principal 0123456789ab' ""; }
reset
final_ok
dv_approved
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "設計の版が一致しても依頼が書かれない: $(<"$test_dir/out")"
reset
final_ok
dv_approved
printf '設計の版: ffffffffffff\n' >"$test_dir/dv-out"
run final-1
expect_leader '確認した設計の版（0123456789ab）と違う'
expect_nothing_written
reset
final_ok
dv_approved
echo 1 >"$test_dir/dv-status"
run final-1
expect_leader '設計の版を読めない'
expect_nothing_written
reset
final_ok
dv_approved
printf '設計の版: 読めない（本文に ## 設計 の行がない）\n' >"$test_dir/dv-out"
run final-1
expect_leader '設計の版を読めない'
expect_nothing_written
approval_line() {
	reset
	final_ok
	add dv-approved orchestrator "設計の確認: 通った $1" ""
	printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
	echo 0 >"$test_dir/dv-status"
	run final-1
}
for locale in none C C.UTF-8; do
	(
		unset LANG "${!LC_@}"
		[[ $locale == none ]] || export LC_ALL=$locale
		for roles in 'claude-principal、codex-principal' 'code-reviewer、claude-principal、codex-principal' claude-principal 条件の照合; do
			approval_line "$roles 0123456789ab"
			expect_status 0
			[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "ロケール ${locale}: ロール「${roles}」の行で依頼が書かれない: $(<"$test_dir/out")"
		done
		for line in 'claude-principal　codex-principal 0123456789ab' 'claude-principal、codex　principal 0123456789ab' \
			'claude-principal 0123456789abc' 'claude-principal 0123456789AB' 'claude-principal 0123456789a' 'claude-principal 0123456789abx'; do
			approval_line "$line"
			expect_leader '設計の確認の行を読めない'
		done
	)
done
echo 'PASS review-next-decide: 設計の確認の行は、ロケールがなくても C でも UTF-8 でも、「、」でつないだロールと 条件の照合 を読み、全角空白のロールと形の違う設計の版で止まる'
reset
final_ok
echo 1 >"$test_dir/dv-status"
add old-approval orchestrator '承認した設計の版: ffffffffffff' ""
add wrong-author claude-principal '設計の確認: 通った claude-principal ffffffffffff' ""
add quoted-version orchestrator $'```\n設計の確認: 通った claude-principal ffffffffffff\n```' ""
run final-1
expect_leader '設計の確認: 通った の行がない'
expect_call_lacks pr-watch-calls 'design-version test-issue'
expect_nothing_written
dv_approved
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
echo 0 >"$test_dir/dv-status"
run final-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "行がなくても依頼が書かれない: $(<"$test_dir/out")"
echo 'PASS review-next-decide: 設計の確認の数える行があれば照合し、違うか読めなければ書かない。以前の承認の行だけなら書かない'
