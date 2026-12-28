#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-followup-test-lib.sh"

followup_completed_one >"$test_dir/seed-out"
reset_db
printf '\n{{missing_value}}\n' >>"$TEST_PACKAGE/common/squad.md"
deny; no_writes
cp "$root/common/squad.md" "$TEST_PACKAGE/common/squad.md"
cp "$TEST_PACKAGE/common/autopilots.md" "$test_dir/autopilots-original"
sed 's/USAGE_CHECK_ASSIGNEE/{{missing_value}}/' "$test_dir/autopilots-original" >"$TEST_PACKAGE/common/autopilots.md"
deny; no_writes
cp "$test_dir/autopilots-original" "$TEST_PACKAGE/common/autopilots.md"
echo 'PASS followup: スクワッドかオートパイロットの値が不足したら、どちらにも書き込まない'
TEST_BAD_ROSTER=yes deny; no_writes
TEST_FAIL='squad member list' deny; no_writes
TEST_FAIL='agent list' deny; no_writes
echo 'PASS followup: ロールの一覧・エージェントの取得失敗や不正なロールの一覧は空集合と読み替えず止まる'
TEST_FAIL='squad update' deny; no_autopilot_writes
run
echo 'PASS followup: スクワッド更新の失敗を返し、再実行で続けられる'

reset_db
TEST_FAIL='squad member add' deny; no_autopilot_writes
run
[[ $(jq length "$TEST_DB/roster.json") == 25 ]]
echo 'PASS followup: メンバー追加の失敗後も、再実行で重複なくロールの一覧がそろう'
reset_db
TEST_FAIL='autopilot trigger-add' deny
[[ $(jq length "$TEST_DB/autopilots.json") == 1 ]]
run
[[ $(jq length "$TEST_DB/autopilots.json") == 3 ]]
echo 'PASS followup: 作成後のトリガー追加で失敗しても、再実行で同じオートパイロットに追加する'
: >"$TEST_DB/calls"; TEST_BAD_AUTOPILOTS=yes deny; no_autopilot_writes
echo 'PASS followup: 不正なオートパイロット一覧を未作成と扱わず、重ねて作らない'

reset_db
export TEST_DISABLED='codex-planner codex-designer codex-qa codex-implementer codex-fixer codex-principal codex-code-reviewer codex-ux-reviewer codex-security-reviewer codex-performance-reviewer' TEST_RUNTIMES='["claude"]'
run
jq -e 'length==15 and all(.[]; .member_id|startswith("agent-codex-")|not)' "$TEST_DB/roster.json" >/dev/null
[[ $(jq length "$TEST_DB/autopilots.json") == 3 ]]
echo 'PASS followup: 使わないランタイムのロールはロールの一覧に入れず、定期確認は全部作る'
unset TEST_DISABLED TEST_RUNTIMES
reset_db
jq '.creator_id="another"' "$TEST_DB/squad.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/squad.json"
deny; no_writes
echo 'PASS followup: スクワッドの所有者が変わったときは設定の書き込みを行わない'

restore_completed one
jq 'map(if .assignee_id=="agent-codex-security-reviewer" then .assignee_id="agent-codex-fixer" | .description="old" else . end)' "$TEST_DB/autopilots.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
export TEST_DISABLED='codex-fixer'
run
jq -e 'any(.[]; .assignee_id=="agent-codex-security-reviewer" and .description!="old")' "$TEST_DB/autopilots.json" >/dev/null
echo 'PASS followup: 共有の現在の担当が使わなくなったロールでも、自分のものと照合して有効な担当へ直す'
unset TEST_DISABLED
jq 'map(.description="old")' "$TEST_DB/autopilots.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
TEST_FAIL='autopilot update' deny
run
[[ $(jq length "$TEST_DB/autopilots.json") == 3 ]]
jq -e 'all(.[]; .description!="old")' "$TEST_DB/autopilots.json" >/dev/null
jq 'map(.cron_expression="0 0 * * *")' "$TEST_DB/triggers-auto-1.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/triggers-auto-1.json"
TEST_FAIL='autopilot trigger-update' deny
run
jq -e --arg cron "$(schedule_cron '週 1 回の依存ライブラリの脆弱性チェック demo example/project' '10 * * 1')" '.[0].cron_expression==$cron' "$TEST_DB/triggers-auto-1.json" >/dev/null
echo 'PASS followup: オートパイロットとスケジュールの更新失敗を返し、再実行で ID を保って直す'
