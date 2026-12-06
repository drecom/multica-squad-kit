#!/usr/bin/env python3
import errno
import os
import signal
import subprocess
import sys
import tempfile
import time

COMMAND = ["codex", "app-server", "--strict-config", "--listen", "stdio://"]
POLL_SECONDS = 0.05
STATE_POLL_SECONDS = 0.25

RUNNING = "running"
STOPPED = "stopped"
UNDETERMINABLE = "undeterminable"


class Operations:
    def __init__(self, child):
        self.child = child

    def send(self, pgid, number):
        os.killpg(pgid, number)

    def state(self, pgid, timeout):
        try:
            done = subprocess.run(["ps", "-A", "-o", "pid,pgid,stat"], stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=timeout)
        except (OSError, subprocess.SubprocessError):
            return UNDETERMINABLE
        return classify(done.returncode, done.stdout.decode("utf-8", errors="replace"), pgid)

    def reap(self):
        return self.child.poll() is not None

    def now(self):
        return time.monotonic()

    def sleep(self, seconds):
        time.sleep(seconds)


def classify(returncode, text, pgid):
    if returncode != 0:
        return UNDETERMINABLE
    lines = text.splitlines()
    if not lines or lines[0].split()[:3] != ["PID", "PGID", "STAT"]:
        return UNDETERMINABLE
    running = False
    for line in lines[1:]:
        if not line.strip():
            continue
        fields = line.split(None, 3)
        if len(fields) < 3 or not fields[0].isdigit() or not fields[1].isdigit():
            return UNDETERMINABLE
        if int(fields[1]) == pgid and not fields[2].startswith("Z"):
            running = True
    return RUNNING if running else STOPPED


def send_name(error):
    if error is None:
        return "ok"
    if error.errno == errno.ESRCH:
        return "ESRCH"
    if error.errno == errno.EPERM:
        return "EPERM"
    return "error"


def stop_group(ops, pgid, grace, confirm):
    sends = []
    limits = {}

    def send(name, number):
        try:
            ops.send(pgid, number)
        except OSError as error:
            sends.append((name, send_name(error)))
        else:
            sends.append((name, send_name(None)))

    try:
        send("TERM", signal.SIGTERM)
        term_time = ops.now()
        limits["last"] = term_time + grace + confirm
        while True:
            remaining = term_time + grace - ops.now()
            if remaining <= 0:
                break
            ops.sleep(min(remaining, POLL_SECONDS))
        send("KILL", signal.SIGKILL)
        deadline = min(ops.now() + confirm, limits["last"])
        limits["deadline"] = deadline
        while True:
            remaining = deadline - ops.now()
            if remaining <= 0:
                break
            if ops.state(pgid, remaining) == STOPPED and ops.reap():
                return "timeout", sends
            ops.sleep(min(max(deadline - ops.now(), 0), STATE_POLL_SECONDS))
        ops.reap()
        return "unconfirmed", sends
    except Exception:
        reap_until(ops, limits.get("deadline"), limits.get("last"), confirm)
        return "unconfirmed", sends


def reap_until(ops, deadline, last, confirm):
    try:
        if deadline is None:
            deadline = ops.now() + confirm
            if last is not None:
                deadline = min(deadline, last)
        while True:
            try:
                if ops.reap():
                    return
            except Exception:
                pass
            remaining = deadline - ops.now()
            if remaining <= 0:
                return
            ops.sleep(min(remaining, POLL_SECONDS))
    except Exception:
        try:
            ops.reap()
        except Exception:
            pass


def run(home, seconds, grace, confirm, make_operations=Operations):
    environment = dict(os.environ, CODEX_HOME=home)
    with tempfile.TemporaryFile() as errors:
        try:
            child = subprocess.Popen(COMMAND, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                     stderr=errors, env=environment, start_new_session=True)
        except OSError:
            return "launch", ""
        try:
            code = child.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            result, _ = stop_group(make_operations(child), child.pid, grace, confirm)
            return (result, str(child.pid)) if result == "unconfirmed" else (result, "")
        errors.seek(0)
        text = errors.read().decode("utf-8", errors="replace")
    if code == 0:
        return "ok", ""
    if code == 2 and "unexpected argument '--strict-config'" in text:
        return "old", ""
    return "failed", str(code)


def main(argv):
    home, seconds, grace = argv[1], float(argv[2]), float(argv[3])
    confirm = float(argv[4]) if len(argv) > 4 else 5.0
    status, detail = run(home, seconds, grace, confirm)
    print(status)
    print(detail)


if __name__ == "__main__":
    main(sys.argv)
