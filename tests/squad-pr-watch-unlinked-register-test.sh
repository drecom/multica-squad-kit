#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export MULTICA_AGENT_ID=orchestrator
mark='紐付いていない PR のマージ待ちの監視で起きました。'
rule() {
	fixture issue-wakeups | jq --arg id "$1" --arg instruction "$2" '.id=$id | .instruction=$instruction'
}
deleted_ids() { jq -sr '[.[] | select(.[0:3] == ["issue","wakeup","delete"]) | .[4]] | sort | join(",")' "$test_dir/calls.jsonl"; }
reset_fixture
jq 'del(.metadata.ci_watch_thread)' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output"
assert_jq '.metadata.ci_watch_thread == "trigger-comment"' "$test_dir/task.json"
assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "monitor")
	and (.[0].args | index("--parent") as $i | .[$i+1] == "trigger-comment")
	and (.[0].body | contains("squad-pr-watch unlinked-check test-issue orchestrator monitor\n"))
	and (.[0].body | contains("記録のスレッド: trigger-comment"))' "$test_dir/wakeups.jsonl"
echo 'PASS unlinked: 監視ロールを起動し、きっかけを保存して確認のコマンドを指示する'
for operation in delete create; do
	reset_fixture
	printf '%s\n' "$(rule old "$mark")" | jq -s . >"$test_dir/rules.json"
	printf 'issue wakeup %s' "$operation" >"$test_dir/fail"
	status=0
	(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/wakeups.jsonl ]]
done
reset_fixture
status=0
(unset MULTICA_AGENT_ID; cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/calls.jsonl ]]
echo 'PASS unlinked: 登録・削除の失敗やリーダー不明を、登録できたという出力に置き換えない'
for command in unlinked unlinked-check; do
	args=(test-issue trigger-or-leader monitor extra)
	for count in 0 1 2 4; do
		status=0
		bash "$script" "$command" "${args[@]:0:$count}" >"$test_dir/output" 2>"$test_dir/error" || status=$?
		[[ $status == 2 && ! -s $test_dir/output ]]
		grep -qF '使い方:' "$test_dir/error"
	done
done
echo 'PASS unlinked: 両方のコマンドは引数の不足・過剰を終了コード2で返す'
assert_jq '.entries["issue-wakeups"].items.fields | any(.[]; .path == "created_at" and .class == "required" and .nullable == false)' "$test_dir/contracts.json"
for value in absent null; do
	reset_fixture
	if [[ $value == absent ]]; then filter='del(.created_at)'; else filter='.created_at=null'; fi
	fixture issue-wakeups | jq "$filter | [. + {id:\"old\",instruction:\"$mark\"}]" >"$test_dir/rules.json"
	status=0
	(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/wakeups.jsonl ]]
	assert_jq 'map(.id) == ["old"]' "$test_dir/rules.json"
done
echo 'PASS unlinked: 作成日時が欠けた一覧では、規則を変えずに失敗を返す'
assert_jq '.entries["issue-wakeups"].items.fields | any(.[]; .path == "parent_comment_id" and .class == "required" and .nullable == true)' "$test_dir/contracts.json"
reset_fixture
touch "$test_dir/allow-missing-fields"
fixture issue-wakeups | jq 'del(.parent_comment_id) | [. + {id:"old"}]' >"$test_dir/rules.json"
status=0
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/wakeups.jsonl ]]
grep -q 'parent_comment_id' "$test_dir/error"
assert_jq 'map(.id) == ["old"]' "$test_dir/rules.json"
echo 'PASS unlinked: 規則の返信先の欄が欠けた一覧では、規則と記録先を変更しない'
rename_leader() {
	jq 'map(if .id == "orchestrator" then .id = "leader-x" else . end)' "$test_dir/agents.json" >"$test_dir/agents.updated"
	mv "$test_dir/agents.updated" "$test_dir/agents.json"
	jq 'map(.leader_id = "leader-x")' "$test_dir/squads.json" >"$test_dir/squads.updated"
	mv "$test_dir/squads.updated" "$test_dir/squads.json"
}
for form in 'trigger-comment monitor --leader leader-x' '--leader leader-x trigger-comment monitor'; do
	reset_fixture
	rename_leader
	# shellcheck disable=SC2086
	(cd "$test_dir" && env -u MULTICA_AGENT_ID bash "$script" unlinked test-issue $form) >"$test_dir/output"
	assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "monitor")
		and (.[0].args | index("--parent") as $i | .[$i+1] == "ci-thread")
		and (.[0].body | contains("squad-pr-watch unlinked-check test-issue leader-x monitor\n"))' "$test_dir/wakeups.jsonl"
done
reset_fixture
rename_leader
MULTICA_AGENT_ID=role-agent bash -c 'cd "$1" && bash "$2" unlinked test-issue trigger-comment monitor --leader leader-x' _ "$test_dir" "$script" >"$test_dir/output"
assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "monitor")
	and (.[0].body | contains("squad-pr-watch unlinked-check test-issue leader-x monitor\n"))
	and (.[0].body | contains("role-agent") | not)' "$test_dir/wakeups.jsonl"
echo 'PASS unlinked: --leader でリーダーを決め、環境の ID に頼らない。監視ロールを起こす'
reset_fixture
status=0
(cd "$test_dir" && env -u MULTICA_AGENT_ID bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/wakeups.jsonl && $(<"$test_dir/error") == *'--leader もありません'* ]]
status=0
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor --leader) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 2 && ! -s $test_dir/wakeups.jsonl && $(<"$test_dir/error") == '使い方:'* ]]
echo 'PASS unlinked: --leader も環境の ID もなければ失敗し、値のない --leader は使い方のエラー'

former_mark=$(jq -rn '"\u7d10\u4ed8\u3044\u3066\u3044\u306a\u3044 PR \u306e\u30de\u30fc\u30b8\u5f85\u3061\u306e\u898b\u5f35\u308a\u3067\u8d77\u304d\u307e\u3057\u305f\u3002"')
reset_fixture
printf '%s\n' "$(rule former "$former_mark"$'\n古い指示')" "$(rule current "$mark")" "$(rule ci 'PR の CI が終わりました。')" | jq -s . >"$test_dir/rules.json"
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output"
[[ $(deleted_ids) == current,former ]]
assert_jq -s --arg mark "$mark" 'length == 1 and (.[0].body | startswith($mark + "\n"))' "$test_dir/wakeups.jsonl"
echo 'PASS unlinked: 前の文の規則も新しい文の規則と同じに消し、新しい規則は新しい文で書く'

reset_fixture
rule former-late "$former_mark" | jq '.created_at = "2000-01-01T00:00:00Z" | .parent_comment_id = "ci-thread"' >"$test_dir/late-rule.json"
mv "$test_dir/bin/multica" "$test_dir/bin/multica-inner"
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env bash
"$PR_WATCH_TEST_DIR/bin/multica-inner" "$@" || exit
if [[ "${1-} ${2-} ${3-}" == 'issue wakeup create' ]]; then
	jq --slurpfile late "$PR_WATCH_TEST_DIR/late-rule.json" '. + $late' "$PR_WATCH_TEST_DIR/rules.json" >"$PR_WATCH_TEST_DIR/rules-late.json"
	mv "$PR_WATCH_TEST_DIR/rules-late.json" "$PR_WATCH_TEST_DIR/rules.json"
fi
STUB
chmod +x "$test_dir/bin/multica"
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output"
mv "$test_dir/bin/multica-inner" "$test_dir/bin/multica"
[[ $(deleted_ids) == "$(jq -r .id "$test_dir/wakeup-prototype.json")" ]]
assert_jq 'map(.id) == ["former-late"]' "$test_dir/rules.json"
echo 'PASS unlinked: 重複を除くときは、前の文の規則も数え、最も古いものを残す'
