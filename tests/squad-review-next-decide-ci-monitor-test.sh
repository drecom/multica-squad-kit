#!/usr/bin/env bash
# decide がスクワッドの名簿よりリーダーの指示を使って CI の見張り役を決めることを確認する。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

# CI の呼び出し時点で、マージの依頼がまだ書かれていないことを確認する。
mv "$test_dir/monitor/squad-pr-watch" "$test_dir/monitor/squad-pr-watch-stub"
cat >"$test_dir/monitor/squad-pr-watch" <<'STUB'
#!/usr/bin/env bash
case $1 in
ci | ci-wait)
	if [[ -s $REVIEW_NEXT_TEST_DIR/posted.jsonl ]]; then
		echo 'CI の確認より前にマージの依頼を書いた' >&2
		exit 1
	fi ;;
esac
exec "$(dirname "$0")/squad-pr-watch-stub" "$@"
STUB
chmod +x "$test_dir/monitor/squad-pr-watch"

conf_line="コンフリクト: MERGEABLE head: $sha"
results=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')
approved_round() {
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}

# セットアップと同じ構成では、見張り役がスクワッドの外にいても CI を待つ。
reset
set_ci_merge_roster
jq -e 'all(.[]; .member_id != "ci-monitor")' "$test_dir/members.json" >/dev/null
approved_round
ci_line="CI $(tr '[:lower:]' '[:upper:]' <<<"$sha"): 成功"
printf '%s\n' "$ci_line" >"$test_dir/ciwait-out"
run final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator'
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "$ci_line" "${results[@]}")" final-1
echo 'PASS review-next-decide: スクワッドの外の見張り役で CI を待ち、ci-wait の行をそのままマージの依頼に添える'

# head の照合のあとで push が入ると、ci-wait は別の head の結果を返す。
for ci_state in 成功 '判断が要る結果あり（STALE 1 件）' '未確認（待つ上限の 2 時間を超えた）'; do
	reset
	set_ci_merge_roster
	approved_round
	printf 'CI %s: %s\n' "$old" "$ci_state" >"$test_dir/ciwait-out"
	run final-1
	expect_leader "CI の結果の head（${old}）が照合した PR の head（${sha}）と違う"
	expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1\nci-wait test-issue orchestrator final-1'
done
echo 'PASS review-next-decide: 別の head の CI の行では依頼を止め、PR の head の確認をリーダーに戻す'

# 指示が「置かない」なら、手でメンバーに足された見張り役も使わない。
reset
set_roster orchestrator "${agent_roles[@]}" ci-monitor
approved_round
run final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nconflicts test-issue --leader orchestrator'
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "${results[@]}")" final-1
echo 'PASS review-next-decide: 指示が「置かない」なら、見張り役が名簿にあっても ci と ci-wait を流さない'

# 見張り役を決められない場合は、表の 2 の紐付けの確認より前に止まる。
reset
set_ci_merge_roster
approved_round
jq 'map(if .id == "orchestrator" then .instructions = "" else . end)' \
	"$test_dir/agents.json" >"$test_dir/agents.new" && mv "$test_dir/agents.new" "$test_dir/agents.json"
run final-1
reason='CI の見張り役を決められない（リーダーの指示に行がない）'
expect_leader "$reason"
[[ $(<"$test_dir/out") == "次の依頼を決められません: $reason" ]] || fail "理由の行が違う: $(<"$test_dir/out")"
expect_no_calls pr-watch-calls
echo 'PASS review-next-decide: 見張り役を決められなければ、PR を確認せず、コメントや状態の変更も行わずに終了 3 を返す'
