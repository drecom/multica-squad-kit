#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/preflight.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/guard bin" "$test_dir/guard" "$test_dir/tools" "$test_dir/other"
guard_bin="$test_dir/guard bin"
cp "$root/common/monitor/squad-preflight" "$guard_bin/squad-preflight"
chmod +x "$guard_bin/squad-preflight"
for cmd in bash dirname cat jq python3 sed mkdir rmdir rm find mktemp; do
	ln -s "$(command -v "$cmd")" "$test_dir/tools/$cmd"
done
cat >"$test_dir/stub" <<'STUB'
#!/bin/bash
echo called >>"$PREFLIGHT_TEST_CALLED"
exit 99
STUB
export PREFLIGHT_TEST_CALLED="$test_dir/called"
export PREFLIGHT_TEST_DIR=$test_dir PREFLIGHT_TEST_ROOT=$root MULTICA_AGENT_ID=fixture-agent
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"
mkdir -p "$test_dir/responses"
record="$guard_bin/kit-version"
skill_response="$test_dir/responses/skill-get.json"
agent_response="$test_dir/responses/agent-get.json"
skill_id=fixture-skill-id-000012
skill_version=v1.4.1
handoff_name=squad-handoff-v1-4-1
skill_url="https://github.com/drecom/multica-squad-kit/tree/$skill_version/common/skills/squad-handoff"
jq --arg url "$skill_url" --arg name "$handoff_name" '.[0] | .name = $name | .config.origin.source_url = $url | .files |= .[:2]' \
	"$root/tests/fixtures/cli/skill-get.json" >"$test_dir/skill.json"
work_dir="$test_dir/work/workdir"
copy_dir="$work_dir/.claude/skills/$handoff_name"
sha256_of() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
write_copy() {
	rm -rf -- "$1"
	mkdir -p "$1/references"
	printf 'body\n' >"$1/SKILL.md"
	printf 'human\n' >"$1/references/fixture-1.md"
	printf 'diff\n' >"$1/references/fixture-2.md"
}
write_marker() {
	mkdir -p "$work_dir/.multica"
	printf '{"managed_by":"multica-daemon-task","agent_id":"%s","issue_id":"fixture-issue"}\n' "$1" >"$work_dir/.multica/daemon_task_context.json"
}
write_copy "$copy_dir"
write_marker fixture-agent
jq --arg body "$(sha256_of "$copy_dir/SKILL.md")" --arg a "$(sha256_of "$copy_dir/references/fixture-1.md")" \
	--arg b "$(sha256_of "$copy_dir/references/fixture-2.md")" \
	'.content_hash = $body | .files[0].content_hash = $a | .files[1].content_hash = $b' \
	"$test_dir/skill.json" >"$test_dir/skill-copy.json"
mv "$test_dir/skill-copy.json" "$test_dir/skill.json"
jq --arg id "$skill_id" --arg name "$handoff_name" '.[0] | .skills[0] as $sample | .skills = [
	($sample | .id = "other-skill" | .name = "unrelated"),
	($sample | .id = $id | .name = $name)]' \
	"$root/tests/fixtures/cli/agent-get.json" >"$test_dir/agent.json"

versioned_name() {
	local name="squad-handoff-v${1#v}"
	printf '%s\n' "${name//./-}"
}

write_record() {
	local name attached
	name=$(versioned_name "$1")
	attached=$name
	[[ $name =~ ^squad-handoff-v[0-9]+-[0-9]+-[0-9]+$ ]] || attached=$handoff_name
	{
		printf '# multica-squad-kit-managed\n%s\nskill  %s\n' "$1" "$name"
		jq -r --arg name "$name" '.files[] | "\(.content_hash)  \($name)/\(.path)"' "$test_dir/skill.json" | LC_ALL=C sort
		jq -r --arg name "$name" '"\(.content_hash)  \($name)/SKILL.md"' "$test_dir/skill.json"
	} >"$record"
	jq --arg name "$attached" --arg id "$skill_id" '.skills |= map(if .id == $id then .name = $name else . end)' "$agent_response" >"$agent_response.next"
	mv "$agent_response.next" "$agent_response"
	jq --arg name "$attached" '.name = $name' "$skill_response" >"$skill_response.next"
	mv "$skill_response.next" "$skill_response"
}

reset_responses() {
	local name
	jq -n --arg name "$handoff_name" '[{name: "squad-handoff-v1-3-0"}, {name: $name}, {name: "squadkit-verify"}]' >"$test_dir/responses/skill-list.json"
	jq --arg id "$(jq -r .runtime_id "$test_dir/agent.json")" '.[0] | .[0].id = $id' "$root/tests/fixtures/cli/runtime-list.json" >"$test_dir/responses/runtime-list.json"
	jq '.[0] | .issues = [] | .total = 0 | .has_more = false' "$root/tests/fixtures/cli/issue-list.json" >"$test_dir/responses/issue-list.json"
	jq '.[0]' "$root/tests/fixtures/cli/issue-create.json" >"$test_dir/responses/issue-create.json"
	for name in squad-list issue-get issue-comments issue-runs issue-wakeups; do
		jq '.[0]' "$root/tests/fixtures/cli/$name.json" >"$test_dir/responses/$name.json"
	done
	cp "$test_dir/agent.json" "$agent_response"
	cp "$test_dir/skill.json" "$skill_response"
	write_record "$skill_version"
	rm -f "$test_dir/allow-missing-fields" "$test_dir/cli-fail"
}
reset_responses
head -n 1 "$root/tests/fixtures/cli/VERSION" >"$test_dir/version"
read -r version_command version_number _ <"$test_dir/version"
verified_version="$version_command $version_number"
different_version='multica 0.8.0'
if [[ $different_version == "$verified_version" ]]; then different_version='multica 0.9.0'; fi
cat >"$test_dir/tools/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
work=$PREFLIGHT_TEST_DIR
if [[ -n ${MULTICA_TASK_ENV_FILE-} ]] && python3 -c 'import os, sys; sys.exit(not any("fake-preflight-env-token" in value for value in os.environ.values()))'; then
	printf 'token\n' >>"$work/token-in-cli-env"
fi
stub_args=("$@")
stub() { recorded=1; python3 "$PREFLIGHT_TEST_ROOT/tests/cli-stub.py" multica "$work" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
if [[ "$*" == version ]]; then
	stub record
	cat "$work/version"
	if [[ -f $work/version-fail ]]; then exit 19; fi
	exit 0
fi
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
case "${1-} ${2-} ${3-}" in
'squad list --output') name=squad-list ;;
'agent get fixture-agent') name=agent-get ;;
'skill get fixture-skill-id-000012') name=skill-get ;;
'issue get fixture-issue') name=issue-get ;;
'issue comment list') name=issue-comments ;;
'issue runs fixture-issue') name=issue-runs ;;
'issue wakeup list') name=issue-wakeups ;;
'skill list --output') name=skill-list ;;
'runtime list --output') name=runtime-list ;;
'issue list --metadata') name=issue-list ;;
'issue create --title') name=issue-create ;;
'issue metadata set') name=issue-metadata-set ;;
*) echo "Unexpected mock call: $*" >&2; exit 99 ;;
esac
if [[ -f $work/cli-fail && $(cat "$work/cli-fail") == "$name" ]]; then
	echo 'mock CLI failure' >&2; exit 19
fi
case $name in
skill-list) stub record; cat "$work/responses/$name.json"; exit 0 ;;
issue-metadata-set) stub record; echo '{}'; exit 0 ;;
esac
stub emit "$name" "$work/responses/$name.json"
STUB
chmod +x "$test_dir/tools/multica"
monitors=()
for file in "$root/common/monitor/"squad-*; do
	cmd=${file##*/}
	[[ $cmd != squad-preflight ]] || continue
	monitors+=("$cmd")
done
for cmd in gh "${monitors[@]}"; do
	if [[ $cmd == squad-task-id || $cmd == squad-ctype-lib ]]; then
		cp "$root/common/monitor/$cmd" "$guard_bin/$cmd"
	else
		cp "$test_dir/stub" "$guard_bin/$cmd"
	fi
	chmod +x "$guard_bin/$cmd"
done
cp "$root/common/guard/task_env.py" "$test_dir/guard/"

source "$root/lib/host.sh"
agent_home="$test_dir/installed"
mkdir -p "$agent_home/bin"
host_cli_library
cp "$agent_home/bin/squad-cli-lib" "$guard_bin/squad-cli-lib"

cd "$work_dir"

run_preflight() {
	local expected=$1 test_path=$2 status=0
	shift 2
	: >"$test_dir/calls.jsonl"
	env -u MULTICA_TOKEN BASH_ENV= PATH="$test_path" MULTICA_TASK_ID="${PREFLIGHT_RUN_ID-fixture-run}" \
		MULTICA_TASK_ENV_FILE="${PREFLIGHT_ENV_FILE-}" SQUAD_KIT_STATE_DIR="$test_dir/state" \
		/bin/bash -c 'squad-preflight "$@"' -- "$@" \
		>"$test_dir/out" 2>"$test_dir/err" || status=$?
	if [[ $status != "$expected" ]]; then
		cat "$test_dir/out" "$test_dir/err" >&2
		echo "FAIL preflight: status=$status (expected $expected)" >&2
		exit 1
	fi
	[[ ! -e $PREFLIGHT_TEST_CALLED ]]
}
assert_failure() {
	local cmd=$1 actual=$2
	[[ ! -s $test_dir/out ]]
	[[ ! -s $test_dir/calls.jsonl ]]
	grep -Fq "squad-preflight: $cmd が使えません。実際の解決先: ${actual}（期待: $guard_bin/${cmd}）" "$test_dir/err"
	grep -q '動いているタスクがないときに、同じプロジェクトでセットアップを再実行' "$test_dir/err"
}
assert_no_run_values() {
	if grep -rEq "$@"; then
		echo 'FAIL preflight: 実行の ID か仮のトークンが出た' >&2
		exit 1
	fi
}

jq 'del(.skills)' "$test_dir/agent.json" >"$agent_response"
run_preflight 0 "$guard_bin:$test_dir/tools"
[[ $(wc -l <"$test_dir/out") -eq 4 && ! -s $test_dir/err ]]
grep -q 'すべての監視スクリプトが使えます' "$test_dir/out"
grep -qxF 'squad-preflight: フックが、この実行をロールの実行と見分けられます（読み方: 環境変数）。' "$test_dir/out"
assert_no_run_values 'fixture-run' "$test_dir/out"
jq -se '. == [["squad","list","--output","json"],["agent","get","fixture-agent","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: 正常時はガードと実行の ID を確認し、CLI で 2 種類を読む'

cp "$test_dir/agent.json" "$agent_response"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 10 && ! -s $test_dir/err ]]
jq -se --arg id "$skill_id" '. == [
 ["squad","list","--output","json"], ["agent","get","fixture-agent","--output","json"],
 ["skill","get",$id,"--output","json"],
 ["issue","get","fixture-issue","--output","json"],
 ["issue","comment","list","fixture-issue","--full","--output","json"],
 ["issue","runs","fixture-issue","--output","json"],
 ["issue","wakeup","list","fixture-issue","--output","json"],
 ["skill","list","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: バージョンとハッシュがそろっていればタスクを読み、正常な省略と null を受け入れる'

notice_dir="$test_dir/update-notice"
notice_setup() {
	reset_responses
	rm -rf -- "$notice_dir"
	jq '.project_id = "fixture-project"' "$test_dir/responses/issue-get.json" >"$test_dir/responses/issue-get.next"
	mv "$test_dir/responses/issue-get.next" "$test_dir/responses/issue-get.json"
	jq -n --arg name "$handoff_name" '[{name: "squad-handoff-v1-5-0"}, {name: "squad-handoff-v1-10-0"}, {name: "squad-handoff-v1-9-3"}, {name: $name}]' >"$test_dir/responses/skill-list.json"
	notice_key="$(jq -r ".[0][0].daemon_id" "$root/tests/fixtures/cli/runtime-list.json")@v1.10.0"
}
notice_calls() { jq -c --arg cmd "$1" 'select(.[0:2] == ($cmd | split(" ")))' "$test_dir/calls.jsonl"; }
assert_notice_warning() {
	[[ $(wc -l <"$test_dir/err") -eq 1 ]]
	grep -qF 'squad-preflight: 新しいバージョンの知らせを作れませんでした（' "$test_dir/err"
}

notice_setup
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
grep -qxF 'squad-preflight: 新しいバージョン v1.10.0 の知らせのタスクを作りました。' "$test_dir/out"
[[ ! -s $test_dir/err ]]
jq -se --arg key "$notice_key" --arg owner "$(jq -r .owner_id "$test_dir/agent.json")" '
 (map(select(.[0:2] == ["issue","create"])) | length == 1) and
 (map(select(.[0:2] == ["issue","create"])) | .[0] | . as $a | ($a | index("--project") | $a[. + 1]) == "fixture-project"
   and ($a | index("--assignee-id") | $a[. + 1]) == $owner and ($a[1:] | index("--status")) == null) and
 (map(select(.[0:3] == ["issue","metadata","set"])) | length == 1 and
   (.[0] | . as $a | ($a | index("--key") | $a[. + 1]) == "squad_update_notice" and ($a | index("--value") | $a[. + 1]) == $key) ) and
 (map(select(.[0:2] == ["issue","list"])) | length == 1 and (.[0] | index("squad_update_notice=" + $key) != null)) and
 (map(select(.[0] == "runtime")) | length == 1) and
 (map(select(.[0:2] == ["issue","update"] or .[0:2] == ["issue","assign"] or .[0:2] == ["issue","status"] or .[0:3] == ["issue","comment","add"])) | length == 0)
' "$test_dir/calls.jsonl" >/dev/null
[[ -f $notice_dir/$notice_key && ! -e $notice_dir/lock ]]
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'issue create') && -z $(notice_calls 'issue list') && ! -s $test_dir/err ]]
echo 'PASS preflight: 新しいバージョンがあれば、同じプロジェクトで持ち主に知らせのタスクを 1 件作り、マークを書く。2 回目は作らない'

notice_setup
jq -n --arg name "$handoff_name" '[{name: "squad-handoff-v1-3-0"}, {name: $name}]' >"$test_dir/responses/skill-list.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'runtime list') && -z $(notice_calls 'issue create') && ! -e $notice_dir && ! -s $test_dir/err ]]
jq -n '[{name: "squad-handoff-v1-3-9"}, {name: "squad-handoff-v0-99-0"}, {name: "squad-handoff"}]' >"$test_dir/responses/skill-list.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'runtime list') && -z $(notice_calls 'issue create') && ! -e $notice_dir && ! -s $test_dir/err ]]
echo 'PASS preflight: この PC が最新かそれ以上なら、ランタイムの一覧も読まず、知らせを作らない'

notice_setup
mkdir -p "$notice_dir"
: >"$notice_dir/$notice_key"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'issue create') && -z $(notice_calls 'issue list') && ! -e $notice_dir/lock && ! -s $test_dir/err ]]
echo 'PASS preflight: マークがあれば、何も作らない'

notice_setup
mkdir -p "$notice_dir/lock"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'issue create') && -z $(notice_calls 'issue list') && -d $notice_dir/lock && ! -e $notice_dir/$notice_key && ! -s $test_dir/err ]]
touch -t 200001010000 "$notice_dir/lock"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -n $(notice_calls 'issue create') && -f $notice_dir/$notice_key && ! -e $notice_dir/lock && ! -s $test_dir/err ]]
echo 'PASS preflight: lock が新しければ何も作らず、10 分より古ければ消して取り直す'

notice_setup
jq '.[0]' "$root/tests/fixtures/cli/issue-list.json" >"$test_dir/responses/issue-list.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ -z $(notice_calls 'issue create') && -z $(notice_calls 'issue metadata') && -f $notice_dir/$notice_key && ! -e $notice_dir/lock && ! -s $test_dir/err ]]
echo 'PASS preflight: 同じ鍵のタスクが既にあれば、マークだけ書いて作らない'

for failing in skill-list runtime-list issue-list issue-create invalid-skill-list; do
	notice_setup
	if [[ $failing == invalid-skill-list ]]; then
		printf 'not json\n' >"$test_dir/responses/skill-list.json"
	else
		echo "$failing" >"$test_dir/cli-fail"
	fi
	run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
	grep -qF 'issue-wakeups の欄を確認しました' "$test_dir/out"
	grep -c '知らせを作れませんでした' "$test_dir/err" | grep -qx 1
	[[ -z $(notice_calls 'issue metadata') && ! -e $notice_dir/lock && ! -e $notice_dir/$notice_key ]]
done
echo 'PASS preflight: 知らせの読み取りか作成に失敗しても、警告を 1 行出して終了 0 になり、lock を残さずマークも書かない'

notice_setup
echo issue-metadata-set >"$test_dir/cli-fail"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
grep -c '知らせを作れませんでした' "$test_dir/err" | grep -qx 1
[[ -n $(notice_calls 'issue create') && -f $notice_dir/$notice_key && ! -e $notice_dir/lock ]]
reset_responses
echo 'PASS preflight: 鍵を書けなかったときも、警告を出して終了 0 になり、マークは残る'

cat >"$test_dir/child-env.sh" <<'STUB'
echo repaired >"$PREFLIGHT_TEST_DIR/repaired"
export PATH="$PREFLIGHT_TEST_DIR/other:$PATH"
STUB
status=0
BASH_ENV="$test_dir/child-env.sh" PATH="$guard_bin:$test_dir/tools" MULTICA_TASK_ID=fixture-run MULTICA_TASK_ENV_FILE= \
	/bin/sh "$guard_bin/squad-preflight" fixture-issue \
	>"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ $status == 0 && ! -e $test_dir/repaired && ! -s $test_dir/err ]]
echo 'PASS preflight: 欄を読む子のBashも、BASH_ENVを読み直してPATHを変えない'

(umask 077
	printf '%s\n' '{"active":true,"env":{"MULTICA_TASK_ID":"file-run","MULTICA_TOKEN":"fake-preflight-env-token"}}' >"$test_dir/task-env.json"
	printf '%s\n' '{"active":false,"env":{"MULTICA_TOKEN":"fake-preflight-env-token"}}' >"$test_dir/inactive-task-env.json"
	printf '%s\n' 'not json' >"$test_dir/invalid-task-env.json"
	printf '%s\n' '{"active":1}' >"$test_dir/wrong-shape.json")
PREFLIGHT_RUN_ID= PREFLIGHT_ENV_FILE="$test_dir/task-env.json" run_preflight 0 "$guard_bin:$test_dir/tools"
[[ $(wc -l <"$test_dir/out") -eq 6 && ! -s $test_dir/err && -s $test_dir/calls.jsonl ]]
grep -qxF 'squad-preflight: フックが、この実行をロールの実行と見分けられます（読み方: 実行の環境のファイル）。' "$test_dir/out"
[[ ! -e $test_dir/token-in-cli-env ]]
assert_no_run_values 'file-run|fake-preflight-env-token' "$test_dir/out" "$test_dir/err" "$test_dir/calls.jsonl"
if [[ -e $test_dir/state ]]; then
	assert_no_run_values 'fake-preflight-env-token' "$test_dir/state"
fi
PREFLIGHT_ENV_FILE=$'\xc2\xa0' run_preflight 0 "$guard_bin:$test_dir/tools"
grep -qxF 'squad-preflight: フックが、この実行をロールの実行と見分けられます（読み方: 環境変数）。' "$test_dir/out"

assert_task_env_failure() {
	[[ ! -s $test_dir/out && ! -s $test_dir/calls.jsonl ]]
	[[ $(wc -l <"$test_dir/err") -eq 2 ]]
	grep -qF 'squad-preflight: フックが、この実行をロールの実行と見分けられません' "$test_dir/err"
	grep -qF "$1" "$test_dir/err"
	grep -qxF '直し方: Multica のデーモンが、実行の ID を MULTICA_TASK_ID か MULTICA_TASK_ENV_FILE で渡しているかを確認してください。デーモンから起動した実行でないときは、この確認は通りません。' "$test_dir/err"
	assert_no_run_values 'fake-preflight-env-token' "$test_dir/err"
	if [[ -e $test_dir/state ]]; then
		assert_no_run_values 'fake-preflight-env-token' "$test_dir/state"
	fi
}
PREFLIGHT_RUN_ID= run_preflight 1 "$guard_bin:$test_dir/tools"
assert_task_env_failure '人の実行'
PREFLIGHT_ENV_FILE="$test_dir/missing-task-env.json" run_preflight 1 "$guard_bin:$test_dir/tools"
assert_task_env_failure 'ファイルがない'
PREFLIGHT_ENV_FILE="$test_dir/invalid-task-env.json" run_preflight 1 "$guard_bin:$test_dir/tools"
assert_task_env_failure 'JSON でない'
PREFLIGHT_ENV_FILE="$test_dir/wrong-shape.json" run_preflight 1 "$guard_bin:$test_dir/tools"
assert_task_env_failure '形が違う'
PREFLIGHT_ENV_FILE="$test_dir/inactive-task-env.json" run_preflight 1 "$guard_bin:$test_dir/tools"
assert_task_env_failure '実行の外'
echo 'PASS preflight: ファイルの ID を読めば読み方を出し、読めなければ CLI の前に理由と直し方を出す'

mv "$test_dir/guard/task_env.py" "$test_dir/task_env.py"
run_preflight 1 "$guard_bin:$test_dir/tools"
[[ ! -s $test_dir/out && ! -s $test_dir/calls.jsonl ]]
diff -u - "$test_dir/err" <<'EXPECTED'
squad-preflight: 配布したモジュール task_env.py を読み込めないため、フックが、この実行をロールの実行と見分けられません（squad-task-id: 実行の ID を確認できません（モジュールを読み込めない）。）。
直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを再実行して、モジュールを置き直してください。
EXPECTED
mv "$test_dir/task_env.py" "$test_dir/guard/task_env.py"
echo 'PASS preflight: 配布モジュールがなければ、モジュール名とセットアップの再実行を案内する'

for name in squad-list issue-comments issue-runs issue-wakeups; do echo '[]' >"$test_dir/responses/$name.json"; done
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(grep -c '確認できない（空）' "$test_dir/out") == 4 ]]
reset_responses
echo 'PASS preflight: 空の一覧は確認できないことを知らせ、失敗にしない'

printf '%s (commit: other, built: 2026-11-10T00:00:00Z)\n' "$verified_version" >"$test_dir/version"
for pair in squad-list:id agent-get:name issue-get:metadata issue-runs:trigger_comment_id issue-wakeups:condition.type; do
	reset_responses
	name=${pair%%:*}; field=${pair#*:}
	case $name in
	 squad-list) expression='map(del(.id))' ;;
	 agent-get) expression='del(.name)' ;;
	 issue-get) expression='del(.metadata)' ;;
	 issue-runs) expression='map(if .kind=="comment" then del(.trigger_comment_id) else . end)' ;;
	 issue-wakeups) expression='map(if .condition!=null then del(.condition.type) else . end)' ;;
	esac
	jq "$expression" "$test_dir/responses/$name.json" >"$test_dir/changed.json"
	mv "$test_dir/changed.json" "$test_dir/responses/$name.json"
	: >"$test_dir/allow-missing-fields"
	run_preflight 1 "$guard_bin:$test_dir/tools" fixture-issue
	grep -qF "$name の $field" "$test_dir/err"
	[[ $(tail -n 1 "$test_dir/err") == "squad-preflight: $name を読めません。CLI のバージョンは見本と同じです（${verified_version}）。" ]]
done
reset_responses
echo 'PASS preflight: 5種類の欄の欠落で、コミットとビルドの時刻が違っても見本と同じバージョンだと知らせて終了1'

jq 'map(del(.source_task_id))' "$test_dir/responses/issue-comments.json" >"$test_dir/changed.json"
jq -e 'map(.author_type) | index("agent") != null and index("system") != null' "$test_dir/changed.json" >/dev/null
mv "$test_dir/changed.json" "$test_dir/responses/issue-comments.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 10 && ! -s $test_dir/err ]]
grep -qxF 'squad-preflight: issue-comments の欄を確認しました。' "$test_dir/out"
reset_responses
echo 'PASS preflight: エージェントとシステムのコメントに source_task_id がなくても、終了 0 になる'

run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 10 && ! -s $test_dir/err ]]
printf '%s (commit: other)\n' "$different_version" >"$test_dir/version"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 10 && ! -s $test_dir/err ]]
echo 'PASS preflight: 読み取りが通れば、バージョンもコミットも違いを知らせない'

echo squad-list >"$test_dir/cli-fail"
run_preflight 1 "$guard_bin:$test_dir/tools"
[[ $(cat "$test_dir/err") == "mock CLI failure
squad-preflight: squad-list を読めません。CLI: ${different_version}、見本: ${verified_version}。
直し方: CLI のバージョンが見本と違います。この出力を原本を変える人に知らせる。見本を採り直すかを判断してもらう。" ]]
echo 'PASS preflight: CLI の失敗のあとに、異なるバージョンと原本を変える人への案内を出して終了1'

unreadable="mock CLI failure
squad-preflight: squad-list を読めません。CLI のバージョンを読めません（見本: ${verified_version}）。"
printf '%s\n' 'multica unknown' "$different_version" >"$test_dir/version"
run_preflight 1 "$guard_bin:$test_dir/tools"
[[ $(cat "$test_dir/err") == "$unreadable" ]]
printf '%s\n' "$different_version" >"$test_dir/version"
: >"$test_dir/version-fail"
run_preflight 1 "$guard_bin:$test_dir/tools"
[[ $(cat "$test_dir/err") == "$unreadable" ]]
rm -f "$test_dir/version-fail"
reset_responses
echo 'PASS preflight: CLI のバージョンを読めないときは、見本だけを知らせて終了1'

unset MULTICA_AGENT_ID
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF MULTICA_AGENT_ID "$test_dir/err"
[[ ! -s "$test_dir/calls.jsonl" ]]
export MULTICA_AGENT_ID=fixture-agent
run_preflight 2 "$guard_bin:$test_dir/tools" first second
grep -qxF '使い方: squad-preflight [--skill <スキル>] [<タスク>]' "$test_dir/err"
[[ ! -s "$test_dir/calls.jsonl" ]]
echo 'PASS preflight: エージェントID不足と余分な引数を明示して失敗する'

for invalid in '--skill' 'unknown' '' 'squad-handoff'; do
	case $invalid in
	--skill) run_preflight 2 "$guard_bin:$test_dir/tools" --skill ;;
	squad-handoff) run_preflight 2 "$guard_bin:$test_dir/tools" --skill "$invalid" fixture-issue extra ;;
	*) run_preflight 2 "$guard_bin:$test_dir/tools" --skill "$invalid" ;;
	esac
	[[ $(cat "$test_dir/err") == '使い方: squad-preflight [--skill <スキル>] [<タスク>]' ]]
	[[ ! -s $test_dir/calls.jsonl ]]
done
echo 'PASS preflight: スキルの指定が不正か引数が多い場合は、新しい使い方を出して終了2'

run_skill_failure() {
	run_preflight 1 "$guard_bin:$test_dir/tools" "$@" fixture-issue
	jq -es 'all(.[]; .[0] != "issue")' "$test_dir/calls.jsonl" >/dev/null
}

assert_not_printed() {
	local value
	for value in "$@"; do
		if grep -qF -- "$value" "$test_dir/out" "$test_dir/err"; then
			echo 'FAIL preflight: 診断に出さない値が含まれています' >&2
			return 1
		fi
	done
}

for mode in task explicit-task no-task explicit-no-task; do
	case $mode in
	task) run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue ;;
	explicit-task) run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff fixture-issue ;;
	no-task) run_preflight 0 "$guard_bin:$test_dir/tools" ;;
	explicit-no-task) run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff ;;
	esac
	grep -qxF "squad-preflight: 監視スクリプトと共通スキル ${handoff_name} のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
	grep -qxF "squad-preflight: 手順を読む場所（照合した共通スキル ${handoff_name}）: $(cd "$copy_dir" && pwd -P)" "$test_dir/out"
	[[ ! -s $test_dir/err ]]
	jq -es --arg id "$skill_id" --arg mode "$mode" '
		.[0:3] == [["squad","list","--output","json"],["agent","get","fixture-agent","--output","json"],["skill","get",$id,"--output","json"]]
		and .[3:] == (if ($mode | endswith("no-task")) then [] else [
			["issue","get","fixture-issue","--output","json"],
			["issue","comment","list","fixture-issue","--full","--output","json"],
			["issue","runs","fixture-issue","--output","json"],
			["issue","wakeup","list","fixture-issue","--output","json"],
			["skill","list","--output","json"]] end)' "$test_dir/calls.jsonl" >/dev/null
done
echo 'PASS preflight: バージョンとハッシュがそろえば、どの呼び方でも付いたスキルを一度比べてから進む'

for host_version in v1.3.9 v1.4.0; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: このホストの監視スクリプトが、共通スキル $(versioned_name "$host_version") より古いバージョンです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: このホストで、動いているタスクがないときにセットアップを再実行する。バージョンは ${skill_version} にする。" "$test_dir/err"
done
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF 'より古いバージョンです' "$test_dir/err"
echo 'PASS preflight: 古いホストはパッチの差でも止まり、両方のバージョンとこのホストの再実行を案内する'

for host_version in v1.4.2 v1.10.0; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: 共通スキル $(versioned_name "$host_version") が、このホストの監視スクリプトより古いバージョンです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: このホストを再実行しても直りません。共通スキルを更新できる人（ワークスペースのオーナー・管理者、スキルを最初に取り込んだ人）が、${host_version} でセットアップを実行する。" "$test_dir/err"
	assert_not_printed '直し方: このホストで'
done
echo 'PASS preflight: ホストが新しいときは、共通スキルを更新できる人に案内する'

for host_version in v1.04.1 v01.4.1; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: 共通スキル $(versioned_name "$host_version") のバージョンが、このホストの監視スクリプトと別のタグです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: 共通スキルを更新できる人が、このホストと同じ ${host_version} でセットアップを実行する。" "$test_dir/err"
	assert_not_printed 'そろっています'
done
echo 'PASS preflight: 数が同じで書き方だけ違う別のタグは、タグの文字列の違いとして止める'

rm -f "$record"
run_skill_failure
grep -qF '監視スクリプトのバージョンを読めません（記録がありません）' "$test_dir/err"
grep -qxF '直し方: このホストで、動いているタスクがないときにセットアップを再実行する。' "$test_dir/err"
for invalid in version hash; do
	case $invalid in
	version) write_record v1.4 ;;
	hash) printf '# multica-squad-kit-managed\n%s\nskill  %s\nwrong  %s/SKILL.md\n' "$skill_version" "$handoff_name" "$handoff_name" >"$record" ;;
	esac
	run_skill_failure
	grep -qF '監視スクリプトのバージョンを読めません（記録の形が違います）' "$test_dir/err"
	grep -qF 'このホストで、動いているタスクがないときにセットアップを再実行する' "$test_dir/err"
done
echo 'PASS preflight: 記録がないか、バージョンやハッシュの行の形が違うと止まる'

printf 'human record\n# multica-squad-kit-managed\n' >"$record"
run_skill_failure
grep -qF '監視スクリプトのバージョンの記録は、セットアップが書いたものではありません' "$test_dir/err"
grep -qF 'kit-version の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
write_record "$skill_version"
mv "$record" "$test_dir/valid-record"
ln -s "$test_dir/valid-record" "$record"
run_skill_failure
grep -qF '監視スクリプトのバージョンの記録は、セットアップが書いたものではありません' "$test_dir/err"
grep -qF 'kit-version の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
rm -f "$record"
echo 'PASS preflight: 先頭に管理のマークがない記録とシンボリックリンクは退避を案内する'

printf '# multica-squad-kit-managed\nincomplete\nkept  squad-preflight\nkept  非公開の名前\nkept  squad-task-read\n' >"$record"
run_skill_failure
grep -qF 'このホストの監視スクリプト squad-preflight、squad-task-read は' "$test_dir/err"
grep -qF 'squad-preflight、squad-task-read の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
assert_not_printed '非公開の名前'
printf '# multica-squad-kit-managed\nincomplete\nkept  非公開の名前\n' >"$record"
run_skill_failure
grep -qF '監視スクリプトのバージョンを読めません（記録の形が違います）' "$test_dir/err"
assert_not_printed '非公開の名前'
write_record "$skill_version"
mv "$guard_bin/squad-cli-lib" "$test_dir/cli-lib.saved"
printf 'human library\nsquad_cli_read() { echo 人間の関数; }\n' >"$guard_bin/squad-cli-lib"
chmod +x "$guard_bin/squad-cli-lib"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-cli-lib\n' >"$record"
run_skill_failure
grep -qF 'このホストの監視スクリプト squad-cli-lib は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-cli-lib の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
! grep -qF '人間の関数' "$test_dir/out" "$test_dir/err"
mv "$test_dir/cli-lib.saved" "$guard_bin/squad-cli-lib"
write_record "$skill_version"
mv "$guard_bin/squad-cli-lib" "$test_dir/cli-lib.saved"
printf 'human library\n' >"$guard_bin/squad-cli-lib"
chmod -x "$guard_bin/squad-cli-lib"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-cli-lib\n' >"$record"
run_skill_failure
grep -qF 'このホストの監視スクリプト squad-cli-lib は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-cli-lib の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
! grep -qF '使えません' "$test_dir/err"
mv "$test_dir/cli-lib.saved" "$guard_bin/squad-cli-lib"
write_record "$skill_version"
echo 'PASS preflight: マークのない squad-cli-lib が残っていても、対象の名前と退避の案内を出して止まる'

mv "$guard_bin/squad-task-id" "$test_dir/task-id.saved"
printf '#!/bin/sh\necho called >"$0.called"\n' >"$guard_bin/squad-task-id"
chmod +x "$guard_bin/squad-task-id"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-task-id\n' >"$record"
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF 'このホストの監視スクリプト squad-task-id は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-task-id の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
[[ ! -e $guard_bin/squad-task-id.called ]]
mv "$test_dir/task-id.saved" "$guard_bin/squad-task-id"
write_record "$skill_version"
echo 'PASS preflight: セットアップが残したマークのない squad-task-id は実行せず、名前と退避の手順を出して止まる'

for cmd in "${monitors[@]}"; do
	[[ $cmd != squad-cli-lib ]] || continue
	mv "$guard_bin/$cmd" "$test_dir/monitor.saved"
	printf 'human file\n' >"$guard_bin/$cmd"
	chmod -x "$guard_bin/$cmd"
	run_preflight 1 "$guard_bin:$test_dir/tools"
	grep -qF "このホストの監視スクリプト $cmd は、セットアップが置いたものではなく、実行権限もありません" "$test_dir/err"
	grep -qF "ガードのディレクトリの $cmd の中身を確認し、要らなければ別の名前に移して" "$test_dir/err"
	mv "$test_dir/monitor.saved" "$guard_bin/$cmd"
done
echo 'PASS preflight: マークのない・実行権限のない監視スクリプトは、どれでもファイル名と退避の手順を出して止まる'
echo 'PASS preflight: incomplete は一覧にある監視だけを出し、有効な名前がなければ記録の形の誤りで止まる'

body_hash=$(jq -r '.content_hash' "$test_dir/skill.json")
file_hash=$(jq -r '.files[0].content_hash' "$test_dir/skill.json")
for expression in \
	'.content_hash = .files[0].content_hash' '.files[0].content_hash = .content_hash' \
	'.files += [.files[0] | .path = "references/extra.md"]' '.files |= .[1:]' \
	'del(.content_hash)' 'del(.files[0].content_hash)' 'del(.files)' 'del(.files[0].path)'; do
	jq "$expression" "$test_dir/skill.json" >"$skill_response"
	run_skill_failure
	grep -qF "共通スキル ${handoff_name} の中身が、バージョン ${skill_version} のものと合いません" "$test_dir/err"
	grep -qF "更新できる人が ${skill_version} でセットアップを再実行する" "$test_dir/err"
	assert_not_printed 'references/' "$body_hash" "$file_hash"
done
echo 'PASS preflight: 本文や補助ファイルのハッシュ、パスの集まり、欄の欠落を照合する'

cp "$test_dir/skill.json" "$skill_response"
write_record "$skill_version"
codex_home="$test_dir/work/codex-home"
codex_copy="$codex_home/skills/$handoff_name"
restore_copy() {
	rm -rf -- "$work_dir/.claude" "$codex_home" "$test_dir/work/outside"
	write_copy "$copy_dir"
	write_marker fixture-agent
}

run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff
grep -qxF "squad-preflight: 監視スクリプトと共通スキル ${handoff_name} のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
grep -qxF "squad-preflight: 手順を読む場所（照合した共通スキル ${handoff_name}）: $(cd "$copy_dir" && pwd -P)" "$test_dir/out"
[[ ! -s $test_dir/err ]]
rm -rf -- "$work_dir/.claude"
write_copy "$codex_copy"
run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff
grep -qxF "squad-preflight: 監視スクリプトと共通スキル ${handoff_name} のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
grep -qxF "squad-preflight: 手順を読む場所（照合した共通スキル ${handoff_name}）: $(cd "$codex_copy" && pwd -P)" "$test_dir/out"
[[ ! -s $test_dir/err ]]
restore_copy
mkdir -p "$work_dir/multica-squad-kit/lib"
(cd "$work_dir/multica-squad-kit/lib" && run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue)
[[ ! -s $test_dir/err ]]
echo 'PASS preflight: 写しが Claude と Codex のどちらの置き場にあっても、記録と同じなら 0 で終わる'

for change in body file extra missing; do
	restore_copy
	case $change in
	body) printf 'changed\n' >"$copy_dir/SKILL.md" ;;
	file) printf 'changed\n' >"$copy_dir/references/fixture-1.md" ;;
	extra) printf 'extra\n' >"$copy_dir/references/extra.md" ;;
	missing) rm -- "$copy_dir/references/fixture-2.md" ;;
	esac
	run_skill_failure
	[[ $(cat "$test_dir/err") == "squad-preflight: この実行に配られた共通スキル ${handoff_name} の中身が、このホストの監視スクリプトのバージョン ${skill_version} のものと合いません（実行が始まったあとに、共通スキルが更新されたか写しが変わっています）。
直し方: この実行では進まない。呼ぶ人間が、ロールを動かし直す。" ]]
	assert_not_printed 'そろっています' "$test_dir" "$body_hash" "$file_hash" 'references/' 'extra.md'
	jq -se 'any(.[]; .[0] == "skill")' "$test_dir/calls.jsonl" >/dev/null
done
restore_copy
echo 'PASS preflight: サーバーの中身が記録と同じで、写しのファイルが違う・多い・少ないと、写しが合わない案内で 1 で終わる'

assert_copy_not_found() {
	run_skill_failure "$@"
	[[ $(cat "$test_dir/err") == "squad-preflight: この実行に配られた共通スキル ${handoff_name} を見つけられません。
直し方: 実行の作業ディレクトリの中で呼んだかを確認する。中で呼んでも出るときは、この出力を原本を変える人に知らせる。" ]]
	assert_not_printed 'そろっています' "$test_dir" "$body_hash" "$file_hash" 'references/'
}
for scene in no-marker other-agent broken-marker both-candidates none-candidate link-replaces-file link-extra fifo-extra link-copy outside; do
	restore_copy
	case $scene in
	no-marker) rm -- "$work_dir/.multica/daemon_task_context.json" ;;
	other-agent) write_marker other-agent ;;
	broken-marker) printf 'not json\n' >"$work_dir/.multica/daemon_task_context.json" ;;
	both-candidates) write_copy "$codex_copy" ;;
	none-candidate) rm -rf -- "$work_dir/.claude" ;;
	link-replaces-file)
		cp "$copy_dir/references/fixture-1.md" "$test_dir/other/fixture-1.md"
		rm -- "$copy_dir/references/fixture-1.md"
		ln -s "$test_dir/other/fixture-1.md" "$copy_dir/references/fixture-1.md" ;;
	link-extra) ln -s "$test_dir/other" "$copy_dir/references/linked" ;;
	fifo-extra) mkfifo "$copy_dir/references/pipe" ;;
	link-copy)
		mv "$copy_dir" "$test_dir/work/real-copy"
		ln -s "$test_dir/work/real-copy" "$copy_dir" ;;
	outside) ;;
	esac
	if [[ $scene == outside ]]; then
		(cd "$test_dir/other" && assert_copy_not_found)
	else
		assert_copy_not_found
	fi
	rm -rf -- "$test_dir/work/real-copy"
done
restore_copy
run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff
echo 'PASS preflight: 作業ディレクトリのマークがない・agent_id が違う・候補が 2 つとも・どちらもない・写しにシンボリックリンクがあると、見つけられない案内で 1 で終わる'

assert_origin_failure() {
	[[ $(cat "$test_dir/err") == "squad-preflight: 共通スキル ${handoff_name} のバージョンを読めません（${1}）。
直し方: 共通スキルを更新できる人が、このホストと同じ ${skill_version} でセットアップを実行する。" ]]
	[[ $(cat "$test_dir/out") == 'squad-preflight: ガードの gh と、すべての監視スクリプトが使えます。
squad-preflight: フックが、この実行をロールの実行と見分けられます（読み方: 環境変数）。
squad-preflight: squad-list の欄を確認しました。
squad-preflight: agent-get の欄を確認しました。' ]]
}

jq --arg name "$handoff_name" '.[1] | .name = $name' "$root/tests/fixtures/cli/skill-get.json" >"$skill_response"
run_skill_failure
assert_origin_failure '取り込み元がありません'
for expression in '.name = "unrelated"' '.config.origin.type = "other"' \
	'.config.origin.source_url += "?token=private-token"' \
	'.config.origin.source_url |= sub("https://"; "https://user:private-token@")' \
	'.config.origin.source_url |= sub("v1.4.1"; "main")'; do
	jq "$expression" "$test_dir/skill.json" >"$skill_response"
	run_skill_failure
	assert_origin_failure '取り込み元が原本のタグの形ではありません'
done
echo 'PASS preflight: 名前・取り込み元を確認し、URL や認証情報は表示しない'

jq '.id = "private-agent-value" | del(.name)' "$test_dir/agent.json" >"$agent_response"
: >"$test_dir/allow-missing-fields"
run_skill_failure
grep -qF 'agent-get の name' "$test_dir/err"
assert_not_printed 'private-agent-value'
cp "$test_dir/agent.json" "$agent_response"
jq '.id = "private-skill-value" | del(.name)' "$test_dir/skill.json" >"$skill_response"
run_skill_failure
grep -qF 'skill-get を読めません。CLI:' "$test_dir/err"
assert_not_printed 'private-skill-value'
cp "$test_dir/skill.json" "$skill_response"
for name in agent-get skill-get; do
	echo "$name" >"$test_dir/cli-fail"
	run_skill_failure
	[[ $(cat "$test_dir/err") == "CLI の読み取りに失敗しました: $name
squad-preflight: $name を読めません。CLI: ${different_version}、見本: ${verified_version}。
直し方: CLI のバージョンが見本と違います。この出力を原本を変える人に知らせる。見本を採り直すかを判断してもらう。" ]]
done
rm -f "$test_dir/cli-fail" "$test_dir/allow-missing-fields"
echo 'PASS preflight: CLI の読み取りが失敗したときはバージョンを示し、応答の値を表示しない'

rm -f "$record"
jq 'del(.skills[1])' "$test_dir/agent.json" >"$agent_response"
for issue in '' fixture-issue; do
	if [[ -n $issue ]]; then run_preflight 0 "$guard_bin:$test_dir/tools" "$issue"
	else run_preflight 0 "$guard_bin:$test_dir/tools"; fi
	[[ ! -s $test_dir/err ]]
	jq -es 'all(.[]; .[0] != "skill")' "$test_dir/calls.jsonl" >/dev/null
done
run_skill_failure --skill squad-handoff
grep -qF 'このエージェントに共通スキル squad-handoff が付いていません' "$test_dir/err"
grep -qxF '直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを再実行する。' "$test_dir/err"
write_record "$skill_version"
for expression in 'del(.skills[1].id)' '.skills[1].id = ""'; do
	jq "$expression" "$test_dir/agent.json" >"$agent_response"
	run_skill_failure
	grep -qF "このエージェントに付いている共通スキル ${handoff_name} の ID を読めません" "$test_dir/err"
done
echo 'PASS preflight: 共通スキルがなければ比較を飛ばし、明示したスキルの未付与や ID の不備は止める'

write_record "$skill_version"
old_name=squad-handoff-v1-4-0
for expression in \
	'.skills[1].name = "squad-handoff"' \
	".skills[1].name = \"$old_name\"" \
	".skills += [.skills[1] | .id = \"second-skill\" | .name = \"$old_name\"]" \
	'.skills += [.skills[1] | .id = "second-skill" | .name = "squad-handoff"]' \
	'.skills += [.skills[1] | .id = "second-skill"]'; do
	jq "$expression" "$test_dir/agent.json" >"$agent_response"
	run_skill_failure
	case $expression in
	'.skills += '*)
		grep -qF 'このエージェントに共通スキルの複数のバージョンが付いています' "$test_dir/err"
		grep -qxF "直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを再実行する。付くのは ${handoff_name} だけになる。" "$test_dir/err" ;;
	*)
		grep -qF "このホストの監視スクリプトのバージョンのもの（${handoff_name}）と違います" "$test_dir/err"
		grep -qxF '直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを再実行する。' "$test_dir/err" ;;
	esac
	assert_not_printed 'そろっています'
done
cp "$test_dir/agent.json" "$agent_response"
echo 'PASS preflight: 別のバージョンや古い名前が付いているか、複数のバージョンが付いていると止まる'

jq --arg url "https://github.com/drecom/multica-squad-kit/tree/v1.4.0/common/skills/squad-handoff" '.config.origin.source_url = $url' "$test_dir/skill.json" >"$skill_response"
run_skill_failure
grep -qxF "squad-preflight: 共通スキル ${handoff_name} が、このホストの監視スクリプトより古いバージョンです（ホスト: ${skill_version}、共通スキル: v1.4.0）。" "$test_dir/err"
jq --arg url "https://github.com/drecom/multica-squad-kit/tree/v1.4.2/common/skills/squad-handoff" '.config.origin.source_url = $url' "$test_dir/skill.json" >"$skill_response"
run_skill_failure
grep -qxF "squad-preflight: このホストの監視スクリプトが、共通スキル ${handoff_name} より古いバージョンです（ホスト: ${skill_version}、共通スキル: v1.4.2）。" "$test_dir/err"
cp "$test_dir/skill.json" "$skill_response"
echo 'PASS preflight: 名前のバージョンと取り込み元のバージョンが違うと止まる'

cp "$test_dir/stub" "$test_dir/other/gh"
chmod +x "$test_dir/other/gh"
run_preflight 1 "$test_dir/other:$guard_bin:$test_dir/tools"
assert_failure gh "$test_dir/other/gh"
grep -q 'CLAUDE_ENV_FILE（Claude）か custom_args（Codex）' "$test_dir/err"
echo 'PASS preflight: 別の gh が先にあると、解決先とランタイムの直し方を出す'

mv "$guard_bin/gh" "$test_dir/gh.saved"
run_preflight 1 "$guard_bin:$test_dir/tools"
assert_failure gh 見つからない
mv "$test_dir/gh.saved" "$guard_bin/gh"
echo 'PASS preflight: gh の欠落を報告する'

for cmd in "${monitors[@]}"; do
	mv "$guard_bin/$cmd" "$test_dir/monitor.saved"
	run_preflight 1 "$guard_bin:$test_dir/tools"
	assert_failure "$cmd" 見つからない
	grep -q '監視スクリプトを置き直してください' "$test_dir/err"
	[[ $(grep -c 'が使えません' "$test_dir/err") == 1 ]]
	mv "$test_dir/monitor.saved" "$guard_bin/$cmd"
done
echo 'PASS preflight: 配布する監視スクリプトをそれぞれ欠落させ、確認の一覧の書き忘れを検出する'

cp "$test_dir/stub" "$test_dir/other/squad-pr-watch"
chmod +x "$test_dir/other/squad-pr-watch"
run_preflight 1 "$test_dir/other:$guard_bin:$test_dir/tools"
assert_failure squad-pr-watch "$test_dir/other/squad-pr-watch"
assert_failure gh "$test_dir/other/gh"
[[ $(grep -c 'が使えません' "$test_dir/err") == 2 ]]
echo 'PASS preflight: 別の監視スクリプトが先にある場合と、複数の不一致をまとめて報告する'

sed -e "s|{{AGENT_BIN_DIR}}|$guard_bin|g" -e "s|{{ALLOWED_REPOS_FILE}}|$test_dir/allowed|g" \
	"$root/common/shell/env.sh" >"$test_dir/env.sh"
for shell in /bin/bash /bin/zsh; do
	BASH_ENV="$test_dir/env.sh" MULTICA_TASK_ID=fixture-run MULTICA_TASK_ENV_FILE= "$shell" -c '
		export PATH="$1"
		command -v gh >"$2/before"
		preflight_status=0
		squad-preflight >"$2/out" 2>"$2/err" || preflight_status=$?
		command -v gh >"$2/after"
		test "$preflight_status" = 1
	' preflight-test "$test_dir/other:$guard_bin:$test_dir/tools" "$test_dir"
	grep -qxF "$test_dir/other/gh" "$test_dir/before"
	cmp "$test_dir/before" "$test_dir/after"
	assert_failure gh "$test_dir/other/gh"
	assert_failure squad-pr-watch "$test_dir/other/squad-pr-watch"
	[[ $(grep -c 'が使えません' "$test_dir/err") == 2 ]]
	[[ ! -e $PREFLIGHT_TEST_CALLED ]]
done
echo 'PASS preflight: BASH_ENV が有効でも、bash と zsh の親が渡した PATH の不一致を検出する'

for cmd in gh "${monitors[@]}"; do mv "$guard_bin/$cmd" "$test_dir/$cmd.saved"; done
run_preflight 1 "$guard_bin:$test_dir/tools"
for cmd in gh "${monitors[@]}"; do assert_failure "$cmd" 見つからない; done
[[ $(grep -c 'が使えません' "$test_dir/err") == $((${#monitors[@]} + 1)) ]]
echo 'PASS preflight: 確認する一覧が配布する全監視スクリプトと一致する'

run_preflight 127 "$test_dir/tools"
echo 'PASS preflight: PATH にガードのディレクトリがなければ、名前での呼び出しが 127 で失敗する'
