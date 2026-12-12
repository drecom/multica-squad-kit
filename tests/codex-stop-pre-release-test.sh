#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/codex-stop-pre-release-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

cat >"$test_dir/stop_run.py" <<'PY'
import importlib.machinery
import importlib.util
import json
import os
import signal
import subprocess
import sys
from unittest import mock

sys.dont_write_bytecode = True
guard, pid_file, mode = sys.argv[1:4]
loader = importlib.machinery.SourceFileLoader("stop_guard", guard)
spec = importlib.util.spec_from_loader("stop_guard", loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
real_fork = os.fork


def fork():
    pid = real_fork()
    if pid:
        with open(pid_file, "w") as f:
            f.write(str(pid))
    return pid


def cli(args, **kwargs):
    if args[2] == "tasks":
        payload = [{"id": "run-1", "issue_id": "issue-1", "status": "running", "started_at": "2026-11-26T09:00:00Z"}]
    elif args[2] == "comment":
        payload = [{"id": "c1", "source_task_id": "run-1", "created_at": "2026-11-26T09:05:00Z"}]
    else:
        payload = []
    return subprocess.CompletedProcess([], 0, json.dumps(payload).encode(), b"")


patches = [mock.patch.object(os, "fork", fork), mock.patch.object(module.subprocess, "run", cli)]
if mode == "stuck":
    patches += [mock.patch.object(os, "kill", lambda *a: None),
                mock.patch.object(module, "scan_rollout", lambda *a: signal.pause())]
for p in patches:
    p.start()
status = module.main()
sys.stdout.flush()
sys.stderr.flush()
os._exit(status)
PY

cat >"$test_dir/stop_check.py" <<'PY'
import json
import os
import signal
import subprocess
import sys
import time

guard, runner, work = sys.argv[1:4]
home = os.path.join(work, "codex-home")
state = os.path.join(work, "state")
rollout = os.path.join(home, "sessions/2026/11/26/rollout-x.jsonl")
os.makedirs(os.path.dirname(rollout))
os.makedirs(state)
meta = {"type": "session_meta", "payload": {"cli_version": "0.174.0"}}
start = {"type": "event_msg", "payload": {"type": "task_started", "turn_id": "t1"}}
running = {"type": "world_state", "payload": {"full": False, "state": {"command_sessions": {
    "sessions": {"52968": {"session_id": 52968, "status": "Running", "in_use": False}},
    "omitted": 0, "polling_unavailable": False}}}}
stop_input = json.dumps({"session_id": "019a-x", "turn_id": "t1", "transcript_path": rollout, "stop_hook_active": False})
env = dict(os.environ, MULTICA_TASK_ID="run-1", MULTICA_AGENT_ID="agent-1", SQUAD_KIT_STATE_DIR=state, CODEX_HOME=home)
env.pop("MULTICA_TASK_ENV_FILE", None)


def fail(message):
    sys.stderr.write("FAIL Stop（Codex）の実時間: %s\n" % message)
    sys.exit(1)


def write(*lines, pad=0):
    with open(rollout, "w") as f:
        f.write(json.dumps(meta) + "\n")
        padding = json.dumps({"type": "turn_context", "payload": {"pad": "x" * 1000}}) + "\n"
        for _ in range(pad):
            f.write(padding)
        for line in lines:
            f.write(json.dumps(line) + "\n")


def run(mode, pid_file):
    started = time.monotonic()
    proc = subprocess.Popen([sys.executable, "-I", runner, guard, pid_file, mode], stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    try:
        out, err = proc.communicate(stop_input.encode(), timeout=60)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        fail("Stop の呼び出し側に EOF が届かない（モード %s）" % mode)
    return out, err.decode(), time.monotonic() - started


write(start, running)
pid_file = os.path.join(work, "stuck.pid")
child_pid = None
try:
    out, err, seconds = run("stuck", pid_file)
    if not os.path.exists(pid_file):
        fail("子の PID が記録されていない")
    with open(pid_file) as f:
        child_pid = int(f.read())
    os.kill(child_pid, 0)
    if seconds >= 10:
        fail("終わらない子がいても、5 秒の待ちのあとすぐ EOF が届くはず（%.1f 秒）" % seconds)
    if out != b"":
        fail("コメントがあれば標準出力は空のはず: %r" % out)
    if "（time）" not in err:
        fail("標準エラー出力は種類 time の 1 行のはず: %r" % err)
finally:
    if child_pid is not None:
        try:
            os.kill(child_pid, signal.SIGKILL)
        except OSError:
            pass
print("PASS Stop（Codex）の実時間: 終わらない子がいても、待ちの 5 秒のあとに EOF が届き、種類 time を残す")

pad = (64 * 1024 * 1024 - 4096) // 1070
write(start, running, pad=pad)
size = os.path.getsize(rollout)
if not (60 * 1024 * 1024 < size <= 64 * 1024 * 1024):
    fail("上限に近い大きさの記録のはず: %d" % size)
out, err, seconds = run("read", os.path.join(work, "big.pid"))
if err != "":
    fail("上限に近い有効な記録は読み切れて、標準エラー出力は空のはず: %r" % err)
reason = json.loads(out)["reason"]
if "52968" not in reason:
    fail("理由に残っている処理の番号があるはず: %r" % reason)
if seconds >= 6:
    fail("上限に近い記録を 5 秒の待ちの中で読み切るはず（%.1f 秒）" % seconds)
print("PASS Stop（Codex）の実時間: 上限に近い大きさの記録を 5 秒の待ちの中で読み切り、残る処理を理由に書く")
PY

python3 -I "$test_dir/stop_check.py" "$root/common/guard/stop" "$test_dir/stop_run.py" "$test_dir"
echo 'PASS codex-stop-pre-release: 実時間での Stop（Codex）の確認'
