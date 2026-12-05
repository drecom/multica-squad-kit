#!/usr/bin/env bash
# マージ待ちの定期確認の登録と、以前の規則だけを消すことを確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export MULTICA_AGENT_ID=orchestrator
mark='紐付いていない PR のマージ待ちの見張りで起きました。'
rule() {
	fixture issue-wakeups | jq --arg id "$1" --arg instruction "$2" '.id=$id | .instruction=$instruction'
}
deleted_ids() { jq -sr '[.[] | select(.[0:3] == ["issue","wakeup","delete"]) | .[4]] | sort | join(",")' "$test_dir/calls.jsonl"; }


reset_fixture
jq 'del(.metadata.ci_watch_thread)' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment) >"$test_dir/output"
assert_jq '.metadata.ci_watch_thread == "trigger-comment"' "$test_dir/task.json"
assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "orchestrator")
	and (.[0].args | index("--parent") as $i | .[$i+1] == "trigger-comment")
	and (.[0].body | contains("squad-pr-watch unlinked-check test-issue orchestrator\n"))
	and (.[0].body | contains("紐付け: 食い違い"))
	and (.[0].body | contains("PR を作った役へ戻し、正しい PR を squad-pr-link で紐付け直してもらってください"))
	and (.[0].body | contains("紐付け: 作業先と違う、紐付け: 不正な pr_url"))
	and (.[0].body | contains("その行だけを添えて PR を作った役へ戻し、squad-pr-link で紐付け直すか metadata の pr_url と repository を直してもらってください"))
	and (.[0].body | contains("どちらかの PR がプロジェクトのリポジトリの一覧にないときだけ、致命的な問題（外へ出る変更）として人間を呼んでください"))
	and (.[0].body | contains("致命的な問題（外へ出る変更）として人間を呼んでください"))
	and (.[0].body | contains("元の値は写さず"))
	and (.[0].body | contains("両方の PR を示して人間を呼び") | not)
	and (.[0].body | contains("その行だけを添えて人間を呼び") | not)
	and (.[0].body | contains("CI <SHA>: 失敗あり"))
	and (.[0].body | contains("コンフリクト: CONFLICTING"))
	and (.[0].body | contains("記録のスレッド: trigger-comment"))' "$test_dir/wakeups.jsonl"
echo 'PASS unlinked: 見張り役がなければリーダーを起こし、きっかけを保存して行ごとの動きを指示する'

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
(unset MULTICA_AGENT_ID; cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/calls.jsonl ]]
echo 'PASS unlinked: 登録・削除の失敗やリーダー不明を、登録できたという出力に置き換えない'

for command in unlinked unlinked-check; do
	args=(test-issue trigger-or-leader monitor extra)
	for count in 0 1 4; do
		status=0
		bash "$script" "$command" "${args[@]:0:$count}" >"$test_dir/output" 2>"$test_dir/error" || status=$?
		[[ $status == 2 && ! -s $test_dir/output ]]
		grep -qF '使い方:' "$test_dir/error"
	done
done
echo 'PASS unlinked: 両方のコマンドは引数の不足・過剰を終了コード2で返す'

# 重複の整理に読む作成日時は、見本にある必須欄として確認する。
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

# 記録先は実物にある必須欄から読み、欄の欠落をきっかけのコメントで補わない。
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

# --leader <ID> は、MULTICA_AGENT_ID の代わりにリーダーを決める。役の実行から呼ぶときは、環境の ID が役のものになるため。
# 引数のどこにあっても受ける。見張り役を渡したときは、見張り役を起こし、リーダーは unlinked-check に渡す。
for form in 'trigger-comment --leader leader-x' '--leader leader-x trigger-comment'; do
	reset_fixture
	# shellcheck disable=SC2086
	(cd "$test_dir" && env -u MULTICA_AGENT_ID bash "$script" unlinked test-issue $form) >"$test_dir/output"
	assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "leader-x")
		and (.[0].args | index("--parent") as $i | .[$i+1] == "ci-thread")
		and (.[0].body | contains("squad-pr-watch unlinked-check test-issue leader-x\n"))' "$test_dir/wakeups.jsonl"
done
reset_fixture
jq 'map(if .id == "orchestrator" then .id = "leader-x" else . end)' "$test_dir/agents.json" >"$test_dir/agents.updated"
mv "$test_dir/agents.updated" "$test_dir/agents.json"
jq 'map(.leader_id = "leader-x")' "$test_dir/squads.json" >"$test_dir/squads.updated"
mv "$test_dir/squads.updated" "$test_dir/squads.json"
MULTICA_AGENT_ID=role-agent bash -c 'cd "$1" && bash "$2" unlinked test-issue trigger-comment monitor --leader leader-x' _ "$test_dir" "$script" >"$test_dir/output"
assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "monitor")
	and (.[0].body | contains("squad-pr-watch unlinked-check test-issue leader-x monitor\n"))
	and (.[0].body | contains("role-agent") | not)' "$test_dir/wakeups.jsonl"
reset_fixture
MULTICA_AGENT_ID=role-agent bash -c 'cd "$1" && bash "$2" unlinked test-issue trigger-comment --leader leader-x' _ "$test_dir" "$script" >"$test_dir/output"
assert_jq -s 'length == 1 and (.[0].args | index("--agent-id") as $i | .[$i+1] == "leader-x")
	and (.[0].body | contains("unlinked-check test-issue leader-x\n"))' "$test_dir/wakeups.jsonl"
echo 'PASS unlinked: --leader でリーダーを決め、環境の ID に頼らない。見張り役があれば見張り役を起こす'

# --leader も MULTICA_AGENT_ID もなければ失敗し、規則を作らない。--leader に値がなければ使い方のエラー。
reset_fixture
status=0
(cd "$test_dir" && env -u MULTICA_AGENT_ID bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/wakeups.jsonl && $(<"$test_dir/error") == *'--leader もありません'* ]]
status=0
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment --leader) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 2 && ! -s $test_dir/wakeups.jsonl && $(<"$test_dir/error") == '使い方:'* ]]
echo 'PASS unlinked: --leader も環境の ID もなければ失敗し、値のない --leader は使い方のエラー'
