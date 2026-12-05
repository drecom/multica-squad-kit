#!/usr/bin/env python3
"""改善のループが使う、類のキー・判断の記録・ハーネスの量・基準値と写し・類の選び方・分類の検証・検証の手順のずれを扱う。"""

import argparse
from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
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

BASELINE_CUTOFF = "2026-11-30T12:24:37Z"
BASELINE_CHECKSUMS = {
    "pdca-baseline-result.md": "8caf5e573ada32b439e148ed19632b55d11f66d1ca11e6b2ec1e1431446ea927",
    "pdca-baseline-task-index.tsv": "c5331bc7e4ea1b101acaedec7bb43c0bbde86f4e7a09fc8c60f62823fbb5af9d",
    "rule-mechanism-map.md": "acc880c95529aa482f8fc5c1aebf219b294cc841d84f17024c1418209005f050",
}
BASELINE_RESULT = "pdca-baseline-result.md"
BASELINE_INDEX = "pdca-baseline-task-index.tsv"
BASELINE_SECTION = "## 起きたことの一覧"
BASELINE_INDEX_HEADER = "番号\tタスク識別子"
BASELINE_TASK = re.compile(r"R[0-9]{2}")
BASELINE_EVENT = re.compile(r"(R[0-9]{2})-([0-9]+[a-z]?)")
BASELINE_PR = re.compile(r"#[0-9]+")
TASK_IDENTIFIER = re.compile(r"[A-Z][A-Z0-9]*-[0-9]+")
SHA256 = re.compile(r"[0-9a-f]{64}")

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
LOG_ATTACHMENT = "improve-log.tsv"
SWEEP_KINDS = ("出来事", "数えない", "ずれ", "類の判定", "結果")
PAGE_SIZE = 100
OPEN_STATUSES = ("backlog", "todo", "in_progress", "in_review", "blocked")
CLOSED_STATUSES = ("done", "cancelled")
TASK_STATUSES = OPEN_STATUSES + CLOSED_STATUSES

WINDOW_DAYS = 28
AUTO_LIMIT = 3
HIGH_USAGE = Decimal(80)
STOP_KIND = "実行の停止"
SWEEP_NOT_COUNTED_REASONS = tuple(reason for reason in NOT_COUNTED_REASONS if reason != "外の障害")
SWEEP_CLASS_SUFFIX = "なかった"

RESULT_MINIMUM = 5
CLASS_JUDGEMENT_LINE = re.compile(r"類の判定:[ \t]*(\S+)(?:[ \t].*)?")
DRIFT_CLASS = "検証の手順を、コードの変更に合わせて直さなかった"
DRIFT_SOURCES = ("AGENTS.md", "CONTRIBUTING.md")
DRIFT_COMMAND = re.compile(r"\b(?:bash|python3)[ \t]+(?:-[A-Za-z]+[ \t]+)*([^\s`'\"|;&<>()$*?{}\[\]~,、。]++)(?![*?{\[$~])")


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


def load_checksums(path):
    if path is None:
        return dict(BASELINE_CHECKSUMS)
    checksums = {}
    for number, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), start=1):
        digest, separator, name = line.partition("  ")
        if not separator or SHA256.fullmatch(digest) is None or name in checksums:
            raise ValueError(f"{number} 行目: SHA-256 の一覧は「<SHA-256>  <ファイル名>」の形にしてください")
        checksums[name] = digest
    if checksums.keys() != BASELINE_CHECKSUMS.keys():
        raise ValueError("SHA-256 の一覧が、基準値の 3 つのファイルと合いません")
    return checksums


def verify_baseline(directory, checksums):
    contents = {}
    broken = []
    for name, expected in checksums.items():
        path = Path(directory) / name
        if path.is_symlink() or not path.is_file():
            broken.append(f"{name}（ファイルがありません）")
        elif hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            broken.append(f"{name}（SHA-256 が合いません）")
        else:
            contents[name] = path.read_bytes().decode("utf-8")
    if broken:
        raise ValueError("基準値のファイルを検証できません: " + "、".join(broken))
    return contents


def parse_task_index(text):
    lines = text.split("\n")
    if lines[-1] == "":
        lines.pop()
    if not lines or lines[0] != BASELINE_INDEX_HEADER:
        raise ValueError("対応の一覧の見出しが違います")
    index = {}
    for number, line in enumerate(lines[1:], start=2):
        task, separator, identifier = line.partition("\t")
        if (not separator or BASELINE_TASK.fullmatch(task) is None
                or TASK_IDENTIFIER.fullmatch(identifier) is None or task in index):
            raise ValueError(f"対応の一覧の {number} 行目が読めません")
        index[task] = identifier
    if not index:
        raise ValueError("対応の一覧に行がありません")
    return index


def parse_baseline_events(text):
    lines = text.split("\n")
    if BASELINE_SECTION not in lines:
        raise ValueError(f"{BASELINE_SECTION} の節がありません")
    events = []
    for line in lines[lines.index(BASELINE_SECTION) + 1:]:
        if line.startswith("## "):
            break
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells[0] == "番号" or set(line) <= set("|- "):
            continue
        if len(cells) != 6 or BASELINE_EVENT.fullmatch(cells[0]) is None:
            raise ValueError(f"起きたことの一覧の行が読めません: {cells[0][:20]}")
        events.append(cells)
    if not events:
        raise ValueError("起きたことの一覧に行がありません")
    numbers = [cells[0] for cells in events]
    if len(set(numbers)) != len(numbers):
        raise ValueError("起きたことの一覧に、同じ番号の行があります")
    return events


def seed_rows(index, events):
    rows = [("読んだ", ("1", identifier, BASELINE_CUTOFF)) for identifier in index.values()]
    unresolved = []
    for number, kind, stage, what, name, origin in events:
        task_number, item = BASELINE_EVENT.fullmatch(number).groups()
        if BASELINE_PR.fullmatch(origin):
            pull_request = " " + origin
        elif origin == task_number:
            pull_request = ""
        else:
            raise ValueError(f"{number}: 出どころは #<PR の番号> か {task_number} にしてください")
        identifier = index.get(task_number)
        if identifier is None:
            source, task = f"解決できない:{number}", f"解決できない:{task_number}"
        else:
            source, task = f"{identifier} の {item}{pull_request}", identifier
        fields = ("seed", class_key(name), name, kind, stage, what, source, task, BASELINE_CUTOFF)
        try:
            check_row("出来事", fields)
        except ValueError as error:
            raise ValueError(f"{number}: {error}") from None
        rows.append(("出来事", fields))
        if identifier is None:
            unresolved.append(format_row("出来事", fields))
    return rows, unresolved


def seed(source, log, checksums):
    contents = verify_baseline(source, checksums)
    if Path(log).exists() and any(kind == "出来事" and fields[0] == "seed" for kind, fields in read_log(log)):
        raise ValueError("seed は済んでいます。もう一度は流しません")
    rows, unresolved = seed_rows(parse_task_index(contents[BASELINE_INDEX]),
                                 parse_baseline_events(contents[BASELINE_RESULT]))
    append_rows(log, rows)
    return {"events": sum(kind == "出来事" for kind, _ in rows),
            "read": sum(kind == "読んだ" for kind, _ in rows),
            "unresolved": unresolved}


def cli(arguments):
    result = subprocess.run(["multica", *arguments], capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise ValueError(f"Multica の読み取りに失敗しました: {' '.join(arguments[:3])}")
    return result.stdout


def cli_json(arguments):
    return json.loads(cli([*arguments, "--output", "json"]))


def download_attachment(attachment, scratch):
    folder = tempfile.mkdtemp(dir=scratch)
    cli(["attachment", "download", attachment, "-o", folder])
    files = list(Path(folder).iterdir())
    if len(files) != 1 or files[0].is_symlink() or not files[0].is_file():
        raise ValueError("添付を 1 つのファイルとして読めませんでした")
    try:
        return files[0].read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        raise ValueError("記録が UTF-8 ではありません") from None


def collect_copies(task, writer, allowed, scratch):
    comments = cli_json(["issue", "comment", "list", task, "--full"])
    if not isinstance(comments, list):
        raise ValueError("コメントの一覧を読めませんでした")
    rows, used, skipped = [], 0, []
    for comment in sorted(comments, key=lambda item: (item["created_at"], item["id"])):
        for attachment in comment.get("attachments") or []:
            if attachment.get("filename") != LOG_ATTACHMENT:
                continue
            where = {"task": task, "comment": comment["id"], "attachment": attachment["id"]}
            if comment.get("author_id") != writer:
                skipped.append({**where, "reason": "書き手が決めた書き手ではありません"})
            elif UUID.fullmatch(attachment["id"]) is None:
                skipped.append({**where, "reason": "添付の ID の形が違います"})
            else:
                try:
                    rows += parse_log(download_attachment(attachment["id"], scratch), allowed)
                except ValueError as error:
                    skipped.append({**where, "reason": str(error)})
                else:
                    used += 1
    return rows, used, skipped


def list_sweep_tasks(project):
    tasks = {}
    for status in TASK_STATUSES:
        offset = 0
        while True:
            page = cli_json(["issue", "list", "--project", project, "--status", status,
                             "--metadata", "improve_log=true", "--limit", str(PAGE_SIZE), "--offset", str(offset)])
            batch = page["issues"]
            for task in batch:
                if task.get("project_id") == project and (task.get("metadata") or {}).get("improve_log") is True:
                    tasks[task["id"]] = task
            if not page.get("has_more") or not batch:
                break
            offset += len(batch)
    return sorted(tasks.values(), key=lambda task: (task["created_at"], task["id"]))


def write_copy(path, rows):
    data = "".join(format_row(kind, fields) + "\n" for kind, fields in rows).encode("utf-8")
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        if os.write(descriptor, data) != len(data):
            raise OSError("記録を最後まで書けませんでした")
    finally:
        os.close(descriptor)


def logs(project, store, watcher, sweep_agent, out):
    task = cli_json(["issue", "get", store])
    if task.get("project_id") != project or (task.get("metadata") or {}).get("improve_store") is not True:
        raise ValueError("記録のタスクが、このプロジェクトの improve_store=true のタスクではありません")
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    skipped = []
    with tempfile.TemporaryDirectory(dir=out) as scratch:
        watcher_rows, watcher_used, lost = collect_copies(store, watcher, None, scratch)
        skipped += lost
        sweep_rows, sweep_used = [], 0
        for sweep_task in list_sweep_tasks(project):
            rows, used, lost = collect_copies(sweep_task["id"], sweep_agent, SWEEP_KINDS, scratch)
            sweep_rows += rows
            sweep_used += used
            skipped += lost
    write_copy(out / "watcher.tsv", watcher_rows)
    write_copy(out / "sweep.tsv", sweep_rows)
    return {"watcher": {"file": str(out / "watcher.tsv"), "attachments": watcher_used, "rows": len(watcher_rows)},
            "sweep": {"file": str(out / "sweep.tsv"), "attachments": sweep_used, "rows": len(sweep_rows)},
            "skipped": skipped}


def parse_time(value):
    return datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ")


def load_logs(watcher, sweep):
    try:
        watcher_rows = read_log(watcher)
    except ValueError as error:
        raise ValueError(f"見張りの記録 {watcher}: {error}") from None
    try:
        sweep_rows = read_log(sweep, SWEEP_KINDS) if sweep is not None else []
    except ValueError as error:
        raise ValueError(f"掃除の記録 {sweep}: {error}") from None
    return watcher_rows, sweep_rows


def read_times(rows):
    times = {}
    for kind, fields in rows:
        if kind == "読んだ" and (fields[1] not in times or fields[2] < times[fields[1]]):
            times[fields[1]] = fields[2]
    return times


def event_time(event_kind, task, own, times):
    return own if event_kind == STOP_KIND or task not in times else times[task]


def window_start(at):
    return (parse_time(at) - timedelta(days=WINDOW_DAYS)).strftime("%Y-%m-%dT%H:%M:%SZ")


def task_order(identifier):
    prefix, _, number = identifier.rpartition("-")
    return prefix, int(number) if number.isdigit() else 0, identifier


def read_snapshot(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except ValueError:
        raise ValueError("タスクの一覧を JSON として読めません") from None
    tasks = data.get("tasks") if isinstance(data, dict) else None
    if not isinstance(tasks, list):
        raise ValueError("タスクの一覧の tasks が配列ではありません")
    for index, task in enumerate(tasks, start=1):
        problem = None
        if not isinstance(task, dict):
            problem = "オブジェクトではありません"
        elif not isinstance(task.get("identifier"), str) or TASK_IDENTIFIER.fullmatch(task["identifier"]) is None:
            problem = "identifier が識別子の形ではありません"
        elif task.get("status") not in TASK_STATUSES:
            problem = "status が決まった値ではありません"
        elif not isinstance(task.get("class"), str) or CLASS_KEY.fullmatch(task["class"]) is None:
            problem = "class が類のキーの形ではありません"
        elif not isinstance(task.get("auto"), bool):
            problem = "auto が真偽値ではありません"
        else:
            closed = task.get("closed_at")
            if task["status"] in CLOSED_STATUSES and not isinstance(closed, str):
                problem = "閉じたタスクに closed_at がありません"
            elif closed is not None:
                try:
                    check_time(closed)
                except (TypeError, ValueError):
                    problem = "closed_at が時刻の形ではありません"
        if problem:
            raise ValueError(f"タスクの一覧の {index} 件目: {problem}")
    return tasks


def usage_percent(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    number = Decimal(str(value))
    return number if number.is_finite() and number >= 0 else None


def read_usage(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        week = usage_percent(data["claude"]["week"]["used_percent"])
        session = usage_percent(data["claude"]["session"]["used_percent"])
        codex = usage_percent(data["codex"]["week"]["used_percent"])
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return None, None, None
    return week, session, codex


def usage_field(value):
    return "不明" if value is None else format(min(value, Decimal(100)), "f")


def hold_back(usage):
    week, session, codex = read_usage(usage)
    reasons = []
    if week is None or session is None:
        reasons.append("Claude の使用率を読めない")
    else:
        if week >= HIGH_USAGE:
            reasons.append("Claude の週の使用率が 80% 以上")
        if session >= HIGH_USAGE:
            reasons.append("Claude の 5 時間の枠が 80% 以上")
    if codex is None:
        reasons.append("Codex の使用率を読めない")
    else:
        if codex >= HIGH_USAGE:
            reasons.append("Codex の週の使用率が 80% 以上")
    claude = None if week is None or session is None else max(week, session)
    return "、".join(reasons), (usage_field(claude), usage_field(codex))


def previous_conclusions(rows):
    conclusions = {}
    for kind, fields in rows:
        if kind == "判定":
            conclusions[fields[1]] = fields[3]
        elif kind == "見送り":
            conclusions[fields[1]] = "見送り"
    return conclusions


def failed_attempts(sweep_rows):
    latest = {}
    for kind, fields in sweep_rows:
        if kind == "結果":
            latest[(fields[1], fields[2])] = fields[7]
    attempts = {}
    for (key, task), verdict in latest.items():
        if verdict == "外れ":
            attempts.setdefault(key, []).append(task)
    return {key: "、".join(sorted(tasks, key=task_order)) for key, tasks in attempts.items()}


def partial_tasks(rows, listed):
    made = {(fields[1], fields[2]) for kind, fields in rows if kind == "作った"}
    partial = {}
    for kind, fields in rows:
        if kind == "作りかけ" and (fields[1], fields[2]) not in made and fields[2] not in listed:
            partial[fields[2]] = fields[1]
    return partial


def select(watcher, sweep, snapshot, usage, at, pass_number):
    watcher_rows, sweep_rows = load_logs(watcher, sweep)
    rows = watcher_rows + sweep_rows
    times = read_times(rows)
    tasks = read_snapshot(snapshot)
    start = window_start(at)
    closed = {}
    for task in tasks:
        if task["status"] in CLOSED_STATUSES:
            closed[task["class"]] = max(closed.get(task["class"], ""), task["closed_at"])
    counts, names, seen = {}, {}, set()
    for kind, fields in rows:
        if kind != "出来事" or fields in seen:
            continue
        seen.add(fields)
        when = event_time(fields[3], fields[7], fields[8], times)
        if start <= when <= at and when > closed.get(fields[1], ""):
            counts[fields[1]] = counts.get(fields[1], 0) + 1
            names[fields[1]] = fields[2]
    listed = {task["identifier"] for task in tasks}
    partial = partial_tasks(watcher_rows, listed)
    open_by_class = {}
    for task in tasks:
        if task["status"] in OPEN_STATUSES:
            open_by_class.setdefault(task["class"], []).append(task["identifier"])
    for identifier, key in partial.items():
        open_by_class.setdefault(key, []).append(identifier)
    used = len({task["identifier"] for task in tasks if task["status"] in OPEN_STATUSES and task["auto"]}
               | set(partial))
    reason, shown = hold_back(usage)
    previous = previous_conclusions(watcher_rows)
    tried = failed_attempts(sweep_rows)
    classes, output = [], []
    for key in sorted(counts, key=lambda item: (-counts[item], item)):
        number = counts[key]
        entry = {"key": key, "name": names[key], "count": number, "tried": tried.get(key, "なし")}
        if number == 1:
            conclusion = "作らない:1回だけ"
        elif key in open_by_class:
            conclusion = "作らない:開いたタスク " + sorted(open_by_class[key], key=task_order)[0]
        elif used >= AUTO_LIMIT:
            conclusion = "作らない:上限"
        elif reason:
            conclusion = "見送り"
            entry["reason"] = reason
        else:
            used += 1
            conclusion = "作る"
        entry["conclusion"] = conclusion
        classes.append(entry)
        if previous.get(key) != conclusion:
            if conclusion == "見送り":
                output.append(format_row("見送り", (str(pass_number), key, reason, *shown)))
            else:
                output.append(format_row("判定", (str(pass_number), key, str(number), conclusion, entry["tried"])))
    recurring = sum(item["count"] >= 2 for item in classes)
    events = sum(counts.values())
    return {"at": at, "pass": pass_number, "window": {"from": start, "to": at}, "classes": classes, "rows": output,
            "summary": {"events": events, "classes": len(classes), "recurring": recurring,
                        "once": len(classes) - recurring, "repeats": events - len(classes)}}


def classify(watcher, sweep, at):
    watcher_rows, sweep_rows = load_logs(watcher, sweep)
    times = read_times(watcher_rows + sweep_rows)
    start = window_start(at)
    pending, seen = [], set()
    for kind, fields in watcher_rows:
        if kind == "未分類" and fields[2] not in seen:
            seen.add(fields[2])
            if start <= event_time(fields[1], fields[3], fields[4], times) <= at:
                pending.append(fields)
    classified = {}
    problems = []
    for kind, fields in sweep_rows:
        if kind not in ("出来事", "数えない"):
            continue
        origin = fields[6] if kind == "出来事" else fields[3]
        if fields[0] != "掃除":
            problems.append(f"{origin}: 掃除の行の書いたものが 掃除 ではありません")
        elif kind == "数えない" and fields[1] not in SWEEP_NOT_COUNTED_REASONS:
            problems.append(f"{origin}: 掃除が選べない理由です: {fields[1]}")
        classified.setdefault(origin, []).append((kind, fields))
    known = {fields[1] for kind, fields in watcher_rows if kind == "出来事"}
    counted = not_counted = 0
    missing = []
    for fields in pending:
        found = classified.get(fields[2], [])
        if not found:
            missing.append(fields[2])
        elif len(found) > 1:
            problems.append(f"{fields[2]}: 分類の行が 2 つ以上あります")
        elif found[0][0] == "数えない":
            not_counted += 1
        else:
            event = found[0][1]
            if (event[3], event[7], event[8]) != (fields[1], fields[3], fields[4]):
                problems.append(f"{fields[2]}: 種類・タスク・時刻が未分類の行と違います")
            elif not event[2].endswith(SWEEP_CLASS_SUFFIX) and event[1] not in known:
                problems.append(f"{fields[2]}: 類の名前は、すでにある類の名前か「何をしなかったか」の形（{SWEEP_CLASS_SUFFIX}で終わる）にしてください")
            else:
                counted += 1
    if missing:
        problems.insert(0, "分類の行がない未分類があります: " + "、".join(missing))
    if problems:
        raise ValueError("\n".join(problems))
    return {"unclassified": len(pending), "counted": counted, "not_counted": not_counted}


def drift_pairs(repository, files):
    pairs = []
    for name, content in files:
        for match in DRIFT_COMMAND.finditer(content):
            path = match.group(1).rstrip(".:")
            if (not path or path.startswith(("-", "/")) or ".." in path.split("/")
                    or not ("/" in path or path.endswith((".sh", ".py")))):
                continue
            if (name, path) not in pairs:
                pairs.append((path, name))
    return [pair for pair in pairs if not (Path(repository) / pair[0]).exists()]


def read_skill(skill):
    data = cli_json(["skill", "get", skill, "--with-content"])
    if not isinstance(data, dict) or not isinstance(data.get("content"), str) or not isinstance(data.get("name"), str):
        raise ValueError("検証のスキルを読めませんでした")
    files = [file["content"] for file in data.get("files") or [] if isinstance(file.get("content"), str)]
    return "スキル " + data["name"], "\n".join([data["content"], *files])


def drift(repository, skill, sweep_id, previous, sweep, at, out):
    files = []
    for name in DRIFT_SOURCES:
        try:
            files.append((name, (Path(repository) / name).read_text(encoding="utf-8")))
        except OSError:
            raise ValueError(f"{name} を読めません") from None
    files.append(read_skill(skill))
    _, sweep_rows = load_logs(os.devnull, sweep)
    before = {fields[1:] for kind, fields in sweep_rows if kind == "ずれ" and fields[0] == previous}
    gaps = drift_pairs(repository, files)
    rows = []
    added = 0
    for path, name in gaps:
        rows.append(("ずれ", (sweep_id, path, name)))
        if (path, name) not in before:
            added += 1
            rows.append(("出来事", ("掃除", class_key(DRIFT_CLASS), DRIFT_CLASS, "検証の手順のずれ", "検証",
                                  f"{path} が {name} に書かれているが、リポジトリにない", f"{name} の {path}",
                                  sweep_id, at)))
    for kind, fields in rows:
        check_row(kind, fields)
    if out is not None:
        append_rows(out, rows)
    return {"gaps": len(gaps), "added": added, "rows": [format_row(kind, fields) for kind, fields in rows]}


def read_improve_tasks(path):
    tasks = read_snapshot(path)
    for task in tasks:
        label = task["identifier"]
        created = task.get("created_at")
        if created is not None:
            try:
                check_time(created)
            except (TypeError, ValueError):
                raise ValueError(f"タスクの一覧の {label}: created_at が時刻の形ではありません") from None
        comments = task.get("comments", [])
        if not isinstance(comments, list):
            raise ValueError(f"タスクの一覧の {label}: comments が配列ではありません")
        for comment in comments:
            if (not isinstance(comment, dict) or not isinstance(comment.get("id"), str)
                    or not isinstance(comment.get("author_type"), str)
                    or not isinstance(comment.get("author_id"), str) or not isinstance(comment.get("content"), str)):
                raise ValueError(f"タスクの一覧の {label}: comments の要素に id・author_type・author_id・content が要ります")
    return tasks


def class_judgement(task, planner):
    found = None
    for comment in task.get("comments", []):
        if comment["author_type"] != "member" and comment["author_id"] != planner:
            continue
        for line in comment["content"].splitlines():
            matched = CLASS_JUDGEMENT_LINE.fullmatch(line.strip())
            if matched:
                found = (matched.group(1) if matched.group(1) in ("正しい", "誤検出") else "未判定", comment["id"])
    return found or ("未判定", "-")


def window_rate(hit_tasks, read, start, end):
    members = {task for task, when in read.items() if start <= parse_time(when) < end}
    return len(members & hit_tasks), len(members)


def ratio_text(hits, total):
    return "-" if total == 0 else format((Decimal(hits) / Decimal(total)).quantize(Decimal("0.0001")), "f")


def results(watcher, sweep, snapshot, planner, sweep_id, at, out):
    watcher_rows, sweep_rows = load_logs(watcher, sweep)
    rows = watcher_rows + sweep_rows
    read = read_times(rows)
    tasks = read_improve_tasks(snapshot)
    hit_tasks = {}
    for kind, fields in rows:
        if kind == "出来事":
            hit_tasks.setdefault(fields[1], set()).add(fields[7])
    judged, evaluated = {}, {}
    for kind, fields in sweep_rows:
        if kind == "類の判定":
            judged[fields[2]] = fields[3]
        elif kind == "結果":
            evaluated[(fields[1], fields[2])] = fields
    now = parse_time(at)
    output, report = [], []
    for task in sorted(tasks, key=lambda item: task_order(item["identifier"])):
        identifier, key = task["identifier"], task["class"]
        verdict, comment = class_judgement(task, planner)
        entry = {"task": identifier, "class": key, "judgement": verdict}
        if judged.get(identifier) != verdict:
            output.append(("類の判定", (sweep_id, key, identifier, verdict, comment)))
        if verdict == "正しい" and task["status"] == "done":
            created, closed = task.get("created_at"), task["closed_at"]
            if created is None:
                raise ValueError(f"タスクの一覧の {identifier}: 手当てを見るには created_at が要ります")
            created_at, closed_at = parse_time(created), parse_time(closed)
            span = timedelta(days=WINDOW_DAYS)
            before = window_rate(hit_tasks.get(key, set()), read, created_at - span, created_at)
            after = window_rate(hit_tasks.get(key, set()), read, closed_at, closed_at + span)
            if now < closed_at + span or before[1] < RESULT_MINIMUM or after[1] < RESULT_MINIMUM:
                outcome = "まだ"
            else:
                outcome = "当たり" if after[0] * before[1] < before[0] * after[1] else "外れ"
            numbers = (ratio_text(*before), str(before[1]), ratio_text(*after), str(after[1]))
            entry["result"] = outcome
            entry["before"], entry["after"] = list(before), list(after)
            prior = evaluated.get((key, identifier))
            if prior is None or prior[3:7] != numbers or prior[7] not in (outcome, "保留"):
                output.append(("結果", (sweep_id, key, identifier, *numbers, outcome, "")))
        report.append(entry)
    for kind, fields in output:
        check_row(kind, fields)
    if out is not None:
        append_rows(out, output)
    return {"at": at, "sweep": sweep_id, "tasks": report, "rows": [format_row(kind, fields) for kind, fields in output]}


def rate(numerator, denominator):
    return None if denominator == 0 else round(numerator / denominator, 4)


def hits(sweep):
    _, sweep_rows = load_logs(os.devnull, sweep)
    judged, evaluated = {}, {}
    for kind, fields in sweep_rows:
        if kind == "類の判定":
            judged[fields[2]] = fields[3]
        elif kind == "結果":
            evaluated[fields[2]] = fields
    counted = {name: sum(value == name for value in judged.values()) for name in CLASS_VERDICTS}
    verdicts = {}
    for fields in evaluated.values():
        verdict = "保留" if fields[7] in ("当たり", "外れ") and not fields[8] else fields[7]
        verdicts[verdict] = verdicts.get(verdict, 0) + 1
    hit, miss = verdicts.get("当たり", 0), verdicts.get("外れ", 0)
    return {"class": {"correct": counted["正しい"], "false_alarm": counted["誤検出"], "undetermined": counted["未判定"],
                      "rate": rate(counted["正しい"], counted["正しい"] + counted["誤検出"])},
            "treatment": {"hit": hit, "miss": miss, "not_yet": verdicts.get("まだ", 0),
                          "pending": verdicts.get("保留", 0), "rate": rate(hit, hit + miss)}}


def uuid_argument(value):
    if UUID.fullmatch(value) is None:
        raise argparse.ArgumentTypeError("ID は小文字の UUID にしてください")
    return value


def time_argument(value):
    try:
        check_time(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError(str(error)) from None
    return value


def pass_argument(value):
    if PASS_NUMBER.fullmatch(value) is None:
        raise argparse.ArgumentTypeError("パスは 1 以上の整数にしてください")
    return int(value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    keyer = subparsers.add_parser("key", help="類の名前から類のキーを決めて出す")
    keyer.add_argument("name")
    measurer = subparsers.add_parser("harness", help="コミットのハーネスの量を数えて JSON で出す")
    measurer.add_argument("--commit", required=True)
    measurer.add_argument("--repository", type=Path, default=Path("."), help="原本のリポジトリ（既定は現在の場所）")
    seeder = subparsers.add_parser("seed", help="フェーズ 1 の基準値を判断の記録に入れる")
    seeder.add_argument("--source", type=Path, required=True, help="基準値の 3 つのファイルを置いたディレクトリ")
    seeder.add_argument("--log", type=Path, required=True, help="足す先の improve-log.tsv")
    seeder.add_argument("--checksums", type=Path, help="SHA-256 の一覧（テスト用。見張りは渡さない）")
    collector = subparsers.add_parser("logs", help="記録のタスクと掃除のタスクの写しを、書き手を検証して集める")
    collector.add_argument("--project", required=True, type=uuid_argument)
    collector.add_argument("--store", required=True, type=uuid_argument, help="記録のタスク")
    collector.add_argument("--watcher", required=True, type=uuid_argument, help="見張りのアカウントの ID")
    collector.add_argument("--sweep-agent", required=True, type=uuid_argument, help="掃除の担当のエージェントの ID")
    collector.add_argument("--out", type=Path, required=True, help="写しを置くディレクトリ")
    selector = subparsers.add_parser("select", help="窓の中の出来事を類ごとに数え、作る・作らない・見送りを決める")
    selector.add_argument("--watcher", type=Path, required=True, help="見張りの記録（seed の行を含む）")
    selector.add_argument("--sweep", type=Path, help="掃除の記録の写し")
    selector.add_argument("--snapshot", type=Path, required=True, help="改善のタスクの一覧（JSON）")
    selector.add_argument("--usage", type=Path, required=True, help="squad-usage-read の出力（JSON）")
    selector.add_argument("--at", type=time_argument, required=True, help="判定の時刻")
    selector.add_argument("--pass", dest="pass_number", type=pass_argument, required=True, help="パスの番号")
    classifier = subparsers.add_parser("classify", help="窓の中の未分類に、分類の行がそろっているかを検証する")
    classifier.add_argument("--watcher", type=Path, required=True)
    classifier.add_argument("--sweep", type=Path, help="掃除の記録（分類の行を含む）")
    classifier.add_argument("--at", type=time_argument, required=True, help="判定の時刻")
    drifter = subparsers.add_parser("drift", help="手順に書かれたパスのうち、リポジトリにないものを出す")
    drifter.add_argument("--repository", type=Path, default=Path("."), help="原本のリポジトリ（既定は現在の場所）")
    drifter.add_argument("--skill", required=True, type=uuid_argument, help="検証のスキルの ID")
    drifter.add_argument("--sweep-id", required=True, help="この掃除の実行のタスク")
    drifter.add_argument("--previous", help="前の掃除の実行のタスク（初めてなら省く）")
    drifter.add_argument("--sweep", type=Path, help="掃除の記録の写し（前のずれを読む）")
    drifter.add_argument("--at", type=time_argument, required=True, help="この掃除の時刻")
    drifter.add_argument("--out", type=Path, help="出した行を足す先")
    resulter = subparsers.add_parser("results", help="改善のタスクごとに類の判定と、手当ての前後の率を出す")
    resulter.add_argument("--watcher", type=Path, required=True, help="見張りの記録（seed の行を含む）")
    resulter.add_argument("--sweep", type=Path, help="掃除の記録の写し（前の判定と結果を読む）")
    resulter.add_argument("--snapshot", type=Path, required=True, help="改善のタスクの一覧（JSON。コメントと created_at を含む）")
    resulter.add_argument("--planner", required=True, type=uuid_argument, help="要件を決める役のエージェントの ID")
    resulter.add_argument("--sweep-id", required=True, help="この掃除の実行のタスク")
    resulter.add_argument("--at", type=time_argument, required=True, help="この掃除の時刻")
    resulter.add_argument("--out", type=Path, help="出した行を足す先")
    hitter = subparsers.add_parser("hits", help="類が当たっていた割合と、手当てが効いた割合を数える")
    hitter.add_argument("--sweep", type=Path, required=True, help="掃除の記録の写し")
    args = parser.parse_args()
    try:
        if args.command == "key":
            print(class_key(args.name))
        elif args.command == "seed":
            print(json.dumps(seed(args.source, args.log, load_checksums(args.checksums)),
                             ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "logs":
            print(json.dumps(logs(args.project, args.store, args.watcher, args.sweep_agent, args.out),
                             ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "select":
            result = select(args.watcher, args.sweep, args.snapshot, args.usage, args.at, args.pass_number)
            print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "classify":
            print(json.dumps(classify(args.watcher, args.sweep, args.at), ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "drift":
            result = drift(args.repository, args.skill, args.sweep_id, args.previous, args.sweep, args.at, args.out)
            print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "results":
            result = results(args.watcher, args.sweep, args.snapshot, args.planner, args.sweep_id, args.at, args.out)
            print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "hits":
            print(json.dumps(hits(args.sweep), ensure_ascii=False, sort_keys=True, indent=2))
        else:
            print(json.dumps(harness(args.repository, args.commit), ensure_ascii=False, sort_keys=True, indent=2))
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"エラー: {error}\n")
    except (KeyError, TypeError, AttributeError):
        parser.exit(1, "エラー: Multica の応答の形が想定と違います\n")


if __name__ == "__main__":
    main()
