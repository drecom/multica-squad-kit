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
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator'
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "$ci_line" "${results[@]}")" final-1
echo 'PASS review-next-decide: スクワッドの外の見張り役で CI を待ち、ci-wait の行をそのままマージの依頼に添える'

# head の照合のあとで push が入ると、ci-wait は別の head の結果を返す。
for ci_state in 成功 '判断が要る結果あり（STALE 1 件）' '未確認（待つ上限の 2 時間を超えた）'; do
	reset
	set_ci_merge_roster
	approved_round
	printf 'CI %s: %s\n' "$old" "$ci_state" >"$test_dir/ciwait-out"
	run final-1
	expect_leader "確認の間に head が変わった（${sha} から ${old}）"
	expected_attempt=$'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1'
	expect_calls pr-watch-calls "$expected_attempt"$'\n'"$expected_attempt"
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

# 見張り役を決められない場合も読み取りが失敗した場合も、紐付けの確認より前に止まる。
change_agents() {
	jq "$1" "$test_dir/agents.json" >"$test_dir/agents.new"
	mv "$test_dir/agents.new" "$test_dir/agents.json"
}

while IFS=$'\t' read -r expected_status reason filter; do
	reset
	set_ci_merge_roster
	approved_round
	change_agents "$filter"
	run final-1
	case $expected_status in
	3) expect_leader "$reason" ;;
	1) expect_failure "$reason" ;;
	esac
	expect_nothing_written
	expect_no_calls pr-watch-calls
	expect_no_calls head-calls
done <<'CASES'
3	CI の見張り役を決められない（リーダーの指示に行がない）	map(if .id == "orchestrator" then .instructions = "" else . end)
3	CI の見張り役を決められない（値の行と食い違う）	map(if .id == "orchestrator" then .instructions += "\n## このプロジェクトの値\n- ci-monitor の ID: other" else . end)
3	CI の見張り役を決められない（所有者が合わない）	map(if .id == "ci-monitor" then .owner_id = "other" else . end)
3	CI の見張り役を決められない（見張り役の名前が合わない）	map(if .id == "ci-monitor" then .name = "other-ci-monitor-test" else . end)
3	CI の見張り役を決められない（見張り役がアーカイブ済み）	map(if .id == "ci-monitor" then .archived_at = "2026-11-10T00:00:00Z" else . end)
1	CI の見張り役を読めない	map(select(.id != "ci-monitor"))
1	CI の見張り役を読めない	map(if .id == "ci-monitor" then del(.owner_id) else . end)
CASES
echo 'PASS review-next-decide: 見張り役を照合できない理由と読み取り失敗は、PR の確認と依頼を止める'

# 実際の report が終了 1 の理由を知らせ、取得が復旧した同じ回だけでマージの依頼へ進める。
cp "$root/common/monitor/squad-review-wait" "$test_dir/monitor/squad-review-wait"
reset
set_ci_merge_roster
ok_round
final_round final-1 "$sha" round-1
cp "$test_dir/agents.json" "$test_dir/agents.valid"
change_agents 'map(select(.id != "ci-monitor"))'
echo claude-principal >"$test_dir/report-author"
printf '確認したコミット: %s\n✅ demo-claude-principal-test: 結果\n設計への指摘: なし\n' "$sha" >"$test_dir/principal-result.md"
(cd "$test_dir" && MULTICA_AGENT_ID=claude-principal bash monitor/squad-review-wait report test-issue final-1 principal-result.md)
jq -se 'length == 3
	and (.[0].body | contains("\n返事の回: final-1\n"))
	and (.[2].body | split("\n")[1] == "次の依頼を決められません: CI の見張り役を読めない")
	and all(.[]; .body | contains("マージの依頼:") | not)' "$test_dir/posted.jsonl" >/dev/null
expect_no_calls pr-watch-calls
expect_no_calls status-calls

# 結果と知らせは残し、次の実行の投稿だけを検査する。
mv "$test_dir/agents.valid" "$test_dir/agents.json"
rm -f "$test_dir/report-author"
: >"$test_dir/posted.jsonl"
run final-1
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1\nconflicts test-issue --leader orchestrator'
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" "CI ${sha}: 成功" "${results[@]}")" final-1
echo 'PASS review-next-decide: 取得失敗の理由を report が知らせ、同じ回で照合できてからマージの依頼に進む'
