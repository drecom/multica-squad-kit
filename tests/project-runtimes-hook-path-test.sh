#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

export TEMPLATE_AGENT_HOME="$test_dir/ho st's home"
export TEST_RUNTIMES='["codex"]' TEST_COMPLETE=yes TEST_ROLE_COUNT=14
export TEST_REPOSITORIES='[{"url":"https://github.com/example/project","repository":"example/project"}]'
reset_db
cp "$root/common/guard/pre-tool-use" "$root/common/guard/stop" "$root/common/guard/shell_split.py" "$TEMPLATE_AGENT_HOME/guard/"
chmod +x "$TEMPLATE_AGENT_HOME/guard/pre-tool-use" "$TEMPLATE_AGENT_HOME/guard/stop"
run
guard_env_dir="$test_dir/guard-env"
mkdir -p "$guard_env_dir/bin" "$guard_env_dir/state"
ln -sf "$(command -v python3)" "$guard_env_dir/bin/python3"
python3 - "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" "$TEMPLATE_AGENT_HOME" "$guard_env_dir" <<'PY'
import json
import subprocess
import sys

args = json.load(open(sys.argv[1], encoding="utf-8"))["custom_args"]
guard = sys.argv[2] + "/guard"
guard_env = {"PATH": sys.argv[3] + "/bin:/usr/bin:/bin", "HOME": sys.argv[3], "MULTICA_TASK_ID": "task-test", "SQUAD_KIT_STATE_DIR": sys.argv[3] + "/state"}
commands = {}
for value in args:
    for name in ("PreToolUse", "Stop"):
        if value.startswith("hooks.%s=" % name):
            start = value.index('command="') + len("command=")
            commands[name] = json.loads(value[start:value.index('"}', start) + 1])
assert set(commands) == {"PreToolUse", "Stop"}, args
assert commands["PreToolUse"].startswith("'") and commands["PreToolUse"].endswith("'"), commands
pre = subprocess.run(["/bin/sh", "-c", commands["PreToolUse"]], input='{"tool_name":"Bash","tool_input":{"command":"ls"}}', capture_output=True, text=True, env=guard_env)
assert pre.returncode == 2 and "PreToolUse のガード" in pre.stderr, (pre.returncode, pre.stderr)
stop = subprocess.run(["/bin/sh", "-c", commands["Stop"]], input='{"hook_event_name":"Stop"}', capture_output=True, text=True, env=guard_env)
assert stop.returncode == 0 and "decision" in stop.stdout, (stop.returncode, stop.stdout, stop.stderr)
bare = subprocess.run(["/bin/sh", "-c", guard + "/pre-tool-use"], input="{}", capture_output=True, text=True, env=guard_env)
assert bare.returncode != 2 or "PreToolUse のガード" not in bare.stderr, bare
PY
echo 'PASS project runtimes: 置き場に空白と単引用符があっても、ロールの引数のコマンドをシェルで実行すると 2 つのフックのスクリプトが起動する'
