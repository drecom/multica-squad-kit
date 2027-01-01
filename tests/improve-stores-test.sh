#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
stores_dir=$(mktemp -d "$root/tmp/improve-stores-test.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$stores_dir/out" "$stores_dir/err" >&8; fi; rm -rf -- "$stores_dir"' EXIT
mkdir -p "$stores_dir/bin"
printf '#!/bin/bash\ncase "$1 $2 ${3-} ${4-}" in\n"squad member list squad-sweep") cat "$TEST_DB/sweep-roster.json"; exit ;;\n"squad get squad-sweep "*) cat "$TEST_DB/sweep-squad.json"; exit ;;\nesac\nexec %q %q "$TEST_DB" "$@"\n' "$(command -v python3)" "$root/tests/setup-runtime-cli.py" >"$stores_dir/bin/multica"
chmod +x "$stores_dir/bin/multica"
cat >"$stores_dir/driver" <<'DRIVER'
set -euo pipefail
root=$TEST_ROOT
die() { printf '%s\n' "$*" >&2; exit 1; }
source "$root/lib/ui.sh"
source "$root/lib/check.sh"
source "$root/lib/project.sh"
source "$root/lib/setup-issues.sh"
server_url=https://example.test; workspace_id=workspace-a
project_id=project-a; host_owner_id=member-a
project_key=demo; member_key=owner; member_ids='["member-a"]'
setup_issue_rows='[]'; improve_store_id=''; improve_lessons_id=''
lesson_squad_id=${TEST_LESSON_SQUAD_ID-}; lesson_squad_name=DEMO-FIRST
prepare_improve_stores
printf '%s %s\n' "$improve_store_id" "$improve_lessons_id"
jq -r '.[] | "\(.action) \(.identifier) \(.title)"' <<<"$setup_issue_rows"
DRIVER
new_case() {
	TEST_DB="$stores_dir/$1"; export TEST_DB
	mkdir -p "$TEST_DB"
	echo '{"issues":[],"squads":[],"roster":[]}' >"$TEST_DB/db.json"
	: >"$TEST_DB/calls.jsonl"
}
edit() { jq "$@" "$TEST_DB/db.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/db.json"; }
seed() {
	edit --arg id "$1" --arg key "$2" --arg title "$3" \
		'.issues+=[{id:$id,identifier:("TEST-"+$id),title:$title,status:"backlog",project_id:"project-a",creator_id:"member-a",creator_type:"member",metadata:{($key):true},labels:[]}]'
}
run() { TEST_ROOT="$root" PATH="$stores_dir/bin:$PATH" /bin/bash "$stores_dir/driver" >"$stores_dir/out" 2>"$stores_dir/err"; }
deny() { if run; then echo 'unexpected success'; exit 1; fi; }
writes() { jq -s '[.[] | select(.[0:2]==["issue","create"] or .[0:3]==["issue","metadata","set"])] | length' "$TEST_DB/calls.jsonl"; }
record_title=改善のループの記録
lessons_title=改善のループの教訓

new_case first
run
[[ $(head -n 1 "$stores_dir/out") == 'issues-1 issues-2' ]]
grep -qx "created TEST-1 $record_title" "$stores_dir/out"
grep -qx "created TEST-2 $lessons_title" "$stores_dir/out"
jq -e --arg record "$record_title" --arg lessons "$lessons_title" '
	[.issues[] | [.title,.project_id,.status,.metadata]]==[
		[$record,"project-a","backlog",{improve_store:true}],
		[$lessons,"project-a","backlog",{improve_lessons:true}]]
' "$TEST_DB/db.json" >/dev/null
python3 -I - "$root/common/monitor/squad-improve" "$TEST_DB/db.json" <<'PY'
import importlib.machinery
import importlib.util
import json
import sys

sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader('squad_improve', sys.argv[1])
module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(module)
with open(sys.argv[2], encoding='utf-8') as source:
    module.check_store(json.load(source)['issues'][0], 'project-a', {'member-a'})
PY
: >"$TEST_DB/calls.jsonl"
run
[[ $(head -n 1 "$stores_dir/out") == 'issues-1 issues-2' ]]
grep -qx "existing TEST-1 $record_title" "$stores_dir/out"
grep -qx "existing TEST-2 $lessons_title" "$stores_dir/out"
[[ $(writes) == 0 && $(jq '.issues|length' "$TEST_DB/db.json") == 2 ]]
echo 'PASS stores: 記録と教訓のタスクを 1 つずつ作り、再実行は同じ ID を使う'

new_case partial
seed 7 improve_store "$record_title"
seed 8 improve_store "$record_title"
edit '.issues[1].project_id="project-b"'
run
[[ $(head -n 1 "$stores_dir/out") == '7 issues-3' && $(writes) == 2 ]]
echo 'PASS stores: ないものだけを作り、ほかのプロジェクトのタスクは使わない'

for key in improve_store improve_lessons; do
	title=$record_title
	[[ $key == improve_store ]] || title=$lessons_title
	new_case "double-$key"
	seed 7 "$key" "$title"
	seed 8 "$key" "$title"
	deny
	grep -qF "「${title}」のタスクが 2 つ以上あります: TEST-7 TEST-8" "$stores_dir/err"
	[[ $(writes) == 0 ]]
done
echo 'PASS stores: どちらかが 2 つ以上あれば、何も作らずに止まる'

for case in 'creator_id="member-x"|作り手' 'creator_type="agent"|作り手' 'title="別のタスク"|タイトル'; do
	new_case "wrong-${case%%=*}-${case##*|}"
	seed 8 improve_lessons "$lessons_title"
	edit ".issues[0].${case%|*}"
	deny
	grep -qF "「${lessons_title}」のタスク TEST-8 の ${case##*|} が合いません" "$stores_dir/err"
	[[ $(writes) == 0 ]]
done
echo 'PASS stores: 作り手かタイトルが合わなければ、何も作らずに止まる'

new_case roster
seed 7 improve_store "$record_title"
seed 8 improve_lessons "$lessons_title"
edit '.issues[].creator_id="member-b"'
deny
edit '.squads=[{id:"squad-a",name:"DEMO-OWNER"}] | .roster=[{member_id:"member-b",member_type:"agent"}]'
deny
edit '.roster[0].member_type="member"'
run
[[ $(head -n 1 "$stores_dir/out") == '7 8' && $(writes) == 0 ]]
echo 'PASS stores: スクワッドの人間のメンバーが作ったタスクは使う'

for creator in first-person first-owner; do
	new_case "sweep-$creator"
	seed 7 improve_store "$record_title"
	seed 8 improve_lessons "$lessons_title"
	edit --arg creator "$creator" '.issues[].creator_id=$creator'
	echo '[{"member_id":"first-person","member_type":"member"},{"member_id":"first-agent","member_type":"agent"}]' >"$TEST_DB/sweep-roster.json"
	echo '{"id":"squad-sweep","creator_id":"first-owner"}' >"$TEST_DB/sweep-squad.json"
	deny
	grep -qF 'の 作り手 が合いません' "$stores_dir/err"
	TEST_LESSON_SQUAD_ID=squad-sweep run
	[[ $(head -n 1 "$stores_dir/out") == '7 8' && $(writes) == 0 ]]
	edit '.issues[].creator_id="first-agent"'
	TEST_LESSON_SQUAD_ID=squad-sweep deny
	grep -qF 'の 作り手 が合いません' "$stores_dir/err"
done
echo 'PASS stores: 掃除を持つスクワッドが自分と違うホストは、そのスクワッドの人間のメンバーと作り手が作ったタスクも使う'

(
	source "$root/tests/project-test-lib.sh"
	mv "$test_dir/bin/multica" "$test_dir/bin/multica-project"
	cat >"$test_dir/bin/multica" <<'STUB'
#!/bin/bash
[[ $1 == issue ]] || exec "$(dirname "$0")/multica-project" "$@"
jq -nc --args '$ARGS.positional' -- "$@" >>"$TEST_DB/calls"
exec python3 "$TEST_ISSUE_STUB" "$TEST_DB" "$@"
STUB
	chmod +x "$test_dir/bin/multica"
	export TEST_ISSUE_STUB="$root/tests/setup-runtime-cli.py"
	awk '{print} $0=="source \"$root/lib/project.sh\"" {print "source \"$root/lib/setup-issues.sh\""}' "$test_dir/driver" >"$test_dir/driver-stores"
	mv "$test_dir/driver-stores" "$test_dir/driver"

	reset_db
	echo '{"issues":[]}' >"$TEST_DB/db.json"
	run
	! jq -es 'any(.[]; .[0]=="issue")' "$TEST_DB/calls" >/dev/null

	reset_db
	echo '{"issues":[]}' >"$TEST_DB/db.json"
	improve_loop=remote run
	jq -es '
		[to_entries[] | select(.value[0:2]==["issue","create"]) | .key] as $stores |
		([to_entries[] | select(.value[0:2]==["agent","create"]) | .key] | min) as $agent |
		($stores|length)==2 and ($stores|max)<$agent
	' "$TEST_DB/calls" >/dev/null

	reset_db
	jq -n --arg title "$record_title" '{issues:[range(2) | {id:"\(.)",identifier:"TEST-\(.)",title:$title,status:"backlog",project_id:"project-a",metadata:{improve_store:true}}]}' >"$TEST_DB/db.json"
	improve_loop=local
	export improve_loop
	deny
	grep -qF 'タスクが 2 つ以上あります' "$test_dir/err"
	! jq -es 'any(.[]; .[0:2]==["agent","create"] or .[0:2]==["squad","create"] or .[0:2]==["autopilot","create"])' "$TEST_DB/calls" >/dev/null
)
echo 'PASS stores: 使わない答えでは触らず、使う答えではロールの登録より前に用意して止まる'
