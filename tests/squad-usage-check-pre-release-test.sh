#!/usr/bin/env bash
# ログインの読み取りと既存タスクの読み取りで、実際に期限が切れたときの扱いを確認する。
set -euo pipefail
source "$(dirname "$0")/squad-usage-check-fixture.sh"

# 時間切れは確認失敗にする。
login_reset
touch "$test_dir/claude-auth-hang"
login_run claude USAGE_LOGIN_READ_SECONDS=1
[[ $(created_title) == '[ログイン] Claude Code のログインを確認できない（login:claude）' ]]
grep -qx 'claude auth status --json が時間切れになった' "$test_dir/description.md"
assert_no_leak
echo 'PASS ログインの状態: 時間切れは確認失敗'

codex_unverified_title='[ログイン] Codex のログインを確認できない（login:codex）'
login_reset
codex_login 0 'fake.person@example.invalid'
touch "$test_dir/codex-login-hang"
login_run codex USAGE_LOGIN_READ_SECONDS=1
[[ $(created_title) == "$codex_unverified_title" ]]
grep -qx 'codex login status が時間切れになった' "$test_dir/description.md"
assert_no_leak
echo 'PASS Codex のログイン: 時間切れは確認失敗'

# 既存タスクを読めず時間切れになった行は、同じ実行で読み直さず前回の状態を残す。
login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
echo '{"is_error":false,"result":"Current session: 100% used · resets Oct 27 at 12:29pm (Asia/Tokyo)"}' >"$test_dir/claude.json"
claude_auth 0 "$(expiry_json 3)"
touch "$test_dir/hang-get"
rc=0
login_run 'claude codex' USAGE_TASK_READ_SECONDS=2 || rc=$?
[[ $rc == 1 ]]
grep -qF 'サーバーから読めなかった' "$test_dir/err"
jq -se '[.[] | select(.[0:2] == ["issue", "get"])] == [["issue","get",env.TEST_USAGE_ID,"--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
jq -e '."claude:Current session" == {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}
	and ."login:claude".level == "warn" and ."login:codex".level == "ok"' "$(login_state_file)" >/dev/null
[[ $(comment_count) == 0 ]]
echo 'PASS 既存タスクの時間切れ: その行を保ち、ログインと後続ランタイムを更新する'
