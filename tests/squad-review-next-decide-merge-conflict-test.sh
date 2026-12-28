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
echo 1 >"$test_dir/conflicts-status"
run final-1
expect_leader 'コンフリクトの規則を入れ直せない'
reset
final_ok
printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"
run final-1
expect_leader 'コンフリクト: CONFLICTING'
expect_call_lacks pr-watch-calls 'conflicts test-issue'
reset
final_ok
unlinked
printf 'CI %s: 失敗あり\n' "$sha" >"$test_dir/ciwait-out"
run final-1
expect_leader "CI ${sha}: 失敗あり"
expect_call_lacks pr-watch-calls 'conflicts test-issue'
reset
final_ok
unlinked
echo 1 >"$test_dir/ciwait-status"
run final-1
expect_failure 'CI の待ちを実行できない'
reset
final_ok
: >"$test_dir/conf-out"
run final-1
expect_status 0
[[ $(posted_body) == *$'\nコンフリクト: 未確認 head: '"$sha"$' 理由: 判定の行が出なかった\n'* ]] || fail "未確認の行がない: $(posted_body)"
[[ $(posted_body) == *'<th scope="row">コンフリクト</th><td>状態を確認できない</td>'* ]] || fail '判断表にコンフリクトの未確認がない'
echo 'PASS review-next-decide: マージの依頼の確認で止まる値は、書かず、状態も変えずにリーダーに任せる'

resume_after_conflict() {
	local kind=$1 link=$2 round
	reset
	if [[ $kind == principal ]]; then
		final_ok
		round=final-1
	else
		set_roster orchestrator code-reviewer qa
		ok_round
		round=round-1
	fi
	[[ $link == linked ]] || unlinked
	[[ $link == linked ]] || printf 'CI %s: 成功\n' "$sha" >"$test_dir/cinow-out"
	printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"
	run "$round"
	expect_leader 'コンフリクト: CONFLICTING'
	expect_call_lacks pr-watch-calls 'conflicts test-issue'
	expect_call_lacks pr-watch-calls 'unlinked test-issue'
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha" >"$test_dir/conf-out"
	run "$round"
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼'* ]] || fail "再開しても依頼が書かれない: $(<"$test_dir/out")"
	expect_call_has pr-watch-calls 'conflicts test-issue --leader orchestrator'
	if [[ $link == linked ]]; then
		expect_call_lacks pr-watch-calls 'unlinked test-issue'
	else
		grep -q -- "^unlinked test-issue ${round} ci-monitor --leader orchestrator" "$test_dir/pr-watch-calls" || fail "unlinked が登録されない: $(<"$test_dir/pr-watch-calls")"
	fi
	[[ $(grep -c -- '^conflicts test-issue' "$test_dir/pr-watch-calls") == 1 ]] || fail "conflicts の登録が 1 回でない: $(<"$test_dir/pr-watch-calls")"
}
for kind in principal plain; do
	for link in linked unlinked; do
		resume_after_conflict "$kind" "$link"
	done
done
echo 'PASS review-next-decide: コンフリクトで止まったあと、解消してから同じ回を再実行すると、最上位のロールの有無と紐付けの有無によらず conflicts（と、紐付いていなければ unlinked）を登録する'
