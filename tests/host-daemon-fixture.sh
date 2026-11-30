# デーモンの入口をスタブの CLI で確認するための準備。
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/host-daemon-test.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/home" "$test_dir/away"
: >"$test_dir/out"
: >"$test_dir/err"
cat >"$test_dir/bin/multica" <<'STUB'
#!/bin/bash
set -euo pipefail
base=$(cd "${0%/*}/.." && pwd)
printf '%s\n' "$*" >>"$base/calls"
if [[ -f $base/fail && $(cat "$base/fail") == "$*" ]]; then exit 77; fi
delay_response() {
 exec python3 - "$base" "$*" <<'PY'
import pathlib, sys, time
base = pathlib.Path(sys.argv[1])
time.sleep(float((base / 'slow-delay').read_text()))
# 応答が最後まで続いたマーク。期限で止められた呼び出しは、ここに届かない。
with (base / 'slow-finished').open('a') as finished:
    finished.write(sys.argv[2] + '\n')
if sys.argv[2] == 'daemon status --output json':
    print((base / 'status.json').read_text())
elif sys.argv[2] == 'runtime list --output json':
    print('[]')
PY
}
if [[ -f $base/slow-call && -f $base/started-env.json && $(cat "$base/slow-call") == "$*" ]]; then delay_response "$@"; fi
case "$*" in
'user profile get --output json') printf '{"id":"member-a"}\n' ;;
'daemon status --output json')
 count=$(cat "$base/status-count"); count=$((count+1)); printf '%s\n' "$count" >"$base/status-count"
 file=$base/status.json
 if [[ $count -ge 2 && -f $base/next-status.json ]]; then file=$base/next-status.json; fi
 cat "$file"
 if [[ -f $base/status-nonzero ]]; then exit 1; fi ;;
'runtime list --output json')
 workspace=${MULTICA_WORKSPACE_ID:-}
 printf '%s\t%s\n' "$workspace" "${MULTICA_SERVER_URL:-}" >>"$base/runtime-queries"
 [[ $workspace == workspace-* ]] || exit 93
 if [[ -f $base/unreadable-workspace && $(cat "$base/unreadable-workspace") == "$workspace" ]]; then exit 77; fi
 if [[ -f $base/no-online ]]; then echo '[]'
 elif [[ -f $base/runtimes-$workspace.json ]]; then cat "$base/runtimes-$workspace.json"
 elif [[ $(jq -r .status "$base/status.json") != running ]]; then echo '[]'
 elif [[ -f $base/delay-workspace && $(cat "$base/delay-workspace") == "$workspace" && ! -f $base/was-delayed ]]; then
  touch "$base/was-delayed"
  echo '[{"id":"runtime-claude","owner_id":"member-a","daemon_id":"daemon-a","provider":"claude","status":"online"}]'
 else
  echo '[{"id":"runtime-claude","owner_id":"member-a","daemon_id":"daemon-a","provider":"claude","status":"online"},{"id":"runtime-codex","owner_id":"member-a","daemon_id":"daemon-a","provider":"codex","status":"online"}]'
 fi ;;
'daemon stop') echo '{"status":"stopped"}' >"$base/status.json" ;;
'daemon start')
 python3 -c 'import time; print(time.monotonic())' >"$base/started-at"
 jq -nc --arg home "$HOME" --arg user "${USER:-}" --arg shell "$SHELL" --arg path "$PATH" --arg codex "$CODEX_HOME" --arg server "$MULTICA_SERVER_URL" --arg ide "${VSCODE_TEST_MARKER:-}" --arg workspace "${MULTICA_WORKSPACE_ID:-}" --arg test "${TEST_DAEMON_DIR:-}" \
  '{home:$home,user:$user,shell:$shell,path:$path,codex:$codex,server:$server,ide:$ide,workspace:$workspace,test:$test}' >"$base/started-env.json"
 printf 'CODEX_HOME=%s PATH=%s\n' "$CODEX_HOME" "$PATH" >"$base/process-env"
 echo '{"status":"running","pid":4242,"daemon_id":"daemon-a","active_task_count":0,"server_url":"https://example.test"}' >"$base/status.json"
 rm -f "$base/status-nonzero"
 if [[ -f $base/slow-call && $(cat "$base/slow-call") == "$*" ]]; then delay_response "$@"; fi
 ;;
'daemon autostart status --output json')
case $TEST_AUTOSTART in
 enabled) printf '{"enabled":true,"mechanism":"launchd"}\n' ;;
 disabled) printf '{"enabled":false,"mechanism":"launchd"}\n' ;;
 failed) printf '{"enabled":true}\n'; exit 1 ;;
 invalid) printf 'invalid json\n' ;;
 missing) printf '{}\n' ;;
 string) printf '{"enabled":"true"}\n' ;;
 null) printf '{"enabled":null}\n' ;;
 multiple) printf '{"enabled":true}\n{"enabled":false}\n' ;;
 *) exit 91 ;;
esac
 ;;
*) exit 90 ;;
esac
STUB
cat >"$test_dir/bin/ps" <<'STUB'
#!/bin/bash
base=$(cd "${0%/*}/.." && pwd)
[[ $* == 'eww -o command= -p 4242' && ! -f $base/ps-fail ]] || exit 1
cat "$base/process-env"
STUB
cat >"$test_dir/bin/sleep" <<'STUB'
#!/bin/bash
base=$(cd "${0%/*}/.." && pwd)
printf '%s\n' "$*" >>"$base/sleeps"
STUB
# 見張りの待ち（/bin/sleep "$remaining"）の代わりに置き、渡された秒数を控えてから、その秒数だけ本当に待つ。
cat >"$test_dir/bin/watch-sleep" <<'STUB'
#!/bin/bash
base=$(cd "${0%/*}/.." && pwd)
printf '%s\n' "$1" >>"$base/watch-sleeps"
exec /bin/sleep "$1"
STUB
cat >"$test_dir/bin/gh" <<'STUB'
#!/bin/bash
printf 'gh\n' >>"$TEST_DAEMON_DIR/calls"
exit 92
STUB
chmod +x "$test_dir/bin/"*
export TEST_DAEMON_DIR=$test_dir TEST_AUTOSTART=disabled
export HOME=$test_dir/home TEMPLATE_AGENT_HOME="$test_dir/agent's home"
export TEMPLATE_DAEMON_ID_FILE=$test_dir/daemon.id TEMPLATE_DAEMON_ATTEMPTS=2 TEMPLATE_DAEMON_INTERVAL=0
export VSCODE_TEST_MARKER=must-not-be-inherited MULTICA_WORKSPACE_ID=must-not-be-inherited
export PATH="$test_dir/bin:$PATH"
unset MULTICA_SERVER_URL GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
# 原本の外へコピーして実行し、起動まで進んだあとの確認対象も控える。
cp "$root/common/host/start-daemon" "$test_dir/away/start-daemon"
# コピーの見張りの待ち（/bin/sleep）だけを、渡された秒数を控える補助に替える（秒数の式には触れない）。替える行が 1 行だけでなければ、原本の形が変わったので失敗にする。
sed -i.orig 's#/bin/sleep #"$TEST_DAEMON_DIR/bin/watch-sleep" #' "$test_dir/away/start-daemon"
[[ $(grep -c 'bin/watch-sleep"' "$test_dir/away/start-daemon") -eq 1 && $(grep -c '/bin/sleep' "$test_dir/away/start-daemon") -eq 0 ]]
rm -f "$test_dir/away/start-daemon.orig"
cat >>"$test_dir/away/start-daemon" <<'REPORT'
jq -nc --arg server "$server_url" --argjson requirements "$runtime_requirements" '{server:$server,requirements:$requirements}' >"$TEST_DAEMON_DIR/resolved.json"
REPORT
run() {
 local result=0
 : >"$test_dir/calls"
 : >"$test_dir/runtime-queries"
 : >"$test_dir/sleeps"
 : >"$test_dir/watch-sleeps"
 printf '0\n' >"$test_dir/status-count"
 if [[ ${PATH} != "$test_dir/tools" ]]; then snapshot >"$test_dir/run-before" || return 97; fi
 (cd "$test_dir/away" && /bin/bash ./start-daemon "$@" </dev/null) >"$test_dir/out" 2>"$test_dir/err" || result=$?
 if [[ ${PATH} != "$test_dir/tools" ]]; then
  snapshot >"$test_dir/run-after" || return 97
  cmp "$test_dir/run-before" "$test_dir/run-after" || return 97
 else
  return "$result"
 fi
 # 読み取りとデーモンの停止・起動以外の CLI は、どの経路でも呼ばない。
 if grep -Ev '^(daemon autostart status --output json|user profile get --output json|daemon status --output json|runtime list --output json|daemon stop|daemon start)$' "$test_dir/calls"; then return 98; fi
 return "$result"
}
deny() {
 local result=0
 run "$@" || result=$?
 [[ $result == 1 ]]
 grep -q '^エラー:' "$test_dir/err"
 [[ ! -s $test_dir/calls ]]
}
# 見張りに頼んだ待ちが、すべて期限（秒）に収まることを確認する。待ちは期限までの残りの整数秒（1 以上、期限以下）で、
# 負荷では変わらない。期限を超えて待たせる不具合（残りに秒を足すなど）は、期限を超える秒数になって失敗する。
watch_sleeps_within() {
 local deadline=$1
 [[ -s $test_dir/watch-sleeps ]] || return 1
 ! grep -Evx "[1-$deadline]" "$test_dir/watch-sleeps"
}
answer() {
 local workspace=$1 name=$2 server=$3 runtimes=$4
 mkdir -p "$TEMPLATE_AGENT_HOME/template/answers/$workspace"
 jq -nc --arg workspace "$workspace" --arg server "$server" --argjson runtimes "$runtimes" \
  '{schema:1,workspace_id:$workspace,server_url:$server,runtimes:$runtimes}' >"$TEMPLATE_AGENT_HOME/template/answers/$workspace/$name.json"
 touch -t 202601010001 "$TEMPLATE_AGENT_HOME/template/answers/$workspace/$name.json"
}
reset_host() {
 rm -rf -- "$TEMPLATE_AGENT_HOME"
 mkdir -p "$TEMPLATE_AGENT_HOME/template" "$TEMPLATE_AGENT_HOME/bin"
 printf '1.0.0\n' >"$TEMPLATE_AGENT_HOME/template/version"
 printf '#!/bin/bash\nexit 92\n' >"$TEMPLATE_AGENT_HOME/bin/gh"
 chmod +x "$TEMPLATE_AGENT_HOME/bin/gh"
 answer workspace-a project-a https://example.test '["claude"]'
 printf 'daemon-a\n' >"$TEMPLATE_DAEMON_ID_FILE"
 echo '{"status":"running","pid":4242,"daemon_id":"daemon-a","active_task_count":0,"server_url":"https://example.test"}' >"$test_dir/status.json"
 printf 'CODEX_HOME=%s/codex PATH=%s/bin:/usr/bin\n' "$TEMPLATE_AGENT_HOME" "$TEMPLATE_AGENT_HOME" >"$test_dir/process-env"
 rm -f "$test_dir/next-status.json" "$test_dir/status-nonzero" "$test_dir/no-online" "$test_dir/ps-fail" "$test_dir/fail" "$test_dir/unreadable-workspace" "$test_dir/delay-workspace" "$test_dir/was-delayed" "$test_dir/started-env.json" "$test_dir/slow-call" "$test_dir/slow-delay" "$test_dir/slow-finished" "$test_dir/"runtimes-*.json
}
snapshot() {
 python3 - "${TEMPLATE_AGENT_HOME:-$HOME/.multica-agent}" <<'PY'
import hashlib, json, os, sys
from pathlib import Path
base = Path(sys.argv[1])
rows = []
for p in sorted(base.rglob('*')):
    if not p.is_file():
        continue
    # 権限・大きさ・更新の時刻はすべてのファイルで控える。中身は、読めるファイルだけ控える。
    st = p.stat()
    digest = hashlib.sha256(p.read_bytes()).hexdigest() if os.access(p, os.R_OK) else None
    rows.append((str(p.relative_to(base)), oct(st.st_mode & 0o7777), st.st_size, st.st_mtime_ns, digest))
print(json.dumps(rows))
PY
}

fail_run() {
 local result=0
 run || result=$?
 [[ $result == 1 ]]
 grep -q '^エラー:' "$test_dir/err"
}
no_daemon_change() {
 fail_run
 ! grep -Eq '^daemon (stop|start)$' "$test_dir/calls"
}
stopped() { echo '{"status":"stopped","pid":null}' >"$test_dir/status.json"; }
