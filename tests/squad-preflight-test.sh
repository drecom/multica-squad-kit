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
# PATH を閉じ、ホストの gh や見張りへ抜けないようにする。
for cmd in bash dirname cat jq python3 sed; do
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
skill_url="https://github.com/drecom/multica-squad-kit/tree/$skill_version/common/skills/squad-handoff"
jq --arg url "$skill_url" '.[0] | .config.origin.source_url = $url | .files |= .[:2]' \
	"$root/tests/fixtures/cli/skill-get.json" >"$test_dir/skill.json"
# 実行に配られた写し。記録とサーバーの応答のハッシュは、この写しのファイルから作る。
work_dir="$test_dir/work/workdir"
copy_dir="$work_dir/.claude/skills/squad-handoff"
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
jq --arg id "$skill_id" '.[0] | .skills[0] as $sample | .skills = [
	($sample | .id = "other-skill" | .name = "unrelated"),
	($sample | .id = $id | .name = "squad-handoff")]' \
	"$root/tests/fixtures/cli/agent-get.json" >"$test_dir/agent.json"

write_record() {
	{
		printf '# multica-squad-kit-managed\n%s\n' "$1"
		jq -r '.files[] | "\(.content_hash)  squad-handoff/\(.path)"' "$test_dir/skill.json" | LC_ALL=C sort
		jq -r '"\(.content_hash)  squad-handoff/SKILL.md"' "$test_dir/skill.json"
	} >"$record"
}

reset_responses() {
	local name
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
*) echo "Unexpected mock call: $*" >&2; exit 99 ;;
esac
if [[ -f $work/cli-fail && $(cat "$work/cli-fail") == "$name" ]]; then
	echo 'mock CLI failure' >&2; exit 19
fi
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
	if [[ $cmd == squad-task-id ]]; then
		cp "$root/common/monitor/$cmd" "$guard_bin/$cmd"
	else
		cp "$test_dir/stub" "$guard_bin/$cmd"
	fi
	chmod +x "$guard_bin/$cmd"
done
cp "$root/common/guard/task_env.py" "$test_dir/guard/"

# 本物のセットアップの関数で、採取バージョンを埋めたライブラリを作る。
source "$root/lib/host.sh"
agent_home="$test_dir/installed"
mkdir -p "$agent_home/bin"
host_cli_library
cp "$agent_home/bin/squad-cli-lib" "$guard_bin/squad-cli-lib"

# 作業ディレクトリの中で流す。写しは今のディレクトリから親へたどって探す。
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
	grep -q '動いているタスクがないときに、同じプロジェクトでセットアップを流し直' "$test_dir/err"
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
grep -q 'すべての見張りが使えます' "$test_dir/out"
grep -qxF 'squad-preflight: フックが、この実行を役の実行と見分けられます（読み方: 環境変数）。' "$test_dir/out"
assert_no_run_values 'fixture-run' "$test_dir/out"
jq -se '. == [["squad","list","--output","json"],["agent","get","fixture-agent","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: 正常時はガードと実行の ID を確認し、CLI で 2 種類を読む'

cp "$test_dir/agent.json" "$agent_response"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 9 && ! -s $test_dir/err ]]
jq -se --arg id "$skill_id" '. == [
 ["squad","list","--output","json"], ["agent","get","fixture-agent","--output","json"],
 ["skill","get",$id,"--output","json"],
 ["issue","get","fixture-issue","--output","json"],
 ["issue","comment","list","fixture-issue","--full","--output","json"],
 ["issue","runs","fixture-issue","--output","json"],
 ["issue","wakeup","list","fixture-issue","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: バージョンとハッシュがそろっていればタスクを読み、正常な省略と null を受け入れる'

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
[[ $(wc -l <"$test_dir/out") -eq 5 && ! -s $test_dir/err && -s $test_dir/calls.jsonl ]]
grep -qxF 'squad-preflight: フックが、この実行を役の実行と見分けられます（読み方: 実行の環境のファイル）。' "$test_dir/out"
[[ ! -e $test_dir/token-in-cli-env ]]
assert_no_run_values 'file-run|fake-preflight-env-token' "$test_dir/out" "$test_dir/err" "$test_dir/calls.jsonl"
if [[ -e $test_dir/state ]]; then
	assert_no_run_values 'fake-preflight-env-token' "$test_dir/state"
fi
PREFLIGHT_ENV_FILE=$'\xc2\xa0' run_preflight 0 "$guard_bin:$test_dir/tools"
grep -qxF 'squad-preflight: フックが、この実行を役の実行と見分けられます（読み方: 環境変数）。' "$test_dir/out"

assert_task_env_failure() {
	[[ ! -s $test_dir/out && ! -s $test_dir/calls.jsonl ]]
	[[ $(wc -l <"$test_dir/err") -eq 2 ]]
	grep -qF 'squad-preflight: フックが、この実行を役の実行と見分けられません' "$test_dir/err"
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
squad-preflight: 配布した部品 task_env.py を読み込めないため、フックが、この実行を役の実行と見分けられません（squad-task-id: 実行の ID を確認できません（部品を読み込めない）。）。
直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを流し直して、部品を置き直してください。
EXPECTED
mv "$test_dir/task_env.py" "$test_dir/guard/task_env.py"
echo 'PASS preflight: 配布部品がなければ、部品名とセットアップの流し直しを案内する'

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

# source_task_id は任意の欄なので、エージェントとシステムのコメントになくても止まらない。
jq 'map(del(.source_task_id))' "$test_dir/responses/issue-comments.json" >"$test_dir/changed.json"
jq -e 'map(.author_type) | index("agent") != null and index("system") != null' "$test_dir/changed.json" >/dev/null
mv "$test_dir/changed.json" "$test_dir/responses/issue-comments.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 9 && ! -s $test_dir/err ]]
grep -qxF 'squad-preflight: issue-comments の欄を確認しました。' "$test_dir/out"
reset_responses
echo 'PASS preflight: エージェントとシステムのコメントに source_task_id がなくても、終了 0 になる'

run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 9 && ! -s $test_dir/err ]]
printf '%s (commit: other)\n' "$different_version" >"$test_dir/version"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 9 && ! -s $test_dir/err ]]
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
	grep -qxF "squad-preflight: 見張りと共通スキル squad-handoff のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
	[[ ! -s $test_dir/err ]]
	jq -es --arg id "$skill_id" --arg mode "$mode" '
		.[0:3] == [["squad","list","--output","json"],["agent","get","fixture-agent","--output","json"],["skill","get",$id,"--output","json"]]
		and .[3:] == (if ($mode | endswith("no-task")) then [] else [
			["issue","get","fixture-issue","--output","json"],
			["issue","comment","list","fixture-issue","--full","--output","json"],
			["issue","runs","fixture-issue","--output","json"],
			["issue","wakeup","list","fixture-issue","--output","json"]] end)' "$test_dir/calls.jsonl" >/dev/null
done
echo 'PASS preflight: バージョンとハッシュがそろえば、どの呼び方でも付いたスキルを一度比べてから進む'

for host_version in v1.3.9 v1.4.0; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: このホストの見張りが、共通スキル squad-handoff より古いバージョンです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: このホストで、動いているタスクがないときにセットアップを流し直す。バージョンは ${skill_version} にする。" "$test_dir/err"
done
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF 'より古いバージョンです' "$test_dir/err"
echo 'PASS preflight: 古いホストはパッチの差でも止まり、両方のバージョンとこのホストの流し直しを案内する'

for host_version in v1.4.2 v1.10.0; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: 共通スキル squad-handoff が、このホストの見張りより古いバージョンです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: このホストを流し直しても直りません。共通スキルを更新できる人（ワークスペースのオーナー・管理者、スキルを最初に取り込んだ人）が、${host_version} でセットアップを流す。" "$test_dir/err"
	assert_not_printed '直し方: このホストで'
done
echo 'PASS preflight: ホストが新しいときは、共通スキルを更新できる人に案内する'

# 数が同じで書き方だけ違う別のタグ（v1.04.1 と v1.4.1）は、大小では同じでも、ずれとして止める。
for host_version in v1.04.1 v01.4.1; do
	write_record "$host_version"
	run_skill_failure
	grep -qxF "squad-preflight: 共通スキル squad-handoff のバージョンが、このホストの見張りと別のタグです（ホスト: ${host_version}、共通スキル: ${skill_version}）。" "$test_dir/err"
	grep -qxF "直し方: 共通スキルを更新できる人が、このホストと同じ ${host_version} でセットアップを流す。" "$test_dir/err"
	assert_not_printed 'そろっています'
done
echo 'PASS preflight: 数が同じで書き方だけ違う別のタグは、タグの文字列の違いとして止める'

rm -f "$record"
run_skill_failure
grep -qF '見張りのバージョンを読めません（記録がありません）' "$test_dir/err"
grep -qxF '直し方: このホストで、動いているタスクがないときにセットアップを流し直す。' "$test_dir/err"
for invalid in version hash; do
	case $invalid in
	version) write_record v1.4 ;;
	hash) printf '# multica-squad-kit-managed\n%s\nwrong  squad-handoff/SKILL.md\n' "$skill_version" >"$record" ;;
	esac
	run_skill_failure
	grep -qF '見張りのバージョンを読めません（記録の形が違います）' "$test_dir/err"
	grep -qF 'このホストで、動いているタスクがないときにセットアップを流し直す' "$test_dir/err"
done
echo 'PASS preflight: 記録がないか、バージョンやハッシュの行の形が違うと止まる'

printf 'human record\n# multica-squad-kit-managed\n' >"$record"
run_skill_failure
grep -qF '見張りのバージョンの記録は、セットアップが書いたものではありません' "$test_dir/err"
grep -qF 'kit-version の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
write_record "$skill_version"
mv "$record" "$test_dir/valid-record"
ln -s "$test_dir/valid-record" "$record"
run_skill_failure
grep -qF '見張りのバージョンの記録は、セットアップが書いたものではありません' "$test_dir/err"
grep -qF 'kit-version の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
rm -f "$record"
echo 'PASS preflight: 先頭に管理の印がない記録とシンボリックリンクは退避を案内する'

printf '# multica-squad-kit-managed\nincomplete\nkept  squad-preflight\nkept  非公開の名前\nkept  squad-task-read\n' >"$record"
run_skill_failure
grep -qF 'このホストの見張り squad-preflight、squad-task-read は' "$test_dir/err"
grep -qF 'squad-preflight、squad-task-read の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
assert_not_printed '非公開の名前'
printf '# multica-squad-kit-managed\nincomplete\nkept  非公開の名前\n' >"$record"
run_skill_failure
grep -qF '見張りのバージョンを読めません（記録の形が違います）' "$test_dir/err"
assert_not_printed '非公開の名前'
write_record "$skill_version"
# セットアップが置き換えなかった（印のない）squad-cli-lib が残っていても、読み込まずに、対象の名前と退避の案内を出す。
mv "$guard_bin/squad-cli-lib" "$test_dir/cli-lib.saved"
printf 'human library\nsquad_cli_read() { echo 人間の関数; }\n' >"$guard_bin/squad-cli-lib"
chmod +x "$guard_bin/squad-cli-lib"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-cli-lib\n' >"$record"
run_skill_failure
grep -qF 'このホストの見張り squad-cli-lib は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-cli-lib の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
! grep -qF '人間の関数' "$test_dir/out" "$test_dir/err"
mv "$test_dir/cli-lib.saved" "$guard_bin/squad-cli-lib"
write_record "$skill_version"
# 実行権限のない印のない squad-cli-lib をセットアップは置き換えず、incomplete に残す。この状態でも案内を出す。
mv "$guard_bin/squad-cli-lib" "$test_dir/cli-lib.saved"
printf 'human library\n' >"$guard_bin/squad-cli-lib"
chmod -x "$guard_bin/squad-cli-lib"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-cli-lib\n' >"$record"
run_skill_failure
grep -qF 'このホストの見張り squad-cli-lib は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-cli-lib の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
! grep -qF '使えません' "$test_dir/err"
mv "$test_dir/cli-lib.saved" "$guard_bin/squad-cli-lib"
write_record "$skill_version"
echo 'PASS preflight: 印のない squad-cli-lib が残っていても、対象の名前と退避の案内を出して止まる'

# 実行権限があっても、セットアップが残した squad-task-id を実行しない。
mv "$guard_bin/squad-task-id" "$test_dir/task-id.saved"
printf '#!/bin/sh\necho called >"$0.called"\n' >"$guard_bin/squad-task-id"
chmod +x "$guard_bin/squad-task-id"
printf '# multica-squad-kit-managed\nincomplete\nkept  squad-task-id\n' >"$record"
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF 'このホストの見張り squad-task-id は、セットアップが置いたものではありません' "$test_dir/err"
grep -qF 'squad-task-id の中身を確認し、要らなければ別の名前に移して' "$test_dir/err"
[[ ! -e $guard_bin/squad-task-id.called ]]
mv "$test_dir/task-id.saved" "$guard_bin/squad-task-id"
write_record "$skill_version"
echo 'PASS preflight: セットアップが残した印のない squad-task-id は実行せず、名前と退避の手順を出して止まる'

# 印のない・実行権限のない見張りは、squad-usage-lib を含むどれでも、ファイル名と退避の手順を出して止まる。
for cmd in "${monitors[@]}"; do
	[[ $cmd != squad-cli-lib ]] || continue
	mv "$guard_bin/$cmd" "$test_dir/monitor.saved"
	printf 'human file\n' >"$guard_bin/$cmd"
	chmod -x "$guard_bin/$cmd"
	run_preflight 1 "$guard_bin:$test_dir/tools"
	grep -qF "このホストの見張り $cmd は、セットアップが置いたものではなく、実行権限もありません" "$test_dir/err"
	grep -qF "ガードのディレクトリの $cmd の中身を確認し、要らなければ別の名前に移して" "$test_dir/err"
	mv "$test_dir/monitor.saved" "$guard_bin/$cmd"
done
echo 'PASS preflight: 印のない・実行権限のない見張りは、どれでもファイル名と退避の手順を出して止まる'
echo 'PASS preflight: incomplete は一覧にある見張りだけを出し、有効な名前がなければ記録の形の誤りで止まる'

body_hash=$(jq -r '.content_hash' "$test_dir/skill.json")
file_hash=$(jq -r '.files[0].content_hash' "$test_dir/skill.json")
for expression in \
	'.content_hash = .files[0].content_hash' '.files[0].content_hash = .content_hash' \
	'.files += [.files[0] | .path = "references/extra.md"]' '.files |= .[1:]' \
	'del(.content_hash)' 'del(.files[0].content_hash)' 'del(.files)' 'del(.files[0].path)'; do
	jq "$expression" "$test_dir/skill.json" >"$skill_response"
	run_skill_failure
	grep -qF "共通スキル squad-handoff の中身が、バージョン ${skill_version} のものと合いません" "$test_dir/err"
	grep -qF "更新できる人が ${skill_version} でセットアップを流し直す" "$test_dir/err"
	assert_not_printed 'references/' "$body_hash" "$file_hash"
done
echo 'PASS preflight: 本文や補助ファイルのハッシュ、パスの集まり、欄の欠落を照合する'

# --- 実行に配られた写し ---
cp "$test_dir/skill.json" "$skill_response"
write_record "$skill_version"
codex_home="$test_dir/work/codex-home"
codex_copy="$codex_home/skills/squad-handoff"
restore_copy() {
	rm -rf -- "$work_dir/.claude" "$codex_home" "$test_dir/work/outside"
	write_copy "$copy_dir"
	write_marker fixture-agent
}

# 写しが Claude の置き場にあっても、Codex の置き場にあっても、記録と同じなら通る。作業ディレクトリの下から呼んでもよい。
run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff
grep -qxF "squad-preflight: 見張りと共通スキル squad-handoff のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
[[ ! -s $test_dir/err ]]
rm -rf -- "$work_dir/.claude"
write_copy "$codex_copy"
run_preflight 0 "$guard_bin:$test_dir/tools" --skill squad-handoff
grep -qxF "squad-preflight: 見張りと共通スキル squad-handoff のバージョンがそろっています（${skill_version}）。" "$test_dir/out"
[[ ! -s $test_dir/err ]]
restore_copy
mkdir -p "$work_dir/multica-squad-kit/lib"
(cd "$work_dir/multica-squad-kit/lib" && run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue)
[[ ! -s $test_dir/err ]]
echo 'PASS preflight: 写しが Claude と Codex のどちらの置き場にあっても、記録と同じなら 0 で終わる'

# サーバーの中身と記録が同じで、写しだけが違うとき、写しが合わない案内で止まる。
for change in body file extra missing; do
	restore_copy
	case $change in
	body) printf 'changed\n' >"$copy_dir/SKILL.md" ;;
	file) printf 'changed\n' >"$copy_dir/references/fixture-1.md" ;;
	extra) printf 'extra\n' >"$copy_dir/references/extra.md" ;;
	missing) rm -- "$copy_dir/references/fixture-2.md" ;;
	esac
	run_skill_failure
	[[ $(cat "$test_dir/err") == "squad-preflight: この実行に配られた共通スキル squad-handoff の中身が、このホストの見張りのバージョン ${skill_version} のものと合いません（実行が始まったあとに、共通スキルが更新されたか写しが変わっています）。
直し方: この実行では進まない。呼ぶ人間が、役を動かし直す。" ]]
	assert_not_printed 'そろっています' "$test_dir" "$body_hash" "$file_hash" 'references/' 'extra.md'
	jq -se 'any(.[]; .[0] == "skill")' "$test_dir/calls.jsonl" >/dev/null
done
restore_copy
echo 'PASS preflight: サーバーの中身が記録と同じで、写しのファイルが違う・多い・少ないと、写しが合わない案内で 1 で終わる'

# 作業ディレクトリが見つからない、写しの候補が 1 つでない、写しにシンボリックリンクなどがあるとき、写しを見つけられない。
assert_copy_not_found() {
	run_skill_failure "$@"
	[[ $(cat "$test_dir/err") == "squad-preflight: この実行に配られた共通スキル squad-handoff を見つけられません。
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
echo 'PASS preflight: 作業ディレクトリの印がない・agent_id が違う・候補が 2 つとも・どちらもない・写しにシンボリックリンクがあると、見つけられない案内で 1 で終わる'

assert_origin_failure() {
	[[ $(cat "$test_dir/err") == "squad-preflight: 共通スキル squad-handoff のバージョンを読めません（${1}）。
直し方: 共通スキルを更新できる人が、このホストと同じ ${skill_version} でセットアップを流す。" ]]
	[[ $(cat "$test_dir/out") == 'squad-preflight: ガードの gh と、すべての見張りが使えます。
squad-preflight: フックが、この実行を役の実行と見分けられます（読み方: 環境変数）。
squad-preflight: squad-list の欄を確認しました。
squad-preflight: agent-get の欄を確認しました。' ]]
}

jq '.[1] | .name = "squad-handoff"' "$root/tests/fixtures/cli/skill-get.json" >"$skill_response"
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
grep -qxF '直し方: 動いているタスクがないときに、同じプロジェクトでセットアップを流し直す。' "$test_dir/err"
for expression in '.skills += [.skills[1]]' 'del(.skills[1].id)' '.skills[1].id = ""'; do
	jq "$expression" "$test_dir/agent.json" >"$agent_response"
	run_skill_failure
	grep -qF 'このエージェントに共通スキル squad-handoff が付いていません' "$test_dir/err"
done
echo 'PASS preflight: 共通スキルがなければ比較を飛ばし、明示したスキルの未付与や ID の不備は止める'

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
	grep -q '見張りを置き直してください' "$test_dir/err"
	[[ $(grep -c 'が使えません' "$test_dir/err") == 1 ]]
	mv "$test_dir/monitor.saved" "$guard_bin/$cmd"
done
echo 'PASS preflight: 配布する見張りをそれぞれ欠落させ、確認の一覧の書き忘れを検出する'

cp "$test_dir/stub" "$test_dir/other/squad-pr-watch"
chmod +x "$test_dir/other/squad-pr-watch"
run_preflight 1 "$test_dir/other:$guard_bin:$test_dir/tools"
assert_failure squad-pr-watch "$test_dir/other/squad-pr-watch"
assert_failure gh "$test_dir/other/gh"
[[ $(grep -c 'が使えません' "$test_dir/err") == 2 ]]
echo 'PASS preflight: 別の見張りが先にある場合と、複数の不一致をまとめて報告する'

# 親の起動後に PATH が崩れた場合も、確認用シェルだけが修復して成功してはいけない。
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

# すべて外した結果と配布元を照合し、余分な確認対象も検出する。
for cmd in gh "${monitors[@]}"; do mv "$guard_bin/$cmd" "$test_dir/$cmd.saved"; done
run_preflight 1 "$guard_bin:$test_dir/tools"
for cmd in gh "${monitors[@]}"; do assert_failure "$cmd" 見つからない; done
[[ $(grep -c 'が使えません' "$test_dir/err") == $((${#monitors[@]} + 1)) ]]
echo 'PASS preflight: 確認する一覧が配布する全見張りと一致する'

run_preflight 127 "$test_dir/tools"
echo 'PASS preflight: PATH にガードのディレクトリがなければ、名前での呼び出しが 127 で失敗する'
