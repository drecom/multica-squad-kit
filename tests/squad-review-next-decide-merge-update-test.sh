#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-merge-update-test.sh で実行する。
# squad-review-next decide のマージの依頼で、確認 4 が squad-pr-watch update-branch を流し、head を読み直して確認 2 と 3 をやり直し、
# CI の見張り役がある構成では ci-wait に --expect-checks を付けること、取り込みの行を依頼に添える条件、止まる条件を確認する。準備は tests/review-next-decide-common.sh にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

new=$old
conf_sha="コンフリクト: MERGEABLE head: $sha"
conf_new="コンフリクト: MERGEABLE head: $new"
match_line="head の取り込み: base の取り込みだけ（確認したコミット $sha から 1 回、PR の差分は同じ） PR: $pr_url head: $new"
merged="取り込み: 取り込んだ head: $new 前の head: $sha"
lines_all=('✅ demo-claude-principal-test: 結果' '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')

ci_final_ok() { # 見張り役がある構成で、最終レビューまで済んだ状態にする。回は final-1
	set_ci_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
final_ok() { # 見張り役がない構成
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}
update_out() { printf '%s\n' "$1" >"$test_dir/updatebranch-out"; }
# 1 回目の head の読み取りは今の head、2 回目（取り込みのあと）は新しい head を返す。新しい head は、確認したコミットと違うので、base の取り込みだけの照合を流す。
head_moves() {
	cp "$test_dir/head.json" "$test_dir/head.json.1"
	printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json"
	printf '%s\n' "$match_line" >"$test_dir/baseonly-out"
	printf '%s\n' "$conf_new" >"$test_dir/conf-out.2"
}
ciwait() { printf '%s\n' "$@" >"$test_dir/ciwait-out"; }

# ---- BEHIND を取り込み、新しい head で 2 と 3 を流し直し、新しい head の CI を待ってから依頼する。取り込んだ行は添えない。
reset
ci_final_ok
update_out "$merged"
head_moves
ciwait "CI ${new}: 成功"
run final-1
expect_merge_posted "$(merge_body final-1 "$new" "$match_line" "$conf_new" "CI ${new}: 成功" "${lines_all[@]}")" final-1
expect_calls update-calls "update-branch test-issue $pr_url $sha --leader orchestrator"
expect_calls pr-watch-calls $'link-check test-issue final-1\nconflicts-check test-issue\nbase-only test-issue '"$pr_url $new $sha"$'\nconflicts-check test-issue\nci test-issue ci-monitor final-1 --leader orchestrator\nci-wait test-issue orchestrator final-1 --expect-checks='"$new"$'\nconflicts test-issue --leader orchestrator'
[[ $(wc -l <"$test_dir/head-calls") -eq 3 ]] || fail "head の読み取りが 3 回でない: $(<"$test_dir/head-calls")"
[[ $(<"$test_dir/calls-gh.jsonl") != *update-branch* ]] || fail 'decide が gh pr update-branch を呼んでいる'
echo 'PASS review-next-decide: BEHIND を取り込み、新しい head で確認 2 と 3 をやり直し、--expect-checks を付けて CI を待ってから依頼し、取り込んだ行は添えない'

# ---- 取り込んだ直後にチェックが 0 件なら、依頼せず、チェックの登録を待つ記録を書く。
reset
ci_final_ok
update_out "$merged"
head_moves
ciwait "CI ${new}: 実行中（チェックの登録を待つ）"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中（チェックの登録を待つ）\n前の回: final-1\n' "$new")" final-1
expect_no_calls status-calls
expect_call_has pr-watch-calls "ci-wait test-issue orchestrator final-1 --expect-checks=$new"
expect_call_lacks pr-watch-calls 'conflicts test-issue'
echo 'PASS review-next-decide: 取り込んだ直後にチェックが 0 件なら、依頼せずにチェックの登録を待つ記録を書く'

# ---- CI の待ちのあとに BEHIND なら、同じ回の流し直しで取り込み直し、新しい head の CI を待つ（起きた規則を渡し、--expect-checks も付ける）。
reset
ci_final_ok
ciwait "CI ${sha}: 実行中"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$sha")" final-1
expect_call_lacks pr-watch-calls 'ci-wait test-issue orchestrator final-1 rule-1'
expect_call_lacks pr-watch-calls '--expect-checks'
: >"$test_dir/posted.jsonl"
: >"$test_dir/pr-watch-calls"
: >"$test_dir/update-calls"
: >"$test_dir/head-calls"
update_out "$merged"
head_moves
ciwait "CI ${new}: 実行中"
run final-1 rule-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中\n前の回: final-1\n' "$new")" final-1
expect_calls update-calls "update-branch test-issue $pr_url $sha --rule rule-1 --leader orchestrator"
expect_call_has pr-watch-calls "ci-wait test-issue orchestrator final-1 rule-1 --expect-checks=$new"
echo 'PASS review-next-decide: CI の待ちのあとに BEHIND なら、流し直しで取り込み直し、起きた規則と --expect-checks を渡して待つ'

# ---- 見張り役がなければ、取り込んで待たずに依頼し、取り込んだ行をコンフリクトの行の次に添える。
reset
final_ok
update_out "$merged"
head_moves
run final-1
expect_status 0
[[ $(posted_body) == *"取り込んだ head の CI は未確認です。"$'\n'* ]] || fail '冒頭に CI の案内がない'
[[ $(posted_body) == *"マージの前に人間がすること: GitHub の PR の画面で、head $new のチェックが通ったか確認する"* ]] || fail '人間がすることに head の CI 確認がない'
[[ $(posted_body) == *"$conf_new"$'\n'"$merged"* ]] || fail '取り込みの行がない'
expect_call_lacks pr-watch-calls ci-wait
expect_call_lacks pr-watch-calls 'ci test-issue'
expect_call_lacks pr-watch-calls ci-now
# 紐付いていなければ、新しい head で ci-now を流し、その行を取り込んだ行の次に添える。
reset
final_ok
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
update_out "$merged"
head_moves
printf 'CI %s: 成功\n' "$new" >"$test_dir/cinow-out"
run final-1
expect_status 0
expect_call_has pr-watch-calls 'ci-now test-issue orchestrator final-1 --full-head'
[[ $(posted_body) == *"$conf_new"$'\n'"$merged"$'\n'"CI ${new}: 成功"$'\n'* ]] || fail "行の並びが違う: $(posted_body)"
echo 'PASS review-next-decide: 見張り役がなければ、取り込んで待たずに依頼し、取り込んだ行をコンフリクトの行の次に添える（紐付いていなければ、新しい head の ci-now を続けて添える）'

# ---- 流し直した確認 2 と 3 で止まるときは、書かずに止まる。
reset
ci_final_ok
update_out "$merged"
head_moves
printf 'コンフリクト: CONFLICTING head: %s\n' "$new" >"$test_dir/conf-out.2"
run final-1
expect_leader 'コンフリクト: CONFLICTING'
expect_call_lacks pr-watch-calls ci-wait
reset
ci_final_ok
update_out "$merged"
head_moves
printf 'head の取り込み: 一致しない（PR の差分が違う）\n' >"$test_dir/baseonly-out"
run final-1
expect_leader '一致しない（PR の差分が違う）'
expect_call_lacks pr-watch-calls ci-wait
echo 'PASS review-next-decide: 取り込んだあとの確認 2 と 3 で止まる値が出れば、書かずに止まる'

# ---- 失敗は、依頼せずに止まる。コンフリクトの失敗も、ほかの失敗も、行を添えてリーダーに任せる。
for line in "取り込み: 失敗（コンフリクト） head: $sha" "取り込み: 失敗（gh pr update-branch が失敗） head: $sha" "取り込み: 失敗（60 秒たっても head が変わらない） head: $sha"; do
	reset
	ci_final_ok
	update_out "$line"
	run final-1
	expect_leader "$line"
	expect_call_lacks pr-watch-calls ci
	expect_call_lacks pr-watch-calls 'conflicts test-issue'
	[[ $(wc -l <"$test_dir/head-calls") -eq 1 ]] || fail "止まる行のあとに head を読み直している: $(<"$test_dir/head-calls")"
done
echo 'PASS review-next-decide: 取り込みの失敗は、コンフリクトもほかも、依頼せず行を添えて止まる'

# ---- 書かない行は、何も書かずに終わる。今の head に依頼済みで BEHIND でも、タスクのコメントは増えない。
reset
ci_final_ok
update_out "取り込み: 書かない（マージを依頼済み） head: $sha"
run final-1
expect_status 0
[[ $(<"$test_dir/out") == "次の依頼: 書かない（取り込み: 書かない（マージを依頼済み） head: ${sha}）" ]] || fail "標準出力が違う: $(<"$test_dir/out")"
expect_nothing_written
expect_call_lacks pr-watch-calls ci
expect_call_lacks pr-watch-calls 'conflicts test-issue'
echo 'PASS review-next-decide: 取り込みが書かないと言えば、何も書かず、確認の先へ進まない'

# ---- 取り込みの要らない PR は、依頼が今と同じになる。gh pr update-branch は decide から呼ばない。
reset
ci_final_ok
ciwait "CI ${sha}: 成功"
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_sha" "CI ${sha}: 成功" "${lines_all[@]}")" final-1
expect_calls update-calls "update-branch test-issue $pr_url $sha --leader orchestrator"
expect_call_lacks pr-watch-calls --expect-checks
expect_call_has pr-watch-calls 'ci-wait test-issue orchestrator final-1'
[[ $(wc -l <"$test_dir/head-calls") -eq 3 ]] || fail "head の読み取りが 3 回でない: $(<"$test_dir/head-calls")"
[[ $(<"$test_dir/calls-gh.jsonl") != *update-branch* ]] || fail 'decide が gh pr update-branch を呼んでいる'
# 未確認としないと言う行は、見張り役の有無によらず、コンフリクトの行の次に添える。行が出ないときと 0 以外で終わったときも未確認と同じに進む。
for variant in ci plain; do
	for line in "取り込み: 未確認 head: $sha" "取り込み: しない（Dependabot の PR） head: $sha"; do
		reset
		if [[ $variant == ci ]]; then ci_final_ok; else final_ok; fi
		update_out "$line"
		run final-1
		expect_status 0
		if [[ $variant == ci ]]; then
			expect_merge_posted "$(merge_body final-1 "$sha" "$conf_sha" "$line" "CI ${sha}: 成功" "${lines_all[@]}")" final-1
			expect_call_lacks pr-watch-calls --expect-checks
		else
			expect_merge_posted "$(merge_body final-1 "$sha" "$conf_sha" "$line" "${lines_all[@]}")" final-1
		fi
	done
done
for status in 0 1; do
	reset
	ci_final_ok
	: >"$test_dir/updatebranch-out"
	echo "$status" >"$test_dir/updatebranch-status"
	run final-1
	expect_merge_posted "$(merge_body final-1 "$sha" "$conf_sha" "取り込み: 未確認 head: $sha" "CI ${sha}: 成功" "${lines_all[@]}")" final-1
	expect_call_lacks pr-watch-calls --expect-checks
done
echo 'PASS review-next-decide: 取り込みの要らない PR は依頼が今と同じで、未確認としないは行を添え、行が出ないときと 0 以外で終わったときは未確認として進む'

# ---- 取り込みのコマンドが 0 以外で終わっても、head が変わっていれば、新しい head で 2 と 3 を流し直し、--expect-checks を付ける。
reset
ci_final_ok
: >"$test_dir/updatebranch-out"
echo 1 >"$test_dir/updatebranch-status"
head_moves
ciwait "CI ${new}: 成功"
run final-1
expect_merge_posted "$(merge_body final-1 "$new" "$match_line" "$conf_new" "取り込み: 未確認 head: $new" "CI ${new}: 成功" "${lines_all[@]}")" final-1
expect_call_has pr-watch-calls "ci-wait test-issue orchestrator final-1 --expect-checks=$new"
# 行が不要でも、読み直した head が変わっていれば、同じに流し直す。
reset
ci_final_ok
update_out "取り込み: 不要（CLEAN） head: $sha"
head_moves
ciwait "CI ${new}: 成功"
run final-1
expect_merge_posted "$(merge_body final-1 "$new" "$match_line" "$conf_new" "CI ${new}: 成功" "${lines_all[@]}")" final-1
expect_call_has pr-watch-calls "ci-wait test-issue orchestrator final-1 --expect-checks=$new"
echo 'PASS review-next-decide: 取り込みの行が取り込んだと言わなくても、読み直した head が変わっていれば、確認 2 と 3 をやり直して --expect-checks を付ける'

# ---- 取り込みのあとの head を読めなければ、止まる。取り込んだ行でも、不要の行でも同じ。
for line in "$merged" "取り込み: 不要（CLEAN） head: $sha" ''; do
	for defect in fail short; do
		reset
		ci_final_ok
		update_out "$line"
		if [[ $defect == fail ]]; then
			touch "$test_dir/head-fail.2"
		else
			printf '{"headRefOid": "short"}\n' >"$test_dir/head.json.2"
		fi
		run final-1
		expect_leader '取り込みのあとの head を読めない'
		expect_call_lacks pr-watch-calls ci
		expect_call_lacks pr-watch-calls 'conflicts test-issue'
	done
done
echo 'PASS review-next-decide: 取り込みのあとの head を読めなければ、行によらず、書かずに止まる'

reset
ci_final_ok
update_out "取り込み: 書かない（終わった規則で起きた） head: $sha"
run final-1 stale-rule
expect_status 0
expect_nothing_written
expect_calls update-calls "update-branch test-issue $pr_url $sha --rule stale-rule --leader orchestrator"
expect_call_lacks pr-watch-calls ci-wait
echo 'PASS review-next-decide: 終わった規則の ID を取り込みに渡し、書かない行で終了する'

restart_count() {
	[[ $(grep -c '^link-check ' "$test_dir/pr-watch-calls") -eq $1 ]] || fail "確認 1 の回数が $1 でない"
}

reset
ci_final_ok
printf '取り込み: やり直す（head が変わった） head: %s\n' "$new" >"$test_dir/updatebranch-out.1"
run final-1
expect_status 0
restart_count 2
reset
ci_final_ok
update_out "取り込み: やり直す（head が変わった） head: $new"
run final-1
expect_leader "確認の間に head が変わった（$sha から ${new}）"
restart_count 2
echo 'PASS review-next-decide: やり直す行で確認 1 に戻り、2 回目も変われば止まる'

reset
ci_final_ok
printf '%s\n' "$merged" >"$test_dir/updatebranch-out.1"
head_moves
ciwait "CI $sha: 成功"
printf 'CI %s: 実行中（チェックの登録を待つ）\n' "$new" >"$test_dir/ciwait-out.2"
run final-1
expect_posted 'CI の待ち' "$(printf 'マージの前の CI の待ち: CI %s: 実行中（チェックの登録を待つ）\n前の回: final-1\n' "$new")" final-1
restart_count 2
[[ $(grep -c "^ci-wait .*--expect-checks=$new$" "$test_dir/pr-watch-calls") == 2 ]] || fail '取り込んだ head を流し直しで引き継いでいない'
reset
ci_final_ok
printf '%s\n' "$merged" >"$test_dir/updatebranch-out.1"
head_moves
ciwait "CI $sha: 成功"
run final-1
expect_leader "確認の間に head が変わった（$new から ${sha}）"
restart_count 2
echo 'PASS review-next-decide: 取り込み前の head の CI 成功では依頼せず、流し直して新しい head の CI を確認する'

# CI 待ちの規則で起きて、CI の成功を読んだ直後に head が変わったとき。ci-wait が規則を消すので、流し直しでは起動時の規則 ID を渡さず、新しい head の CI を読み直す。
reset
ci_final_ok
printf '%s\n' "$merged" >"$test_dir/updatebranch-out.1"
printf '取り込み: 不要（CLEAN） head: %s\n' "$new" >"$test_dir/updatebranch-out.2"
head_moves
ciwait "CI $sha: 成功"
printf 'CI %s: 成功\n' "$new" >"$test_dir/ciwait-out.2"
printf '%s\n' "$conf_new" >"$test_dir/conf-out.3"
run final-1 fired-rule
expect_status 0
[[ $(<"$test_dir/out") != *終わった規則* ]] || fail "流し直しが終わった規則で止まった: $(<"$test_dir/out")"
expect_merge_posted "$(merge_body final-1 "$new" "$match_line" "$conf_new" "CI ${new}: 成功" "${lines_all[@]}")" final-1
[[ $(grep -c -- '--rule fired-rule' "$test_dir/update-calls") == 1 ]] || fail "起動時の規則 ID を渡すのは 1 回目の取り込みだけのはず: $(<"$test_dir/update-calls")"
[[ $(grep -c '^ci-wait test-issue orchestrator final-1 fired-rule' "$test_dir/pr-watch-calls") == 1 ]] || fail "起動時の規則 ID を ci-wait に渡すのは 1 回目だけのはず: $(<"$test_dir/pr-watch-calls")"
echo 'PASS review-next-decide: CI 待ちの規則を使い終えたあとの流し直しは、規則 ID を渡さず、新しい head の CI を読み直す'

reset
ci_final_ok
update_out "$merged"
run final-1
expect_status 0
expect_call_has pr-watch-calls "ci-wait test-issue orchestrator final-1 --expect-checks=$sha"
[[ $(grep -c '^conflicts-check ' "$test_dir/pr-watch-calls") == 2 ]] || fail '取り込んだ行で確認を流し直さなかった'
echo 'PASS review-next-decide: 取り込んだ行では、読み直しの head が同じでも確認 2 と 3 を流し直す'

for outcome in retry stop; do
	reset
	ci_final_ok
	printf '{"headRefOid": "%s"}\n' "$new" >"$test_dir/head.json.3"
	if [[ $outcome == stop ]]; then cp "$test_dir/head.json.3" "$test_dir/head.json.6"; fi
	run final-1
	restart_count 2
	if [[ $outcome == retry ]]; then expect_status 0
	else expect_leader "確認の間に head が変わった（$sha から ${new}）"; fi
done
echo 'PASS review-next-decide: 投稿直前の head の変化からも確認 1 に戻り、2 回目に止まる'

reset
ci_final_ok
update_out "取り込み: やり直す（head が変わった） head: $new"
cat >"$test_dir/bin/date" <<'EOF'
#!/usr/bin/env bash
if [[ $* == '+%s' ]]; then
	mark=$REVIEW_NEXT_TEST_DIR/start-clock
	if [[ -e $mark ]]; then echo 1241; else touch "$mark"; echo 1000; fi
else
	exec /bin/date "$@"
fi
EOF
chmod +x "$test_dir/bin/date"
run final-1
expect_leader "確認の間に head が変わった（$sha から ${new}）"
restart_count 1
echo 'PASS review-next-decide: 開始から 240 秒を超えていれば流し直さずに止まる'
