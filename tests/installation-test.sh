#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/installation-test.XXXXXX")
# 標準エラーを err に向けたまま止まっても、trap が err 自身へ書き足し続けないよう、元の標準エラーを控えて出す。
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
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
source "$root/lib/check.sh"
source "$root/lib/questions.sh"
source "$root/lib/render.sh"
source "$root/lib/project.sh"
source "$root/lib/setup-issues.sh"
source "$root/lib/installation.sh"
source "$root/lib/autopilots.sh"
server_url=https://example.test; workspace_id=workspace-a
project_id=project-a; project_key=demo; member_key=owner; host_owner_id=actor
squad_id=squad-a; squad_name=DEMO-OWNER
member_ids='["actor","member-b"]'; runtimes='["codex"]'; codex_runtime_id=runtime-codex
enabled='orchestrator codex-implementer ci-monitor dependabot-merger'
project_work=$TEST_DB/work
records=$(cat "$project_work/records.json")
setup_installation_rows='[]'; setup_issue_rows='[]'; setup_issue_failures='[]'
# TEST_EXPAND があるときは、固定の定義の代わりに、その見出しの定義を prepare_autopilots で展開して導入の確認に渡す。
if [[ -n ${TEST_EXPAND:-} ]]; then
	template_roles='dependabot-merger'
	mkdir -p "$TEST_DB/kit/common"
	cp "$TEST_EXPAND" "$TEST_DB/kit/common/autopilots.md"
	root=$TEST_DB/kit; autopilots_known_source=$root/common/autopilots.md
	enabled='dependabot-merger'
	selected_repositories='[{"repository":"example/one"}]'
	printf '%s\n' '{"project_key":"demo","project_name":"Demo","member_key":"owner","project_id":"project-a","agent.dependabot-merger.name":"demo-dependabot-merger-owner"}' >"$project_work/values.json"
	prepare_autopilots
	root=$TEST_PACKAGE
fi
verify_project_installation
project_installation_completion
project_issue_completion
[[ $(jq length <<<"$setup_issue_failures") == 0 ]]
DRIVER
export PATH="$test_dir/bin:$PATH" TEST_PACKAGE="$test_dir/package"
new_case() {
 TEST_DB="$test_dir/$1"; export TEST_DB
 mkdir -p "$TEST_DB"
 python3 "$root/tests/project-issues-fixture.py" "$test_dir/package" "$TEST_DB/db.json"
 python3 "$root/tests/installation-fixture.py" "$TEST_DB"
 : >"$test_dir/out"; : >"$test_dir/err"
}
edit() { jq "$1" "$TEST_DB/db.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/db.json"; }
edit_definitions() { jq "$1" "$TEST_DB/work/autopilots.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/work/autopilots.json"; }
run() { /bin/bash "$test_dir/driver" >"$test_dir/out" 2>"$test_dir/err"; }
# `set -e` の下の `! grep` は、見つけても終了しない。見つけたら明示的に失敗させる。
absent() {
 if grep -q "$@" "$test_dir/out"; then printf '出てはならない行がある: %s\n' "$*" >&2; grep "$@" "$test_dir/out" >&2 || true; exit 1; fi
}
# CLI の呼び出しの記録から、指定した先頭の引数で始まる呼び出しの数を数える。
calls_of() { jq -s --argjson prefix "$1" '[.[]|select(.[0:($prefix|length)]==$prefix)]|length' "$TEST_DB/calls.jsonl"; }
HELD_ROW="  · オートパイロット 検証用 scheduled  保持（別の担当: demo-dependabot-merger-member2）"
# 定義と同じ題のオートパイロットが、今のとおり比べられて要確認になり、保持の行が出ないこと。
expect_compared() {
 grep -qxF "  ! オートパイロット 検証用 scheduled  定義と一致しません。" "$test_dir/out"
 absent '^  · オートパイロット'
 jq -e '.issues|length==1 and (.[0].metadata.squad_kit_targets|fromjson|index("オートパイロット 検証用 scheduled"))!=null' "$TEST_DB/db.json" >/dev/null
}
new_case matches
cp "$TEST_DB/db.json" "$test_dir/before"
run
cmp "$test_dir/before" "$TEST_DB/db.json"
[[ $(grep -c '^  ✔ ' "$test_dir/out") == 14 ]]
! grep -q '^  ! ' "$test_dir/out"
! jq -es 'any(.[]; .[1]=="create" or .[1]=="update" or index("--show-secrets")!=null)' "$TEST_DB/calls.jsonl" >/dev/null
echo 'PASS installation: 定義と一致する 5 群を読み直して一致を表示し、変更も起票もしない'

new_case large-agent-list
edit '.agents += [range(1200) as $i | ($i|tostring) as $n |
 {id:("10000000-0000-4000-8000-"+("000000000000"+$n)[-12:]),
  name:("unrelated-workspace-agent-"+$n),owner_id:"unrelated-workspace-member-owner-000"}]'
source "$root/tests/arg-limit-lib.sh"
install_arg_limit_jq "$test_dir/arg-limit-bin" "$test_dir/rejected-calls"
PATH="$test_dir/arg-limit-bin:$PATH" run
assert_no_rejected_calls
[[ $(grep -c '^  ✔ エージェント ' "$test_dir/out") == 4 ]]
absent '^  ! '
jq -e '.issues|length==0' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: エージェント一覧が Linux の引数の上限を超えても、定義との一致を確認して起票しない'

new_case duplicates
edit '.skills += [(.skills[0]|.id="duplicate-skill")] | .labels += [{id:"duplicate-label",name:"開発"}] |
 .agents += [(.agents[1]|.id="duplicate-agent")] | .autopilots += [(.autopilots[0]|.id="duplicate-pilot")]'
run
[[ $(grep -c '^  ! ' "$test_dir/out") == 4 ]]
echo 'PASS installation: 共通スキル・ラベル・エージェント・オートパイロットの同名の重複を要確認にする'

new_case drift
edit '.labels |= map(select(.name!="開発")) | .skills=[] | .agents[1].model="changed" |
 .roster += [{member_id:"agent-ci-monitor",member_type:"agent",role:"監視"}] |
 .autopilots[0].status="paused" | .runtime_status.codex="offline"'
run
[[ $(grep -c '^  ! ' "$test_dir/out") == 6 ]]
jq -e '.issues | length==1 and (.[0] | .title=="導入の確認で要確認になった項目を直す" and .assignee_id=="actor" and .status=="todo" and .labels[0].id=="ops" and
 .metadata.squad_kit_task=="installation-check" and (.metadata.squad_kit_targets|fromjson|length)==6 and (.description|contains("エージェント demo-codex-implementer-owner")))' "$TEST_DB/db.json" >/dev/null
run
jq -e '.issues|length==1' "$TEST_DB/db.json" >/dev/null
grep -q '^  · TEST-' "$test_dir/out"
grep -q '^  ! .*  定義と一致しません。' "$test_dir/out"
echo 'PASS installation: 登録時の定義と違う現在の値を 1 件にまとめ、題・担当・状態・ラベルと再実行時の重複防止を守る'

for change in 'model="other"' 'runtime_id="offline-runtime"' 'permission_mode="private"' 'invocation_targets=[]' 'skills=[]'; do
 new_case "agent-${change%%=*}"
 edit ".agents[1].$change"
 run
 [[ $(grep -c '^  ! ' "$test_dir/out") == 1 ]]
 grep -q '^  ! エージェント demo-codex-implementer-owner  ' "$test_dir/out"
done
echo 'PASS installation: エージェントのモデル・ランタイム・公開・スキルの不一致を見逃さない'

case_number=0
for change in '.squads[0].leader_id="other"' '.squads[0].instructions="old"' '.roster[1].role="wrong"' '.roster |= map(select(.member_id!="actor"))'; do
 case_number=$((case_number+1)); new_case "squad-$case_number"
 edit "$change"
 run
 grep -q '^  ! スクワッド DEMO-OWNER  ' "$test_dir/out"
done
echo 'PASS installation: スクワッドのリーダー・指示・役・選んだ人間を確認し、手動の専門家を保つ'

for role in usage-monitor dependabot-merger planner; do
 new_case "roster-$role"
 edit ".agents += (if any(.agents[]; .id==\"agent-$role\") then [] else [{id:\"agent-$role\",name:\"demo-$role-owner\"}] end) | .roster += [{member_id:\"agent-$role\",member_type:\"agent\",role:\"unexpected\"}]"
 run
 [[ $(grep -c '^  ! ' "$test_dir/out") == 1 ]]
 grep -q '^  ! スクワッド DEMO-OWNER  ' "$test_dir/out"
done
echo 'PASS installation: 監視の 3 役と外した役が名簿に残っていれば要確認にする'

for change in '.triggers.scheduled[0].cron_expression="0 0 * * *"' '.triggers.scheduled[0].timezone="UTC"' '.triggers.scheduled[0].enabled=false' '.autopilots[0].description="old"' '.triggers["event-only"][0].enabled=false'; do
 case_number=$((case_number+1)); new_case "autopilot-$case_number"
 edit "$change"
 run
 [[ $(grep -c '^  ! ' "$test_dir/out") == 1 ]]
done
echo 'PASS installation: オートパイロットの指示・有効・スケジュール・時間帯と Webhook だけの拡張を確認する'

# 別のメンバーの役が担当するオートパイロットは、比べずに保持の行にし、起票しない。
new_case held
edit '.autopilots[0].assignee_id="agent-other-member"'
run
grep -qxF "$HELD_ROW" "$test_dir/out"
absent '^  ! '
[[ $(grep -c '^  ✔ ' "$test_dir/out") == 13 ]]
jq -e '.issues|length==0' "$TEST_DB/db.json" >/dev/null
# 保持のときは、定義と違う状態・指示・スケジュールも比べない。
new_case held-differs
edit '.autopilots[0] += {assignee_id:"agent-other-member",status:"paused",description:"別のメンバーの指示"} | .triggers.scheduled[0].cron_expression="0 0 * * *"'
run
grep -qxF "$HELD_ROW" "$test_dir/out"
absent '^  ! '
jq -e '.issues|length==0' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 別のメンバーの役が担当するオートパイロットを保持の行にし、定義と比べず、起票しない'

# スクワッドの名簿は読まない。名簿を読めなくても、名簿にない役の担当は保持になる。読み取りは一覧 1 回と、候補のスクワッドごとの詳細 1 回。
new_case held-roster-unread
edit '.autopilots[0].assignee_id="agent-other-member" | .autopilots[1].assignee_id="agent-other-member"'
run
[[ $(grep -c '^  · オートパイロット .*  保持（別の担当: demo-dependabot-merger-member2）$' "$test_dir/out") == 2 ]]
absent '^  ! '
[[ $(calls_of '["squad","list"]') == 1 ]]
[[ $(calls_of '["squad","get","squad-b"]') == 1 ]]
[[ $(calls_of '["squad","member","list","squad-b"]') == 0 ]]
[[ $(calls_of '["agent","list"]') == 1 ]]
new_case held-roster-denied
edit '.autopilots[0].assignee_id="agent-other-member"'
printf '%s\n' 'squad member list' >"$TEST_DB/fail-read"
run
grep -qxF "$HELD_ROW" "$test_dir/out"
echo 'PASS installation: 名簿にない役の担当も保持にする。名簿は読まず、スクワッドの読み取りは一覧 1 回と詳細 1 回'

# 同じ人が 2 つのメンバーのキーで導入したとき、そのキーのスクワッドも自分が作っていれば保持にする。
new_case held-self-other-key
edit '.autopilots[0].assignee_id="agent-self-other-key"'
run
grep -qxF "  · オートパイロット 検証用 scheduled  保持（別の担当: demo-dependabot-merger-member3）" "$test_dir/out"
absent '^  ! '
new_case held-self-other-key-creator
edit '.autopilots[0].assignee_id="agent-self-other-key" | .squads |= map(if .id=="squad-c" then .creator_id="member-b" else . end)'
run
expect_compared
# スクワッドの名前は、大文字小文字を除いて同じなら当たる。
new_case held-squad-case
edit '.autopilots[0].assignee_id="agent-other-member" | .squads |= map(if .id=="squad-b" then .name="Demo-Member2" else . end)'
run
grep -qxF "$HELD_ROW" "$test_dir/out"
echo 'PASS installation: 持ち主が自分のときも、そのキーのスクワッドを自分が作っていれば保持にする'

# 保持のほかが一致だけのとき、前に起票した開いたタスクは、完了の表示に並ばない。
new_case held-after-issue
edit '.autopilots[1].description="old"'
run
jq -e '.issues|length==1 and .[0].status=="todo"' "$TEST_DB/db.json" >/dev/null
edit '.autopilots[1].description="オートパイロットの指示 event-only" | .autopilots[0].assignee_id="agent-other-member"'
run
grep -q '^  · オートパイロット 検証用 scheduled  保持' "$test_dir/out"
absent '^  ! '
absent '^  [·+] TEST-'
jq -e '.issues|length==1 and .[0].status=="todo"' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 保持だけがあり要確認がないとき、前に起票した開いたタスクを完了の表示に並べない'

# 自分の役が担当するオートパイロットは、今のとおり比べる。
new_case own-drift
edit '.autopilots[0].description="old"'
run
grep -qxF "  ! オートパイロット 検証用 scheduled  定義と一致しません。" "$test_dir/out"
absent '保持'
jq -e '.issues|length==1 and (.[0].metadata.squad_kit_targets|fromjson)==["オートパイロット 検証用 scheduled"]' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 自分の役が担当するオートパイロットの差は、今のとおり要確認にして起票する'

# 範囲が member の定義は、担当が別のメンバーの役でも比べる。
new_case held-member-scope
edit '.autopilots[0].assignee_id="agent-other-member"'
edit_definitions '.[0] += {scope:"member",shared_title:false}'
run
expect_compared
echo 'PASS installation: 範囲が member の定義は、担当が別のメンバーの役でも保持にせず、要確認にして起票する'

# 範囲が repository でも、題にメンバーの値を入れた拡張の定義は、題が共通でないので比べる。題が共通なら保持する。
new_case held-member-title
edit '.autopilots[0].assignee_id="agent-other-member"'
edit_definitions '.[0] += {scope:"repository",shared_title:false}'
run
expect_compared
echo 'PASS installation: 範囲が repository でも題がメンバーごとに変わる定義は、担当が別のメンバーの役でも保持にせず、要確認にして起票する'
new_case held-shared-title
edit '.autopilots[0].assignee_id="agent-other-member"'
edit_definitions '.[0] += {scope:"repository",shared_title:true}'
run
grep -qxF "$HELD_ROW" "$test_dir/out"
absent '^  ! オートパイロット 検証用 scheduled'
jq -e '.issues|length==0' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 範囲が repository で題が共通の拡張の定義は、担当が別のメンバーの役なら保持の行になり、起票しない'
new_case held-no-shared-field
edit '.autopilots[0].assignee_id="agent-other-member"'
edit_definitions '.[0] |= del(.shared_title)'
run
expect_compared
echo 'PASS installation: 題の共通が決まっていない定義は、保持にせず比べる'

# 拡張の定義を prepare_autopilots で展開し、生成した定義をそのまま導入の確認に渡す。波括弧付きの共通の題は保持になり、メンバーごとの題だけが起票に入る。
cat >"$test_dir/expand-autopilots.md" <<'EXPAND'
# オートパイロット

## Braced {{{project_key}}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.dependabot-merger.name}}
- 実行: `run_only`
- スケジュール: `0 1 * * 1`（Asia/Tokyo）

```text
{{repository}}
```

## Per member {{member_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.dependabot-merger.name}}
- 実行: `run_only`
- スケジュール: `0 2 * * 1`（Asia/Tokyo）

```text
{{repository}}
```
EXPAND
new_case expanded-titles
edit '.autopilots=[range(2) as $i | {id:("expanded-"+($i|tostring)), title:(["Braced {demo} example/one","Per member owner example/one"][$i]), description:"別のメンバーの指示", project_id:"project-a", status:"active", assignee_type:"agent", assignee_id:"agent-other-member", execution_mode:"run_only"}] | .triggers={"expanded-0":[{id:"t0",kind:"schedule",enabled:true,cron_expression:"0 1 * * 1",timezone:"Asia/Tokyo"}],"expanded-1":[{id:"t1",kind:"schedule",enabled:true,cron_expression:"0 2 * * 1",timezone:"Asia/Tokyo"}]}'
TEST_EXPAND="$test_dir/expand-autopilots.md" run
grep -qxF "  · オートパイロット Braced {demo} example/one  保持（別の担当: demo-dependabot-merger-member2）" "$test_dir/out"
grep -qxF "  ! オートパイロット Per member owner example/one  定義と一致しません。" "$test_dir/out"
absent '^  ! オートパイロット Braced'
jq -e '.issues|length==1 and ((.[0].metadata.squad_kit_targets|fromjson) as $t | ($t|index("オートパイロット Per member owner example/one"))!=null and ([$t[]|select(startswith("オートパイロット"))]==["オートパイロット Per member owner example/one"]))' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 拡張を展開した定義を導入の確認に渡すと、波括弧付きの共通の題は保持になり、メンバーごとの題だけが起票に入る'

# 題にプロジェクトの ID だけを使う拡張の定義は、同じプロジェクトの全員に同じ題で渡るので保持になる。同じ見出しにメンバーのキーも入れると、メンバーごとの題なので要確認になる。
cat >"$test_dir/expand-project-id.md" <<'EXPAND'
# オートパイロット

## Per project {{project_id}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.dependabot-merger.name}}
- 実行: `run_only`
- スケジュール: `0 1 * * 1`（Asia/Tokyo）

```text
{{repository}}
```

## Per project member {{project_id}} {{member_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.dependabot-merger.name}}
- 実行: `run_only`
- スケジュール: `0 2 * * 1`（Asia/Tokyo）

```text
{{repository}}
```
EXPAND
new_case expanded-project-id
edit '.autopilots=[range(2) as $i | {id:("project-id-"+($i|tostring)), title:(["Per project project-a example/one","Per project member project-a owner example/one"][$i]), description:"別のメンバーの指示", project_id:"project-a", status:"active", assignee_type:"agent", assignee_id:"agent-other-member", execution_mode:"run_only"}] | .triggers={"project-id-0":[{id:"t0",kind:"schedule",enabled:true,cron_expression:"0 1 * * 1",timezone:"Asia/Tokyo"}],"project-id-1":[{id:"t1",kind:"schedule",enabled:true,cron_expression:"0 2 * * 1",timezone:"Asia/Tokyo"}]}'
TEST_EXPAND="$test_dir/expand-project-id.md" run
grep -qxF "  · オートパイロット Per project project-a example/one  保持（別の担当: demo-dependabot-merger-member2）" "$test_dir/out"
grep -qxF "  ! オートパイロット Per project member project-a owner example/one  定義と一致しません。" "$test_dir/out"
absent '^  ! オートパイロット Per project project-a'
jq -e '.issues|length==1 and ((.[0].metadata.squad_kit_targets|fromjson) as $t | ([$t[]|select(startswith("オートパイロット"))]==["オートパイロット Per project member project-a owner example/one"]))' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 題にプロジェクトの ID だけを使う拡張の定義は保持になり、メンバーのキーも入れると要確認になって起票に入る'

# 保持の条件に合わないものは、保持にならず、今の理由の文のまま要確認になる。
new_case held-other-project
edit '.autopilots[0] += {assignee_id:"agent-other-member",project_id:"project-b"}'
run
expect_compared
new_case held-human
edit '.autopilots[0] += {assignee_type:"member",assignee_id:"actor"}'
run
expect_compared
new_case held-missing-agent
edit '.autopilots[0].assignee_id="agent-missing"'
run
expect_compared
for agent in agent-other-project agent-same-key agent-bad-key agent-unknown-role agent-space-role; do
 new_case "held-$agent"
 edit ".autopilots[0].assignee_id=\"$agent\""
 run
 expect_compared
done
new_case held-duplicate-agent
edit '.agents += [(.agents[] | select(.id=="agent-other-member") | .name="demo-dependabot-merger-member3")] | .autopilots[0].assignee_id="agent-other-member"'
run
expect_compared
new_case held-agent-name-control
edit '.autopilots[0].assignee_id="agent-other-member" | (.agents[]|select(.id=="agent-other-member")|.name) += "\n"'
run
expect_compared
[[ $(calls_of '["squad","list"]') == 0 ]]
new_case held-agent-list
edit '.autopilots[0].assignee_id="agent-other-member"'
printf '%s\n' 'agent list' >"$TEST_DB/fail-read"
run
grep -qxF "  ! オートパイロット 検証用 scheduled  定義と一致しません。" "$test_dir/out"
absent '^  · オートパイロット'
for failure in 'squad list' 'squad get'; do
 new_case "held-${failure// /-}"
 edit '.autopilots[0].assignee_id="agent-other-member"'
 printf '%s\n' "$failure" >"$TEST_DB/fail-read"
 run
 expect_compared
done
new_case held-squad-list-shape
edit '.autopilots[0].assignee_id="agent-other-member"'
printf '%s\n' 'squad list' >"$TEST_DB/bad-read"
run
expect_compared
echo 'PASS installation: 別のプロジェクト・人間・一覧にない担当・ID が重複する担当・名前の規則に合わない担当・空白を含む役・一覧や詳細を読めないときは、保持にせず要確認にする'

# 持ち主とスクワッドを作った人の確認に合わないものは、保持にならない。
new_case held-owner-outside
edit '.autopilots[0].assignee_id="agent-other-member" | .agents |= map(if .id=="agent-other-member" then .owner_id="stranger" else . end) | .squads |= map(if .id=="squad-b" then .creator_id="stranger" else . end)'
run
expect_compared
new_case held-squad-missing
edit '.autopilots[0].assignee_id="agent-other-member" | .squads |= map(select(.id!="squad-b"))'
run
expect_compared
new_case held-squad-creator
edit '.autopilots[0].assignee_id="agent-other-member" | .squads |= map(if .id=="squad-b" then .creator_id="actor" else . end)'
run
expect_compared
new_case held-squad-duplicate
edit '.autopilots[0].assignee_id="agent-other-member" | .squads += [{id:"squad-b2",name:"demo-member2",creator_id:"member-b",leader_id:"x",instructions:""}]'
run
expect_compared
for patch in '{"id":"squad-other"}' '{"name":"DEMO-RENAMED"}' '{"creator_id":"actor"}'; do
 new_case "held-squad-reread-${patch//[^a-z]/}"
 edit '.autopilots[0].assignee_id="agent-other-member"'
 printf '{"squad get squad-b":%s}' "$patch" >"$TEST_DB/get-override.json"
 run
 expect_compared
done
echo 'PASS installation: 持ち主が入れていない人・スクワッドがない・作った人が違う・読み直したスクワッドが違うときは、保持にせず要確認にする'

# 一覧の題は定義と同じで、読み直した題だけが違うときは、保持にせず比べて起票する。
new_case held-title-reread
edit '.autopilots[0].assignee_id="agent-other-member"'
printf '%s' '{"autopilot get scheduled":{"title":"改名された題"}}' >"$TEST_DB/get-override.json"
run
expect_compared
echo 'PASS installation: 読み直した題だけが違うオートパイロットは、保持にせず要確認にして起票する'

# 保持と要確認が同じ回にあるとき、起票の対象は要確認の名前だけになる。
new_case held-and-drift
edit '.autopilots[0].assignee_id="agent-other-member" | .autopilots[1].description="old"'
run
grep -q '^  · オートパイロット 検証用 scheduled  保持' "$test_dir/out"
grep -qxF "  ! オートパイロット 検証用 event-only  定義と一致しません。" "$test_dir/out"
jq -e '.issues|length==1 and (.[0].metadata.squad_kit_targets|fromjson)==["オートパイロット 検証用 event-only"] and (.[0].description|contains("検証用 scheduled")|not)' "$TEST_DB/db.json" >/dev/null
echo 'PASS installation: 保持と要確認が同じ回にあるとき、起票の対象に要確認の名前だけを入れる'

for failure in 'skill list' 'agent list' 'agent get' 'squad get' 'squad member list' 'autopilot list' 'autopilot get' 'runtime list'; do
 new_case "read-${failure// /-}"
 printf '%s\n' "$failure" >"$TEST_DB/fail-read"
 run
 grep -q '^  ! ' "$test_dir/out"
 grep -q 'CLI の読み直しに失敗しました。' "$test_dir/out"
 jq -e '.issues|length==1' "$TEST_DB/db.json" >/dev/null
done
new_case malformed
printf '%s\n' 'agent list' >"$TEST_DB/bad-read"
run
grep -q '^  ! スクワッド DEMO-OWNER  ' "$test_dir/out"
echo 'PASS installation: 読み取り失敗と不正な応答も要確認として起票し、残りの確認を続ける'

new_case label-read
printf '%s\n' 'label list' >"$TEST_DB/fail-read"
if run; then exit 1; fi
[[ $(grep -c '^  ! ラベル ' "$test_dir/out") == 5 ]]
grep -q '^  ✔ ランタイム codex$' "$test_dir/out"
grep -q '^  ✖ ' "$test_dir/out"

new_case issue-failed
edit '.runtime_status.codex="offline"'
printf '%s\n' '導入の確認で要確認になった項目を直す' >"$TEST_DB/fail-issue"
if run; then exit 1; fi
grep -q '^  ✖ 導入の確認で要確認になった項目を直す  ' "$test_dir/out"
echo 'PASS installation: 要確認の起票の失敗は表示して失敗を返す'

new_case credentials
edit '.autopilots[1].canary_on_default_get=true'
/bin/bash -x "$test_dir/driver" >"$test_dir/out" 2>"$test_dir/err"
python3 - "$test_dir" <<'PY'
import sys
from pathlib import Path
canary = ('https://' + 'webhook-canary.example.test/').encode()
assert all(canary not in p.read_bytes() for p in Path(sys.argv[1]).rglob('*') if p.is_file())
PY
echo 'PASS installation: 通常の取得結果に URL があっても表示・一時ファイル・xtrace へ出さない'

# 完了の表示のバージョンの食い違いの結果。結果ごとの ! の行と、「次にすること」の先頭の › の行を出す。
cat >"$test_dir/driver-version" <<'DRIVER'
set -euo pipefail
root=$1
source "$root/lib/ui.sh"
source "$root/lib/project.sh"
source "$root/lib/webhooks.sh"
source "$root/lib/installation.sh"
uses_runtime() { [[ $1 == codex ]]; }
ui_init
project_name=デモ; workspace_id=workspace-id; workspace_name=; enabled='orchestrator'; dependabot_webhook=false
created_agents=0; created_squads=0; created_autopilots=0; agent_home=/tmp/agent-home
setup_installation_rows='[{"name":"ラベル 開発","status":"一致","reason":""}]'
setup_webhook_rows='[]'; setup_issue_rows='[]'; setup_issue_failures='[]'
workspace_result_file=$2
host_version_record_kept=${3:-no}
host_kept_watchers=${4:-}
project_completion
DRIVER
version_screen() {
 # 引数: 結果の行（区切りはタブ）、記録を残したか、置き換えなかった見張り
 printf '%b' "$1" >"$test_dir/results"
 env -i PATH="$PATH" HOME="$test_dir" TERM=dumb /bin/bash "$test_dir/driver-version" "$root" "$test_dir/results" "${2:-no}" "${3:-}" >"$test_dir/out" 2>"$test_dir/err"
}
next_steps_head='  › 表示したタスクを対象のプロジェクトで開き、担当と本文に沿って作業してください。'

# 更新した・飛ばした・キットより新しい: 塊の ! の行と、次にすることの先頭の › の行が出る。
version_screen 'updated\tsquad-handoff\tv1.4.0\tv1.5.0\t\nskipped\tsquad-other\tv1.4.0\tv1.5.0\tCreator\nnewer\tsquad-third\tv1.6.0\tv1.5.0\t\nupdated\tsquad-fourth\t\tv1.5.0\t\nskipped\tsquad-fifth\t\tv1.5.0\t\n'
cat >"$test_dir/expected" <<'EXPECTED'

✔ デモ  workspace-id

  ✔ ラベル 開発

  ! 共通スキル squad-handoff  v1.4.0 から v1.5.0 に更新しました
  ! 共通スキル squad-other  更新できる人でないので v1.4.0 のままです
  ! 共通スキル squad-third  このキットより新しい v1.6.0 のままにしました
  ! 共通スキル squad-fourth  v1.5.0 に更新しました
  ! 共通スキル squad-fifth  更新できる人でないので更新していません

  › ほかのホストの担当に、動いているタスクがないときに v1.5.0 でセットアップを流し直すよう知らせてください。流し直すまで、そのホストの役は実行の始めで止まります。
  › 共通スキルを更新できる人（ワークスペースのオーナー・管理者、Creator）に、v1.5.0 でセットアップを流すよう頼んでください。それまで、このホストの役は実行の始めで止まります。
  › このホストで、v1.6.0 のキットでセットアップを流し直してください。それまで、このホストの役は実行の始めで止まります。
  › 共通スキルを更新できる人（ワークスペースのオーナー・管理者、最初に取り込んだ人）に、v1.5.0 でセットアップを流すよう頼んでください。それまで、このホストの役は実行の始めで止まります。
EXPECTED
sed -n '/^  › 表示したタスク/,$p' "$test_dir/out" >"$test_dir/rest"
sed '/^  › 表示したタスク/,$d' "$test_dir/out" >"$test_dir/head"
cmp -s "$test_dir/head" "$test_dir/expected" || { diff "$test_dir/expected" "$test_dir/head" >&2; exit 1; }
[[ $(sed -n 1p "$test_dir/rest") == "$next_steps_head" ]]
echo 'PASS installation: 共通スキルの更新・飛ばし・戻さなかった結果を ! の行で出し、人がすることを次にすることの先頭に › の行で出す'

# 説明欄だけが違って更新しなかったときは、役が止まらず、待たなくてよい文にする。
version_screen 'described\tsquad-handoff\tv1.5.0\tv1.5.0\tCreator\n'
grep -qF '! 共通スキル squad-handoff  説明欄だけが違うので更新していません（v1.5.0、中身は同じです）' "$test_dir/out"
grep -qF '› 役は止まりません。説明欄をそろえるには、共通スキルを更新できる人（ワークスペースのオーナー・管理者、Creator）が v1.5.0 でセットアップを流します。待たずに進めて構いません。' "$test_dir/out"
refute_out() { ! grep -qF "$1" "$test_dir/out"; }
refute_out '実行の始めで止まります'
echo 'PASS installation: 説明欄だけの違いは待たせない文で出す'

# ホストの記録と見張りを置き換えなかったときも出す。同じ行は 1 回だけ出す。
version_screen 'unchanged\tsquad-handoff\tv1.5.0\tv1.5.0\t\n' yes 'squad-b squad-a'
cat >"$test_dir/expected" <<'EXPECTED'

✔ デモ  workspace-id

  ✔ ラベル 開発

  ! ホストのバージョンの記録  セットアップが書いたものではないので置き換えていません
  ! ホストの見張り  セットアップが置いたものではない squad-b を置き換えていません
  ! ホストの見張り  セットアップが置いたものではない squad-a を置き換えていません

  › ガードのディレクトリの kit-version の中身を確認し、要らなければ別の名前に移してから流し直してください。それまで、このホストの役は実行の始めで止まります。
  › ガードのディレクトリの squad-b の中身を確認し、要らなければ別の名前に移してから流し直してください。それまで、このホストの役は実行の始めで止まります。
  › ガードのディレクトリの squad-a の中身を確認し、要らなければ別の名前に移してから流し直してください。それまで、このホストの役は実行の始めで止まります。
EXPECTED
sed -n '/^  › 表示したタスク/,$p' "$test_dir/out" >"$test_dir/rest"
sed '/^  › 表示したタスク/,$d' "$test_dir/out" >"$test_dir/head"
cmp -s "$test_dir/head" "$test_dir/expected" || { diff "$test_dir/expected" "$test_dir/head" >&2; exit 1; }
[[ $(sed -n 1p "$test_dir/rest") == "$next_steps_head" ]]
echo 'PASS installation: 置き換えなかったホストの記録と見張りも ! の行と › の行で出す'

# 同じ結果が続くときは、› の行を 1 回だけ出す。
version_screen 'updated\tsquad-handoff\tv1.4.0\tv1.5.0\t\nupdated\tsquad-other\tv1.4.0\tv1.5.0\t\n'
[[ $(grep -c '^  ! 共通スキル ' "$test_dir/out") == 2 ]]
[[ $(grep -c '^  › ほかのホストの担当に' "$test_dir/out") == 1 ]]
echo 'PASS installation: 同じ › の行は重ねず 1 回だけ出す'

# 新しく取り込んだ・変えなかったときと、結果がないときは、塊も › の行も出さない。
for results in 'unchanged\tsquad-handoff\tv1.5.0\tv1.5.0\t\n' '' ; do
 version_screen "$results"
 ! grep -q '^  ! ' "$test_dir/out"
 [[ $(grep -c '^  › ' "$test_dir/out") == 4 ]]
 [[ $(sed -n 1,5p "$test_dir/out" | grep -c "") == 5 ]]
 [[ $(sed -n 5p "$test_dir/out") == '' ]]
 [[ $(sed -n 6p "$test_dir/out") == "$next_steps_head" ]]
done
echo 'PASS installation: 変えなかった結果と結果なしでは、塊も次にすることの先頭の › の行も出さない'
