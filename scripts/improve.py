#!/usr/bin/env python3
"""改善のループが使う、類のキー・判断の記録・ハーネスの量を扱う。"""

import argparse
from datetime import datetime
from decimal import Decimal, InvalidOperation
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import unicodedata


FIELD = re.compile(r"[^\t\r\n]*")
PASS_NUMBER = re.compile(r"[1-9][0-9]*")
COUNT = re.compile(r"0|[1-9][0-9]*")
TIME = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z")
CLASS_KEY = re.compile(r"c[0-9a-f]{10}")
VERDICT = re.compile(r"作る|作らない:\S.*")

WRITERS = ("見張り", "seed", "掃除")
NOT_COUNTED_REASONS = ("対処", "読めない", "誤りでない", "前からある", "その場限り", "外の障害")
CLASS_VERDICTS = ("正しい", "誤検出", "未判定")
RESULT_VERDICTS = ("当たり", "外れ", "まだ", "保留")

HARNESS_GROUPS = (
    ("役の指示", "common/agents/ の直下の .md（FORMAT を除く）、common/squad.md、common/autopilots.md"),
    ("共通スキル", "common/skills/ の下のすべて"),
    ("見張り", "common/monitor/ の下のすべて"),
    ("ガード", "common/guard/ の下のすべて"),
)
AGENT_FILE = re.compile(r"common/agents/([^/]+)\.md")
REGULAR_MODES = frozenset((b"100644", b"100755"))


def class_key(name):
    text = unicodedata.normalize("NFC", name).strip()
    if not text or FIELD.fullmatch(text) is None:
        raise ValueError("類の名前は、空でなく、タブと改行を含まない 1 行にしてください")
    return "c" + hashlib.sha256(text.encode("utf-8")).hexdigest()[:10]


def check_text(value):
    if not value:
        raise ValueError("空にできません")


def check_time(value):
    if TIME.fullmatch(value) is None:
        raise ValueError("時刻は YYYY-MM-DDTHH:MM:SSZ の形にしてください")
    datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ")


def check_pattern(pattern, shape):
    def check(value):
        if pattern.fullmatch(value) is None:
            raise ValueError(shape)
    return check


def check_choice(choices):
    def check(value):
        if value not in choices:
            raise ValueError("次のどれかにしてください: " + "、".join(choices))
    return check


def check_ratio(value):
    if value == "-":
        return
    try:
        number = Decimal(value)
    except InvalidOperation:
        raise ValueError("率は 0 から 1 までの小数か - にしてください") from None
    if not number.is_finite() or not 0 <= number <= 1 or value != format(number, "f"):
        raise ValueError("率は 0 から 1 までの小数か - にしてください")


def check_usage(value):
    if value == "不明":
        return
    try:
        number = Decimal(value)
    except InvalidOperation:
        raise ValueError("使用率は 0 から 100 までの小数か 不明 にしてください") from None
    if not number.is_finite() or not 0 <= number <= 100 or value != format(number, "f"):
        raise ValueError("使用率は 0 から 100 までの小数か 不明 にしてください")


def allow_empty(value):
    return None


text = check_text
pass_number = check_pattern(PASS_NUMBER, "パスは 1 以上の整数にしてください")
count = check_pattern(COUNT, "数は 0 以上の整数にしてください")
class_key_field = check_pattern(CLASS_KEY, "類のキーは c と 16 進数 10 桁にしてください")
verdict_field = check_pattern(VERDICT, "判定は 作る か 作らない:<理由> にしてください")
writer = check_choice(WRITERS)

RECORD_KINDS = {
    "範囲": (("パス", pass_number), ("から", check_time), ("まで", check_time),
            ("読んだタスクの数", count), ("読んだ実行の数", count)),
    "読んだ": (("パス", pass_number), ("タスク", text), ("基準時刻", check_time)),
    "出来事": (("書いたもの", writer), ("類のキー", class_key_field), ("類の名前", text), ("種類", text),
            ("工程", text), ("起きたこと", text), ("出どころ", text), ("タスク", text), ("時刻", check_time)),
    "未分類": (("パス", pass_number), ("種類", text), ("出どころ", text), ("タスク", text), ("時刻", check_time)),
    "数えない": (("書いたもの", writer), ("理由", check_choice(NOT_COUNTED_REASONS)), ("根拠", text),
              ("出どころ", text)),
    "ずれ": (("掃除", text), ("パス", text), ("書いてあるファイル", text)),
    "判定": (("パス", pass_number), ("類のキー", class_key_field), ("回数", count), ("結論", verdict_field),
            ("前に試した", text)),
    "見送り": (("パス", pass_number), ("類のキー", class_key_field), ("理由", text),
            ("Claude の使用率", check_usage), ("Codex の使用率", check_usage)),
    "作った": (("パス", pass_number), ("類のキー", class_key_field), ("タスク", text)),
    "作りかけ": (("パス", pass_number), ("類のキー", class_key_field), ("タスク", text)),
    "類の判定": (("掃除", text), ("類のキー", class_key_field), ("タスク", text),
              ("判定", check_choice(CLASS_VERDICTS)), ("根拠のコメント", text)),
    "結果": (("掃除", text), ("類のキー", class_key_field), ("タスク", text), ("前の率", check_ratio),
            ("前の分母", count), ("後の率", check_ratio), ("後の分母", count),
            ("判定", check_choice(RESULT_VERDICTS)), ("説明", allow_empty)),
}


def check_row(kind, fields):
    if kind not in RECORD_KINDS:
        raise ValueError(f"記録の行の種類にありません: {kind}")
    spec = RECORD_KINDS[kind]
    if len(fields) != len(spec):
        raise ValueError(f"{kind} の行は {len(spec)} 個の欄が要ります（{len(fields)} 個ありました）")
    for (name, check), value in zip(spec, fields):
        if not isinstance(value, str) or FIELD.fullmatch(value) is None:
            raise ValueError(f"{kind} の {name} にタブと改行は入れられません")
        try:
            check(value)
        except ValueError as error:
            raise ValueError(f"{kind} の {name}: {error}") from None
    if kind == "出来事" and fields[1] != class_key(fields[2]):
        raise ValueError("出来事 の類のキーが、類の名前から決まるキーと違います")


def format_row(kind, fields):
    fields = tuple(fields)
    check_row(kind, fields)
    return "\t".join((kind, *fields))


def parse_log(content, allowed=None):
    if "\r" in content:
        raise ValueError("記録に復帰文字は入れられません")
    if content and not content.endswith("\n"):
        raise ValueError("記録の最後の行が改行で終わっていません")
    rows = []
    for number, line in enumerate(content.split("\n")[:-1], start=1):
        kind, *fields = line.split("\t")
        try:
            if allowed is not None and kind not in allowed:
                raise ValueError(f"この記録に置けない行の種類です: {kind}")
            check_row(kind, fields)
        except ValueError as error:
            raise ValueError(f"{number} 行目: {error}") from None
        rows.append((kind, tuple(fields)))
    return rows


def read_log(path, allowed=None):
    try:
        content = Path(path).read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        raise ValueError("記録が UTF-8 ではありません") from None
    return parse_log(content, allowed)


def append_rows(path, rows):
    lines = [format_row(kind, fields) + "\n" for kind, fields in rows]
    if not lines:
        return
    data = "".join(lines).encode("utf-8")
    descriptor = os.open(path, os.O_RDWR | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        size = os.fstat(descriptor).st_size
        if size and os.pread(descriptor, 1, size - 1) != b"\n":
            raise ValueError("記録の最後の行が改行で終わっていません。足しません")
        if os.write(descriptor, data) != len(data):
            raise OSError("記録を最後まで書けませんでした")
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def git(repository, *arguments, data=None):
    result = subprocess.run(["git", "-C", str(repository), *arguments], input=data,
                            capture_output=True, timeout=120)
    if result.returncode:
        raise ValueError(f"git {arguments[0]} に失敗しました: {result.stderr.decode('utf-8', 'replace').strip()}")
    return result.stdout


def harness_group(path):
    agent = AGENT_FILE.fullmatch(path)
    if agent or path in ("common/squad.md", "common/autopilots.md"):
        return "役の指示", agent is not None
    for name, prefix in (("共通スキル", "common/skills/"), ("見張り", "common/monitor/"),
                         ("ガード", "common/guard/")):
        if path.startswith(prefix):
            return name, False
    return None, False


def harness(repository, commit):
    sha = git(repository, "rev-parse", "--verify", "--end-of-options", commit + "^{commit}").decode().strip()
    tree = git(repository, "ls-tree", "-r", "-z", sha).split(b"\0")
    members = []
    for entry in tree:
        if not entry:
            continue
        head, path = entry.split(b"\t", 1)
        mode, kind, blob = head.split(b" ")
        name = path.decode("utf-8")
        group, role = harness_group(name)
        if group is not None and kind == b"blob" and mode in REGULAR_MODES:
            members.append((group, role, blob))
    objects = b"".join(blob + b"\n" for _, _, blob in members)
    lines = {}
    if members:
        output = git(repository, "cat-file", "--batch", data=objects)
        position = 0
        for _, _, blob in members:
            header, _, _ = output[position:].partition(b"\n")
            name, kind, size = header.split(b" ")
            start = position + len(header) + 1
            body = output[start:start + int(size)]
            lines[blob] = body.count(b"\n")
            position = start + int(size) + 1
    groups = {name: {"files": 0, "lines": 0} for name, _ in HARNESS_GROUPS}
    roles = 0
    for group, role, blob in members:
        groups[group]["files"] += 1
        groups[group]["lines"] += lines[blob]
        roles += role
    return {
        "commit": sha,
        "groups": groups,
        "roles": roles,
        "total": {"files": sum(item["files"] for item in groups.values()),
                  "lines": sum(item["lines"] for item in groups.values())},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    keyer = subparsers.add_parser("key", help="類の名前から類のキーを決めて出す")
    keyer.add_argument("name")
    measurer = subparsers.add_parser("harness", help="コミットのハーネスの量を数えて JSON で出す")
    measurer.add_argument("--commit", required=True)
    measurer.add_argument("--repository", type=Path, default=Path("."), help="原本のリポジトリ（既定は現在の場所）")
    args = parser.parse_args()
    try:
        if args.command == "key":
            print(class_key(args.name))
        else:
            print(json.dumps(harness(args.repository, args.commit), ensure_ascii=False, sort_keys=True, indent=2))
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"エラー: {error}\n")


if __name__ == "__main__":
    main()
