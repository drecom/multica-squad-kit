# 使用量・ログイン・タスクの読み取りを CLI のスタブに置き換える共通の準備。
unset USAGE_CHECK_RUNTIMES
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"

mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/usage-check-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export USAGE_FIXTURE_ROOT=$root
script=$root/common/monitor/squad-usage-check
source "$(dirname "$script")/squad-usage-lib"
awk '/^[a-z_]+\(\) \{/ {inside=1} inside {print} /^}$/ {inside=0}' "$script" >"$test_dir/functions.sh"
source "$test_dir/functions.sh"
source "$root/common/monitor/squad-cli-lib"
squad_cli_contracts >"$test_dir/contracts.json"

USAGE_CHECK_ASSIGNEE='テスト担当者 名前'
USAGE_CHECK_PROJECT=test-project
USAGE_CHECK_MEMBER=member-a
STATE_FILE=$test_dir/state.json
LABEL_NAME=運用
task_failed=false
USAGE_WARN_PERCENT=80
# ローカルのスタブだけで使う、形の合うタスク ID。
fixture_id=0
for name in ISSUE LOGIN USAGE LEGACY DISABLED OTHER; do
	fixture_id=$((fixture_id + 1))
	printf -v "TEST_${name}_ID" '%08x-%04x-%04x-%04x-%012x' 0 0 0 0 "$fixture_id"
	export "TEST_${name}_ID"
done

# 読み取りだけを偽物にし、行のキー・状態・表示を現行の出力に固定する。
mkdir -p "$test_dir/bin"
export USAGE_TEST_DIR=$test_dir
# app-server のスタブの応答待ちを短くする。時間切れを確認する長い sleep はそのまま使う。
cat >"$test_dir/bin/sleep" <<'MOCK'
#!/bin/bash
if [[ $# == 1 && $1 == 1 ]]; then
	exec /bin/sleep 0.1
fi
exec /bin/sleep "$@"
MOCK
chmod +x "$test_dir/bin/sleep"
# Linux の引数の上限を超える jq の呼び出しを拒む包み。拒んだ呼び出しは、終わるときに記録を確認する。
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
export PATH="$test_dir/bin:$PATH"
export TZ=UTC
cat >"$test_dir/bin/claude" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
# ログインの読み取りは、バージョンと auth status --json の応答を、ファイルで差し替える。
# 出力は、メールアドレスと組織を足した偽の見本にする（実機の出力は採取しない）。
if [[ "$*" == --version ]]; then
	printf 'claude-version\n' >>"$USAGE_TEST_DIR/login-calls"
	cat "$USAGE_TEST_DIR/claude-version"
	exit "$(cat "$USAGE_TEST_DIR/claude-version.status" 2>/dev/null || echo 0)"
fi
if [[ "$*" == 'auth status --json' ]]; then
	printf 'claude-auth\n' >>"$USAGE_TEST_DIR/login-calls"
	[[ ! -f $USAGE_TEST_DIR/claude-auth-hang ]] || exec sleep 600
	cat "$USAGE_TEST_DIR/claude-auth.json"
	echo 'ログインの警告 fake.person@example.invalid' >&2
	exit "$(cat "$USAGE_TEST_DIR/claude-auth.status")"
fi
[[ "$*" == '-p /usage --output-format json' ]]
python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "$USAGE_TEST_DIR" claude - emit claude-usage "$USAGE_TEST_DIR/claude.json" -- "$@"
printf 'claude\n' >>"$USAGE_TEST_DIR/runtime-calls"
cat "$USAGE_TEST_DIR/claude.err" >&2
exit "$(cat "$USAGE_TEST_DIR/claude.status")"
MOCK
cat >"$test_dir/bin/codex" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == --version ]]; then
	jq -r '.versions.codex' "$USAGE_FIXTURE_ROOT/tests/fixtures/cli/USAGE-CAPTURE.json"
	exit 0
fi
if [[ "$*" == 'login status' ]]; then
	printf 'codex-login\n' >>"$USAGE_TEST_DIR/login-calls"
	cat "$USAGE_TEST_DIR/codex-login.err" >&2
	[[ ! -f $USAGE_TEST_DIR/codex-login-hang ]] || exec sleep 600
	exit "$(cat "$USAGE_TEST_DIR/codex-login.status")"
fi
[[ "$*" == app-server ]]
stub_args=("$@")
stub() { recorded=1; python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "$USAGE_TEST_DIR" codex - "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
printf 'codex\n' >>"$USAGE_TEST_DIR/runtime-calls"
for _ in 1 2 3; do
	IFS= read -r request
	printf '%s\n' "$request" >>"$USAGE_TEST_DIR/requests.jsonl"
done
if [[ -f "$USAGE_TEST_DIR/codex-defect.json" ]]; then
	jq -cn --slurpfile result "$USAGE_TEST_DIR/codex-defect.json" '{id:2,result:$result[0]}'
else
	stub emit codex-rate-limits "$USAGE_TEST_DIR/codex.jsonl"
fi
cat >/dev/null
MOCK
chmod +x "$test_dir/bin/claude" "$test_dir/bin/codex"
: >"$test_dir/claude.err"
echo 0 >"$test_dir/claude.status"
echo '2.1.322 (Claude Code)' >"$test_dir/claude-version"
echo 0 >"$test_dir/claude-auth.status"
# 既定は、期限のない ok。ログインのテストが、欄を差し替える。
claude_auth() { # 終了コード JSON
	echo "$1" >"$test_dir/claude-auth.status"
	printf '%s\n' "$2" >"$test_dir/claude-auth.json"
}
claude_auth 0 '{"loggedIn":true,"authMethod":"claude.ai","email":"fake.person@example.invalid","orgName":"Fake Org Inc"}'
codex_login() { # 終了コード stderr
	echo "$1" >"$test_dir/codex-login.status"
	printf '%s\n' "$2" >"$test_dir/codex-login.err"
}
codex_login 0 'Logged in using ChatGPT'
create_default=$(python3 "$root/tests/multica-fixture.py" "$test_dir" base issue-create | jq '.id = env.TEST_ISSUE_ID')
label_default=$(python3 "$root/tests/multica-fixture.py" "$test_dir" base label-list | jq '[.id = "operations-label" | .name = "運用"]')
get_default=$(python3 "$root/tests/multica-fixture.py" "$test_dir" base issue-get)
export create_default label_default get_default
# 見張りがタスクを更新する前に読むサーバーのタスク。既定は、この見張りが同じプロジェクトに、指定の題で作ったもの。
# get-title に題を、get-override.json に差し替える欄を置く。
export MULTICA_AGENT_ID=test-agent
record_mock_task() {
	[[ -f $test_dir/check-pairs ]] || return 0
	jq -c --argjson call "$(wc -l <"$test_dir/calls.jsonl")" --arg kind "$1" --arg title "${2-}" '
		{call: $call, kind: $kind, task: (if $kind == "create" then . + {title: $title} else . end)}' \
		>>"$test_dir/responses.jsonl"
}
export -f record_mock_task
multica() {
	if [[ "$*" == version ]]; then echo 'multica fixture-version'; return; fi
	python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" none "$test_dir" multica calls.jsonl record -- "$@"
	case "$1 $2" in
	'issue create')
		if [[ -f $test_dir/fail-create-prefix && $4 == "$(cat "$test_dir/fail-create-prefix")"* ]]; then
			echo 'mock create failure' >&2
			return 1
		fi
		local file response title=$4
		while (($#)); do
			if [[ $1 == --description-file ]]; then file=$2; break; fi
			shift
		done
		cat "$file" >"$test_dir/description.md"
		if [[ -f $test_dir/create-response.json ]]; then
			response=$(cat "$test_dir/create-response.json")
		else
			response=$create_default
		fi
		record_mock_task create "$title" <<<"$response" || return 1
		echo "$response"
		;;
	'issue comment')
		if [[ -f $test_dir/fail-comment ]]; then echo 'mock comment failure' >&2; return 1; fi
		local file
		while (($#)); do
			if [[ $1 == --content-file ]]; then file=$2; break; fi
			shift
		done
		jq -Rs '{body:.}' <"$file" >>"$test_dir/comments.jsonl"
		;;
	'issue get')
		if [[ -f $test_dir/fail-get ]]; then echo 'mock get failure' >&2; return 1; fi
		if [[ -f $test_dir/hang-get ]]; then exec sleep 600; fi
		local response
		response=$(jq --arg id "$3" --arg project "$USAGE_CHECK_PROJECT" --arg agent "${MULTICA_AGENT_ID-}" --arg title "$(cat "$test_dir/get-title")" \
			'.id = $id | .project_id = $project | .creator_type = "agent" | .creator_id = $agent | .title = $title' <<<"$get_default" |
			jq --slurpfile o <(if [[ -f $test_dir/get-override.json ]]; then cat "$test_dir/get-override.json"; else echo '{}'; fi) '. + $o[0]') || return 1
		record_mock_task get <<<"$response" || return 1
		echo "$response"
		;;
	'issue update')
		if [[ -f $test_dir/fail-update ]]; then echo 'mock update failure' >&2; return 1; fi
		local issue=$3 title file
		while (($#)); do
			case $1 in
			--title) title=$2 ;;
			--description-file) file=$2 ;;
			esac
			shift
		done
		jq -n --arg id "$issue" --arg t "$title" --rawfile d "$file" '{id: $id, title: $t, description: $d}' >>"$test_dir/updates.jsonl"
		;;
	'issue status') [[ $4 == done && ! -f $test_dir/fail-done ]] ;;
	'label list')
		[[ ! -f $test_dir/fail-label-list ]] || return 1
		if [[ -f $test_dir/label-response.json ]]; then cat "$test_dir/label-response.json"; else
			echo "$label_default"
		fi ;;
	'issue label')
		if [[ -f $test_dir/check-saved-id ]]; then
			jq -e --arg id "$4" '."login:claude".issue == $id' \
				"$USAGE_CHECK_STATE_ROOT/$USAGE_CHECK_PROJECT/$USAGE_CHECK_MEMBER.state" >/dev/null || return 1
			touch "$test_dir/saved-id-checked"
		fi
		[[ $3 == add && $5 == operations-label && ! -f $test_dir/fail-label ]] ;;
	*) echo "Unexpected mock call: $*" >&2; return 1 ;;
	esac
}

# Python からも CLI を起動するので、同じスタブを実行ファイルとして置く。
export test_dir USAGE_CHECK_PROJECT
{
	printf '#!/usr/bin/env bash\n'
	declare -f record_mock_task multica
	printf 'multica "$@"\n'
} >"$test_dir/bin/multica"
chmod +x "$test_dir/bin/multica"
created_title() {
	jq -rs '[.[] | select(.[0:2] == ["issue", "create"])][0] | .[index("--title") + 1]' "$test_dir/calls.jsonl"
}
comment_count() { [[ -f $test_dir/comments.jsonl ]] && jq -s 'length' "$test_dir/comments.jsonl" || echo 0; }
reset_server() {
	rm -f "$test_dir/get-override.json" "$test_dir/fail-get" "$test_dir/hang-get" \
		"$test_dir/fail-update" "$test_dir/fail-comment" "$test_dir/fail-create-prefix" \
		"$test_dir/fail-label" "$test_dir/fail-label-list" "$test_dir/fail-done" "$test_dir/label-response.json" \
		"$test_dir/check-saved-id" "$test_dir/saved-id-checked" "$test_dir/check-pairs" \
		"$test_dir/create-response.json"
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/comments.jsonl"
	: >"$test_dir/updates.jsonl"
	: >"$test_dir/responses.jsonl"
	task_failed=false
}
login_state_file() { printf '%s/login-states/%s/%s.state\n' "$test_dir" "$USAGE_CHECK_PROJECT" "$USAGE_CHECK_MEMBER"; }
usage_zero='{"is_error":false,"result":"Current session: 0% used · resets Oct 27 at 12:29pm (Asia/Tokyo)"}'
login_reset() {
	reset_server
	rm -f "$(login_state_file)" "$test_dir/description.md" "$test_dir/create-response.json" \
		"$test_dir/claude-auth-hang" "$test_dir/codex-login-hang"
	: >"$test_dir/runtime-calls"; : >"$test_dir/login-calls"
	echo "$usage_zero" >"$test_dir/claude.json"; echo 0 >"$test_dir/claude.status"
	echo '2.1.322 (Claude Code)' >"$test_dir/claude-version"
	rm -f "$test_dir/claude-version.status"
	claude_auth 0 '{"loggedIn":true,"authMethod":"claude.ai","email":"fake.person@example.invalid","orgName":"Fake Org Inc"}'
	codex_login 0 'Logged in using ChatGPT'
	echo '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{}}}' >"$test_dir/codex.jsonl"
}
# 本体を、ログインの状態のファイルで動かす。stdout と stderr は out と err に置く。
login_run() { # [見張るランタイム] [環境変数...]
	local runtimes=${1:-claude}
	shift || true
	(
		export -f multica
		export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER MULTICA_AGENT_ID USAGE_WARN_PERCENT
		export USAGE_CHECK_STATE_ROOT="$test_dir/login-states" USAGE_CHECK_RUNTIMES=$runtimes
		cd "$test_dir" && env "$@" bash "$script"
	) >"$test_dir/out" 2>"$test_dir/err"
}
# 偽のメールアドレスと組織が、stdout・stderr・状態のファイル・タスクの本文・コメント・CLI の呼び出しのどこにもないこと。
assert_no_leak() {
	local file
	for file in out err description.md comments.jsonl calls.jsonl; do
		[[ -f $test_dir/$file ]] || continue
		if grep -qE 'fake\.person|example\.invalid|Fake Org' "$test_dir/$file"; then echo "FAIL: ${file} に偽のメールアドレスか組織がある" >&2; exit 1; fi
	done
	if [[ -f $(login_state_file) ]] && grep -qE 'fake\.person|example\.invalid|Fake Org' "$(login_state_file)"; then
		echo 'FAIL: 状態のファイルに偽のメールアドレスか組織がある' >&2; exit 1
	fi
}
expiry_json() { # 期限までの日数 [ms]
	python3 - "$@" <<'PY'
import json
import sys
import time
from datetime import datetime, timezone

at = time.time() + float(sys.argv[1]) * 86400
value = int(at * 1000) if len(sys.argv) > 2 else datetime.fromtimestamp(at, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
print(json.dumps({"loggedIn": True, "authMethod": "claude.ai", "email": "fake.person@example.invalid",
	"orgName": "Fake Org Inc", "loginExpiresAt": value}))
PY
}
