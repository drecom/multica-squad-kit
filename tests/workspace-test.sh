#!/usr/bin/env bash
set -euo pipefail
code_root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$code_root/tmp"
test_dir=$(mktemp -d "$code_root/tmp/workspace-test.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/package/common/skills/squad-check/scripts" "$test_dir/package/common/skills/squad-check/references" "$test_dir/bin"
printf 'v1.0.0\n' >"$test_dir/package/VERSION"
cp "$code_root/common/labels" "$test_dir/package/common/labels"
cat >"$test_dir/package/common/skills/squad-check/SKILL.md" <<'SKILL'
---
name: squad-check
description: Workspace test skill
---

new primary content
SKILL
printf 'new script\n' >"$test_dir/package/common/skills/squad-check/scripts/run.sh"
printf 'text & literal $HOME\n' >"$test_dir/package/common/skills/squad-check/references/file with spaces.txt"
cat >"$test_dir/bin/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
[[ $MULTICA_WORKSPACE_ID == ws-a && $MULTICA_SERVER_URL == https://example.test ]] || exit 95
printf '%s\n' "$*" >>"$TEST_DB/calls"
command_key="$1 $2"
[[ $command_key != 'skill files' ]] || command_key="$1 $2 $3"
if [[ -f $TEST_DB/fail && $(cat "$TEST_DB/fail") == "$command_key" ]]; then
 if [[ -f $TEST_DB/fail-edit ]]; then jq "$(cat "$TEST_DB/fail-edit")" "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"; fi
 echo 'intentional CLI failure' >&2; exit 77
fi
if [[ -f $TEST_DB/fail-second && $(cat "$TEST_DB/fail-second") == "$command_key" ]]; then
 echo x >>"$TEST_DB/count-${command_key// /-}"
 if [[ $(wc -l <"$TEST_DB/count-${command_key// /-}") -ge 2 ]]; then echo 'intentional CLI failure' >&2; exit 77; fi
fi
if [[ -f $TEST_DB/fail-nth ]]; then
 read -r nth_a nth_b nth_n <"$TEST_DB/fail-nth"
 if [[ "$nth_a $nth_b" == "$command_key" ]]; then
  echo x >>"$TEST_DB/nth-${command_key// /-}"
  if [[ $(wc -l <"$TEST_DB/nth-${command_key// /-}") -eq $nth_n ]]; then echo 'intentional CLI failure' >&2; exit 77; fi
 fi
fi
option() { local key=$1; shift; while (($#)); do if [[ $1 == "$key" ]]; then printf '%s\n' "$2"; return; fi; shift; done; return 1; }
write() { printf '%s\n' "$command_key" >>"$TEST_DB/writes"; }
replace() { mv "$TEST_DB/new.json" "$1"; }
sha() { shasum -a 256 | awk '{print $1}'; }
hashed() {
 local body fh
 body=$(jq -j '.content' "$1" | sha)
 fh=$(for i in $(jq -r '.files|keys[]' "$1"); do jq -j ".files[$i].content" "$1" | sha; done | jq -R . | jq -s .)
 jq --arg body "$body" --argjson fh "$fh" '.content_hash=$body | .files=[.files|to_entries[]|.value+{content_hash:$fh[.key]}]' "$1"
}
refresh_state() {
 local files='[]' file path
 while IFS= read -r -d '' file; do
  [[ $file != "$TEST_SKILL_DIR/SKILL.md" ]] || continue
  path=${file#"$TEST_SKILL_DIR"/}
  files=$(jq -c --arg path "$path" --rawfile content "$file" '.+[{id:("file-"+((length+1)|tostring)),path:$path,content:$content}]' <<<"$files")
 done < <(find "$TEST_SKILL_DIR" -type f -print0)
 jq --rawfile content "$TEST_SKILL_DIR/SKILL.md" --argjson files "$files" '.content=$content | .description="Workspace test skill" | .files=$files' "$TEST_DB/skill.json" >"$TEST_DB/new.json"
 replace "$TEST_DB/skill.json"
}
case $command_key in
'label list') cat "$TEST_DB/labels.json" ;;
'label create')
 write
 [[ $(option --resource-type "$@") == issue ]]
 item=$(jq -n --arg id "label-$(jq length "$TEST_DB/labels.json")" --arg name "$(option --name "$@")" --arg color "$(option --color "$@")" --arg description "$(option --description "$@")" '{id:$id,name:$name,color:$color,description:$description}')
 jq --argjson item "$item" '.+[$item]' "$TEST_DB/labels.json" >"$TEST_DB/new.json"; replace "$TEST_DB/labels.json"; echo "$item" ;;
'label update')
 write
 jq --arg id "$3" --arg color "$(option --color "$@")" --arg description "$(option --description "$@")" 'map(if .id==$id then .color=$color | .description=$description else . end)' "$TEST_DB/labels.json" >"$TEST_DB/new.json"
 replace "$TEST_DB/labels.json"; echo '{}' ;;
'skill list')
 if [[ -f $TEST_DB/bad-list ]]; then echo '{}'; elif [[ -f $TEST_DB/skill.json ]]; then jq '[{id:.id,name:.name}] + [{id:"unrelated-id",name:"personal-skill"}]' "$TEST_DB/skill.json"; else echo '[]'; fi ;;
'skill get')
 [[ $3 == skill-a ]]
 case ${4-} in
  --with-content) jq 'del(.content_hash) | .files|=map(del(.content_hash))' "$TEST_DB/skill.json" ;;
  --output) hashed "$TEST_DB/skill.json" | jq 'del(.content) | .files|=map(del(.content))' ;;
  *) exit 90 ;;
 esac
 if [[ -f $TEST_DB/other-after-get ]]; then
  rm "$TEST_DB/other-after-get"
  jq --argjson config "$(cat "$TEST_DB/other-config")" '.config=$config' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; replace "$TEST_DB/skill.json"
  refresh_state
 fi ;;
'user profile') echo '{"id":"actor"}' ;;
'workspace member') jq -n --arg role "$(cat "$TEST_DB/role")" '[{id:"membership-row",user_id:"actor",role:$role,name:"Runner"},{id:"creator-row",user_id:"creator",role:"member",name:"Original Creator"}]' ;;
'skill import')
 write
 [[ $(option --on-conflict "$@") == fail && ! -f $TEST_DB/skill.json ]]
 [[ $(option --url "$@") == https://github.com/drecom/multica-squad-kit/tree/*/common/skills/squad-check ]]
 mkdir "$TEST_DB/imported"
 cp -R "$TEST_SKILL_DIR/". "$TEST_DB/imported/"
 [[ -f $TEST_DB/imported/SKILL.md && -f "$TEST_DB/imported/references/file with spaces.txt" ]]
 files='[]'; counter=0
 while IFS= read -r -d '' file; do
  [[ $file != "$TEST_DB/imported/SKILL.md" ]] || continue
  counter=$((counter+1)); path=${file#"$TEST_DB/imported"/}
  files=$(jq -c --arg id "file-$counter" --arg path "$path" --rawfile content "$file" '.+[{id:$id,path:$path,content:$content}]' <<<"$files")
 done < <(find "$TEST_DB/imported" -type f -print0)
 jq -n --rawfile content "$TEST_DB/imported/SKILL.md" --argjson files "$files" --arg url "$(option --url "$@")" '{id:"skill-a",name:"squad-check",description:"Workspace test skill",created_by:"actor",content:$content,files:$files,config:{keep:"yes",origin:{type:"github",source_url:$url}}}' >"$TEST_DB/skill.json"
 echo '{"status":"created","skill":{"id":"skill-a","name":"squad-check"}}' ;;
'skill update')
 write
 [[ $3 == skill-a && $* != *--name* ]]
 if [[ -f $TEST_DB/other-update ]]; then
  rm "$TEST_DB/other-update"
  jq --argjson config "$(option --config "$@")" '.config=$config' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; replace "$TEST_DB/skill.json"
  refresh_state
 fi
 if [[ $* == *--config* ]]; then
  jq --argjson config "$(option --config "$@")" '.config=$config' "$TEST_DB/skill.json" >"$TEST_DB/new.json"
 else
  jq --rawfile content "$(option --content-file "$@")" --arg description "$(option --description "$@")" '.content=$content | .description=$description' "$TEST_DB/skill.json" >"$TEST_DB/new.json"
 fi
 replace "$TEST_DB/skill.json"; echo '{}' ;;
'skill refresh')
 write
 if [[ -f $TEST_DB/refresh-short ]]; then cat "$TEST_DB/skill.json"; else refresh_state; cat "$TEST_DB/skill.json"; fi ;;
'skill files upsert')
 write
 [[ $4 == skill-a ]]
 path=$(option --path "$@"); [[ $path != SKILL.md ]]
 file_id=$(jq -r --arg path "$path" '[.files[]|select(.path==$path)][0].id // ("file-"+((.files|length)+1|tostring))' "$TEST_DB/skill.json")
 jq --arg path "$path" --arg id "$file_id" --rawfile content "$(option --content-file "$@")" '.files=([.files[]|select(.path!=$path)]+[{id:$id,path:$path,content:$content}])' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; replace "$TEST_DB/skill.json"; echo '{}' ;;
'skill files delete')
 write
 [[ $4 == skill-a ]]
 jq --arg id "$5" '.files|any(.[];.id==$id)' "$TEST_DB/skill.json" | grep -qx true
 jq --arg id "$5" '.files|=map(select(.id!=$id))' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; replace "$TEST_DB/skill.json" ;;
*) echo "unexpected command: $*" >&2; exit 90 ;;
esac
STUB
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"
export TEST_SKILL_DIR="$test_dir/package/common/skills/squad-check"
cat >"$test_dir/run.sh" <<'RUN'
#!/bin/bash
set -euo pipefail
code_root=$1; root=$2
source "$code_root/lib/ui.sh"
source "$code_root/lib/check.sh"
source "$code_root/lib/version.sh"
source "$code_root/lib/workspace.sh"
die() { echo "$*" >&2; exit 1; }
server_url=https://example.test
workspace_id=ws-a
kit_version=${TEST_KIT_VERSION:-v1.0.0}
workspace_result_file=$TEST_DB/results
: >"$workspace_result_file"
if [[ ${TEST_LOCAL:-no} == yes ]]; then
 sync_local_project_skill "$root/common/skills/squad-check" squad-check skill-a
else prepare_workspace; fi
RUN
run() { /bin/bash "$test_dir/run.sh" "$code_root" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; }
refute() { if "$@"; then echo "FAIL: 禁止した出力がある: $*" >&2; exit 1; fi; }
deny() { if run; then exit 1; fi; [[ -s $test_dir/err ]]; }
new_case() {
 export TEST_DB="$test_dir/$1"
 mkdir "$TEST_DB"; echo member >"$TEST_DB/role"
 if [[ -f $test_dir/good-labels.json ]]; then cp "$test_dir/good-labels.json" "$TEST_DB/labels.json"; else echo '[]' >"$TEST_DB/labels.json"; fi
}
old_skill() {
 jq '.content="old body" | .description="old description" | .created_by="creator" | .files=[{id:"old-file",path:"obsolete.txt",content:"old"},{id:"kept-file",path:"scripts/run.sh",content:"old script"}]' "$test_dir/good-skill.json" >"$TEST_DB/skill.json"
}
new_case initial
run
jq -e 'length==5 and any(.[]; .name=="重要" and .color=="#dc2626")' "$TEST_DB/labels.json" >/dev/null
jq -e '.id=="skill-a" and (.files|length)==2' "$TEST_DB/skill.json" >/dev/null
[[ $(grep -c '^skill import$' "$TEST_DB/writes") == 1 ]]
cp "$TEST_DB/labels.json" "$test_dir/good-labels.json"
cp "$TEST_DB/skill.json" "$test_dir/good-skill.json"
echo 'PASS workspace: ラベルと共通スキルを新規作成し、主本文と付属ファイルをタグの URL で取り込む'
: >"$TEST_DB/writes"; : >"$TEST_DB/calls"
run
[[ ! -s $TEST_DB/writes ]]
if grep -q '^user profile\|^workspace member' "$TEST_DB/calls"; then exit 1; fi
echo 'PASS workspace: 中身が同じなら権限によらず書き込まず、二度目の取り込みもしない'
mkdir -p "$test_dir/package/common/skills/squad-handoff"
printf '%s\n' '---' 'name: squad-handoff' 'description: Handoff test skill' '---' '' 'handoff body' >"$test_dir/package/common/skills/squad-handoff/SKILL.md"
: >"$TEST_DB/writes"; : >"$TEST_DB/calls"
run
[[ ! -s $TEST_DB/writes ]]
refute grep -q 'squad-handoff' "$TEST_DB/calls"
rm -rf "$test_dir/package/common/skills/squad-handoff"
echo 'PASS workspace: 共通スキルの取り込みは squad-handoff を読み書きせず、バージョンのスキルだけが置く'
for role in owner admin importer; do
 new_case "$role"; old_skill
 if [[ $role == importer ]]; then
  jq '.created_by="actor"' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
 else echo "$role" >"$TEST_DB/role"; fi
 run
 jq -e '.id=="skill-a" and .config.keep=="yes" and (.files|length)==2 and all(.files[]; .path!="obsolete.txt")' "$TEST_DB/skill.json" >/dev/null
 [[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
 grep -qx 'skill refresh' "$TEST_DB/writes"
 if grep -q '^skill import' "$TEST_DB/writes"; then exit 1; fi
 : >"$TEST_DB/writes"; run; [[ ! -s $TEST_DB/writes ]]
done
echo 'PASS workspace: オーナー・管理者・最初の取り込み者は ID を変えず本文・追加・変更・削除を合わせる'
new_case ordinary; old_skill
cp "$TEST_DB/skill.json" "$TEST_DB/before.json"
run
cmp "$TEST_DB/skill.json" "$TEST_DB/before.json"
[[ ! -e $TEST_DB/writes ]]
grep -q '更新を飛ばしました: squad-check' "$test_dir/err"
grep -q 'Original Creator' "$test_dir/err"
echo 'PASS workspace: ほかの人は違う共通スキルを更新せず、更新できる人を表示して続ける'
new_case labels
jq '.[0].color="#000000" | .[0].description="old" | .+[{id:"keep-id",name:"unrelated",color:"#123456",description:"keep"}]' "$TEST_DB/labels.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/labels.json"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
run
[[ $(grep -c '^label update$' "$TEST_DB/writes") == 1 ]]
jq -e 'length==6 and any(.[]; .id=="keep-id" and .description=="keep")' "$TEST_DB/labels.json" >/dev/null
echo 'PASS workspace: 差のあるラベルだけを更新し、無関係のラベルを保持する'
for failure in 'label list' 'skill list' 'skill get' 'workspace member'; do
 name=${failure// /-}; new_case "fail-$name"; old_skill; echo admin >"$TEST_DB/role"
 echo "$failure" >"$TEST_DB/fail"
 deny
 [[ ! -e $TEST_DB/writes ]]
done
echo 'PASS workspace: 読み取り失敗を不存在や更新許可とみなして書き込まない'
new_case malformed; touch "$TEST_DB/bad-list"
deny
[[ ! -e $TEST_DB/writes ]]
echo 'PASS workspace: 不正な一覧では新しいスキルを作らない'
new_case partial; old_skill; echo admin >"$TEST_DB/role"
echo 'skill refresh' >"$TEST_DB/fail"
deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 2 ]]
rm "$TEST_DB/fail"
run
[[ $(grep -c '^skill refresh$' "$TEST_DB/writes") == 1 ]]
jq -e '.id=="skill-a" and (.files|length)==2' "$TEST_DB/skill.json" >/dev/null
echo 'PASS workspace: 途中の更新失敗を返し、再実行では済んだ本文を重ねて書かず残りを合わせる'
for failure in 'label create' 'skill import' 'skill update' 'skill refresh'; do
 name=${failure// /-}; new_case "write-fail-$name"; echo admin >"$TEST_DB/role"
 case $failure in 'label create') echo '[]' >"$TEST_DB/labels.json" ;; 'skill import') : ;; *) old_skill ;; esac
 echo "$failure" >"$TEST_DB/fail"
 deny
done
[[ -z $(find "$test_dir/package/tmp" -name 'workspace.*' -print) ]]
echo 'PASS workspace: 作成・取り込み・編集・削除の失敗を返し、一時ファイルを片付ける'

new_case switch-tag
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
TEST_KIT_VERSION=v2.0.0 run
jq -e '.id=="skill-a" and (.config.origin.source_url|contains("/v2.0.0/")) and .config.keep=="yes"' "$TEST_DB/skill.json" >/dev/null
grep -qx 'skill refresh' "$TEST_DB/writes"
echo 'PASS workspace: 同じ本文でもタグが変われば URL を更新して同じ ID を refresh する'

new_case local-project; old_skill; echo admin >"$TEST_DB/role"
TEST_LOCAL=yes run
jq -e '.id=="skill-a" and (.files|length)==2 and all(.files[]; .path!="obsolete.txt")' "$TEST_DB/skill.json" >/dev/null
refute grep -q '^skill refresh\|^skill import' "$TEST_DB/calls"
: >"$TEST_DB/writes"
TEST_LOCAL=yes run
[[ ! -s $TEST_DB/writes ]]
echo 'PASS extension skill: 手元から本文・追加・変更・削除を合わせ、同じ ID を維持し、URL を取得しない'

mkdir -p "$test_dir/pf-guard" "$test_dir/pf-tools" "$test_dir/guard"
cp "$code_root"/common/monitor/squad-* "$test_dir/pf-guard/"
cp "$code_root/common/guard/task_env.py" "$test_dir/guard/"
printf '#!/bin/sh\nexit 0\n' >"$test_dir/pf-guard/gh"
chmod +x "$test_dir/pf-guard/"*
for cmd in bash dirname cat jq python3 sed; do ln -s "$(command -v "$cmd")" "$test_dir/pf-tools/$cmd"; done
pf_name() { local name="squad-handoff-v${1#v}"; printf '%s\n' "${name//./-}"; }
write_pf_agent() {
 jq --arg name "$(pf_name "$1")" '.[0] | .skills[0] as $sample | .skills = [($sample | .id = "skill-a" | .name = $name)]' "$code_root/tests/fixtures/cli/agent-get.json" >"$test_dir/pf-agent.json"
}
jq '.[0]' "$code_root/tests/fixtures/cli/squad-list.json" >"$test_dir/pf-squad.json"
cat >"$test_dir/pf-tools/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
'squad list') cat "$PF_DIR/pf-squad.json" ;;
'agent get') cat "$PF_DIR/pf-agent.json" ;;
'skill get')
 PATH=$PF_PATH MULTICA_WORKSPACE_ID=ws-a MULTICA_SERVER_URL=https://example.test "$PF_DIR/bin/multica" skill get skill-a --output json |
  jq --arg name "$(cat "$PF_DIR/pf-name")" '.name=$name | .config.origin.source_url|=sub("/squad-check$";"/squad-handoff")' ;;
*) exit 90 ;;
esac
STUB
chmod +x "$test_dir/pf-tools/multica"
write_pf_record() {
 local name
 name=$(pf_name "$1")
 write_pf_agent "$1"
 printf '%s\n' "$name" >"$test_dir/pf-name"
 {
  printf '# multica-squad-kit-managed\n%s\nskill  %s\n' "$1" "$name"
  printf '%s  %s/SKILL.md\n' "$(shasum -a 256 <"$TEST_SKILL_DIR/SKILL.md" | awk '{print $1}')" "$name"
  find "$TEST_SKILL_DIR" -type f ! -name SKILL.md -print | LC_ALL=C sort | while IFS= read -r file; do
   printf '%s  %s/%s\n' "$(shasum -a 256 <"$file" | awk '{print $1}')" "$name" "${file#"$TEST_SKILL_DIR"/}"
  done
 } >"$test_dir/pf-guard/kit-version"
}
write_pf_work() {
 rm -rf "$test_dir/pf-work"
 mkdir -p "$test_dir/pf-work/.multica" "$test_dir/pf-work/.claude/skills"
 printf '{"managed_by":"multica-daemon-task","agent_id":"fixture-agent"}\n' >"$test_dir/pf-work/.multica/daemon_task_context.json"
 cp -R "$TEST_SKILL_DIR" "$test_dir/pf-work/.claude/skills/$(cat "$test_dir/pf-name")"
}
preflight() {
 write_pf_record "$1"
 write_pf_work
 (cd "$test_dir/pf-work" && PF_DIR=$test_dir PF_PATH=$PATH MULTICA_AGENT_ID=fixture-agent MULTICA_TASK_ID=fixture-run MULTICA_TASK_ENV_FILE= \
  PATH="$test_dir/pf-guard:$test_dir/pf-tools" "$test_dir/pf-guard/squad-preflight" --skill squad-handoff >"$test_dir/pf-out" 2>&1) || { cat "$test_dir/pf-out" >&8; return 1; }
}
results_line() { grep -c "^$1"$'\t'"squad-check"$'\t'"$2"$'\t'"$3"$'\t'"[^"$'\t'"]*\$" "$TEST_DB/results"; }

new_case newer; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v2.0.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
cp "$TEST_DB/skill.json" "$TEST_DB/before.json"
run
cmp "$TEST_DB/skill.json" "$TEST_DB/before.json"
[[ ! -e $TEST_DB/writes ]]
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line newer v2.0.0 v1.0.0) == 1 ]]
echo 'PASS workspace: 取り込み元のバージョンがキットより新しいと、更新せずに記録する'

unreadable_count=0
for origin in 'del(.config.origin)' '.config.origin={type:"github",source_url:"https://example.test/other/tree/v9.0.0/common/skills/squad-check"}' '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v9.0.0/common/skills/squad-other"}'; do
 unreadable_count=$((unreadable_count+1)); new_case "unreadable-$unreadable_count"; old_skill; echo admin >"$TEST_DB/role"
 jq "$origin" "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
 run
 jq -e '(.config.origin.source_url|contains("/v1.0.0/")) and .config.keep=="yes"' "$TEST_DB/skill.json" >/dev/null
 [[ $(results_line updated '' v1.0.0) == 1 ]]
done
echo 'PASS workspace: 取り込み元のバージョンを読めないときは更新する'

new_case result-updated; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v0.9.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line updated v0.9.0 v1.0.0) == 1 ]]
run
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line unchanged v1.0.0 v1.0.0) == 1 ]]
new_case result-skipped; old_skill
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v0.9.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line skipped v0.9.0 v1.0.0) == 1 ]]
[[ $(cut -f5 "$TEST_DB/results") == 'Original Creator' ]]
echo 'PASS workspace: 更新した・飛ばした・変えなかったの結果を記録する'

new_case newline; echo admin >"$TEST_DB/role"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
jq '.content+="\n"' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
grep -qx 'skill refresh' "$TEST_DB/writes"
[[ $(results_line updated v1.0.0 v1.0.0) == 1 ]]
preflight v1.0.0
: >"$TEST_DB/writes"; run; [[ ! -s $TEST_DB/writes ]]
echo 'PASS workspace: 末尾の改行だけ違う本文を更新し、同じ応答で squad-preflight が 0 で終わる'

new_case restore; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v0.9.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
jq -c '.config' "$TEST_DB/skill.json" >"$TEST_DB/config-before"
echo 'skill refresh' >"$TEST_DB/fail"
deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 2 ]]
[[ $(jq -c '.config' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/config-before")" ]]
grep -q '共通スキルの再取得に失敗しました' "$test_dir/err"
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 取り直しの失敗で中身が古いままなら、取り込み元を戻して止まり、更新したと記録しない'

new_case restore-mismatch; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config' "$TEST_DB/skill.json" >"$TEST_DB/config-before"
: >"$TEST_DB/refresh-short"
deny
[[ $(jq -c '.config' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/config-before")" ]]
grep -q '取得したスキルが原本と一致しません' "$test_dir/err"
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 中身の比べに失敗しても、中身が古いままなら取り込み元を戻して止まる'

new_case restore-fail; old_skill; echo admin >"$TEST_DB/role"
echo 'skill refresh' >"$TEST_DB/fail"; echo 'skill update' >"$TEST_DB/fail-second"
deny
grep -q '取り込み元を戻せませんでした' "$test_dir/err"
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 戻す更新が失敗したら、戻せなかったことを出して止まる'

new_case restore-get; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config' "$TEST_DB/skill.json" >"$TEST_DB/config-before"
: >"$TEST_DB/refresh-short"; echo 'skill get 3' >"$TEST_DB/fail-nth"
deny
[[ $(jq -c '.config' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/config-before")" ]]
grep -q '更新後の共通スキルを読めませんでした' "$test_dir/err"
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 取り直しのあとの最初の skill get が失敗しても、中身が古いままなら取り込み元を戻して止まる'

new_case url-newline; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v2.0.0/common/skills/squad-check\n"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
jq -e '.config.origin.source_url|endswith("/v1.0.0/common/skills/squad-check")' "$TEST_DB/skill.json" >/dev/null
[[ $(results_line updated '' v1.0.0) == 1 ]]
refute grep -q '^newer' "$TEST_DB/results"
echo 'PASS workspace: URL の末尾に改行があると新しいタグとみなさず更新する'

new_case described; cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
jq '.description="changed description" | .created_by="creator"' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line described v1.0.0 v1.0.0) == 1 ]]
refute grep -q '^skipped' "$TEST_DB/results"
echo 'PASS workspace: 説明欄だけが違う場合は、skipped でなく described と記録する'

new_case overlap; old_skill; echo admin >"$TEST_DB/role"
: >"$TEST_DB/other-update"; echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
preflight v2.0.0
echo 'PASS workspace: 先にもう一方が更新を済ませたら、遅れて失敗した側は戻さず、squad-preflight が 0 で終わる'

new_case identical-overlap; echo admin >"$TEST_DB/role"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
: >"$TEST_DB/other-update"; echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
preflight v2.0.0
echo 'PASS workspace: 前と新しいバージョンの中身が同じでも、遅れて失敗した側は戻さず、squad-preflight が 0 で終わる'

new_case identical-single; echo admin >"$TEST_DB/role"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 前と新しいバージョンの中身が同じなら、取り直しの失敗でも取り込み元を新しいバージョンのまま残す'

new_case reread-newer; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v0.9.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
jq -c '.config | .origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v2.0.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/other-config"
: >"$TEST_DB/other-after-get"
run
[[ ! -e $TEST_DB/writes ]]
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line newer v2.0.0 v1.0.0) == 1 ]]
[[ $(grep -c '^skill get ' "$TEST_DB/calls") == 2 ]]
echo 'PASS workspace: 最初の読み取りのあとに新しいバージョンの更新が済むと、読み直しで更新せず、新しいので戻さなかったと記録する'

new_case reread-unchanged; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config | .origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v1.0.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/other-config"
: >"$TEST_DB/other-after-get"
run
[[ ! -e $TEST_DB/writes ]]
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line unchanged '' v1.0.0) == 0 && $(results_line unchanged v1.0.0 v1.0.0) == 1 ]]
echo 'PASS workspace: 最初の読み取りのあとに同じ更新が済むと、読み直しで更新せず、変えなかったと記録する'

new_case restore-origin-only; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v0.9.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
jq -c '.config.origin' "$TEST_DB/skill.json" >"$TEST_DB/origin-before"
echo 'skill refresh' >"$TEST_DB/fail"; echo '.config.keep="edited" | .config.added="by-admin"' >"$TEST_DB/fail-edit"
deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 2 ]]
jq -e '.config.keep=="edited" and .config.added=="by-admin"' "$TEST_DB/skill.json" >/dev/null
[[ $(jq -c '.config.origin' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/origin-before")" ]]
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 戻すとき取り込み元だけを前の値にし、別の人が直した設定の項目は変えない'

new_case restore-no-origin; old_skill; echo admin >"$TEST_DB/role"
jq 'del(.config.origin)' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
echo 'skill refresh' >"$TEST_DB/fail"; echo '.config.keep="edited"' >"$TEST_DB/fail-edit"
deny
jq -e '.config.keep=="edited" and (.config|has("origin")|not)' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
echo 'PASS workspace: 取り込み元がもとからなければ、戻すと取り込み元を外し、ほかの設定の項目は変えない'

changed_cases=(
 'type|.config.origin.type="other"|.config.origin.type=="other"'
 'url|.config.origin.source_url="https://github.com/drecom/multica-squad-kit/tree/v3.0.0/common/skills/squad-check"|(.config.origin.source_url|contains("/v3.0.0/"))'
)
for changed in "${changed_cases[@]}"; do
 IFS='|' read -r changed_name edit kept <<<"$changed"
 new_case "restore-changed-$changed_name"; old_skill; echo admin >"$TEST_DB/role"
 echo 'skill refresh' >"$TEST_DB/fail"; echo "$edit" >"$TEST_DB/fail-edit"
 deny
 [[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
 jq -e "$kept" "$TEST_DB/skill.json" >/dev/null
 grep -q '取り込み元を戻していません' "$test_dir/err"
 refute grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
 refute grep -q '^updated' "$TEST_DB/results"
done
echo 'PASS workspace: 取り込み元の type か source_url が自分の書いた値と違えば、戻さずに「取り込み元を戻していません」を足す'

place_src=$test_dir/handoff-package/common/skills/squad-handoff
mkdir -p "$place_src/scripts" "$place_src/references" "$test_dir/place-bin"
printf 'v1.2.3\n' >"$test_dir/handoff-package/VERSION"
cat >"$place_src/SKILL.md" <<'SKILL'
---
name: squad-handoff
description: Handoff test skill
---

handoff body
SKILL
printf 'handoff script\n' >"$place_src/scripts/run.sh"
printf 'reference & literal $HOME\n' >"$place_src/references/file with spaces.txt"
cat >"$test_dir/place-bin/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
[[ $MULTICA_WORKSPACE_ID == ws-a && $MULTICA_SERVER_URL == https://example.test ]] || exit 95
printf '%s\n' "$*" >>"$TEST_DB/calls"
command_key="$1 $2"
[[ $command_key != 'skill files' ]] || command_key="$1 $2 $3"
if [[ -f $TEST_DB/fail && $(cat "$TEST_DB/fail") == "$command_key" ]]; then echo 'intentional CLI failure' >&2; exit 77; fi
option() { local key=$1; shift; while (($#)); do if [[ $1 == "$key" ]]; then printf '%s\n' "$2"; return; fi; shift; done; return 1; }
sha() { shasum -a 256 | awk '{print $1}'; }
hashed() {
 local body fh
 body=$(jq -j '.content' "$1" | sha)
 fh=$(for i in $(jq -r '.files|keys[]' "$1"); do jq -j ".files[$i].content" "$1" | sha; done | jq -R . | jq -s .)
 jq --arg body "$body" --argjson fh "$fh" '.content_hash=$body | .files=[.files|to_entries[]|.value+{content_hash:$fh[.key]}]' "$1"
}
skill_file() { printf '%s/skills/%s.json' "$TEST_DB" "$1"; }
name_of() { jq -r '.name' "$(skill_file "$1")"; }
mutate() { printf '%s\t%s\n' "$command_key" "$1" >>"$TEST_DB/writes"; }
case $command_key in
'skill list')
 listing=$(jq -sc '[.[]|{id,name}] + [{id:"unrelated-id",name:"personal-skill"}]' "$TEST_DB"/skills/*.json)
 if [[ -f $TEST_DB/hide-list ]]; then
  read -r hide_name hide_count <"$TEST_DB/hide-list"
  if ((hide_count > 0)); then
   listing=$(jq -c --arg name "$hide_name" 'map(select(.name!=$name))' <<<"$listing")
   echo "$hide_name $((hide_count-1))" >"$TEST_DB/hide-list"
  fi
 fi
 echo "$listing" ;;
'skill get')
 [[ $4 == --output && -f $(skill_file "$3") ]]
 hashed "$(skill_file "$3")" | jq 'del(.content) | .files|=map(del(.content))' ;;
'skill create')
 name=$(option --name "$@")
 if [[ -f $TEST_DB/create-mode && $(cat "$TEST_DB/create-mode") == deny ]]; then echo 'Request forbidden: only workspace admins can create skills' >&2; exit 1; fi
 if jq -e --arg name "$name" 'select(.name==$name)' "$TEST_DB"/skills/*.json >/dev/null; then echo 'Request conflict: a skill with this name already exists' >&2; exit 1; fi
 jq -n --arg id "id-$name" --arg name "$name" --arg description "$(option --description "$@")" '{id:$id,name:$name,description:$description,created_by:"actor",content:"",files:[],config:{}}' >"$(skill_file "id-$name")"
 mutate "$name"; jq -nc --arg id "id-$name" --arg name "$name" '{id:$id,name:$name}' ;;
'skill update')
 [[ $* != *--name* ]]
 file=$(skill_file "$3"); [[ -f $file ]]
 if [[ $* == *--config* && -f $TEST_DB/fail-config-once ]]; then rm "$TEST_DB/fail-config-once"; echo 'intentional CLI failure' >&2; exit 77; fi
 if [[ $* == *--config* ]]; then
  jq --argjson config "$(option --config "$@")" '.config=$config' "$file" >"$file.new"
 else
  jq --rawfile content "$(option --content-file "$@")" '.content=$content' "$file" >"$file.new"
 fi
 mv "$file.new" "$file"; mutate "$(name_of "$3")"; echo '{}' ;;
'skill files upsert')
 file=$(skill_file "$4"); [[ -f $file ]]
 path=$(option --path "$@"); [[ $path != SKILL.md ]]
 file_id=$(jq -r --arg path "$path" '[.files[]|select(.path==$path)][0].id // ("file-"+((.files|length)+1|tostring))' "$file")
 jq --arg path "$path" --arg id "$file_id" --rawfile content "$(option --content-file "$@")" '.files=([.files[]|select(.path!=$path)]+[{id:$id,path:$path,content:$content}])' "$file" >"$file.new"
 mv "$file.new" "$file"; mutate "$(name_of "$4")"; echo '{}' ;;
'user profile') echo '{"id":"actor"}' ;;
'workspace member') echo '[{"id":"membership-row","user_id":"actor","role":"member","name":"Runner"},{"id":"creator-row","user_id":"creator","role":"member","name":"Original Creator"}]' ;;
'agent list')
 echo x >>"$TEST_DB/agent-list-count"
 agents_file=$TEST_DB/agents.json
 if [[ -f $TEST_DB/agents-late.json && $(wc -l <"$TEST_DB/agent-list-count") -ge 2 ]]; then agents_file=$TEST_DB/agents-late.json; fi
 if [[ -f $agents_file ]]; then cat "$agents_file"; else echo '[]'; fi ;;
'skill delete')
 [[ $4 == --yes && -f $(skill_file "$3") ]]
 if [[ -f $TEST_DB/delete-deny && $(cat "$TEST_DB/delete-deny") == "$3" ]]; then echo 'Request forbidden: only the creator or an admin can delete this skill' >&2; exit 1; fi
 mutate "$(name_of "$3")"; rm -f "$(skill_file "$3")" ;;
*) printf '%s\t%s\n' "$command_key" "${3-}" >>"$TEST_DB/unexpected"; echo "unexpected command: $*" >&2; exit 90 ;;
esac
STUB
chmod +x "$test_dir/place-bin/multica"
cat >"$test_dir/place-run.sh" <<'RUN'
#!/bin/bash
set -euo pipefail
code_root=$1; root=$2; place_version=$3
source "$code_root/lib/ui.sh"
source "$code_root/lib/check.sh"
source "$code_root/lib/version.sh"
source "$code_root/lib/workspace.sh"
die() { echo "$*" >&2; exit 1; }
server_url=https://example.test
workspace_id=ws-a
workspace_result_file=$TEST_DB/results
workspace_place_attempts=3
workspace_place_interval=0
: >"$workspace_result_file"
workspace_place_skill "$place_version"
RUN
place_run() { PATH="$test_dir/place-bin:$PATH" /bin/bash "$test_dir/place-run.sh" "$code_root" "$test_dir/handoff-package" "${1:-v1.2.3}" >"$test_dir/out" 2>"$test_dir/err"; }
place_status() { place_status_code=0; place_run "$@" || place_status_code=$?; }
place_case() {
 export TEST_DB="$test_dir/$1"
 mkdir -p "$TEST_DB/skills"
 jq -n '{id:"id-squad-handoff",name:"squad-handoff",created_by:"creator",content:"current body",files:[{id:"f1",path:"keep.txt",content:"keep"}],config:{origin:{type:"github",source_url:"https://example.test/current"}}}' >"$TEST_DB/skills/id-squad-handoff.json"
 jq -n '{id:"id-squad-handoff-v1-0-0",name:"squad-handoff-v1-0-0",created_by:"creator",content:"old version",files:[],config:{}}' >"$TEST_DB/skills/id-squad-handoff-v1-0-0.json"
 cp "$TEST_DB/skills/id-squad-handoff.json" "$TEST_DB/current.before"
 cp "$TEST_DB/skills/id-squad-handoff-v1-0-0.json" "$TEST_DB/old.before"
}
place_good() {
 local version=$1 creator=$2 name files='[]' file path n=0 body
 name=$(printf 'squad-handoff-v%s' "${version#v}"); name=${name//./-}
 body=$test_dir/place-body.md; sed "2s/.*/name: $name/" "$place_src/SKILL.md" >"$body"
 while IFS= read -r -d '' file; do
  [[ $file != "$place_src/SKILL.md" ]] || continue
  n=$((n+1)); path=${file#"$place_src"/}
  files=$(jq -c --arg id "file-$n" --arg path "$path" --rawfile content "$file" '.+[{id:$id,path:$path,content:$content}]' <<<"$files")
 done < <(find "$place_src" -type f -print0)
 jq -n --arg id "id-$name" --arg name "$name" --arg by "$creator" --arg url "https://github.com/drecom/multica-squad-kit/tree/$version/common/skills/squad-handoff" --rawfile content "$body" --argjson files "$files" '{id:$id,name:$name,description:"Handoff test skill",created_by:$by,content:$content,files:$files,config:{origin:{type:"github",source_url:$url}}}' >"$TEST_DB/skills/id-$name.json"
}
place_untouched() {
 cmp "$TEST_DB/skills/id-squad-handoff.json" "$TEST_DB/current.before"
 cmp "$TEST_DB/skills/id-squad-handoff-v1-0-0.json" "$TEST_DB/old.before"
 [[ ! -e $TEST_DB/unexpected ]]
}
place_writes_only() { [[ ! -s $TEST_DB/writes ]] || awk -F'\t' -v name="$1" '$2!=name {bad=1} END {exit bad}' "$TEST_DB/writes"; }

place_case place-new
place_status
[[ $place_status_code == 0 ]]
good=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq -e '.config.origin=={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v1.2.3/common/skills/squad-handoff"} and .created_by=="actor"' "$good" >/dev/null
[[ $(jq -r '.content' "$good" | sed -n 2p) == 'name: squad-handoff-v1-2-3' ]]
[[ $(jq -r '.content' "$good" | sed -n '1p;3,$p') == "$(sed -n '1p;3,$p' "$place_src/SKILL.md")" ]]
jq -e '(.files|map(.path)|sort)==["references/file with spaces.txt","scripts/run.sh"] and (.files|map(select(.path=="scripts/run.sh").content)==["handoff script\n"])' "$good" >/dev/null
place_writes_only squad-handoff-v1-2-3
[[ $(grep -c '^skill create' "$TEST_DB/writes") == 1 && $(grep -c '^skill files upsert' "$TEST_DB/writes") == 2 && $(grep -c '^skill update' "$TEST_DB/writes") == 2 ]]
place_untouched
grep -q '^created	squad-handoff-v1-2-3	v1.2.3	v1.2.3' "$TEST_DB/results"
echo 'PASS workspace: バージョンのスキルを作り、SKILL.md の 2 行目だけを替えて全ファイルと取り込み元を置き、ほかの名前に書き込まない'

: >"$TEST_DB/writes"; : >"$TEST_DB/calls"
place_status
[[ $place_status_code == 0 && ! -s $TEST_DB/writes ]]
if grep -q '^user profile\|^workspace member' "$TEST_DB/calls"; then exit 1; fi
place_untouched
grep -q '^used	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 全ファイルのハッシュと取り込み元が合うバージョンのスキルは、書き込まずそのまま使う'

place_case place-other-creator; place_good v1.2.3 creator
place_status
[[ $place_status_code == 0 && ! -s $TEST_DB/writes ]]
place_untouched
echo 'PASS workspace: 作った人が違っても、中身が合うバージョンのスキルは書き込まずに使う'

place_case place-no-origin; place_good v1.2.3 creator
jq 'del(.config.origin)' "$TEST_DB/skills/id-squad-handoff-v1-2-3.json" >"$TEST_DB/no-origin.json"; mv "$TEST_DB/no-origin.json" "$TEST_DB/skills/id-squad-handoff-v1-2-3.json"
cp "$TEST_DB/skills/id-squad-handoff-v1-2-3.json" "$TEST_DB/no-origin.before"
place_status
[[ $place_status_code == 10 && ! -s $TEST_DB/writes ]]
cmp "$TEST_DB/skills/id-squad-handoff-v1-2-3.json" "$TEST_DB/no-origin.before"
place_untouched
grep -q 'Original Creator' "$test_dir/err"
grep -q '^foreign	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 作った人が自分でなく取り込み元がないバージョンのスキルは、何も書かずに止まって作った人を出す'

place_case place-origin-resume; place_good v1.2.3 actor
origin_resume=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq 'del(.config.origin)' "$origin_resume" >"$origin_resume.new"; mv "$origin_resume.new" "$origin_resume"
place_status
[[ $place_status_code == 0 ]]
jq -e '.config.origin.source_url|endswith("/v1.2.3/common/skills/squad-handoff")' "$origin_resume" >/dev/null
place_writes_only squad-handoff-v1-2-3
[[ $(wc -l <"$TEST_DB/writes") -eq 1 && $(grep -c '^skill update' "$TEST_DB/writes") == 1 ]]
grep -q -- '--config' "$TEST_DB/calls"
place_untouched
grep -q '^resumed	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 自分が作って取り込み元だけがないバージョンのスキルは、取り込み元だけを置き直す'

place_case place-origin-fail-once; place_good v1.2.3 actor
origin_once=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq 'del(.config.origin)' "$origin_once" >"$origin_once.new"; mv "$origin_once.new" "$origin_once"
: >"$TEST_DB/fail-config-once"
place_status
[[ $place_status_code == 1 && ! -s $TEST_DB/writes ]]
jq -e '.config.origin==null' "$origin_once" >/dev/null
: >"$TEST_DB/writes"
place_status
[[ $place_status_code == 0 ]]
jq -e '.config.origin.source_url|endswith("/v1.2.3/common/skills/squad-handoff")' "$origin_once" >/dev/null
[[ $(wc -l <"$TEST_DB/writes") -eq 1 && $(grep -c '^skill update' "$TEST_DB/writes") == 1 ]]
place_untouched
grep -q '^resumed	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 取り込み元を置く 1 回だけが失敗しても、同じ人の再実行で取り込み元だけを置いて使える'

place_case place-conflict-no-origin; place_good v1.2.3 creator
conflict_origin=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq 'del(.config.origin)' "$conflict_origin" >"$conflict_origin.new"; mv "$conflict_origin.new" "$conflict_origin"
echo 'squad-handoff-v1-2-3 1' >"$TEST_DB/hide-list"
place_status
[[ $place_status_code == 12 && ! -s $TEST_DB/writes ]]
place_untouched
grep -q '^conflict	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 名前の衝突で待つ相手に取り込み元がなければ、合ったとみなさず何も書かずに止まる'

place_case place-resume; place_good v1.2.3 actor
resume=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq '.files|=map(select(.path!="scripts/run.sh")) | (.files[]|select(.path=="references/file with spaces.txt")|.content)="broken" | del(.config.origin)' "$resume" >"$resume.new"; mv "$resume.new" "$resume"
place_status
[[ $place_status_code == 0 ]]
[[ $(jq -r '.content' "$resume") == "$(sed '2s/.*/name: squad-handoff-v1-2-3/' "$place_src/SKILL.md")" ]]
jq -e '.files|length==2 and any(.[]; .path=="scripts/run.sh" and .content=="handoff script\n")' "$resume" >/dev/null
jq -e '.config.origin.source_url|endswith("/v1.2.3/common/skills/squad-handoff")' "$resume" >/dev/null
place_writes_only squad-handoff-v1-2-3
[[ $(grep -c '^skill files upsert' "$TEST_DB/writes") == 2 && $(grep -c '^skill update' "$TEST_DB/writes") == 1 && $(grep -c '^skill create' "$TEST_DB/writes" || true) == 0 ]]
place_untouched
grep -q '^resumed	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 自分が作って途中で止まったバージョンは、足りない・違うファイルと取り込み元だけを置き直して合わせる'

place_case place-foreign; place_good v1.2.3 creator
foreign=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq '(.files[]|select(.path=="scripts/run.sh")|.content)="tampered"' "$foreign" >"$foreign.new"; mv "$foreign.new" "$foreign"
cp "$foreign" "$TEST_DB/foreign.before"
place_status
[[ $place_status_code == 10 && ! -s $TEST_DB/writes ]]
cmp "$foreign" "$TEST_DB/foreign.before"
place_untouched
grep -q 'Original Creator' "$test_dir/err"
grep -q '^foreign	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 作った人が自分でなく中身が合わないバージョンのスキルは、何も変えずに止まって作った人を出す'

place_case place-conflict-match; place_good v1.2.3 creator
echo 'squad-handoff-v1-2-3 1' >"$TEST_DB/hide-list"
place_status
[[ $place_status_code == 0 && ! -s $TEST_DB/writes ]]
[[ $(grep -c '^skill create' "$TEST_DB/calls") == 1 ]]
place_untouched
grep -q '^used	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 名前の衝突で作れなかったら、間を空けて照合し直し、合えばそのまま使う'

place_case place-conflict-mismatch; place_good v1.2.3 creator
conflict=$TEST_DB/skills/id-squad-handoff-v1-2-3.json
jq '.files=[]' "$conflict" >"$conflict.new"; mv "$conflict.new" "$conflict"
echo 'squad-handoff-v1-2-3 1' >"$TEST_DB/hide-list"
place_status
[[ $place_status_code == 12 && ! -s $TEST_DB/writes ]]
place_untouched
grep -q '^conflict	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 名前の衝突のあと、数回照合しても合わなければ何も変えずに止まる'

place_case place-denied
echo deny >"$TEST_DB/create-mode"
place_status
[[ $place_status_code == 11 && ! -s $TEST_DB/writes ]]
[[ $(grep -c '^skill create' "$TEST_DB/calls") == 1 ]]
place_untouched
[[ ! -e $TEST_DB/skills/id-squad-handoff-v1-2-3.json ]]
grep -q '^denied	squad-handoff-v1-2-3' "$TEST_DB/results"
echo 'PASS workspace: 作る権限がなく断られたら、何も変えずに権限の終了コードで止まる'

place_case place-create-fail
echo 'skill create' >"$TEST_DB/fail"
place_status
[[ $place_status_code != 0 && $place_status_code != 10 && $place_status_code != 11 && $place_status_code != 12 && ! -s $TEST_DB/writes ]]
grep -q 'バージョンのスキルを作れませんでした' "$test_dir/err"
place_untouched
echo 'PASS workspace: 衝突でも権限でもない作成の失敗は、権限で断られたことにせず、何も変えずに止まる'

place_case place-bad-version
place_status 1.2
[[ $place_status_code == 1 && ! -s $TEST_DB/calls ]]
grep -q 'バージョンの形が不正です' "$test_dir/err"
echo 'PASS workspace: バージョンの形が不正なら、CLI を呼ばずに止まる'

cat >"$test_dir/clean-run.sh" <<'RUN'
#!/bin/bash
set -euo pipefail
code_root=$1; root=$2; clean_version=$3
source "$code_root/lib/ui.sh"
source "$code_root/lib/check.sh"
source "$code_root/lib/version.sh"
source "$code_root/lib/workspace.sh"
die() { echo "$*" >&2; exit 1; }
server_url=https://example.test
workspace_id=ws-a
workspace_cleanup_skills "$clean_version" <"$TEST_DB/answer"
RUN
clean_status() { clean_status_code=0; PATH="$test_dir/place-bin:$PATH" /bin/bash "$test_dir/clean-run.sh" "$code_root" "$test_dir/handoff-package" "${1:-v1.2.3}" >"$test_dir/out" 2>"$test_dir/err" || clean_status_code=$?; }
clean_case() {
 export TEST_DB="$test_dir/$1"
 mkdir -p "$TEST_DB/skills"
 local name
 for name in squad-handoff squad-handoff-v1-0-0 squad-handoff-v1-0-5 squad-handoff-v1-1-0 squad-handoff-v1-2-0 squad-handoff-v1-2-3 squad-handoff-v1-3-0; do
  jq -n --arg id "id-$name" --arg name "$name" '{id:$id,name:$name,created_by:"creator",content:"body",files:[],config:{}}' >"$TEST_DB/skills/id-$name.json"
 done
 jq -n '[{id:"agent-a",name:"A",archived_at:null,skills:[{id:"id-squad-handoff-v1-1-0",name:"squad-handoff-v1-1-0"}]},{id:"agent-b",name:"B",archived_at:"2026-01-01T00:00:00Z",skills:[{id:"id-squad-handoff-v1-0-5",name:"squad-handoff-v1-0-5"}]},{id:"agent-c",name:"C",archived_at:null,skills:[{id:"id-squad-handoff-v1-3-0",name:"squad-handoff-v1-3-0"}]}]' >"$TEST_DB/agents.json"
 echo yes >"$TEST_DB/answer"
}
clean_deleted() { cut -f2 "$TEST_DB/writes" | sort | paste -sd, -; }
clean_untouched() { [[ ! -e $TEST_DB/unexpected ]]; }

clean_case clean-yes
clean_status
[[ $clean_status_code == 0 ]]
[[ $(clean_deleted) == 'squad-handoff,squad-handoff-v1-0-0,squad-handoff-v1-0-5,squad-handoff-v1-2-0' ]]
[[ $(grep -c '^skill delete' "$TEST_DB/writes") == 4 ]]
for kept in squad-handoff-v1-1-0 squad-handoff-v1-2-3 squad-handoff-v1-3-0; do [[ -f $TEST_DB/skills/id-$kept.json ]]; done
[[ ! -f $TEST_DB/skills/id-squad-handoff-v1-0-0.json && ! -f $TEST_DB/skills/id-squad-handoff.json ]]
grep -q '? 消しますか' "$test_dir/err"
grep -q 'squad-handoff-v1-0-5' "$test_dir/err"
clean_untouched
echo 'PASS workspace: どのエージェントにも付いていない古いバージョンと squad-handoff だけを、確認のあとに消し、付いている・同じ・新しいバージョンは消さない'

clean_case clean-archived
clean_status
grep -q 'squad-handoff-v1-0-5' "$test_dir/err"
[[ -f $TEST_DB/skills/id-squad-handoff-v1-1-0.json ]]
echo 'PASS workspace: アーカイブされたエージェントに付いているだけのバージョンは、使われていないものとして一覧に入れる'

clean_case clean-no
echo no >"$TEST_DB/answer"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
grep -q '消していません' "$test_dir/err"
clean_case clean-eof
: >"$TEST_DB/answer"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
grep -q '消していません' "$test_dir/err"
clean_case clean-other
echo y >"$TEST_DB/answer"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
echo 'PASS workspace: yes 以外の答えと入力の終わりでは何も消さず、止まらない'

clean_case clean-reread
jq '.[0].skills += [{id:"id-squad-handoff-v1-0-0",name:"squad-handoff-v1-0-0"}]' "$TEST_DB/agents.json" >"$TEST_DB/agents-late.json"
clean_status
[[ $clean_status_code == 0 ]]
[[ $(clean_deleted) == 'squad-handoff,squad-handoff-v1-0-5,squad-handoff-v1-2-0' ]]
[[ -f $TEST_DB/skills/id-squad-handoff-v1-0-0.json ]]
grep -q 'squad-handoff-v1-0-0 は、消す直前にエージェントに付いていた' "$test_dir/err"
clean_untouched
echo 'PASS workspace: 消す直前に読み直し、確認のあとで付けられたスキルは消さない'

clean_case clean-reread-bad
echo '{}' >"$TEST_DB/agents-late.json"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
[[ $(grep -c '^skill list' "$TEST_DB/calls") == 1 ]]
grep -q '消せませんでした' "$test_dir/err"
echo 'PASS workspace: 消す直前の読み直しで応答が不正なら、付いていないとみなさず消さない'

clean_case clean-denied
echo id-squad-handoff-v1-2-0 >"$TEST_DB/delete-deny"
clean_status
[[ $clean_status_code == 0 ]]
[[ $(clean_deleted) == 'squad-handoff,squad-handoff-v1-0-0,squad-handoff-v1-0-5' ]]
[[ -f $TEST_DB/skills/id-squad-handoff-v1-2-0.json ]]
grep -q 'squad-handoff-v1-2-0 は消せませんでした' "$test_dir/err"
grep -q 'オーナー・管理者' "$test_dir/err"
clean_untouched
echo 'PASS workspace: 消す権限がないスキルは残して案内を出し、ほかは消して止まらない'

clean_case clean-read-fail
echo 'agent list' >"$TEST_DB/fail"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
grep -q '片付けは行っていません' "$test_dir/err"
if grep -q '? 消しますか' "$test_dir/err"; then exit 1; fi
clean_case clean-read-fail-skill
echo 'skill list' >"$TEST_DB/fail"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
grep -q '片付けは行っていません' "$test_dir/err"
echo 'PASS workspace: 読み取りに失敗したら、何も消さず警告だけで止まらない'

clean_case clean-none
rm -f "$TEST_DB/skills/id-squad-handoff.json" "$TEST_DB/skills/id-squad-handoff-v1-0-0.json" "$TEST_DB/skills/id-squad-handoff-v1-0-5.json" "$TEST_DB/skills/id-squad-handoff-v1-2-0.json"
clean_status
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes ]]
if grep -q '共通スキル\|消しますか\|片付け' "$test_dir/err"; then exit 1; fi
echo 'PASS workspace: 片付ける対象がなければ、何も出さず何も消さない'

clean_case clean-bad-version
clean_status 1.2
[[ $clean_status_code == 0 && ! -s $TEST_DB/writes && ! -e $TEST_DB/calls ]]
echo 'PASS workspace: バージョンの形が不正なら、CLI を呼ばず何も消さない'
