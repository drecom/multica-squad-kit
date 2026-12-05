#!/usr/bin/env bash
set -euo pipefail
code_root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$code_root/tmp"
test_dir=$(mktemp -d "$code_root/tmp/workspace-test.XXXXXX")
# 標準エラーを err に向けたまま止まっても、trap が err 自身へ書き足し続けないよう、元の標準エラーを控えて出す。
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
 # fail-edit: 失敗の前に、別の人が設定を直す（jq の式を skill.json に当てる）。
 if [[ -f $TEST_DB/fail-edit ]]; then jq "$(cat "$TEST_DB/fail-edit")" "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"; fi
 echo 'intentional CLI failure' >&2; exit 77
fi
# fail-second: 同じコマンドの 2 回目から失敗する（戻しの更新の失敗を作る）。
if [[ -f $TEST_DB/fail-second && $(cat "$TEST_DB/fail-second") == "$command_key" ]]; then
 echo x >>"$TEST_DB/count-${command_key// /-}"
 if [[ $(wc -l <"$TEST_DB/count-${command_key// /-}") -ge 2 ]]; then echo 'intentional CLI failure' >&2; exit 77; fi
fi
# fail-nth: 「<コマンド> <n>」のとき、そのコマンドの n 回目だけ失敗する。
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
# 本物の skill get と同じに、本文と補助ファイルの sha256 を足して返す。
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
 [[ $3 == skill-a && $* == *--with-content* ]]; hashed "$TEST_DB/skill.json"
 # other-after-get: この読み取りを返したあとに、別のセットアップが新しいバージョンの更新を済ませる。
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
 # other-update: 別のセットアップの更新が、この更新の前に済む。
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
if [[ ${TEST_LOCAL:-no} == yes ]]; then
 sync_local_project_skill "$root/common/skills/squad-check" squad-check skill-a
else prepare_workspace; fi
RUN
run() { /bin/bash "$test_dir/run.sh" "$code_root" "$test_dir/package" >"$test_dir/out" 2>"$test_dir/err"; }
# 禁止した出力があるときに、明示的に失敗させる（単独の ! コマンドは set -e で止まらない）。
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
# 取り込み元の更新と、中身が古いままなので戻す更新の 2 回。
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

# --- バージョンのずれ: 古いバージョンに戻さない・ハッシュで比べる・失敗したときの戻し ---
# 同じスタブの応答を、squad-preflight に読ませる。共通スキルは squad-handoff の名前で見せ、記録はキットのファイルのハッシュで作る。
mkdir -p "$test_dir/pf-guard" "$test_dir/pf-tools" "$test_dir/guard"
cp "$code_root"/common/monitor/squad-* "$test_dir/pf-guard/"
cp "$code_root/common/guard/task_env.py" "$test_dir/guard/"
printf '#!/bin/sh\nexit 0\n' >"$test_dir/pf-guard/gh"
chmod +x "$test_dir/pf-guard/"*
for cmd in bash dirname cat jq python3 sed; do ln -s "$(command -v "$cmd")" "$test_dir/pf-tools/$cmd"; done
jq '.[0] | .skills[0] as $sample | .skills = [($sample | .id = "skill-a" | .name = "squad-handoff")]' "$code_root/tests/fixtures/cli/agent-get.json" >"$test_dir/pf-agent.json"
jq '.[0]' "$code_root/tests/fixtures/cli/squad-list.json" >"$test_dir/pf-squad.json"
cat >"$test_dir/pf-tools/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
'squad list') cat "$PF_DIR/pf-squad.json" ;;
'agent get') cat "$PF_DIR/pf-agent.json" ;;
'skill get')
 PATH=$PF_PATH MULTICA_WORKSPACE_ID=ws-a MULTICA_SERVER_URL=https://example.test "$PF_DIR/bin/multica" skill get skill-a --with-content --output json |
  jq '.name="squad-handoff" | del(.content) | .files|=map(del(.content)) | .config.origin.source_url|=sub("/squad-check$";"/squad-handoff")' ;;
*) exit 90 ;;
esac
STUB
chmod +x "$test_dir/pf-tools/multica"
# ホストの記録は、キットのファイルのハッシュで作る（lib/host.sh の host_record_content と同じ形）。
write_pf_record() {
 {
  printf '# multica-squad-kit-managed\n%s\n' "$1"
  printf '%s  squad-handoff/SKILL.md\n' "$(shasum -a 256 <"$TEST_SKILL_DIR/SKILL.md" | awk '{print $1}')"
  find "$TEST_SKILL_DIR" -type f ! -name SKILL.md -print | LC_ALL=C sort | while IFS= read -r file; do
   printf '%s  squad-handoff/%s\n' "$(shasum -a 256 <"$file" | awk '{print $1}')" "${file#"$TEST_SKILL_DIR"/}"
  done
 } >"$test_dir/pf-guard/kit-version"
}
# 実行に配られた写しは、キットのファイルと同じ中身で、作業ディレクトリの .claude/skills に置く。
write_pf_work() {
 rm -rf "$test_dir/pf-work"
 mkdir -p "$test_dir/pf-work/.multica" "$test_dir/pf-work/.claude/skills"
 printf '{"managed_by":"multica-daemon-task","agent_id":"fixture-agent"}\n' >"$test_dir/pf-work/.multica/daemon_task_context.json"
 cp -R "$TEST_SKILL_DIR" "$test_dir/pf-work/.claude/skills/squad-handoff"
}
preflight() {
 write_pf_record "$1"
 write_pf_work
 (cd "$test_dir/pf-work" && PF_DIR=$test_dir PF_PATH=$PATH MULTICA_AGENT_ID=fixture-agent MULTICA_TASK_ID=fixture-run MULTICA_TASK_ENV_FILE= \
  PATH="$test_dir/pf-guard:$test_dir/pf-tools" "$test_dir/pf-guard/squad-preflight" --skill squad-handoff >"$test_dir/pf-out" 2>&1) || { cat "$test_dir/pf-out" >&8; return 1; }
}
results_line() { grep -c "^$1"$'\t'"squad-check"$'\t'"$2"$'\t'"$3"$'\t'"[^"$'\t'"]*\$" "$TEST_DB/results"; }

# 登録された取り込み元が、流しているキットより新しいときは、更新せず、新しいと記録する。
new_case newer; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v2.0.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
cp "$TEST_DB/skill.json" "$TEST_DB/before.json"
run
cmp "$TEST_DB/skill.json" "$TEST_DB/before.json"
[[ ! -e $TEST_DB/writes ]]
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line newer v2.0.0 v1.0.0) == 1 ]]
echo 'PASS workspace: 取り込み元のバージョンがキットより新しいと、更新せずに記録する'

# 取り込み元を読めない（登録がない・原本のタグの URL でない）ときは、今のとおり更新する。
unreadable_count=0
for origin in 'del(.config.origin)' '.config.origin={type:"github",source_url:"https://example.test/other/tree/v9.0.0/common/skills/squad-check"}' '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v9.0.0/common/skills/squad-other"}'; do
 unreadable_count=$((unreadable_count+1)); new_case "unreadable-$unreadable_count"; old_skill; echo admin >"$TEST_DB/role"
 jq "$origin" "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
 run
 jq -e '(.config.origin.source_url|contains("/v1.0.0/")) and .config.keep=="yes"' "$TEST_DB/skill.json" >/dev/null
 [[ $(results_line updated '' v1.0.0) == 1 ]]
done
echo 'PASS workspace: 取り込み元のバージョンを読めないときは更新する'

# 結果の記録: 更新した（前のバージョンつき）・飛ばした・変えなかった。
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

# 末尾の改行 1 つだけ違う本文も、ハッシュが違うので飛ばさずに更新し、そのあと squad-preflight が通る。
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

# 取り直しが失敗して中身が古いままなら、自分の更新の取り込み元を前の値に戻し、止まる。更新したと記録しない。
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

# 取り直しは通ったが中身が合わないときも、同じく戻す。
new_case restore-mismatch; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config' "$TEST_DB/skill.json" >"$TEST_DB/config-before"
: >"$TEST_DB/refresh-short"
deny
[[ $(jq -c '.config' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/config-before")" ]]
grep -q '取得したスキルが原本と一致しません' "$test_dir/err"
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 中身の比べに失敗しても、中身が古いままなら取り込み元を戻して止まる'

# 戻す更新も失敗したら、戻せなかったと「取り込み元を戻していません」を出す。
new_case restore-fail; old_skill; echo admin >"$TEST_DB/role"
echo 'skill refresh' >"$TEST_DB/fail"; echo 'skill update' >"$TEST_DB/fail-second"
deny
grep -q '取り込み元を戻せませんでした' "$test_dir/err"
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 戻す更新が失敗したら、戻せなかったことを出して止まる'

# 取り直しのあとの最初の skill get が失敗しても、中身が古いままなら取り込み元を戻して止まる。
new_case restore-get; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config' "$TEST_DB/skill.json" >"$TEST_DB/config-before"
: >"$TEST_DB/refresh-short"; echo 'skill get 3' >"$TEST_DB/fail-nth"
deny
[[ $(jq -c '.config' "$TEST_DB/skill.json") == "$(cat "$TEST_DB/config-before")" ]]
grep -q '更新後の共通スキルを読めませんでした' "$test_dir/err"
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 取り直しのあとの最初の skill get が失敗しても、中身が古いままなら取り込み元を戻して止まる'

# URL の末尾に改行があるときは、原本のタグの URL とみなさず、新しいタグとして更新を飛ばさない。
new_case url-newline; old_skill; echo admin >"$TEST_DB/role"
jq '.config.origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v2.0.0/common/skills/squad-check\n"}' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
jq -e '.config.origin.source_url|endswith("/v1.0.0/common/skills/squad-check")' "$TEST_DB/skill.json" >/dev/null
[[ $(results_line updated '' v1.0.0) == 1 ]]
refute grep -q '^newer' "$TEST_DB/results"
echo 'PASS workspace: URL の末尾に改行があると新しいタグとみなさず更新する'

# 取り込み元も中身も同じで説明欄だけが違い、更新できない人が流したときは、役が止まらない結果にする。
new_case described; cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
jq '.description="changed description" | .created_by="creator"' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
run
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line described v1.0.0 v1.0.0) == 1 ]]
refute grep -q '^skipped' "$TEST_DB/results"
echo 'PASS workspace: 説明欄だけが違う場合は、skipped でなく described と記録する'

# 2 つの更新を交互に流す。遅れた側が失敗する前に、もう一方が更新を済ませると、遅れた側は戻さない。
new_case overlap; old_skill; echo admin >"$TEST_DB/role"
: >"$TEST_DB/other-update"; echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
preflight v2.0.0
echo 'PASS workspace: 先にもう一方が更新を済ませたら、遅れて失敗した側は戻さず、squad-preflight が 0 で終わる'

# 前と新しいバージョンの中身が同じ。同じ順で流しても、遅れた側は戻さず、先に済んだ側の記録で squad-preflight が通る。
new_case identical-overlap; echo admin >"$TEST_DB/role"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
: >"$TEST_DB/other-update"; echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
preflight v2.0.0
echo 'PASS workspace: 前と新しいバージョンの中身が同じでも、遅れて失敗した側は戻さず、squad-preflight が 0 で終わる'

# 前と新しいバージョンの中身が同じで、1 つだけ流して取り直しに失敗しても、取り込み元は新しいバージョンのまま残る。
new_case identical-single; echo admin >"$TEST_DB/role"
cp "$test_dir/good-skill.json" "$TEST_DB/skill.json"
echo 'skill refresh' >"$TEST_DB/fail"
TEST_KIT_VERSION=v2.0.0 deny
[[ $(grep -c '^skill update$' "$TEST_DB/writes") == 1 ]]
jq -e '.config.origin.source_url|contains("/v2.0.0/")' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を戻していません' "$test_dir/err"
refute grep -q '^updated' "$TEST_DB/results"
echo 'PASS workspace: 前と新しいバージョンの中身が同じなら、取り直しの失敗でも取り込み元を新しいバージョンのまま残す'

# 最初の読み取りのあと、更新の直前の読み直しまでに新しいバージョンの更新が済むと、更新せず、新しいので戻さなかったと記録する。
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

# 最初の読み取りのあとに、別のセットアップが同じ更新を済ませたときも、読み直しで変えなかったと記録し、更新しない。
new_case reread-unchanged; old_skill; echo admin >"$TEST_DB/role"
jq -c '.config | .origin={type:"github",source_url:"https://github.com/drecom/multica-squad-kit/tree/v1.0.0/common/skills/squad-check"}' "$TEST_DB/skill.json" >"$TEST_DB/other-config"
: >"$TEST_DB/other-after-get"
run
[[ ! -e $TEST_DB/writes ]]
[[ $(grep -c "" "$TEST_DB/results") == 1 && $(results_line unchanged '' v1.0.0) == 0 && $(results_line unchanged v1.0.0 v1.0.0) == 1 ]]
echo 'PASS workspace: 最初の読み取りのあとに同じ更新が済むと、読み直しで更新せず、変えなかったと記録する'

# 戻すとき、取り込み元だけを前の値にする。失敗する前に別の人が直した設定の項目は、変えずに残す。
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

# 取り込み元がもとからなかったときは、戻すと取り込み元を外す。設定のほかの項目は変えない。
new_case restore-no-origin; old_skill; echo admin >"$TEST_DB/role"
jq 'del(.config.origin)' "$TEST_DB/skill.json" >"$TEST_DB/new.json"; mv "$TEST_DB/new.json" "$TEST_DB/skill.json"
echo 'skill refresh' >"$TEST_DB/fail"; echo '.config.keep="edited"' >"$TEST_DB/fail-edit"
deny
jq -e '.config.keep=="edited" and (.config|has("origin")|not)' "$TEST_DB/skill.json" >/dev/null
grep -q '取り込み元を前の値に戻しました' "$test_dir/err"
echo 'PASS workspace: 取り込み元がもとからなければ、戻すと取り込み元を外し、ほかの設定の項目は変えない'

# 取り込み元の type か source_url が自分の書いた値と違えば、戻さずに文を足す。
# 書いた編集と、戻さなかったあとに残るはずの値を、1 組ずつ並べる。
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
