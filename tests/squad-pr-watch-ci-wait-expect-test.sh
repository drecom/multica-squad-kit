#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"
head=abcdef0123456789abcdef0123456789abcdef01

fail() { echo "失敗: ${0##*/} の $1 行目の確認" >&2; exit 1; }
waiting_line="CI $head: 実行中（チェックの登録を待つ）"
other_head=123456789abcdef0123456789abcdef012345678
set_expect() {
	jq --argjson value "$1" '.metadata.ci_wait_expect = $value' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}
assert_waiting() {
	assert_jq -s 'length==1' "$test_dir/wakeups.jsonl"
	assert_jq --arg head "$head" '.metadata.ci_wait_head==$head and .metadata.ci_wait_expect==$head and .metadata.ci_wait_since==10000 and (.metadata | has("ci_wait_rule"))' "$test_dir/task.json"
	assert_jq '[.[] | select(.instruction | startswith("CI の待ちの規則で起きました。"))] | length==1' "$test_dir/rules.json"
	assert_jq '[.[] | select(.id == "old-wait")] | length==0' "$test_dir/rules.json"
}
assert_no_wait() {
	assert_cleared
	[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || fail "$1"
}

wait_fixture
status_pr none
wait_output "$waiting_line" --expect-checks
assert_waiting
echo 'PASS ci-wait --expect-checks: チェックが 0 件なら「チェックの登録を待つ」を出し、規則を作って ci_wait_expect に今の head を書く'

wait_fixture
old_wait
status_pr none
set_expect "\"$head\""
wait_output "$waiting_line" old-wait
assert_waiting
wait_fixture
old_wait
status_pr none
wait_output "CI $head: チェックなし" old-wait
assert_no_wait "$LINENO"
echo 'PASS ci-wait: フラグなしでも ci_wait_expect が今の head なら待ち、マークがなければ今のとおりチェックなしで終える'

for order in before after; do
	wait_fixture
	old_wait
	status_pr none
	if [[ $order == before ]]; then wait_output "$waiting_line" --expect-checks old-wait; else wait_output "$waiting_line" old-wait --expect-checks; fi
	assert_waiting
done
wait_fixture
old_wait
status_pr none
wait_output 'CI 待ち: 終わった規則で起きた' stale-rule --expect-checks
assert_jq '.metadata | has("ci_wait_expect") | not' "$test_dir/task.json"
assert_jq -s 'length==0' "$test_dir/wakeups.jsonl"
echo 'PASS ci-wait --expect-checks: 起きた規則の前後どちらでも受け、終わった規則では何も書かない'

for stale in "\"$other_head\"" '""' 1 true null '["x"]'; do
	wait_fixture
	old_wait
	status_pr none
	set_expect "$stale"
	wait_output "CI $head: チェックなし" old-wait
	assert_no_wait "$LINENO"
done
echo 'PASS ci-wait: ci_wait_expect が今の head と違う値・文字列でない値なら読まず、チェックなしで終えてマークを消す'

wait_fixture
old_wait
status_pr none
set_expect "\"$head\""
jq --arg head "$other_head" '.headRefOid=$head' "$test_dir/pr.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/pr.json"
wait_output "CI $other_head: チェックなし" old-wait
assert_cleared
echo 'PASS ci-wait: マークが前の head のままで head が変わったら、マークは効かず、チェックなしで終えてマークを消す'

for age in 7199 7200; do
	wait_fixture
	old_wait "$age"
	status_pr none
	set_expect "\"$head\""
	if ((age == 7200)); then
		wait_output "CI $head: 実行中（待つ上限の 2 時間を超えた）" old-wait
		assert_no_wait "$LINENO"
	else
		wait_output "$waiting_line" old-wait
		assert_jq -s 'length==1 and (.[0].args | index("--expires-in") as $i | .[$i+1]=="1s")' "$test_dir/wakeups.jsonl"
	fi
done
wait_fixture
old_wait 7200
status_pr none
wait_output "CI $head: 実行中（待つ上限の 2 時間を超えた）" old-wait --expect-checks
assert_no_wait "$LINENO"
echo 'PASS ci-wait: チェックの登録を待つのは 2 時間まで。上限を超えたら実行中の上限の行で終え、規則と記録を残さない'

wait_fixture
old_wait
status_pr SUCCESS
set_expect "\"$head\""
wait_output "CI $head: 成功" old-wait --expect-checks
assert_no_wait "$LINENO"
wait_fixture
old_wait
status_pr FAILURE
set_expect "\"$head\""
wait_output "$(printf 'CI %s: 失敗あり\nCI / test' "$head")" old-wait --expect-checks
assert_cleared
wait_fixture
old_wait
status_pr SUCCESS
jq '.statusCheckRollup[0].status="IN_PROGRESS" | .statusCheckRollup[0].conclusion=null' "$test_dir/pr.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/pr.json"
wait_output "CI $head: 実行中" old-wait --expect-checks
assert_jq -s 'length==1' "$test_dir/wakeups.jsonl"
assert_waiting
: >"$test_dir/wakeups.jsonl"
status_pr none
wait_output "$waiting_line"
assert_waiting
echo 'PASS ci-wait --expect-checks: 実行中にマークを書き、次の実行のチェックが 0 件でも待つ'

mv "$test_dir/bin/gh" "$test_dir/bin/checks-fixture"
cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [[ ${*: -2} == '--json headRefOid' ]]; then
	jq '{headRefOid}' "$PR_WATCH_TEST_DIR/pr.json"
	exit 0
fi
exec "$(dirname "$0")/checks-fixture" "$@"
EOF
chmod +x "$test_dir/bin/gh"
wait_fixture
touch "$test_dir/fail-gh"
wait_output "CI $head: 未確認" --expect-checks
assert_waiting
rm "$test_dir/fail-gh"
: >"$test_dir/wakeups.jsonl"
status_pr none
wait_output "$waiting_line"
assert_waiting
mv "$test_dir/bin/checks-fixture" "$test_dir/bin/gh"
echo 'PASS ci-wait --expect-checks: 最初にチェックを読めなくてもマークを書き、次の実行のチェックが 0 件でも待つ'

for status in SUCCESS none; do
	wait_fixture
	status_pr none
	cp "$test_dir/pr.json" "$test_dir/pending.json"
	status_pr "$status"
	mv "$test_dir/pr.json" "$test_dir/pr-after-first.json"
	cp "$test_dir/pending.json" "$test_dir/pr.json"
	if [[ $status == SUCCESS ]]; then
		wait_output "CI $head: 成功" --expect-checks
		assert_cleared
	else
		wait_output "$waiting_line" --expect-checks
		assert_waiting
	fi
	assert_jq -s 'length==1' "$test_dir/wakeups.jsonl"
done
echo 'PASS ci-wait --expect-checks: 規則を作った直後の再読でチェックが登録されていれば成功で終えてマークを消し、まだ 0 件なら待ちの行を出す'

wait_fixture
old_wait
status_pr none
set_expect "\"$head\""
requested orchestrator "マージの依頼: $head"
wait_output "CI $head: マージを依頼済み" old-wait --expect-checks
assert_no_wait "$LINENO"
echo 'PASS ci-wait --expect-checks: 同じ head にマージの依頼があれば依頼済みで終え、待たない'

wait_fixture
touch "$test_dir/fail-gh"
wait_output "CI $head: 未確認" "--expect-checks=$head"
assert_waiting
rm "$test_dir/fail-gh"
: >"$test_dir/wakeups.jsonl"
status_pr none
wait_output "$waiting_line"
assert_waiting
echo 'PASS ci-wait --expect-checks: PR を読めない回を挟んでも、引数で指定した head の登録を待つ'

wait_fixture
status_pr SUCCESS
wait_output "CI $head: 未確認" "--expect-checks=$other_head"
assert_no_wait "$LINENO"
echo 'PASS ci-wait --expect-checks: 別の head の結果では待ちの記録を作らず、読み取った head を返す'

wait_fixture
code=0
(cd "$test_dir" && bash "$script" ci-wait test-issue orchestrator --expect-checks 2>"$test_dir/usage-err") || code=$?
[[ $code == 2 && $(<"$test_dir/usage-err") == *'[--expect-checks[=<head>]]'* ]] || fail "$LINENO"
echo 'PASS ci-wait --expect-checks: フラグは引数の数に数えない'
