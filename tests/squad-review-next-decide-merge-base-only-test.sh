#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-merge-base-only-test.sh で実行する。
# squad-review-next decide のマージの依頼で、head が照合先と違うとき、base の取り込みだけで変わった head を一致と読むこと、
# 依頼に head の取り込みの行を添えること、読めないときと一致しないときに理由を添えて止まることを確認する。準備は tests/review-next-decide-common.sh にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

conf_old="コンフリクト: MERGEABLE head: $old"
match_line="head の取り込み: base の取り込みだけ（確認したコミット $sha から 1 回、PR の差分は同じ） PR: $pr_url head: $old"

# head を取り込み後の値にし、コンフリクトの行も同じ head で返す。
imported_head() {
	printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
	printf '%s\n' "$conf_old" >"$test_dir/conf-out"
}
short_pair() {
	set_merge_roster
	ok_round
	add path orchestrator '道: 短い'
}
final_ok() {
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}

# ---- 短い道。head が組の確認するコミットと違っても、base の取り込みだけなら一致として、依頼に行を添える。
reset
short_pair
imported_head
printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
run round-1
expect_merge_posted "$(merge_body round-1 "$old" '最終レビューなし（短い道）' "$match_line" "$conf_old" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
expect_calls pr-watch-calls $'link-check test-issue round-1\nbase-only test-issue '"$pr_url $old $sha"$'\nconflicts-check test-issue\nci-held test-issue round-1\nci test-issue ci-monitor round-1 --leader orchestrator\nci-wait test-issue orchestrator round-1\nconflicts test-issue --leader orchestrator'
echo 'PASS review-next-decide: 短い道は、base の取り込みだけで変わった head を一致と読み、行を最終レビューなしの行のあと、コンフリクトの行の前に添える'

# ---- 通常の道。最終レビューの確認したコミットと違っても、base の取り込みだけなら一致として、依頼に行を添える。
reset
final_ok
imported_head
printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
run final-1
expect_merge_posted "$(merge_body final-1 "$old" "$match_line" "$conf_old" '✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')" final-1
expect_call_has pr-watch-calls "base-only test-issue $pr_url $old $sha"
# 照合先が短い SHA でも、書かれた値をそのまま渡す。
reset
final_ok
add res-short claude-principal $'/note\n返事の回: final-1\n確認したコミット: '"${sha:0:7}"$'\n✅ demo-claude-principal-test: 結果\n設計への指摘: なし' final-1
imported_head
printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
run final-1
expect_status 0
expect_call_has pr-watch-calls "base-only test-issue $pr_url $old ${sha:0:7}"
echo 'PASS review-next-decide: 通常の道は、最終レビューの確認したコミットを照合先にして、base の取り込みだけで変わった head を一致と読む'

# ---- 一致するときは、照合を流さず、行を添えない。
reset
short_pair
run round-1
expect_status 0
expect_call_lacks pr-watch-calls base-only
[[ $(posted_body) != *'head の取り込み:'* ]] || fail "head が一致するのに行がある: $(posted_body)"
reset
final_ok
run final-1
expect_status 0
expect_call_lacks pr-watch-calls base-only
[[ $(posted_body) != *'head の取り込み:'* ]] || fail "head が一致するのに行がある: $(posted_body)"
# 最上位の役が名簿になければ照合先がなく、照合を流さない。
reset
set_roster orchestrator code-reviewer qa
ok_round
printf '{"headRefOid": "%s"}\n' "$old" >"$test_dir/head.json"
run round-1
expect_status 0
expect_call_lacks pr-watch-calls base-only
echo 'PASS review-next-decide: head が一致するとき、照合先がないときは、base の取り込みの照合を流さず、行を添えない'

# ---- 一致しない・読めない。書かず、理由を添えて止まり、コンフリクトや CI の確認へ進まない。
for path in short final; do
	if [[ $path == short ]]; then
		stop_text="PR の今の head（${old}）が組の確認するコミット（${sha}）と違う。今の head でレビューと E2E を頼み直す"
		setup=short_pair round=round-1
	else
		stop_text="PR の今の head（${old}）が最終レビューの確認したコミット（${sha}）と違う。今の head で最終レビューを頼み直す"
		setup=final_ok round=final-1
	fi
	# 行の理由を止まる文に添える。
	reasons=('PR の差分が違う')
	[[ $path == final ]] || reasons=('PR の差分が違う' '取り込みでないコミットがある' '照合先にたどり着かない' 'バイナリの差分がある' '差分を読めない' 'コミットが多すぎる')
	for reason in "${reasons[@]}"; do
		reset
		$setup
		imported_head
		printf 'head の取り込み: 一致しない（%s）\n' "$reason" >"$test_dir/baseonly-out"
		run "$round"
		expect_leader "${stop_text}（head の取り込み: 一致しない（${reason}））"
		expect_call_lacks pr-watch-calls conflicts
	done
	# 行が出ない、0 以外で終わる、行の形が違う、一致の行でも 0 以外で終わるときは、読めないとして止まる。
	reset
	$setup
	imported_head
	run "$round"
	expect_leader "${stop_text}（head の取り込み: 一致しない（読めない））"
	[[ $path == short ]] || continue
	reset
	$setup
	imported_head
	echo 1 >"$test_dir/baseonly-status"
	run "$round"
	expect_leader '一致しない（読めない）'
	reset
	$setup
	imported_head
	printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
	echo 1 >"$test_dir/baseonly-status"
	run "$round"
	expect_leader '一致しない（読めない）'
	reset
	$setup
	imported_head
	printf 'head の取り込み: 一致する\n' >"$test_dir/baseonly-out"
	run "$round"
	expect_leader '一致しない（読めない）'
	# 行の頭が違うものは、一致の行に見えても読まない。
	reset
	$setup
	imported_head
	printf '  %s\n' "$match_line" >"$test_dir/baseonly-out"
	run "$round"
	expect_leader '一致しない（読めない）'
	expect_call_lacks pr-watch-calls conflicts
done
echo 'PASS review-next-decide: base の取り込みだけと読めない head は、理由（読めないを含む）を添えて止まり、何も書かない'

# ---- 照合の結果は保存せず、流すたびに読み直す。一致と読んだあとに一致しなくなれば止まる。
reset
short_pair
imported_head
printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
run round-1
expect_status 0
: >"$test_dir/posted.jsonl"
: >"$test_dir/status-calls"
printf 'head の取り込み: 一致しない（PR の差分が違う）\n' >"$test_dir/baseonly-out"
run round-1
expect_leader '一致しない（PR の差分が違う）'
echo 'PASS review-next-decide: 照合の結果は保存せず、流すたびに読み直す'

reset
final_ok
imported_head
printf '%s\n' "${match_line/$pr_url/https://github.com/demo/project/pull/8}" >"$test_dir/baseonly-out.1"
printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
run final-1
expect_status 0
[[ $(grep -c '^link-check ' "$test_dir/pr-watch-calls") == 2 ]] || fail '別の PR の一致をそのまま使った'
[[ $(posted_body) == *"$match_line"* ]] || fail '確認した PR の照合の行がない'
echo 'PASS review-next-decide: 一致の行の PR が違えば、確認 1 から照合を流し直す'
