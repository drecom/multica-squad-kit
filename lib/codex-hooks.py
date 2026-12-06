#!/usr/bin/env python3
import json
import os
import select
import signal
import subprocess
import sys
import time

MATCHER = "^(Bash|shell|exec_command|local_shell)$"
EVENTS = (("preToolUse", "pre-tool-use"), ("stop", "stop"))
NAMES = {"preToolUse": "PreToolUse", "stop": "Stop"}


def command(guard, script):
    return "'" + (guard + "/" + script).replace("'", "'\\''") + "'"


def toml_string(value):
    return json.dumps(value, ensure_ascii=False).replace("\x7f", "\\u007f")


def hook_args(guard):
    pre = 'hooks.PreToolUse=[{matcher="%s",hooks=[{type="command",command=%s}]}]' % (MATCHER, toml_string(command(guard, "pre-tool-use")))
    stop = 'hooks.Stop=[{hooks=[{type="command",command=%s}]}]' % toml_string(command(guard, "stop"))
    return ["codex", "app-server", "--listen", "stdio://", "-c", pre, "-c", stop]


class Failed(Exception):
    pass


def read_response(child, wanted, deadline, buffer):
    fd = child.stdout.fileno()
    while True:
        newline = buffer.find(b"\n")
        if newline < 0:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise Failed("timeout")
            ready, _, _ = select.select([fd], [], [], remaining)
            if not ready:
                raise Failed("timeout")
            chunk = os.read(fd, 65536)
            if not chunk:
                raise Failed("closed")
            buffer.extend(chunk)
            continue
        line = bytes(buffer[:newline])
        del buffer[:newline + 1]
        try:
            message = json.loads(line)
        except ValueError:
            continue
        if isinstance(message, dict) and message.get("id") == wanted:
            if "error" in message:
                raise Failed("error")
            return message.get("result")


def list_hooks(home, guard, seconds):
    try:
        child = subprocess.Popen(hook_args(guard), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, env=dict(os.environ, CODEX_HOME=home),
                                 start_new_session=True)
    except OSError:
        return "launch", None
    deadline = time.monotonic() + seconds
    buffer = bytearray()
    try:
        def send(message):
            child.stdin.write((json.dumps(message) + "\n").encode("utf-8"))
            child.stdin.flush()

        send({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "multica-squad-kit", "version": "0"}}})
        read_response(child, 1, deadline, buffer)
        send({"method": "initialized"})
        send({"id": 2, "method": "hooks/list", "params": {"cwds": [os.getcwd()]}})
        return "ok", read_response(child, 2, deadline, buffer)
    except (Failed, OSError, ValueError):
        return "failed", None
    finally:
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except OSError:
            pass
        try:
            child.stdin.close()
        except OSError:
            pass
        child.stdout.close()
        child.wait()


def find_kit_hooks(result, guard):
    entries = []
    if isinstance(result, dict):
        for item in result.get("data") or []:
            if isinstance(item, dict):
                entries.extend(item.get("hooks") or [])
    found = {}
    disabled = []
    ambiguous = []
    for event, script in EVENTS:
        wanted = command(guard, script)
        expected_matcher = MATCHER if event == "preToolUse" else None
        matches = [entry for entry in entries
                   if isinstance(entry, dict) and entry.get("eventName") == event and entry.get("command") == wanted
                   and entry.get("source") == "sessionFlags" and (entry.get("matcher") or None) == expected_matcher]
        if len(matches) > 1:
            ambiguous.append(event)
            continue
        if not matches:
            continue
        entry = matches[0]
        key, current = entry.get("key"), entry.get("currentHash")
        if isinstance(key, str) and key and isinstance(current, str) and current:
            found[event] = (key, current)
            if entry.get("enabled") is not True:
                disabled.append({"hook": NAMES[event], "key": key})
    return found, [event for event, _ in EVENTS if event not in found and event not in ambiguous], ambiguous, disabled


def render(found):
    lines = []
    for event, _ in EVENTS:
        key, current = found[event]
        lines += ["[hooks.state.%s]" % toml_string(key), "trusted_hash = %s" % toml_string(current)]
    return "\n".join(lines)


def trusted(config_path, found):
    try:
        import tomllib
        with open(config_path, "rb") as source:
            config = tomllib.load(source)
    except (ImportError, OSError, ValueError):
        return False
    hooks = config.get("hooks")
    state = hooks.get("state") if isinstance(hooks, dict) else None
    if not isinstance(state, dict):
        return False
    for key, current in found.values():
        entry = state.get(key)
        if not isinstance(entry, dict) or entry.get("trusted_hash") != current:
            return False
    return True


def main(argv):
    home, guard, seconds = argv[1], argv[2], float(argv[3])
    config = argv[4] if len(argv) > 4 else ""
    status, result = list_hooks(home, guard, seconds)
    if status != "ok":
        print(status)
        print("")
        print("[]")
        return
    found, missing, ambiguous, disabled = find_kit_hooks(result, guard)
    if ambiguous:
        print("ambiguous")
        print(",".join(ambiguous))
        print("[]")
        return
    if missing:
        print("missing")
        print(",".join(missing))
        print("[]")
        return
    print("ok")
    print(("trusted" if trusted(config, found) else "untrusted") if config else "")
    print(json.dumps(disabled, ensure_ascii=False))
    print(render(found))


if __name__ == "__main__":
    main(sys.argv)
