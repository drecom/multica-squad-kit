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
