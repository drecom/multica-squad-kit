#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/setup-issues-test.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

db = Path(os.environ["TEST_DB"])
args = sys.argv[1:]

def option(name, default=""):
    return args[args.index(name) + 1] if name in args else default

event = " ".join(args[:2])
if event in ("issue metadata", "issue label", "issue comment"):
    event += " " + args[2]
if event == "issue metadata set":
    event += ":" + option("--key")
with (db / "calls").open("a") as out:
    out.write(json.dumps({"event": event, "args": args}) + "\n")
if (db / "fail").exists() and (db / "fail").read_text().strip() == event:
    sys.exit(71)
issues = json.loads((db / "issues.json").read_text())
if event == "issue list":
    if (db / "bad-list").exists():
        print('{"issues":null}')
        sys.exit()
    issues = [i for i in issues if "--project" not in args or i["project_id"] == option("--project")]
    metadata = option("--metadata")
    if metadata:
        key, value = metadata.split("=", 1)
        issues = [i for i in issues if i.get("metadata", {}).get(key) == value]
    offset = int(option("--offset", "0"))
    if (db / "repeat-page").exists():
        offset = 0
    page = issues[offset:offset + 2]
    print(json.dumps({"issues": page, "has_more": False, "total": len(page)}))
    sys.exit()
if event == "label list":
    print((db / "labels.json").read_text())
    sys.exit()
if event == "issue create":
    assert option("--status") == "backlog"
    if any(i["title"] == option("--title") for i in issues):
        assert "--allow-duplicate" in args
    body_file = Path(option("--description-file")).resolve()
    assert body_file.is_relative_to(Path.cwd())
    number = len(issues) + 1
    issue = {"id": f"issue-{number}", "identifier": f"TEST-{number}",
             "title": option("--title"), "description": body_file.read_text(),
             "status": "backlog", "metadata": {}, "labels": [],
             "project_id": option("--project"), "assignee_id": option("--assignee-id")}
    issues.append(issue)
else:
    issue_id = args[3] if event.startswith(("issue metadata", "issue label", "issue comment")) else args[2]
    issue = next(i for i in issues if i["id"] == issue_id)
    if event == "issue get":
        print(json.dumps(issue))
        sys.exit()
    elif event == "issue update":
        body_file = Path(option("--description-file")).resolve()
        assert body_file.is_relative_to(Path.cwd())
        issue["description"] = body_file.read_text()
    elif event.startswith("issue metadata set:"):
        assert option("--type") == "string"
        issue["metadata"][option("--key")] = option("--value")
    elif event == "issue label add":
        if not any(label["id"] == args[4] for label in issue["labels"]):
            issue["labels"].append({"id": args[4]})
    elif event == "issue comment add":
        body_file = Path(option("--content-file")).resolve()
        assert body_file.is_relative_to(Path.cwd())
        with (db / "writes").open("a") as out:
            out.write(json.dumps({"event": event, "issue": issue, "body": body_file.read_text()}) + "\n")
        store = db / "comments.json"
        comments = json.loads(store.read_text()) if store.exists() else {}
        comments.setdefault(issue_id, []).append({"content": body_file.read_text(), "author_type": "member", "revision": 1})
        store.write_text(json.dumps(comments))
        print(json.dumps({"id": "comment-" + issue_id}))
        sys.exit()
    elif event == "issue comment list":
        assert "--roots-only" in args
        store = db / "comments.json"
        print(json.dumps((json.loads(store.read_text()) if store.exists() else {}).get(issue_id, [])))
        sys.exit()
    elif event == "issue status":
        assert issue["metadata"]["squad_kit_task"]
        if issue["metadata"]["squad_kit_task"] != "handoff-skill-place":
            assert isinstance(json.loads(issue["metadata"]["squad_kit_targets"]), list)
        assert issue["labels"]
        issue["status"] = args[3]
    else:
        raise AssertionError(args)
(db / "issues.json").write_text(json.dumps(issues))
with (db / "writes").open("a") as out:
    out.write(json.dumps({"event": event, "issue": issue}) + "\n")
print(json.dumps(issue))
STUB
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"
export TEST_DB="$test_dir/db"
source "$root/lib/ui.sh"
source "$root/lib/check.sh"
source "$root/lib/setup-issues.sh"
server_url=https://example.test
workspace_id=workspace-a
project_id=project-a
kit_version=v9.8.7
cd "$root"

new_case() {
 TEST_DB="$test_dir/$1"; export TEST_DB
 mkdir -p "$TEST_DB"
 echo '[]' >"$TEST_DB/issues.json"
 printf '%s\n' '[{"id":"ops","name":"運用"},{"id":"instructions","name":"指示の改善"},{"id":"trial","name":"検証"}]' >"$TEST_DB/labels.json"
 : >"$test_dir/out"; : >"$test_dir/err"
}
run() { ensure_setup_issue "$@" >"$test_dir/out" 2>"$test_dir/err"; }
deny() { if run "$@"; then exit 1; fi; [[ -s $test_dir/err ]]; }
seed() {
 local id=$1 status=$2 kind=$3 targets=$4 title=$5 project=${6:-project-a}
 jq --arg id "$id" --arg status "$status" --arg kind "$kind" --arg targets "$targets" --arg title "$title" --arg project "$project" '
 .+[{id:$id,identifier:("TEST-"+$id),status:$status,title:$title,description:"人が記入した本文",project_id:$project,
 metadata:(if $kind=="" then {} else {squad_kit_task:$kind,squad_kit_targets:$targets} end),labels:[]}]
 ' "$TEST_DB/issues.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/issues.json"
}
assert_count() { [[ $(jq length "$TEST_DB/issues.json") == "$1" ]]; }

new_case definitions
[[ $(jq length common/setup-issues.json) == 8 ]]
while IFS= read -r kind; do
 assignee=actor
 case $kind in repository-rules|verify-draft) assignee=squad-a ;; esac
 run "$kind" '["対象の名前"]' "$assignee" example/repo
 jq -e --arg kind "$kind" --arg assignee "$assignee" '
 .[-1] | .metadata.squad_kit_task==$kind and (.metadata.squad_kit_targets|type=="string") and
 (.metadata.squad_kit_targets|fromjson)==["対象の名前"] and .assignee_id==$assignee and
 .metadata.repository=="example/repo" and (.labels|length)==1 and
 (.description|contains("/blob/v9.8.7/manual.md#")) and
 ([.title,.description]|all(.[]; contains("{{")|not)) and
 (if $kind=="repository-rules" then .status=="backlog" and (.description|contains("二つのタスクを終えてから"))
  elif $kind=="verify-draft" then .status=="backlog" and .labels[0].id=="instructions" and
   (.description|contains("/blob/v9.8.7/manual.md#検証の手順の下書きを写す"))
  else .status=="todo" end)
 ' "$TEST_DB/issues.json" >/dev/null
done < <(jq -r 'keys[] | select(.!="handoff-skill-place")' common/setup-issues.json)
jq -es '.[0].event=="issue create" and .[1].event=="issue metadata set:squad_kit_targets" and
 .[2].event=="issue metadata set:repository" and .[3].event=="issue metadata set:squad_kit_task" and
 .[4].event=="issue label add" and .[5].event=="issue status"' "$TEST_DB/writes" >/dev/null
echo 'PASS setup issues: 7 種のタイトル・本文・タグの手順・担当・ラベルと、backlog → マーク → ラベル → 最終状態'

jq -e '
 .[] | select(.metadata.squad_kit_task=="verify-draft") | .description as $body |
 ["/blob/v9.8.7/manual.md#検証の手順の下書きを写す",
  "- 共通スキルを、セットアップで取り込むか更新した",
  "- 「スクワッドの動きを試す」を終えた",
  "- このリポジトリを足したときは、「増減を説明と検証スキルに反映する」タスクで、検証スキルにセクションを足した",
  "このタスクを todo にしてください"] |
 map(. as $item | $body | index($item)) as $positions |
 all($positions[]; type=="number") and ($positions == ($positions | unique))
' "$TEST_DB/issues.json" >/dev/null
echo 'PASS setup issues: 下書きの手順リンクと 3 つの条件が todo の案内より前にある'

jq -se '
 . as $writes | map(select(.event=="issue comment add")) |
 length==1 and (.[0] as $note | $note.issue.id as $id |
  $note.body==("/note\n検証の下書きの許可: タスク "+$id+" 作業先 example/repo プロジェクト project-a\n") and
  ($writes | map(select(.issue.id==$id) | .event) == [
   "issue create", "issue metadata set:squad_kit_targets", "issue metadata set:repository",
   "issue metadata set:squad_kit_task", "issue label add", "issue comment add"
  ]))
' "$TEST_DB/writes" >/dev/null
echo 'PASS setup issues: 下書きのタスクだけに、作成の応答と作業先・プロジェクトに合う許可を最後に 1 件書く'

new_case rerun
run repository-rules '["example/repo"]' squad-a example/repo
run verify-draft '["example/repo"]' squad-a example/repo
run project-instructions '["project"]' actor
before=$(cat "$TEST_DB/issues.json")
: >"$TEST_DB/writes"
run repository-rules '["example/repo"]' squad-a example/repo
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].action=="existing"' "$test_dir/out" >/dev/null
run project-instructions '["project"]' actor
[[ ! -s $TEST_DB/writes && $(cat "$TEST_DB/issues.json") == "$before" ]]
jq -e '.[0].action=="existing"' "$test_dir/out" >/dev/null
echo 'PASS setup issues: 同じ対象の再実行では作成・更新せず、既存の identifier を返す'

new_case draft-adoption
seed adopt backlog '' '[]' 'example/repo の検証の手順を下書きする'
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].id=="adopt" and .[0].action=="existing"' "$test_dir/out" >/dev/null
jq -se 'all(.[]; .event!="issue comment add")' "$TEST_DB/calls" >/dev/null
echo 'PASS setup issues: 同じタイトルの下書きタスクを採用しても許可を書かない'

for failure in 'issue metadata set:squad_kit_targets' 'issue metadata set:repository' 'issue metadata set:squad_kit_task' 'issue label add' 'issue comment add'; do
 new_case "draft-fail-${failure//[ :]/-}"
 echo "$failure" >"$TEST_DB/fail"
 deny verify-draft '["example/repo"]' squad-a example/repo
 if [[ $failure == 'issue comment add' ]]; then
  grep -qF '検証の下書きの許可を記録できませんでした。' "$test_dir/err"
 fi
 rm "$TEST_DB/fail"
 run verify-draft '["example/repo"]' squad-a example/repo
 assert_count 1
 jq -e '.[0].action=="existing"' "$test_dir/out" >/dev/null
 jq -se 'all(.[]; .event!="issue comment add")' "$TEST_DB/writes" >/dev/null
 jq -se --arg failure "$failure" '
  [.[] | select(.event=="issue comment add")] |
  length==(if $failure=="issue comment add" then 1 else 0 end)
 ' "$TEST_DB/calls" >/dev/null
done
echo 'PASS setup issues: 起票の途中で止まったタスクには再実行でも許可を書かず、許可の投稿の失敗は起票の失敗になる'

new_case draft-permission-display
run verify-draft '["example/repo"]' squad-a example/repo
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].action=="existing" and .[0].permission==true' "$test_dir/out" >/dev/null
printf '%s\n' 'issue comment list' >"$TEST_DB/fail"
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].action=="existing" and .[0].permission=="unread"' "$test_dir/out" >/dev/null
rm "$TEST_DB/fail"
printf '%s\n' '{"issue-1":{"comments":[]}}' >"$TEST_DB/comments.json"
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].action=="existing" and .[0].permission=="unread"' "$test_dir/out" >/dev/null
echo 'PASS setup issues: 一覧の読み取りが失敗したか、応答が配列でなければ permission が unread の行で返る'
rm "$TEST_DB/comments.json"
run verify-draft '["example/repo"]' squad-a example/repo
jq -e '.[0].action=="existing" and .[0].permission==false' "$test_dir/out" >/dev/null
echo 'PASS setup issues: 許可の記録がない既存の下書きは、permission が false の行で返る'

new_case terminal-pages
for status in done cancelled in_progress in_review; do
 seed "$status" "$status" removed-roles "[\"$status\"]" '変更されたタイトル'
done
seed elsewhere done removed-roles '["new"]' '別のプロジェクト' project-b
run removed-roles '["done","cancelled","in_progress","in_review","new","new"]' actor
assert_count 6
jq -e '.[-1].metadata.squad_kit_targets=="[\"new\"]" and (.[-1].description|contains("- new"))' "$TEST_DB/issues.json" >/dev/null
jq -e 'length==5 and ([.[].targets[]]|sort)==["cancelled","done","in_progress","in_review","new"]' "$test_dir/out" >/dev/null
jq -es 'any(.[]; .event=="issue list" and (.args|index("4"))!=null)' "$TEST_DB/calls" >/dev/null
jq -e '.[0].status=="done" and .[1].status=="cancelled" and .[2].status=="in_progress" and .[3].status=="in_review"' "$TEST_DB/issues.json" >/dev/null
echo 'PASS setup issues: 完了・取り下げ・タイトルの変更も対象のマークで照合し、全ページの対象を引いた残りだけをまとめる'

new_case new-targets
seed prior todo removed-roles '["前の対象"]' '外したロールのエージェントを消すか決める'
run removed-roles '["前の対象","新しい対象その1","新しい対象その2"]' actor
assert_count 2
jq -e '.[-1] | (.metadata.squad_kit_targets|fromjson)==["新しい対象その1","新しい対象その2"] and (.description|contains("前の対象")|not)' "$TEST_DB/issues.json" >/dev/null
: >"$TEST_DB/writes"
run removed-roles '["前の対象","新しい対象その1","新しい対象その2"]' actor
[[ ! -s $TEST_DB/writes ]]
echo 'PASS setup issues: 同じタイトルでも新しい対象だけを 1 件にまとめ、次の実行では重ねて起票しない'

new_case adoption
for id in one two three; do seed "$id" todo '' '[]' '別のタイトル'; done
seed adopt backlog '' '[]' 'example/repo に AGENTS.md と作業別のルールを置く'
run repository-rules '["example/repo"]' squad-a example/repo
assert_count 4
jq -e '.[-1] | .id=="adopt" and .description=="人が記入した本文" and .status=="backlog" and .metadata.repository=="example/repo"' "$TEST_DB/issues.json" >/dev/null
jq -e '.[0].id=="adopt" and .[0].action=="existing"' "$test_dir/out" >/dev/null
echo 'PASS setup issues: 後ろのページのマークのない同じタイトルを採用し、本文を保持する'

new_case adopt-former-title
former=$(jq -rn '"\u5916\u3057\u305f\u5f79\u306e\u30a8\u30fc\u30b8\u30a7\u30f3\u30c8\u3092\u6d88\u3059\u304b\u6c7a\u3081\u308b"')
seed former backlog '' '[]' "$former"
run removed-roles '["ロール A"]' actor
assert_count 1
jq -e --arg former "$former" '.[0] | .id=="former" and .title==$former and .metadata.squad_kit_task=="removed-roles" and (.description|startswith("人が記入した本文"))' "$TEST_DB/issues.json" >/dev/null
jq -e '.[0].id=="former" and .[0].action=="existing"' "$test_dir/out" >/dev/null
! jq -es 'any(.[]; .event=="issue create")' "$TEST_DB/calls" >/dev/null
cp "$TEST_DB/issues.json" "$test_dir/adopted"
cp "$TEST_DB/writes" "$test_dir/adopted-writes"
run removed-roles '["ロール A"]' actor
cmp "$test_dir/adopted" "$TEST_DB/issues.json"
cmp "$test_dir/adopted-writes" "$TEST_DB/writes"
echo 'PASS setup issues: マークのない前の名前のタスクは作らずに使い回し、次の実行では何も変えない'

for status in done cancelled; do
 new_case "adopt-$status"
 seed old "$status" '' '[]' 'プロジェクトの説明と検証スキルを記入する'
 run project-instructions '["project"]' actor
 assert_count 1
 jq -e --arg status "$status" '.[0].status==$status and (.[0].labels|length)==1' "$TEST_DB/issues.json" >/dev/null
done
echo 'PASS setup issues: マークのない完了・取り下げ済みのタスクも開き直さない'

for failure in 'issue create' 'issue metadata set:squad_kit_targets' 'issue metadata set:repository' 'issue metadata set:squad_kit_task' 'issue label add' 'issue status'; do
 new_case "fail-${failure//[ :]/-}"
 echo "$failure" >"$TEST_DB/fail"
 deny repository-change '["example/repo"]' actor example/repo
 rm "$TEST_DB/fail"
 run repository-change '["example/repo"]' actor example/repo
 assert_count 1
 jq -e '.[0] | .status=="todo" and .metadata.repository=="example/repo" and .metadata.squad_kit_task=="repository-change" and (.labels|length)==1' "$TEST_DB/issues.json" >/dev/null
 [[ $(jq -s '[.[]|select(.event=="issue create")]|length' "$TEST_DB/writes") == 1 ]]
done
echo 'PASS setup issues: 作成・各マーク・ラベル・状態の途中停止後も同じタスクを仕上げる'

new_case partial-targets
seed partial backlog '' '[]' '外したロールのエージェントを消すか決める'
jq '.[0].metadata.squad_kit_targets="[\"前の対象\"]"' "$TEST_DB/issues.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/issues.json"
run removed-roles '["追加の対象"]' actor
jq -e '.[0].metadata.squad_kit_targets|fromjson|sort==["前の対象","追加の対象"]' "$TEST_DB/issues.json" >/dev/null
echo 'PASS setup issues: 種類のマークの直前で止まっても、それまでの対象のマークを保つ'

for failure in 'issue metadata set:squad_kit_targets' 'issue metadata set:squad_kit_task'; do
 new_case "adopt-more-${failure//[ :]/-}"
 echo "$failure" >"$TEST_DB/fail"
 deny removed-roles '["ロール A"]' actor
 rm "$TEST_DB/fail"
 jq '.[0].description += "\n人間が追記したメモ"' "$TEST_DB/issues.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/issues.json"
 cp "$TEST_DB/issues.json" "$test_dir/adopt-before.json"
 run removed-roles '["ロール A","ロール B"]' actor
 assert_count 1
 jq -e '.[0] | (.metadata.squad_kit_targets|fromjson)==["ロール A","ロール B"] and
  (.description|contains("- ロール A") and contains("- ロール B") and contains("人間が追記したメモ"))' "$TEST_DB/issues.json" >/dev/null
 jq -e '.[0].description|startswith(input[0].description)' "$TEST_DB/issues.json" "$test_dir/adopt-before.json" >/dev/null
 jq -es 'map(.event) | index("issue update") < index("issue metadata set:squad_kit_task")' "$TEST_DB/writes" >/dev/null
 : >"$TEST_DB/writes"
 run removed-roles '["ロール A","ロール B"]' actor
 [[ ! -s $TEST_DB/writes ]]
done
echo 'PASS setup issues: 対象・種類のマークを書く前に止まっても、採用時に増えた対象の作業を本文へ追記し、人間の本文を保持する'

for failure in 'issue get' 'issue update' 'issue metadata set:squad_kit_targets' 'issue metadata set:squad_kit_task'; do
 new_case "adopt-body-${failure//[ :]/-}"
 seed partial backlog '' '[]' '外したロールのエージェントを消すか決める'
 jq '.[0].description += "\n- ロール A" | .[0].metadata.squad_kit_targets="[\"ロール A\"]"' "$TEST_DB/issues.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/issues.json"
 echo "$failure" >"$TEST_DB/fail"
 deny removed-roles '["ロール A","ロール B"]' actor
 jq -e '.[0] | (.metadata.squad_kit_task==null) and
  (if (.metadata.squad_kit_targets|fromjson|index("ロール B"))!=null then (.description|contains("- ロール B")) else true end)' "$TEST_DB/issues.json" >/dev/null
 cp "$TEST_DB/issues.json" "$test_dir/body-before.json"
 rm "$TEST_DB/fail"
 run removed-roles '["ロール A","ロール B"]' actor
 assert_count 1
 jq -e '.[0] | (.metadata.squad_kit_targets|fromjson)==["ロール A","ロール B"] and
  (.description|startswith("人が記入した本文\n- ロール A") and contains("- ロール B") and (split("- ロール B")|length==2))' "$TEST_DB/issues.json" >/dev/null
 if [[ $failure == 'issue metadata set:squad_kit_targets' || $failure == 'issue metadata set:squad_kit_task' ]]; then
  jq -e '.[0].description==input[0].description' "$TEST_DB/issues.json" "$test_dir/body-before.json" >/dev/null
 fi
 : >"$TEST_DB/writes"
 run removed-roles '["ロール A","ロール B"]' actor
 [[ ! -s $TEST_DB/writes ]]
done
echo 'PASS setup issues: 採用の本文の取得・追記・マークの更新で止まっても同じタスクを仕上げ、本文更新前に対象を起票済みにせず、再実行で追記を重ねない'

for failure in 'issue list' 'label list'; do
 new_case "read-${failure// /-}"
 echo "$failure" >"$TEST_DB/fail"
 deny project-instructions '["project"]' actor
 [[ ! -e $TEST_DB/writes ]]
done
for mode in bad-list repeat-page bad-targets ambiguous; do
 new_case "$mode"
 case $mode in
 bad-list) touch "$TEST_DB/bad-list" ;;
 repeat-page) seed old done project-instructions '["project"]' 'タイトル'; touch "$TEST_DB/repeat-page" ;;
 bad-targets) seed old done project-instructions '壊れたマーク' 'タイトル' ;;
 ambiguous)
  seed one backlog '' '[]' 'プロジェクトの説明と検証スキルを記入する'
  seed two backlog '' '[]' 'プロジェクトの説明と検証スキルを記入する' ;;
 esac
 deny project-instructions '["project"]' actor
 [[ ! -e $TEST_DB/writes ]]
done
new_case invalid
deny unknown '["project"]' actor
deny project-instructions '[]' actor
deny project-instructions '[1]' actor
deny repository-rules '["example/repo"]' squad-a
deny project-instructions '["project"]' ''
[[ ! -e $TEST_DB/calls && ! -e $TEST_DB/writes ]]
[[ -z $(find "$root/tmp" -maxdepth 1 -name 'setup-issue.*' -print) ]]
echo 'PASS setup issues: 読み取り失敗・不正なマーク・重複ページ・採用候補の重複・不正な入力では新規起票しない'

new_case skill-place
ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"
jq -e '.[0].action=="created"' "$test_dir/out" >/dev/null
jq -e '.[-1] | .metadata.squad_skill_place=="v9.8.7" and .metadata.squad_kit_task=="handoff-skill-place" and .assignee_id=="admin-a" and
 .project_id=="project-a" and .status=="todo" and .labels==[{id:"ops"}] and .title=="共通スキルのバージョン v9.8.7 を置く" and
 (.description|contains("install.sh | bash -s -- v9.8.7 --skill-only")) and ([.title,.description]|all(.[]; contains("{{")|not))' "$TEST_DB/issues.json" >/dev/null
jq -es 'map(.event) == ["issue create","issue metadata set:squad_skill_place","issue metadata set:squad_kit_task","issue label add","issue status"]' "$TEST_DB/writes" >/dev/null
before=$(cat "$TEST_DB/issues.json")
: >"$TEST_DB/writes"
project_id=project-b ensure_skill_place_issue v9.8.7 admin-b >"$test_dir/out" 2>"$test_dir/err"
jq -e '.[0].action=="existing" and .[0].identifier=="TEST-1"' "$test_dir/out" >/dev/null
[[ ! -s $TEST_DB/writes && $(cat "$TEST_DB/issues.json") == "$before" ]]
project_id=project-b ensure_skill_place_issue v9.8.8 admin-b >"$test_dir/out" 2>"$test_dir/err"
jq -e '.[0].action=="created"' "$test_dir/out" >/dev/null
jq -e 'length==2 and .[1].project_id=="project-b" and .[1].assignee_id=="admin-b" and .[1].metadata.squad_skill_place=="v9.8.8"' "$TEST_DB/issues.json" >/dev/null
echo 'PASS setup issues: スキルを置くタスクはバージョンごとに 1 件で、別のプロジェクトにあっても重ねて作らない'

new_case skill-place-no-project
project_id= ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"
jq -e '.[0].action=="created"' "$test_dir/out" >/dev/null
jq -e '.[0].project_id==""' "$TEST_DB/issues.json" >/dev/null
jq -es '[.[] | select(.event=="issue list" or .event=="issue create") | .args] | length>=2 and all(.[]; index("--project")==null)' "$TEST_DB/calls" >/dev/null
echo 'PASS setup issues: プロジェクトがないときのスキルを置くタスクは、プロジェクトを指定せずに探して作る'

for failure in 'issue list' 'label list' 'issue create' 'issue label add'; do
 new_case "skill-place-${failure// /-}"
 echo "$failure" >"$TEST_DB/fail"
 if ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 [[ -s $test_dir/err ]]
done
for failure in 'issue metadata set:squad_skill_place' 'issue metadata set:squad_kit_task' 'issue label add' 'issue status'; do
 new_case "skill-place-rerun-${failure//[ :]/-}"
 echo "$failure" >"$TEST_DB/fail"
 if ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 rm "$TEST_DB/fail"
 ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"
 jq -e '.[0].action=="existing"' "$test_dir/out" >/dev/null
 jq -e 'length==1 and .[0].metadata.squad_skill_place=="v9.8.7" and .[0].metadata.squad_kit_task=="handoff-skill-place" and .[0].status=="todo" and .[0].labels==[{id:"ops"}]' "$TEST_DB/issues.json" >/dev/null
done
new_case skill-place-closed
ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"
jq '.[0].status="done"' "$TEST_DB/issues.json" >"$test_dir/closed" && mv "$test_dir/closed" "$TEST_DB/issues.json"
before=$(cat "$TEST_DB/issues.json")
ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"
jq -e '.[0].action=="existing"' "$test_dir/out" >/dev/null
[[ $(cat "$TEST_DB/issues.json") == "$before" ]]
new_case skill-place-duplicate-orphans
seed 1 backlog '' '[]' '共通スキルのバージョン v9.8.7 を置く'
seed 2 backlog '' '[]' '共通スキルのバージョン v9.8.7 を置く'
if ensure_skill_place_issue v9.8.7 admin-a >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
[[ -s $test_dir/err ]] && jq -e 'length==2' "$TEST_DB/issues.json" >/dev/null
new_case skill-place-invalid
if ensure_skill_place_issue v9.8.7 '' >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
[[ ! -e $TEST_DB/calls ]]
echo 'PASS setup issues: スキルを置くタスクは、読み取りや書き込みの失敗と担当の欠けで止まり、理由を出す。途中で止まったあとの再実行は同じタスクを仕上げ、閉じたタスクには触れない'
