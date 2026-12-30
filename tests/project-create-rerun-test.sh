#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

reset_db
run

jq '.description="Edited project"' "$TEST_DB/projects/project-a.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/projects/project-a.json"
jq '.content="Edited skill"' "$TEST_DB/skills/verify.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/skills/verify.json"
jq '.+{EXTRA:"keep"}' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"
jq '.[0].resource_ref={url:"git@github.com:EXAMPLE/PROJECT.git",ref:"preserve-branch"} | .[1].resource_ref.url="https://github.com/Example/SECOND.git/" | .+[{id:"directory-a",resource_type:"local_directory",resource_ref:{local_path:"/preserve/path"}}]' "$TEST_DB/resources.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/resources.json"
cp "$TEST_DB/resources.json" "$test_dir/resources-before"
: >"$TEST_DB/calls"
run
! jq -es 'any(.[]; .[1]=="create" or .[1]=="update" or .[0:3]==["agent","env","set"] or .[0:3]==["agent","skills","set"] or .[0:2]==["skill","import"] or .[0:3]==["project","resource","add"])' "$TEST_DB/calls" >/dev/null
jq -e '.description=="Edited project"' "$TEST_DB/projects/project-a.json" >/dev/null
jq -e '.content=="Edited skill"' "$TEST_DB/skills/verify.json" >/dev/null
jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.instructions=="keep"' "$TEST_DB/agents/other.json" >/dev/null
cmp "$test_dir/resources-before" "$TEST_DB/resources.json"
grep -q "^✔ [^+]*\$" "$test_dir/out"
echo 'PASS project: 再実行は実 ID・説明・プロジェクトのスキル・追加の環境と別人の設定を保ち、同じ内容は書かない'

for role in codex-security-reviewer codex-performance-reviewer; do
 jq '.skills=[{id:"handoff-a"}]' "$TEST_DB/agents/agent-demo-$role-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-$role-owner.json"
done
: >"$TEST_DB/calls"
run
for role in codex-security-reviewer codex-performance-reviewer; do
 jq -e '[.skills[].id]|sort==["handoff-a","verify-a"]' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
done
jq -e '.content=="Edited skill"' "$TEST_DB/skills/verify.json" >/dev/null
jq -es '[.[]|select(.[0:3]==["agent","skills","set"])|.[3]]|sort==["agent-demo-codex-performance-reviewer-owner","agent-demo-codex-security-reviewer-owner"]' "$TEST_DB/calls" >/dev/null
! jq -es 'any(.[]; .[0:2]==["skill","import"] or .[0:2]==["skill","update"])' "$TEST_DB/calls" >/dev/null
jq -es --arg id handoff-a '[.[]|select(.[0:3]==["agent","skills","set"])]|length>0 and all(.[]; (index("--skill-ids") as $i | .[$i+1]|split(",")|index($id)!=null))' "$TEST_DB/calls" >/dev/null
! jq -es 'any(.[]; .[0:2]==["issue","create"] or .[0:2]==["skill","create"])' "$TEST_DB/calls" >/dev/null
echo 'PASS project: 検証スキルの割り当てがない登録の再実行で、codex-security-reviewer と codex-performance-reviewer にだけ割り当て、既存の検証スキルの本文は変えない'
echo 'PASS custom args: 作成時にモデルとロールに合う引数を渡し、同じ内容の再実行では設定を書かない'
echo 'PASS project: HTTPS・SSH・大小文字・末尾の違いは重ねて紐付けず、既存の ref と別種のリソースも保つ'

TEST_REPOSITORIES='[{"url":"https://github.com/example/project","repository":"example/project"}]' run
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/project ]]
grep -qx '許すリポジトリから外しました: example/second' "$test_dir/err"
grep -qx '許すリポジトリから外しました: example/third' "$test_dir/err"
cmp "$test_dir/resources-before" "$TEST_DB/resources.json"
! jq -es 'any(.[]; .[0:3]==["project","resource","remove"])' "$TEST_DB/calls" >/dev/null
echo 'PASS project: 選択を一つに減らすと外した全件を許可から消して表示し、過去の紐付けは消さない'

echo '{"id":"handoff-old","name":"squad-handoff"}' >"$TEST_DB/skills/handoff-old.json"
echo '{"id":"handoff-prev","name":"squad-handoff-v1-8-0"}' >"$TEST_DB/skills/handoff-prev.json"
echo '{"id":"skill-other","name":"other-project-verify"}' >"$TEST_DB/skills/other.json"
add_agent() {
 jq -n --arg id "$1" --arg runtime "$2" --arg archived "$3" --argjson skills "$4" '{id:$id,name:$id,runtime_id:$runtime,skills:($skills|map({id:.}))} + (if $archived == "" then {} else {archived_at:$archived} end)' >"$TEST_DB/agents/$1.json"
}
add_agent pc-old runtime-claude '' '["handoff-old","skill-other"]'
add_agent pc-prev runtime-codex '' '["skill-other","handoff-prev"]'
add_agent pc-twice runtime-claude '' '["handoff-old","handoff-prev","skill-other"]'
add_agent pc-plain runtime-claude '' '["skill-other"]'
add_agent pc-archived runtime-claude '2026-01-01T00:00:00Z' '["handoff-old"]'
add_agent other-pc runtime-pc-b '' '["handoff-old","skill-other"]'
add_agent other-person runtime-person-b '' '["handoff-old"]'
for id in pc-old pc-prev pc-twice pc-plain pc-archived other-pc other-person; do cp "$TEST_DB/agents/$id.json" "$test_dir/before-$id.json"; done
: >"$TEST_DB/calls"
TEST_PC_ROLES=yes run
for id in pc-old pc-prev pc-twice; do
 jq -e '[.skills[].id]|sort==["handoff-a","skill-other"]' "$TEST_DB/agents/$id.json" >/dev/null
done
for id in pc-plain pc-archived other-pc other-person; do
 cmp "$test_dir/before-$id.json" "$TEST_DB/agents/$id.json"
done
jq -es '[.[]|select(.[0:3]==["agent","skills","set"])|.[3]]|sort==["pc-old","pc-prev","pc-twice"]' "$TEST_DB/calls" >/dev/null
[[ $(cat "$TEST_DB/pc-role-changed") == 3 && ! -s $TEST_DB/pc-role-failures ]]
jq -es --arg name "squad-handoff-$(sed 's/\./-/g' "$root/VERSION")" '(.[]|select(.id=="handoff-a")|.name)==$name' "$TEST_DB"/skills/handoff.json >/dev/null
grep -q "ロールの付け替え.*このホストのロール 3 件を squad-handoff-$(sed 's/\./-/g' "$root/VERSION") に付け替えました" "$test_dir/out"
echo 'PASS project: 同じホストのほかのプロジェクトのロールは共通スキルだけを今のバージョンに替え、ほかのスキルを残し、別のホスト・別の人・アーカイブ済み・共通スキルのないロールには触れない'

TEST_PC_ROLES=yes run
[[ $(cat "$TEST_DB/pc-role-changed") == 0 ]]
! grep -q 'ロールの付け替え' "$test_dir/out"
echo 'PASS project: 付け替え済みの再実行は何も書かず、表示もしない'

cp "$test_dir/before-pc-old.json" "$TEST_DB/agents/pc-old.json"
cp "$test_dir/before-pc-prev.json" "$TEST_DB/agents/pc-prev.json"
: >"$TEST_DB/calls"
TEST_FAIL='agent skills set' TEST_PC_ROLES=yes run
[[ $(cat "$TEST_DB/pc-role-changed") == 0 ]]
[[ $(cat "$TEST_DB/pc-role-failures") == $'pc-old\npc-prev' ]]
cmp "$test_dir/before-pc-old.json" "$TEST_DB/agents/pc-old.json"
grep -q 'ロールの付け替え.*pc-old、pc-prev を付け替えられませんでした' "$test_dir/out"
grep -q '付け替えられなかったロールのプロジェクトを、このホストで再実行してください' "$test_dir/out"
echo 'PASS project: 付け替えに失敗したロールの名前を表示し、プロジェクトの作成は続ける'
