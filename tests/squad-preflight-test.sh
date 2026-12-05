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
for cmd in bash dirname cat jq python3; do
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
reset_responses() {
	local name
	for name in squad-list agent-get issue-get issue-comments issue-runs issue-wakeups; do
		jq '.[0]' "$root/tests/fixtures/cli/$name.json" >"$test_dir/responses/$name.json"
	done
	rm -f "$test_dir/allow-missing-fields" "$test_dir/cli-fail"
}
reset_responses
head -n 1 "$root/tests/fixtures/cli/VERSION" >"$test_dir/version"
cat >"$test_dir/tools/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
work=$PREFLIGHT_TEST_DIR
if [[ -n ${MULTICA_TASK_ENV_FILE-} ]] && python3 -c 'import os, sys; sys.exit(not any("fake-preflight-env-token" in value for value in os.environ.values()))'; then
	printf 'token\n' >>"$work/token-in-cli-env"
fi
stub_args=("$@")
stub() { recorded=1; python3 "$PREFLIGHT_TEST_ROOT/tests/cli-stub.py" multica "$work" multica calls.jsonl "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
if [[ "$*" == version ]]; then stub record; cat "$work/version"; exit 0; fi
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
case "${1-} ${2-} ${3-}" in
'squad list --output') name=squad-list ;;
'agent get fixture-agent') name=agent-get ;;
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

run_preflight 0 "$guard_bin:$test_dir/tools"
[[ $(wc -l <"$test_dir/out") -eq 4 && ! -s $test_dir/err ]]
grep -q 'すべての見張りが使えます' "$test_dir/out"
grep -qxF 'squad-preflight: フックが、この実行を役の実行と見分けられます（読み方: 環境変数）。' "$test_dir/out"
assert_no_run_values 'fixture-run' "$test_dir/out"
jq -se 'map(select(.[0]!="version")) == [["squad","list","--output","json"],["agent","get","fixture-agent","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: 正常時はガードと実行の ID を確認し、CLI で 2 種類を読む'

run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 8 && ! -s $test_dir/err ]]
jq -se 'map(select(.[0]!="version")) == [
 ["squad","list","--output","json"], ["agent","get","fixture-agent","--output","json"],
 ["issue","get","fixture-issue","--output","json"],
 ["issue","comment","list","fixture-issue","--full","--output","json"],
 ["issue","runs","fixture-issue","--output","json"],
 ["issue","wakeup","list","fixture-issue","--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS preflight: タスクありでは6種類を読み、正常な省略と null を受け入れる'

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
[[ $(wc -l <"$test_dir/out") -eq 4 && ! -s $test_dir/err && -s $test_dir/calls.jsonl ]]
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
	grep -qF "$(head -n 1 "$test_dir/version")" "$test_dir/err"
done
reset_responses
echo 'PASS preflight: 5種類の必須・条件付きの欠落で、欄名・CLIのバージョンを出して終了1'

# source_task_id は任意の欄なので、エージェントとシステムのコメントになくても止まらない。
jq 'map(del(.source_task_id))' "$test_dir/responses/issue-comments.json" >"$test_dir/changed.json"
jq -e 'map(.author_type) | index("agent") != null and index("system") != null' "$test_dir/changed.json" >/dev/null
mv "$test_dir/changed.json" "$test_dir/responses/issue-comments.json"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
[[ $(wc -l <"$test_dir/out") -eq 8 && ! -s $test_dir/err ]]
grep -qxF 'squad-preflight: issue-comments の欄を確認しました。' "$test_dir/out"
reset_responses
echo 'PASS preflight: エージェントとシステムのコメントに source_task_id がなくても、終了 0 になる'

echo 'multica fixture-upgrade' >"$test_dir/version"
run_preflight 0 "$guard_bin:$test_dir/tools" fixture-issue
grep -qF 'CLI のバージョンが見本と違います' "$test_dir/out"
grep -qF "$(head -n 1 "$root/tests/fixtures/cli/VERSION")" "$test_dir/out"
head -n 1 "$root/tests/fixtures/cli/VERSION" >"$test_dir/version"
echo 'PASS preflight: 採取時と違うバージョンは知らせるだけで、欄が正しければ成功する'

echo squad-list >"$test_dir/cli-fail"
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF 'mock CLI failure' "$test_dir/err"
reset_responses
echo 'PASS preflight: CLI自体の失敗では、検証成功に進めない'

unset MULTICA_AGENT_ID
run_preflight 1 "$guard_bin:$test_dir/tools"
grep -qF MULTICA_AGENT_ID "$test_dir/err"
[[ ! -s "$test_dir/calls.jsonl" ]]
export MULTICA_AGENT_ID=fixture-agent
run_preflight 2 "$guard_bin:$test_dir/tools" first second
grep -qF '使い方: squad-preflight [<タスク>]' "$test_dir/err"
[[ ! -s "$test_dir/calls.jsonl" ]]
echo 'PASS preflight: エージェントID不足と余分な引数を明示して失敗する'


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
