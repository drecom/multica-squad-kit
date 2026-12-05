#!/usr/bin/env python3
# multica-squad-kit-managed
import errno
import json
import os
import re
import stat

ENV_FILE = "MULTICA_TASK_ENV_FILE"
ENV_ID = "MULTICA_TASK_ID"
MAX_BYTES = 64 * 1024

HUMAN = "human"
TASK = "task"
OUTSIDE = "outside"
UNCONFIRMED = "unconfirmed"

REASON_MISSING = "ファイルがない"
REASON_UNREADABLE = "読めない"
REASON_NOT_REGULAR = "通常のファイルでない"
REASON_OWNER_OR_MODE = "持ち主か権限が違う"
REASON_NOT_JSON = "JSON でない"
REASON_BAD_SHAPE = "形が違う"
REASON_BAD_ID = "ID の形でない"

_ID_RE = re.compile(r"\A[A-Za-z0-9._-]{1,128}\Z")


def is_task_id(value):
    return isinstance(value, str) and value not in (".", "..") and _ID_RE.match(value) is not None


def _env_value(environ, name):
    value = environ.get(name)
    if value is None:
        return ""
    return value.strip()


class _AmbiguousKey(ValueError):
    pass


def _unique_object(pairs):
    obj = {}
    folded_keys = set()
    for key, value in pairs:
        folded = key.casefold()
        if folded in folded_keys:
            raise _AmbiguousKey()
        folded_keys.add(folded)
        obj[key] = value
    return obj


def _reject_constant(_):
    raise ValueError(REASON_NOT_JSON)


def _read_file(path):
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_CLOEXEC", 0)
    try:
        fd = os.open(path, flags)
    except FileNotFoundError:
        raise ValueError(REASON_MISSING)
    except NotADirectoryError:
        raise ValueError(REASON_MISSING)
    except OSError as e:
        if e.errno in (errno.ELOOP, getattr(errno, "EMLINK", -1)):
            raise ValueError(REASON_NOT_REGULAR)
        raise ValueError(REASON_UNREADABLE)
    try:
        try:
            st = os.fstat(fd)
        except OSError:
            raise ValueError(REASON_UNREADABLE)
        if not stat.S_ISREG(st.st_mode):
            raise ValueError(REASON_NOT_REGULAR)
        if st.st_uid != os.geteuid() or st.st_mode & (stat.S_IWGRP | stat.S_IWOTH):
            raise ValueError(REASON_OWNER_OR_MODE)
        chunks = []
        total = 0
        while total <= MAX_BYTES:
            try:
                chunk = os.read(fd, MAX_BYTES + 1 - total)
            except OSError:
                raise ValueError(REASON_UNREADABLE)
            if not chunk:
                break
            chunks.append(chunk)
            total += len(chunk)
        if total > MAX_BYTES:
            raise ValueError(REASON_UNREADABLE)
        raw = b"".join(chunks)
    finally:
        os.close(fd)
    try:
        obj = json.loads(raw.decode("utf-8"), object_pairs_hook=_unique_object, parse_constant=_reject_constant)
    except _AmbiguousKey:
        raise ValueError(REASON_BAD_SHAPE)
    except (ValueError, RecursionError):
        raise ValueError(REASON_NOT_JSON)
    del raw
    if not isinstance(obj, dict):
        raise ValueError(REASON_BAD_SHAPE)
    if any(key.casefold() in ("active", "env") for key in obj.keys() - {"active", "env"}):
        raise ValueError(REASON_BAD_SHAPE)
    active = obj.get("active")
    if not isinstance(active, bool):
        raise ValueError(REASON_BAD_SHAPE)
    env = obj.get("env", {})
    if not isinstance(env, dict) or any(not isinstance(value, str) for value in env.values()):
        raise ValueError(REASON_BAD_SHAPE)
    if not active:
        return False, None
    if "env" not in obj:
        raise ValueError(REASON_BAD_SHAPE)
    task_id = env.get(ENV_ID)
    if not is_task_id(task_id):
        raise ValueError(REASON_BAD_ID)
    del obj, env
    return True, task_id


def resolve(environ=None):
    if environ is None:
        environ = os.environ
    path = _env_value(environ, ENV_FILE)
    if path:
        try:
            active, task_id = _read_file(path)
        except ValueError as e:
            reason = e.args[0] if e.args and e.args[0] in _REASONS else REASON_UNREADABLE
            return UNCONFIRMED, None, reason
        except Exception:
            return UNCONFIRMED, None, REASON_UNREADABLE
        if not active:
            return OUTSIDE, None, None
        return TASK, task_id, None
    value = _env_value(environ, ENV_ID)
    if not value:
        return HUMAN, None, None
    if not is_task_id(value):
        return UNCONFIRMED, None, REASON_BAD_ID
    return TASK, value, None


_REASONS = frozenset(
    (REASON_MISSING, REASON_UNREADABLE, REASON_NOT_REGULAR, REASON_OWNER_OR_MODE, REASON_NOT_JSON, REASON_BAD_SHAPE, REASON_BAD_ID)
)
