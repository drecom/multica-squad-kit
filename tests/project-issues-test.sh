#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/project-issues-test.XXXXXX")
# 標準エラーを err に向けたまま止まっても、trap が err 自身へ書き足し続けないよう、元の標準エラーを控えて出す。
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" "${TEST_DB:-$test_dir}/work/issue-error" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/package"
cp "$root/VERSION" "$test_dir/package/"
cp -R "$root/lib" "$root/common" "$test_dir/package/"
printf '#!/bin/bash\nexec %q %q "$TEST_DB" "$@"\n' "$(command -v python3)" "$root/tests/setup-runtime-cli.py" >"$test_dir/bin/multica"
chmod +x "$test_dir/bin/multica"
cat >"$test_dir/driver" <<'DRIVER'
set -euo pipefail
root=$TEST_PACKAGE
cd "$root"
die() { printf '%s\n' "$*" >&2; exit 1; }
source "$root/lib/ui.sh"
source "$root/lib/questions.sh"
source "$root/lib/check.sh"
source "$root/lib/workspace.sh"
source "$root/lib/project.sh"
source "$root/lib/setup-issues.sh"
source "$root/lib/project-changes.sh"
source "$root/lib/webhooks.sh"
source "$root/lib/installation.sh"
server_url=https://example.test
workspace_id=workspace-a
project_id=project-a
host_owner_id=actor
people=$(mc workspace member list --output json)
squad_id=squad-a
project_work=$TEST_DB/work
mkdir -p "$project_work"
enabled=${TEST_ENABLED:-'orchestrator dependabot-merger'}
dependabot_webhook=${TEST_WEBHOOK:-true}
selected_repositories='[{"repository":"example/one"},{"repository":"example/two"}]'
if [[ -n ${TEST_ADDED_REPO:-} ]]; then
 selected_repositories=$(jq -c --arg repo "$TEST_ADDED_REPO" '.+[{repository:$repo}]' <<<"$selected_repositories")
fi
project_name=Demo; workspace_name=Workspace
created_agents=0; created_squads=0; created_autopilots=0
runtimes='["codex"]'; agent_home=$TEST_DB/host
setup_issue_rows='[]'; setup_issue_failures='[]'
prepare_project_issues
project_completion
[[ $(jq length <<<"$setup_issue_failures") == 0 ]]
DRIVER
export PATH="$test_dir/bin:$PATH" TEST_PACKAGE="$test_dir/package"
new_case() {
 TEST_DB="$test_dir/$1"; export TEST_DB
 mkdir -p "$TEST_DB"
 python3 "$root/tests/project-issues-fixture.py" "$test_dir/package" "$TEST_DB/db.json"
 : >"$test_dir/out"; : >"$test_dir/err"
}
run() { /bin/bash "$test_dir/driver" >"$test_dir/out" 2>"$test_dir/err"; }
deny() { if run; then exit 1; fi; }
new_case selected
run
jq -e '.issues as $issues | $issues | length==8 and
 all(.[]; .project_id=="project-a" and (.labels|length)==1 and
  (if (.metadata.squad_kit_task=="repository-rules" or .metadata.squad_kit_task=="verify-draft") then .assignee_id=="squad-a" and .status=="backlog"
   else .assignee_id=="actor" and .status=="todo" end)) and
 all("example/one", "example/two"; . as $repo |
  [$issues[]|select(.metadata.repository==$repo)|.metadata.squad_kit_task]==["dependabot-filter","repository-rules","verify-draft"]) and
 all(.[]; (.metadata.squad_kit_targets|fromjson)==[.metadata.repository // "project"])
' "$TEST_DB/db.json" >/dev/null
for title in 'example/one の Dependabot の Webhook のフィルターを設定する' 'example/two の Dependabot の Webhook のフィルターを設定する' 'example/one に AGENTS.md と作業別のルールを置く' 'example/two に AGENTS.md と作業別のルールを置く' 'example/one の検証の手順を下書きする' 'example/two の検証の手順を下書きする' 'プロジェクトの説明と検証スキルを記入する' 'スクワッドの動きを試す'; do
 grep -qE "^  \+ TEST-[0-9]+  ${title}\$" "$test_dir/out"
done
[[ $(grep -c '^  [+·] TEST-' "$test_dir/out") == 8 ]]
! grep -qF '✖' "$test_dir/out"
cp "$TEST_DB/db.json" "$test_dir/first.json"
run
cmp "$test_dir/first.json" "$TEST_DB/db.json"
[[ $(grep -c '^  · TEST-' "$test_dir/out") == 8 ]]
echo 'PASS project issues: 選んだリポジトリごとの 3 種とプロジェクトの 2 種を正しい担当・状態・ラベルで作り、新規・既存を表示する'

jq '.issues |= map(if .metadata.squad_kit_task=="verify-draft" and .metadata.repository=="example/one"
 then .status="done" | .title="変更された題" else . end)' "$TEST_DB/db.json" >"$test_dir/closed.json"
cp "$test_dir/closed.json" "$TEST_DB/db.json"
TEST_ADDED_REPO=example/three run
jq -e --slurpfile before "$test_dir/closed.json" '
 .issues[:8]==$before[0].issues and
 [.issues[8:][] | select(.metadata.squad_kit_task=="verify-draft") | .metadata.repository]==["example/three"]
' "$TEST_DB/db.json" >/dev/null
echo 'PASS project issues: リポジトリを足しても下書きのタスクは追加分だけ増え、完了・改題済みのタスクはそのまま残る'

new_case excluded
TEST_ENABLED=orchestrator run
jq -e '.issues | length==6 and all(.[]; .metadata.squad_kit_task!="dependabot-filter")' "$TEST_DB/db.json" >/dev/null
! grep -q 'フィルターを設定する' "$test_dir/out" || exit 1
echo 'PASS project issues: Dependabot の役を外したときはフィルターの設定を起票しない'

new_case unused
TEST_WEBHOOK=false run
jq -e '.issues | length==6 and all(.[]; .metadata.squad_kit_task!="dependabot-filter")' "$TEST_DB/db.json" >/dev/null
! grep -q 'フィルターを設定する' "$test_dir/out" || exit 1
grep -qF 'Dependabot の PR は週次のスケジュールだけで扱うため、Webhook の登録は不要です。' "$test_dir/out"
echo 'PASS project issues: Webhook を使わない答えなら、Dependabot の役を残してもフィルターの設定を起票しない'

new_case failed
printf '%s\n' 'example/one の Dependabot の Webhook のフィルターを設定する' >"$TEST_DB/fail-issue"
deny
jq -e '.issues|length==7 and any(.[];.metadata.squad_kit_task=="squad-trial")' "$TEST_DB/db.json" >/dev/null
grep -q '^✔ ' "$test_dir/out"
grep -qF '  ✖ example/one の Dependabot の Webhook のフィルターを設定する  タスクを作れませんでした。' "$test_dir/out"
[[ $(grep -c '^  + TEST-' "$test_dir/out") == 7 ]]
rm "$TEST_DB/fail-issue"
run
jq -e '.issues|length==8' "$TEST_DB/db.json" >/dev/null
[[ $(grep -c '^  + TEST-' "$test_dir/out") == 1 && $(grep -c '^  · TEST-' "$test_dir/out") == 7 ]]
! grep -qF '✖' "$test_dir/out"
echo 'PASS project issues: 途中の起票失敗でも残りを起票し、題と理由を表示して失敗を返し、流し直すと未起票分だけ作る'
