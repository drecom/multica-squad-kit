#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-followup-test-lib.sh"

reset_db
run
run
for role in codex-security-reviewer dependabot-merger; do
	jq -er --arg role "agent-$role" '[.[] | select(.assignee_id==$role and .project_id=="project-a")]
		| if length==1 then .[0].description else error("対象の登録が一意ではありません") end
		| select(type=="string" and length>0)' "$TEST_DB/autopilots.json" >"$test_dir/registered-$role"
	grep -qF 'git ls-remote --symref origin HEAD' "$test_dir/registered-$role"
	grep -qF '対象ブランチ:' "$test_dir/registered-$role"
	grep -qF 'git fetch origin +refs/heads/<ブランチ名>:refs/remotes/origin/<ブランチ名>' "$test_dir/registered-$role"
	grep -qF 'git checkout --detach refs/remotes/origin/<ブランチ名>' "$test_dir/registered-$role"
	if grep -Eq 'main の最新|--ref main|git fetch origin main|git checkout --detach origin/main|FETCH_HEAD' "$test_dir/registered-$role"; then
		echo "登録に main の固定が残っています: $role" >&2
		exit 1
	fi
done
grep -qF '確認したコミット:' "$test_dir/registered-codex-security-reviewer"
grep -qF 'squad-dependabot-merge example/project project-a list --base <対象ブランチ>' "$test_dir/registered-dependabot-merger"
echo 'PASS followup: セットアップを 2 回実行したあとの監査と Dependabot の登録に、デフォルトブランチの取得と結果の行が残る'

followup_completed_one
: >"$TEST_DB/calls"; run; no_writes
grep -q '^✔ [^+]*$' "$test_dir/out"
echo 'PASS followup: 同じ内容で再実行すると、スクワッド・メンバー・オートパイロット・トリガーを書かない'

jq '.instructions="old"' "$TEST_DB/squad.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/squad.json"
jq 'map(if .member_id=="agent-claude-planner" then .role="old" else . end)' "$TEST_DB/roster.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/roster.json"
jq 'map(.description="old" | .execution_mode="run_only" | .status="paused")' "$TEST_DB/autopilots.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
jq 'map(.cron_expression="0 0 * * *" | .timezone="UTC" | .enabled=false)+[{id:"webhook-a",kind:"webhook",enabled:true}]' "$TEST_DB/triggers-auto-1.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/triggers-auto-1.json"
run
jq -e 'any(.[]; .member_id=="agent-claude-planner" and .role!="old")' "$TEST_DB/roster.json" >/dev/null
jq -e 'all(.[]; .status=="paused" and .description!="old") and .[0].execution_mode=="create_issue"' "$TEST_DB/autopilots.json" >/dev/null
jq -e --arg cron "$(schedule_cron '週 1 回の依存ライブラリの脆弱性チェック demo example/project' '10 * * 1')" 'length==2 and .[0].cron_expression==$cron and .[0].timezone=="Asia/Tokyo" and .[0].enabled==false and .[1].kind=="webhook"' "$TEST_DB/triggers-auto-1.json" >/dev/null
echo 'PASS followup: 既存の指示・ロール・担当の設定とスケジュールを更新し、停止状態と手動の Webhook を保つ'
jq 'map(.cron_expression="0 * * * *")' "$TEST_DB/triggers-auto-3.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/triggers-auto-3.json"
run
jq -e --arg cron "$(schedule_cron '使用上限の監視 demo-owner' '* * * *')" 'length==1 and .[0].id=="schedule-auto-3" and .[0].cron_expression==$cron and .[0].timezone=="Asia/Tokyo"' "$TEST_DB/triggers-auto-3.json" >/dev/null
jq -e 'any(.[]; .id=="auto-3" and .title=="使用上限の監視 demo-owner")' "$TEST_DB/autopilots.json" >/dev/null
echo 'PASS followup: 毎時 0 分の既存のスケジュールを、同じトリガーのまま計算した分へ更新する'

cp "$TEST_DB/agents.json" "$test_dir/agents-before"
export TEST_DISABLED='codex-implementer codex-fixer codex-principal'
: >"$TEST_DB/calls"; run
jq -e 'all(.[]; .member_id!="agent-codex-implementer" and .member_id!="agent-codex-fixer" and .member_id!="agent-codex-principal") and any(.[]; .member_id=="other-agent")' "$TEST_DB/roster.json" >/dev/null
jq -e 'length==3 and all(.[]; .assignee_id|IN("agent-codex-security-reviewer","agent-dependabot-merger","agent-usage-monitor"))' "$TEST_DB/autopilots.json" >/dev/null
cmp "$TEST_DB/agents.json" "$test_dir/agents-before"
for role in codex-implementer codex-fixer codex-principal; do grep -q "demo-$role-owner" "$test_dir/err"; done
jq -e 'length==3 and all(.[]; startswith("demo-codex-"))' "$TEST_DB/removed-targets.json" >/dev/null
echo 'PASS followup: 使わなくなったロールはロールの一覧から外し、エージェントを消さずに名前を表示する'
unset TEST_DISABLED
run
[[ $(jq length "$TEST_DB/autopilots.json") == 3 ]]
jq -e 'any(.[]; .member_id=="agent-claude-planner")' "$TEST_DB/roster.json" >/dev/null
echo 'PASS followup: ロールを戻すと同じ実 ID をロールの一覧へ戻し、対応するオートパイロットを用意する'

jq 'map(if .assignee_id!="agent-usage-monitor" then .assignee_id="other-member-agent" | .description="Other member" else .project_id="another-project" | .description="Other project" end)' "$TEST_DB/autopilots.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
cp "$TEST_DB/autopilots.json" "$test_dir/other-autopilots"
: >"$TEST_DB/calls"; run; no_autopilot_writes
cmp "$TEST_DB/autopilots.json" "$test_dir/other-autopilots"
echo 'PASS followup: 共有の担当が別の人ならその指示・担当を保ち、別のプロジェクトの同名のものにも書かない'

