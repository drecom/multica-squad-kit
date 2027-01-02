#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest

(
source "$root/tests/project-followup-test-lib.sh"
export TEST_REPOSITORIES='["example/wiki","example/app"]'
phase3_extension=$test_dir/extension
mkdir -p "$phase3_extension"
cp "$root/VERSION" "$phase3_extension/kit-version"
cat >"$phase3_extension/autopilots.md" <<'DEFINITION'
## DAST の結果の確認 {{project_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.codex-security-reviewer.name}}
- 実行: `run_only`
- スケジュール: `0 9 * * 4`（Asia/Tokyo）

指示:

```text
{{repository}} の {{target.branch}} と {{target.artifact}} を確認する。
```
DEFINITION

phase3_targets() {
 local selection=$1 prepared=$test_dir/prepared-$1
 python3 - "$phase3_extension" "$selection" <<'CONFIG'
import json
import sys
from pathlib import Path
extension = Path(sys.argv[1])
selection = sys.argv[2]
repos = ['example/app'] if selection == 'app' else ['example/wiki', 'example/app']
config = {name: {repo: {} for repo in repos} for name in (
    '週 1 回の依存ライブラリの脆弱性チェック', 'Dependabot の PR の週次の確認')}
if selection == 'empty':
    config.update({name: {} for name in config})
config['DAST の結果の確認'] = {
    repo: {'branch': 'release' if selection == 'restored' else 'develop',
           'artifact': 'new-report' if selection == 'restored' else 'zap-report'}
    for repo in repos
}
(extension / 'autopilot-targets.json').write_text(json.dumps(config))
CONFIG
 python3 "$root/lib/extensions.py" "$root" "$phase3_extension" "$prepared"
 cp -R "$prepared/common/." "$TEST_PACKAGE/common/"
 cp "$prepared/extension-autopilot-targets.json" "$TEST_PACKAGE/"
}
phase3_triggers_unchanged() {
 local trigger
 for trigger in "$test_dir/before-triggers/"*.json; do cmp "$trigger" "$TEST_DB/${trigger##*/}"; done
}

phase3_targets all
reset_db
run
jq -e 'length==7 and all(.[]; .status=="active")' "$TEST_DB/autopilots.json" >/dev/null
cp -R "$TEST_DB" "$test_dir/completed-unfiltered"
cp "$TEST_DB/autopilots.json" "$test_dir/before-targets"
mkdir -p "$test_dir/before-triggers"
cp "$TEST_DB/"triggers-*.json "$test_dir/before-triggers/"
wiki_titles=$(jq -c '[.[]|select(.title|endswith(" example/wiki"))|.title]|sort' "$TEST_DB/autopilots.json")

phase3_targets app
: >"$TEST_DB/calls"
run
jq -e 'length==7 and all(.[]|select(.title|endswith(" example/wiki")); .status=="paused") and all(.[]|select(.title|endswith(" example/wiki")|not); .status=="active")' "$TEST_DB/autopilots.json" >/dev/null
jq -e --slurpfile before "$test_dir/before-targets" 'map(del(.status))==($before[0]|map(del(.status)))' "$TEST_DB/autopilots.json" >/dev/null
jq -e --argjson expected "$wiki_titles" '.==$expected' "$TEST_DB/removed-targets.json" >/dev/null
while IFS= read -r title; do
 grep -F "$title" "$test_dir/err" | grep -q '一時停止'
done < <(jq -r '.[]' <<<"$wiki_titles")
jq -es '([.[]|select(.[0]=="autopilot" and .[1]=="update")]|length)==3 and all(.[]|select(.[0]=="autopilot" and .[1]=="update"); .[3:5]==["--status","paused"]) and all(.[]; index("delete")==null)' "$TEST_DB/calls" >/dev/null
phase3_triggers_unchanged
echo 'PASS autopilot-targets: 選んだまま対象から外した Wiki の登録を止めて名前を表示し、ID・指示・トリガーを残して削除しない'

cp "$TEST_DB/autopilots.json" "$test_dir/after-targets"
: >"$TEST_DB/calls"
run
no_writes
cmp "$test_dir/after-targets" "$TEST_DB/autopilots.json"
phase3_triggers_unchanged
echo 'PASS autopilot-targets: app の登録を重ねず、同じ対象の設定をもう一度実行すると作成も変更も 0 件になる'

python3 - "$phase3_extension/autopilots.md" <<'SCHEDULE'
import sys
from pathlib import Path
path = Path(sys.argv[1])
path.write_text(path.read_text().replace('0 9 * * 4', '0 8 * * 5'))
SCHEDULE
phase3_targets restored
: >"$TEST_DB/calls"
run
jq -e --slurpfile before "$test_dir/after-targets" 'map({id,title,status})==($before[0]|map({id,title,status}))' "$TEST_DB/autopilots.json" >/dev/null
jq -e 'all(.[]|select(.title|startswith("DAST の結果の確認 ")); (.description|contains("release と new-report")))' "$TEST_DB/autopilots.json" >/dev/null
while IFS= read -r id; do
 jq -e '.[0].cron_expression=="0 8 * * 5" and .[0].timezone=="Asia/Tokyo"' "$TEST_DB/triggers-$id.json" >/dev/null
done < <(jq -r '.[]|select(.title|startswith("DAST の結果の確認 "))|.id' "$TEST_DB/autopilots.json")
jq -es 'all(.[]; .[1]!="create" and .[1]!="delete" and index("--status")==null)' "$TEST_DB/calls" >/dev/null
echo 'PASS autopilot-targets: Wiki を対象に戻すと、同じ ID の一時停止を保ち、指示とスケジュールだけを合わせる'

restore_completed unfiltered
cp "$test_dir/prepared-app/common/autopilots.md" "$TEST_PACKAGE/common/"
cp "$test_dir/prepared-app/extension-autopilot-targets.json" "$TEST_PACKAGE/"
jq 'map(if (.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ")) and (.title|endswith(" example/wiki")) then .assignee_id="foreign-agent"
 elif (.title|startswith("Dependabot の PR の週次の確認 ")) and (.title|endswith(" example/wiki")) then .project_id="other-project"
 elif (.title|startswith("DAST の結果の確認 ")) then .status="paused" else . end) |
 .+[(.[]|select(.title=="DAST の結果の確認 demo example/wiki")|.+{id:"manual",title:"利用者の確認 example/wiki",status:"active"})]' "$TEST_DB/autopilots.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
cp "$TEST_DB/autopilots.json" "$test_dir/protected"
: >"$TEST_DB/calls"
run
no_writes
cmp "$test_dir/protected" "$TEST_DB/autopilots.json"
phase3_triggers_unchanged
! grep -q '保持しました' "$test_dir/err"
echo 'PASS autopilot-targets: 別の担当・別プロジェクト・利用者の登録と、人間が止めた対象内外の登録は変えず、保持の表示を出さない'

jq 'map(if .assignee_id=="foreign-agent" then .assignee_id="agent-dependabot-merger" else . end)' "$TEST_DB/autopilots.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
cp "$TEST_DB/autopilots.json" "$test_dir/protected"
: >"$TEST_DB/calls"
run
no_writes
cmp "$test_dir/protected" "$TEST_DB/autopilots.json"
! grep -q '保持しました' "$test_dir/err"
echo 'PASS autopilot-targets: 管理する別のロールの担当へ替えた登録も、対象から外しても止めない'

phase3_targets empty
reset_db
run
jq -e 'length==3 and all(.[]; .status=="active") and all(.[]; (.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ")|not) and (.title|startswith("Dependabot の PR の週次の確認 ")|not))' "$TEST_DB/autopilots.json" >/dev/null
jq -e '[.[]|select(.title|startswith("DAST の結果の確認 "))]|length==2' "$TEST_DB/autopilots.json" >/dev/null
jq -e 'any(.[]; .member_id=="agent-codex-security-reviewer")' "$TEST_DB/roster.json" >/dev/null
echo 'PASS autopilot-targets: 原本の 2 つを {} にした新規の導入は、どちらの定期確認も作らず、ロールはスクワッドに加え、DAST は作る'

restore_completed unfiltered
cp "$test_dir/prepared-empty/common/autopilots.md" "$TEST_PACKAGE/common/"
cp "$test_dir/prepared-empty/extension-autopilot-targets.json" "$TEST_PACKAGE/"
: >"$TEST_DB/calls"
run
jq -e 'length==7 and all(.[]|select((.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ")) or (.title|startswith("Dependabot の PR の週次の確認 "))); .status=="paused") and all(.[]|select((.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ")|not) and (.title|startswith("Dependabot の PR の週次の確認 ")|not)); .status=="active")' "$TEST_DB/autopilots.json" >/dev/null
jq -e --slurpfile before "$test_dir/before-targets" 'map(del(.status))==($before[0]|map(del(.status)))' "$TEST_DB/autopilots.json" >/dev/null
jq -es '([.[]|select(.[0]=="autopilot" and .[1]=="update")]|length)==4 and all(.[]|select(.[0]=="autopilot" and .[1]=="update"); .[3:5]==["--status","paused"]) and all(.[]; index("delete")==null)' "$TEST_DB/calls" >/dev/null
jq -r '.[]|select((.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ")) or (.title|startswith("Dependabot の PR の週次の確認 ")))|.title' "$TEST_DB/autopilots.json" | while IFS= read -r title; do
 grep -F "$title" "$test_dir/err" | grep -q '一時停止'
done
while IFS= read -r id; do cmp "$test_dir/before-triggers/triggers-$id.json" "$TEST_DB/triggers-$id.json"; done < <(jq -r '.[]|select(.status=="paused")|.id' "$TEST_DB/autopilots.json")
echo 'PASS autopilot-targets: 登録済みの導入を {} にして再実行すると、2 つの定期確認の登録を一時停止して名前を表示し、削除せず、設定にない定義と使用上限の監視は変えない'
)

(
source "$root/tests/project-followup-test-lib.sh"
former=$(jq -rn '"\u4f7f\u7528\u4e0a\u9650\u306e\u898b\u5f35\u308a demo-owner"')
rename_to_former() {
 jq --arg former "$former" 'map(if .title=="使用上限の監視 demo-owner" then .title=$former else . end)' "$TEST_DB/autopilots.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
 jq -e --arg former "$former" '[.[]|select(.title==$former)]|length==1' "$TEST_DB/autopilots.json" >/dev/null
}

reset_db
run
cp "$TEST_DB/autopilots.json" "$test_dir/named"
rename_to_former
cp -R "$TEST_DB" "$test_dir/completed-former"
: >"$TEST_DB/calls"
run
cmp <(jq -S . "$test_dir/named") <(jq -S . "$TEST_DB/autopilots.json")
jq -es '[.[]|select(.[0]=="autopilot" and (.[1]=="create" or .[1]=="update" or .[1]=="delete"))] | length==1 and .[0][1]=="update" and .[0][3:5]==["--title","使用上限の監視 demo-owner"]' "$TEST_DB/calls" >/dev/null
: >"$TEST_DB/calls"
run
no_writes
cmp <(jq -S . "$test_dir/named") <(jq -S . "$TEST_DB/autopilots.json")
echo 'PASS autopilot-targets: 前の名前の使用上限の監視は同じ ID のまま名前を変えて作らず、2 回目の再実行は何も変えない'

restore_completed former
export autopilots_known_source=$test_dir/autopilots.known.md
cp "$TEST_PACKAGE/common/autopilots.md" "$autopilots_known_source"
python3 - "$TEST_PACKAGE/common/autopilots.md" <<'REMOVE'
import sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text()
path.write_text(text[:text.index('\n## 使用上限の監視 ')] + '\n')
REMOVE
cp "$TEST_DB/autopilots.json" "$test_dir/before-pause"
: >"$TEST_DB/calls"
run
cmp <(jq -S --arg former "$former" 'map(if .title==$former then .status="paused" else . end)' "$test_dir/before-pause") <(jq -S . "$TEST_DB/autopilots.json")
jq -es '[.[]|select(.[0]=="autopilot" and (.[1]=="create" or .[1]=="update" or .[1]=="delete"))] | length==1 and .[0][1]=="update" and .[0][3:5]==["--status","paused"]' "$TEST_DB/calls" >/dev/null
echo 'PASS autopilot-targets: 使用上限の監視を外すと、前の名前のものも名前を変えずに一時停止する'
)

(
legacy=$test_dir/legacy-sweeps.json
echo '{"autopilots":[{"id":"legacy","title":"毎週の掃除","description":"python3 scripts/improve.py を実行する","project_id":"project-a","assignee_id":"someone","status":"active"}]}' >"$legacy"
export TEST_AUTOPILOTS_FILE=$legacy
printf '1\n1\ndemo\n2\nmembera\n1 2\n1\n2\nyes\n' >"$test_dir/input"
deny
grep -qF '以前の手順で登録した改善のループの掃除が有効です: 毎週の掃除。' "$test_dir/err"
! grep -q TEST-project-prepared "$test_dir/out"
! grep -qE 'autopilot (create|update)' "$TEST_CALLS"
no_state
jq '.autopilots[0].status="paused"' "$legacy" >"$legacy.new"
mv "$legacy.new" "$legacy"
run
grep -q TEST-project-prepared "$test_dir/out"
echo 'PASS improve-sweep: タイトルが違っても scripts/improve.py を呼ぶ有効な掃除があればタイトルを出して何も書かずに止まり、一時停止のあとは進む'
)

(
mv "$test_dir/bin/multica" "$test_dir/bin/multica-fixture"
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env bash
if [[ $* == 'agent get sweeper --output json' ]]; then
 printf 'read\n' >>"$TEST_SWEEPER_READS"
 [[ -n ${TEST_SWEEPER_NAME-} ]] || exit 76
 name=$TEST_SWEEPER_NAME
 [[ $(wc -l <"$TEST_SWEEPER_READS") -eq 1 ]] || name=${TEST_SWEEPER_LATER_NAME:-$name}
 jq -nc --arg name "$name" '{id:"sweeper",name:$name,archived_at:null}'
 exit
fi
exec "$(dirname "$0")/multica-fixture" "$@"
STUB
chmod +x "$test_dir/bin/multica"
export TEST_SWEEPER_READS=$test_dir/sweeper-reads
export TEST_SQUADS_FILE=$test_dir/lesson-squads.json TEST_ROSTER_FILE=$test_dir/lesson-roster.json TEST_AUTOPILOTS_FILE=$test_dir/lesson-sweeps.json
echo '[{"id":"squad-first","name":"DEMO-FIRST"},{"id":"squad-other","name":"DEMO-OTHER"}]' >"$TEST_SQUADS_FILE"
echo '[{"member_id":"sweeper","member_type":"agent"}]' >"$TEST_ROSTER_FILE"
sweeps() {
 jq -nc --argjson count "$1" '{autopilots:[range($count) | {id:"sweep-\(.)",title:"改善のループの掃除 demo",description:"",project_id:"project-a",assignee_type:"agent",assignee_id:"sweeper",status:"paused"}]}' >"$TEST_AUTOPILOTS_FILE"
}
answer() {
 rm -rf -- "$TEMPLATE_STATE_ROOT"
 : >"$TEST_SWEEPER_READS"
 printf '1\n1\ndemo\n2\nmembera\n1 2\n1\n%s\nyes\n' "$1" >"$test_dir/input"
}
shown='  教訓を読むスクワッド  '
unverified='改善のループの掃除を持つスクワッドを確認できないため、教訓の確認には自分のスクワッドを使います（'
waiting='監視するホストのセットアップのあとに再実行するまで、教訓は出ません。'

sweeps 1
for mode in 2 3; do
 answer "$mode"
 TEST_SWEEPER_NAME=demo-claude-planner-first run
 grep -qxF "${shown}DEMO-FIRST" "$test_dir/err"
 ! grep -qF "$unverified" "$test_dir/err"
 grep -q TEST-project-prepared "$test_dir/out"
done
answer 3
TEST_SWEEPER_NAME=demo-codex-planner-membera run
! grep -qF "$shown" "$test_dir/err"
! grep -qF "$waiting" "$test_dir/err"
echo 'PASS lesson-squad: 掃除を持つスクワッドが自分と違うホストは、確認の画面にその名前を出す'

sweeps 0
answer 3
run
grep -qF "改善のループの掃除がまだないため、教訓の確認には自分のスクワッドを使います。$waiting" "$test_dir/err"
! grep -qF "$shown" "$test_dir/err"
grep -q TEST-project-prepared "$test_dir/out"
answer 2
run
! grep -qF "$waiting" "$test_dir/err"
sweeps 1
answer 3
run
grep -qF "${unverified}担当のエージェントを読めないか、アーカイブされています）。$waiting" "$test_dir/err"
! grep -qF "$shown" "$test_dir/err"
grep -q TEST-project-prepared "$test_dir/out"
answer 2
run
grep -qF "${unverified}担当のエージェントを読めないか、アーカイブされています）。" "$test_dir/err"
! grep -qF "$waiting" "$test_dir/err"
answer 3
TEST_SWEEPER_NAME=demo-claude-planner-absent run
grep -qF "${unverified}スクワッド DEMO-ABSENT がありません）。$waiting" "$test_dir/err"
echo '[{"id":"squad-first","name":"DEMO-FIRST"},{"id":"squad-other","name":"demo-first"}]' >"$TEST_SQUADS_FILE"
answer 3
TEST_SWEEPER_NAME=demo-claude-planner-first run
grep -qF "${unverified}スクワッドの一覧から DEMO-FIRST を 1 つに決められません）。$waiting" "$test_dir/err"
! grep -qF "$shown" "$test_dir/err"
grep -q TEST-project-prepared "$test_dir/out"
echo '[{"id":"squad-first","name":"DEMO-FIRST"},{"id":"squad-other","name":"DEMO-OTHER"}]' >"$TEST_SQUADS_FILE"
echo 'PASS lesson-squad: 掃除がないか担当を確認できなければ、自分のスクワッドを使うことを知らせて進む'

sweeps 2
answer 3
TEST_SWEEPER_NAME=demo-claude-planner-first deny
grep -qF '改善のループの掃除が 2 つ以上あります: 改善のループの掃除 demo。' "$test_dir/err"
! grep -q TEST-project-prepared "$test_dir/out"
no_state
sweeps 1
answer 3
TEST_SWEEPER_NAME=demo-claude-planner-first TEST_SWEEPER_LATER_NAME=demo-claude-planner-other deny
grep -qF '教訓を読むスクワッドが、確認の画面を出したあとに変わりました。何も変更していません。' "$test_dir/err"
grep -qxF "${shown}DEMO-FIRST" "$test_dir/err"
! grep -q TEST-project-prepared "$test_dir/out"
no_state
echo 'PASS lesson-squad: 掃除が 2 つ以上あるときと、確認の画面のあとで掃除を持つスクワッドが変わったときは、何も書かずに止まる'
mv "$test_dir/bin/multica-fixture" "$test_dir/bin/multica"
)

(
source "$root/tests/project-followup-test-lib.sh"
export TEMPLATE_STATE_ROOT="$test_dir/state" TEST_TIMESTAMPS=yes improve_loop=local
sweep='改善のループの掃除 demo'
record=$TEMPLATE_STATE_ROOT/workspace-a/project-a.improve-loop
sweep_is() { jq -e --arg title "$sweep" --arg status "$1" '[.[]|select(.title==$title)]|length==1 and .[0].status==$status' "$TEST_DB/autopilots.json" >/dev/null; }
edit_sweep() {
 jq --arg title "$sweep" "map(if .title==\$title then $1 else . end)" "$TEST_DB/autopilots.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/autopilots.json"
}
sweep_untouched() {
 local id
 id=$(jq -r --arg title "$sweep" '.[]|select(.title==$title)|.id' "$TEST_DB/autopilots.json")
 ! jq -es --arg id "$id" 'any(.[]; .[0]=="autopilot" and .[1]=="update" and .[2]==$id)' "$TEST_DB/calls" >/dev/null
}
rerun() {
 export improve_loop=$1
 : >"$TEST_DB/calls"
 run
}
export HOME="$test_dir/home" TEST_LAUNCHD_DIR="$test_dir/launchd"
unset XDG_CONFIG_HOME
mkdir -p "$HOME" "$TEST_LAUNCHD_DIR"
label=com.multica-squad-kit.improve-watch.project-a
plist=$HOME/Library/LaunchAgents/$label.plist
scheduled() { [[ -f $plist && -f $TEST_LAUNCHD_DIR/$label ]]; }
unscheduled() { [[ ! -e $plist && ! -e $TEST_LAUNCHD_DIR/$label ]]; }
cat >"$test_dir/bin/launchctl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case $1 in
print) [[ $2 != */com.* ]] || [[ -f $TEST_LAUNCHD_DIR/${2##*/} ]] ;;
bootstrap) name=${3##*/}; : >"$TEST_LAUNCHD_DIR/${name%.plist}" ;;
bootout) rm "$TEST_LAUNCHD_DIR/${2##*/}" ;;
*) exit 90 ;;
esac
STUB
mv "$test_dir/bin/multica" "$test_dir/bin/multica-followup"
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
'auth status') printf 'User:    Owner (owner@example.test)\n' >&2 ;;
'workspace member list --output json') echo '[{"user_id":"actor","email":"owner@example.test"}]' ;;
*) exec "${0%/*}/multica-followup" "$@" ;;
esac
STUB
chmod +x "$test_dir/bin/launchctl" "$test_dir/bin/multica"
awk '
 /^complete_project$/ { print; print "sync_improve_schedule"; next }
 { print }
 /^source "\$root\/lib\/squad.sh"$/ { print "source \"$root/lib/host.sh\"" }
' "$test_dir/driver" >"$test_dir/driver.new"
mv "$test_dir/driver.new" "$test_dir/driver"

reset_db
jq -n '[{id:"legacy",title:"毎週の掃除",description:"python3 scripts/improve.py を実行する",execution_mode:"create_issue",project_id:"project-a",assignee_type:"agent",assignee_id:"agent-claude-planner",status:"paused"}]' >"$TEST_DB/autopilots.json"
run
scheduled
sweep_is active
jq -e 'all(.[]; .description|contains("--store")|not)' "$TEST_DB/autopilots.json" >/dev/null
jq -e '[.[]|select(.status=="active" and (.description|(contains("scripts/improve.py") or contains("squad-improve"))))]|length==1' "$TEST_DB/autopilots.json" >/dev/null
jq -e 'any(.[]; .id=="legacy" and .status=="paused")' "$TEST_DB/autopilots.json" >/dev/null
id=$(jq -r --arg title "$sweep" '.[]|select(.title==$title)|.id' "$TEST_DB/autopilots.json")
jq -e --arg cron "$(schedule_cron "$sweep" '10 * * 3')" '.[0].cron_expression==$cron and .[0].timezone=="Asia/Tokyo"' "$TEST_DB/triggers-$id.json" >/dev/null
jq -e '.mode=="local" and (has("paused")|not)' "$record" >/dev/null
rerun local
no_writes
scheduled
echo 'PASS improve-sweep: このホストで監視すると監視の定期実行と掃除を 1 件だけ登録して掃除を水曜 10 時台に実行し、再実行は何も変えない'

rerun off
unscheduled
sweep_is paused
jq -e --arg title "$sweep" 'index($title)!=null' "$TEST_DB/removed-targets.json" >/dev/null
jq -e --slurpfile list "$TEST_DB/autopilots.json" --arg title "$sweep" '($list[0][]|select(.title==$title)) as $s | .mode=="off" and .paused=={id:$s.id,updated_at:$s.updated_at}' "$record" >/dev/null
rerun off
no_writes
rerun local
scheduled
sweep_is active
jq -e '.mode=="local" and (has("paused")|not)' "$record" >/dev/null
echo 'PASS improve-sweep: 使わないにすると定期実行を外して掃除を一時停止し、このホストで監視するに戻すと登録し直して自分で止めた掃除を再開する'

rerun off
edit_sweep '.updated_at="human"'
rerun local
scheduled
sweep_is paused
sweep_untouched
grep -qF '停止したままです' "$test_dir/err"
edit_sweep '.status="active"'
rerun local
edit_sweep '.status="paused" | .updated_at="human-again"'
rerun local
sweep_is paused
sweep_untouched
echo 'PASS improve-sweep: 人間が止めた掃除と、止めたあとに変わった掃除は再開しない'

edit_sweep '.status="active"'
rm "$record"
rerun off
sweep_is active
sweep_untouched
grep -qF '保持しました（監視するホストが使っている）' "$test_dir/err"
[[ ! -e $record ]]
rerun local
scheduled
rerun remote
unscheduled
sweep_is active
sweep_untouched
rerun off
sweep_is active
sweep_untouched
rerun local
edit_sweep '.assignee_id="foreign-agent"'
rerun off
sweep_is active
sweep_untouched
grep -qF '保持しました（別の担当）' "$test_dir/err"
echo 'PASS improve-sweep: 監視は別のホストへ変えるとこのホストの定期実行だけを外し、監視するホストの掃除と別の担当の掃除は、使わないにしても止めない'

reset_db
rm -f "$record"
unset improve_loop
run
unscheduled
jq -e --arg title "$sweep" 'all(.[]; .title!=$title)' "$TEST_DB/autopilots.json" >/dev/null
jq -S . "$TEST_DB/autopilots.json" "$TEST_DB"/triggers-*.json >"$test_dir/registrations"
rerun off
no_writes
unscheduled
jq -S . "$TEST_DB/autopilots.json" "$TEST_DB"/triggers-*.json | diff "$test_dir/registrations" -
echo 'PASS improve-sweep: 項目のない古い答えと使わないの再実行は、オートパイロットと定期実行の登録に差を出さない'
)
