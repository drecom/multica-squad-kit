#!/usr/bin/env python3
import json
import os
import sys
import time

sys.dont_write_bytecode = True

STARTED_NS = time.time_ns()
SELF = os.path.abspath(__file__)
HERE = os.path.dirname(SELF)
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
DIAG_DIR = os.path.join(ROOT, "tmp", "repro-diag")
NAME = os.path.basename(sys.argv[0])

_open = os.open
_write = os.write
_close = os.close
_fstat = os.fstat
_stat = os.stat
_mkdir = os.mkdir

_log_fd = None
_busy = False


def log_open(kind):
    global _log_fd
    try:
        _mkdir(DIAG_DIR, 0o700)
    except OSError:
        pass
    path = os.path.join(DIAG_DIR, "%s-%d-%d.jsonl" % (kind, os.getpid(), STARTED_NS))
    try:
        _log_fd = _open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    except OSError:
        _log_fd = None


def log(entry):
    global _busy
    if _log_fd is None or _busy:
        return
    _busy = True
    try:
        entry["t"] = time.time_ns()
        entry["pid"] = os.getpid()
        _write(_log_fd, (json.dumps(entry, ensure_ascii=True, default=repr) + "\n").encode("ascii"))
    except Exception:
        pass
    finally:
        _busy = False


def stat_fields(info):
    return {
        "ino": info.st_ino,
        "mode": oct(info.st_mode),
        "uid": info.st_uid,
        "nlink": info.st_nlink,
        "size": info.st_size,
    }


def error_fields(exc):
    return {"type": type(exc).__name__, "errno": getattr(exc, "errno", None), "msg": str(exc)[:300]}


def describe_args(name, args, kwargs):
    if name == "write" and len(args) >= 2:
        shown = [args[0], len(args[1])]
    else:
        shown = list(args)
    return {"args": [repr(a)[:200] for a in shown], "kwargs": {k: repr(v)[:200] for k, v in kwargs.items()}}


def wrap(name):
    real = getattr(os, name)

    def inner(*args, **kwargs):
        try:
            result = real(*args, **kwargs)
        except BaseException as exc:
            entry = {"kind": "call", "fn": name, "error": error_fields(exc)}
            entry.update(describe_args(name, args, kwargs))
            log(entry)
            raise
        entry = {"kind": "call", "fn": name}
        entry.update(describe_args(name, args, kwargs))
        if name == "open":
            entry["fd"] = result
            try:
                entry["stat"] = stat_fields(_fstat(result))
            except OSError:
                pass
        elif name == "fstat":
            entry["stat"] = stat_fields(result)
        else:
            entry["result"] = repr(result)[:200]
        log(entry)
        return result

    inner.__name__ = name
    setattr(os, name, inner)


def make_tracer():
    guard_prefix = HERE + os.sep

    def local(frame, event, arg):
        if event == "exception":
            etype, value, _ = arg
            log({
                "kind": "exception",
                "fn": frame.f_code.co_name,
                "file": os.path.basename(frame.f_code.co_filename),
                "line": frame.f_lineno,
                "type": etype.__name__,
                "msg": str(value)[:300],
            })
        return local

    def glob(frame, event, arg):
        filename = os.path.abspath(frame.f_code.co_filename)
        if filename == SELF or not filename.startswith(guard_prefix):
            return None
        frame.f_trace_lines = False
        return local

    return glob


def run_hook():
    import io
    import runpy

    if not os.path.isfile(os.path.join(HERE, NAME + ".orig")):
        sys.exit(0)
    data = sys.stdin.buffer.read()
    session = None
    try:
        parsed = json.loads(data.decode("utf-8"))
        if isinstance(parsed, dict):
            session = parsed.get("session_id")
    except ValueError:
        pass
    log_open(NAME)
    log({"kind": "start", "hook": NAME, "session": session, "t0": STARTED_NS})
    sys.stdin = io.TextIOWrapper(io.BytesIO(data), encoding="utf-8")
    for name in ("open", "mkdir", "write", "fstat", "rename", "unlink", "rmdir"):
        wrap(name)
    sys.settrace(make_tracer())
    code = None
    try:
        runpy.run_path(os.path.join(HERE, NAME + ".orig"), run_name="__main__")
    except SystemExit as exc:
        code = exc.code
        sys.settrace(None)
        log({"kind": "end", "hook": NAME, "session": session, "code": code})
        raise
    except BaseException as exc:
        sys.settrace(None)
        log({"kind": "end", "hook": NAME, "session": session, "code": 1, "error": error_fields(exc)})
        raise
    sys.settrace(None)
    log({"kind": "end", "hook": NAME, "session": session, "code": code})


def read_sessions(path):
    sessions = []
    try:
        with open(path, "rb") as handle:
            for raw in handle.read().splitlines():
                try:
                    obj = json.loads(raw.decode("utf-8"))
                    sessions.append(obj.get("session") if isinstance(obj, dict) else None)
                except ValueError:
                    sessions.append(None)
    except OSError:
        pass
    return sessions


def run_jq():
    counted = []
    for arg in sys.argv[1:]:
        if "/run-stops/" not in arg or not os.path.isfile(arg):
            continue
        entry = {"path": arg, "sessions": read_sessions(arg)}
        try:
            info = _stat(arg)
            entry["ino"] = info.st_ino
            entry["size"] = info.st_size
            entry["dir_ino"] = _stat(os.path.dirname(arg)).st_ino
        except OSError:
            pass
        counted.append(entry)
    if counted:
        log_open("jq")
        log({"kind": "count", "argv": sys.argv[1:], "files": counted, "t0": STARTED_NS})
    here = os.path.realpath(HERE)
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        if not directory or os.path.realpath(directory) == here:
            continue
        candidate = os.path.join(directory, "jq")
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            os.execv(candidate, ["jq"] + sys.argv[1:])
    sys.stderr.write("jq: command not found\n")
    sys.exit(127)


def main():
    if NAME == "jq":
        run_jq()
    else:
        run_hook()


if __name__ == "__main__":
    main()
