#!/usr/bin/env python3
import argparse
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import unicodedata


FIELD = re.compile(r"[^\t\r\n]*")
PASS_NUMBER = re.compile(r"[1-9][0-9]*")
COUNT = re.compile(r"0|[1-9][0-9]*")
TIME = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z")
CLASS_KEY = re.compile(r"c[0-9a-f]{10}")
VERDICT = re.compile(r"作る|作らない:\S.*")

WRITERS = ("監視", "seed", "掃除")
_OLD_WRITER = "".join(chr(code) for code in (0x898B, 0x5F35, 0x308A))
NOT_COUNTED_REASONS = ("対処", "読めない", "誤りでない", "前からある", "その場限り", "外の障害")
CLASS_VERDICTS = ("正しい", "誤検出", "未判定")
RESULT_VERDICTS = ("当たり", "外れ", "まだ", "保留")

HARNESS_GROUPS = (
    ("ロールの指示", "common/agents/ の直下の .md（FORMAT を除く）、common/squad.md、common/autopilots.md"),
    ("共通スキル", "common/skills/ の下のすべて"),
    ("監視", "common/monitor/ の下のすべて"),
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

STORE_TITLE = "改善のループの記録"
REPOSITORY = "drecom/multica-squad-kit"
IMPROVE_PREFIX = "改善: "
CLASS_LINE = re.compile(r"^類のキー:[ \t]*(c[0-9a-f]{10})[ \t]*$", re.M)
PULL_REQUEST = re.compile(r"github\.com/" + re.escape(REPOSITORY) + r"/pull/([0-9]+)")
NO_CLASS = "c" + "0" * 10
LEVELS = ("禁止", "機械の判定", "動作の確認", "文")
SEARCH_LIMIT = 20
SEARCH_WORDS = 3
SEARCH_SPLIT = re.compile(r"[のをにはがでともへ、。,:：・()（）\s]+")
ORIGIN_LIMIT = 30
USAGE_TIMEOUT = 60
READ_ERRORS = (ValueError, OSError, subprocess.TimeoutExpired, KeyError, TypeError, AttributeError)
LOG_FILE = "improve-log.tsv"
STATE_FILE = "state.json"
LOCK_FILE = "lock"
COPY_HOURS = 24
STOP_HOURS = 24
RUN_LOOKBACK_HOURS = 24
STOP_SLACK = 120
LEADER_GROUP = "リーダー"
IMPLEMENT_GROUP = "実装・修正"
REVIEW_GROUP = "レビュー"
OTHER_GROUP = "その他"
ROLE_FILES = (
    (IMPLEMENT_GROUP, ("claude-implementer", "codex-implementer", "claude-fixer", "codex-fixer")),
    (REVIEW_GROUP, ("claude-code-reviewer", "codex-code-reviewer", "claude-ux-reviewer", "codex-ux-reviewer",
                    "claude-security-reviewer", "codex-security-reviewer",
                    "claude-performance-reviewer", "codex-performance-reviewer", "qa", "codex-qa",
                    "claude-principal", "codex-principal")),
)
ROLE_LINE = re.compile(r"^role:[ \t]*(.+)$", re.M)
LIST_MARK = re.compile(r"^(?:[-*][ \t]+)+")
MENTION = re.compile(r"\[@[^\]]*\]\(mention://[^)]*\)")
APPROVAL_WORD = "(?:承認(?:します|しました)?|マージ(?:して(?:ください)?|します|OK)?|OK|ok|LGTM|lgtm|お願いします|ありがとうございます)"
APPROVAL = re.compile(f"{APPROVAL_WORD}(?:[\\s、。.!！]*{APPROVAL_WORD})*[\\s、。.!！]*")
RECURRENCE_LINE = re.compile(r"同じ誤り:[ \t]*\S.*[0-9]+[ \t]*回目.*")
CHECK_FAILED = re.compile(r"見直し:[ \t]*できなかった")
CHECK_FIXED = re.compile(r"見直し:.*直したもの:[ \t]*(.*)")
BEFORE_CURSOR = re.compile(r'--before[ =]"?([^"\s]+)"?')
PICK_EVENTS = {
    "同じ誤りの再発": ("同じ誤りが修正のあとも出たと、リーダーが書いた", "修正で同じ誤りが直らなかった"),
    "照合ができなかった": ("push の前の照合ができなかったと書かれた", "push の前の照合をしなかった"),
}
OUTSIDE_REASONS = frozenset(("overloaded", "server_error", "billing_error", "authentication_failed",
                             "oauth_org_not_allowed", "account_on_hold", "verification_required",
                             "cloud_credential_error"))
STOP_REASONS = OUTSIDE_REASONS | frozenset(("rate_limit", "invalid_request", "model_not_found",
                                            "max_output_tokens", "max_turns", "unknown"))
UNKNOWN_REASON = "不明"

RESULT_MINIMUM = 5
CLASS_JUDGEMENT_LINE = re.compile(r"類の判定:[ \t]*(\S+)(?:[ \t].*)?")
DRIFT_CLASS = "検証の手順を、コードの変更に合わせて直さなかった"
DRIFT_KIND = "検証の手順のずれ"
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
            if kind in ("出来事", "数えない") and fields[:1] == [_OLD_WRITER]:
                fields[0] = "監視"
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
        return "ロールの指示", agent is not None
    for name, prefix in (("共通スキル", "common/skills/"), ("監視", "common/monitor/"),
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
        raise ValueError(f"{BASELINE_SECTION} のセクションがありません")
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
        raise ValueError("seed は済んでいます。もう一度は実行しません")
    rows, unresolved = seed_rows(parse_task_index(contents[BASELINE_INDEX]),
                                 parse_baseline_events(contents[BASELINE_RESULT]))
    append_rows(log, rows)
    return {"events": sum(kind == "出来事" for kind, _ in rows),
            "read": sum(kind == "読んだ" for kind, _ in rows),
            "unresolved": unresolved}


def cli_result(arguments):
    result = subprocess.run(["multica", *arguments], capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise ValueError(f"Multica の呼び出しに失敗しました: {' '.join(arguments[:3])}")
    return result.stdout, result.stderr


def cli(arguments):
    return cli_result(arguments)[0]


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


def marked(task, name, value):
    found = (task.get("metadata") or {}).get(name)
    return found is True if value == "true" else found == value


def list_tasks(project, statuses=(None,), metadata=None):
    tasks = {}
    for status in statuses:
        offset = 0
        while True:
            arguments = ["issue", "list", "--project", project]
            if status is not None:
                arguments += ["--status", status]
            if metadata is not None:
                arguments += ["--metadata", f"{metadata[0]}={metadata[1]}"]
            page = cli_json([*arguments, "--limit", str(PAGE_SIZE), "--offset", str(offset)])
            batch = page["issues"]
            for task in batch:
                if task.get("project_id") == project and (metadata is None or marked(task, *metadata)):
                    tasks[task["id"]] = task
            if not page.get("has_more") or not batch:
                break
            offset += len(batch)
    return sorted(tasks.values(), key=lambda task: (task["created_at"], task["id"]))


def list_sweep_tasks(project):
    return list_tasks(project, TASK_STATUSES, ("improve_log", "true"))


def write_copy(path, rows):
    data = "".join(format_row(kind, fields) + "\n" for kind, fields in rows).encode("utf-8")
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        if os.write(descriptor, data) != len(data):
            raise OSError("記録を最後まで書けませんでした")
    finally:
        os.close(descriptor)


def last_pass(rows, now):
    ends = [fields[2] for kind, fields in rows if kind == "範囲"]
    last = max(ends) if ends else None
    return {"last_pass": last, "stopped": last is None or hours_between(last, now) > STOP_HOURS}


def check_store(task, project, watcher):
    if (task.get("project_id") != project or task.get("title") != STORE_TITLE
            or not marked(task, "improve_store", "true") or task.get("creator_id") != watcher):
        raise ValueError("記録のタスクのプロジェクト・タイトル・improve_store=true・作り手を確認してください")


def logs(project, store, watcher, sweep_agent, out, now=None):
    check_store(cli_json(["issue", "get", store]), project, watcher)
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
            "skipped": skipped, **last_pass(watcher_rows, now or utc_now())}


def parse_time(value):
    return datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ")


def load_logs(watcher, sweep):
    try:
        watcher_rows = read_log(watcher)
    except ValueError as error:
        raise ValueError(f"監視の記録 {watcher}: {error}") from None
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
    return own if event_kind in (STOP_KIND, DRIFT_KIND) or task not in times else times[task]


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


NO_SESSION = object()


def usage_value(data, *path):
    try:
        for key in path:
            data = data[key]
    except (KeyError, TypeError):
        return None
    return usage_percent(data)


def claude_session(data):
    try:
        window = data["claude"]["session"]
    except (KeyError, TypeError):
        return None
    if window is None:
        return NO_SESSION
    return usage_value(window, "used_percent")


def parse_usage(text):
    try:
        data = json.loads(text)
    except ValueError:
        return None, None, None
    return usage_value(data, "claude", "week", "used_percent"), claude_session(data), usage_value(data, "codex", "week", "used_percent")


def read_usage(path):
    try:
        text = Path(path).read_text(encoding="utf-8")
    except (OSError, ValueError):
        return None, None, None
    return parse_usage(text)


def run_usage(command):
    try:
        result = subprocess.run(["bash", str(command)], capture_output=True, text=True, timeout=USAGE_TIMEOUT)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None, None, None
    return parse_usage(result.stdout) if result.returncode == 0 else (None, None, None)


def usage_field(value):
    return "不明" if value is None else format(min(value, Decimal(100)), "f")


def hold_back_values(week, session, codex):
    reasons = []
    if week is None or session is None:
        reasons.append("Claude の使用率を読めない")
    else:
        if week >= HIGH_USAGE:
            reasons.append("Claude の週の使用率が 80% 以上")
        if session is not NO_SESSION and session >= HIGH_USAGE:
            reasons.append("Claude の 5 時間の枠が 80% 以上")
    if codex is None:
        reasons.append("Codex の使用率を読めない")
    else:
        if codex >= HIGH_USAGE:
            reasons.append("Codex の週の使用率が 80% 以上")
    if week is None or session is None:
        claude = None
    else:
        claude = week if session is NO_SESSION else max(week, session)
    return "、".join(reasons), (usage_field(claude), usage_field(codex))


def hold_back(usage):
    return hold_back_values(*read_usage(usage))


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


def memo(function):
    cache = []

    def call():
        if not cache:
            cache.append(function())
        return cache[0]
    return call


def count_events(rows, times, closed, start, at):
    counts, names, events, seen = {}, {}, {}, set()
    for kind, fields in rows:
        if kind != "出来事":
            continue
        identity = drift_event_identity(fields) if fields[3] == DRIFT_KIND else fields
        if identity in seen:
            continue
        seen.add(identity)
        when = event_time(fields[3], fields[7], fields[8], times)
        if start <= when <= at and when > closed.get(fields[1], ""):
            counts[fields[1]] = counts.get(fields[1], 0) + 1
            names[fields[1]] = fields[2]
            events.setdefault(fields[1], []).append(fields)
    return counts, names, events


def decide(watcher_rows, other_rows, tasks, usage, tried, at, pass_number, full=True, partial=None, finish=False):
    rows = watcher_rows + other_rows
    times = read_times(rows)
    start = window_start(at)
    closed = {}
    for task in tasks:
        if task["status"] in CLOSED_STATUSES:
            closed[task["class"]] = max(closed.get(task["class"], ""), task["closed_at"])
    counts, names, events = count_events(rows, times, closed, start, at)
    if partial is None:
        partial = partial_tasks(watcher_rows, {task["identifier"] for task in tasks})
    unfinished = set(partial.values())
    open_by_class = {}
    for task in tasks:
        if task["status"] in OPEN_STATUSES:
            open_by_class.setdefault(task["class"], []).append(task["identifier"])
    if not finish:
        for identifier, key in partial.items():
            open_by_class.setdefault(key, []).append(identifier)
    used = len({task["identifier"] for task in tasks if task["status"] in OPEN_STATUSES and task["auto"]}
               | set(partial))
    previous = previous_conclusions(watcher_rows)
    classes, output = [], []
    for key in sorted(counts, key=lambda item: (-counts[item], item)):
        number = counts[key]
        entry = {"key": key, "name": names[key], "count": number}
        shown = None
        if number == 1:
            conclusion = "作らない:1回だけ"
        elif key in open_by_class:
            conclusion = "作らない:開いたタスク " + sorted(open_by_class[key], key=task_order)[0]
        elif used - (finish and key in unfinished) >= AUTO_LIMIT:
            conclusion = "作らない:上限"
        else:
            reason, shown = hold_back_values(*usage())
            if reason:
                conclusion = "見送り"
                entry["reason"] = reason
            else:
                used += not (finish and key in unfinished)
                conclusion = "作る"
        entry["conclusion"] = conclusion
        classes.append(entry)
        changed = previous.get(key) != conclusion
        if full or changed:
            entry["tried"] = tried(key)
        if changed:
            if conclusion == "見送り":
                output.append(("見送り", (str(pass_number), key, entry["reason"], *shown)))
            else:
                output.append(("判定", (str(pass_number), key, str(number), conclusion, entry["tried"])))
    recurring = sum(item["count"] >= 2 for item in classes)
    total = sum(counts.values())
    result = {"at": at, "pass": pass_number, "window": {"from": start, "to": at}, "classes": classes, "rows": output,
              "summary": {"events": total, "classes": len(classes), "recurring": recurring,
                          "once": len(classes) - recurring, "repeats": total - len(classes)}}
    return result, events


def select(watcher, sweep, snapshot, usage, at, pass_number):
    watcher_rows, sweep_rows = load_logs(watcher, sweep)
    values = memo(lambda: read_usage(usage))
    attempts = failed_attempts(sweep_rows)
    result, _ = decide(watcher_rows, sweep_rows, read_snapshot(snapshot), values,
                       lambda key: attempts.get(key, "なし"), at, pass_number)
    result["rows"] = [format_row(kind, fields) for kind, fields in result["rows"]]
    return result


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
        if kind == "出来事" and fields[3] == DRIFT_KIND:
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
            if (path, name) not in pairs:
                pairs.append((path, name))
    return [pair for pair in pairs if not (Path(repository) / pair[0]).exists()]


def read_skill(skill):
    data = cli_json(["skill", "get", skill, "--with-content"])
    if not isinstance(data, dict) or not isinstance(data.get("content"), str) or not isinstance(data.get("name"), str):
        raise ValueError("検証のスキルを読めませんでした")
    files = [file["content"] for file in data.get("files") or [] if isinstance(file.get("content"), str)]
    return "スキル " + data["name"], "\n".join([data["content"], *files])


def drift_source(path, name):
    return f"{name} の {path}"


def drift_event_identity(fields):
    return fields[7], fields[6]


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
            rows.append(("出来事", ("掃除", class_key(DRIFT_CLASS), DRIFT_CLASS, DRIFT_KIND, "検証",
                                  f"{path} が {name} に書かれているが、リポジトリにない", drift_source(path, name),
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


def class_judgement(task, planners):
    found = None
    for comment in task.get("comments", []):
        if comment["author_type"] != "member" and comment["author_id"] not in planners:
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


def results(watcher, sweep, snapshot, planners, sweep_id, at, out):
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
        verdict, comment = class_judgement(task, planners)
        entry = {"task": identifier, "class": key, "judgement": verdict}
        if judged.get(identifier) != verdict:
            output.append(("類の判定", (sweep_id, key, identifier, verdict, comment)))
        if verdict == "正しい" and task["status"] == "done":
            created, closed = task.get("created_at"), task["closed_at"]
            if created is None:
                raise ValueError(f"タスクの一覧の {identifier}: 対策を見るには created_at が要ります")
            created_at, closed_at = parse_time(created), parse_time(closed)
            span = timedelta(days=WINDOW_DAYS)
            before = window_rate(hit_tasks.get(key, set()), read, created_at - span, created_at)
            after = window_rate(hit_tasks.get(key, set()), read, closed_at, closed_at + span)
            reason = ""
            if now < closed_at + span or before[1] < RESULT_MINIMUM or after[1] < RESULT_MINIMUM:
                outcome = "まだ"
            elif before[0] == 0:
                outcome, reason = "保留", "比較できない: 対策の前に再発が 0 件で、前後を比べられない"
            else:
                outcome = "当たり" if after[0] * before[1] < before[0] * after[1] else "外れ"
            numbers = (ratio_text(*before), str(before[1]), ratio_text(*after), str(after[1]))
            entry["result"] = "比較できない" if reason else outcome
            if reason:
                entry["reason"] = reason
            entry["before"], entry["after"] = list(before), list(after)
            prior = evaluated.get((key, identifier))
            if prior is None or prior[3:7] != numbers or prior[7] not in (outcome, "保留"):
                output.append(("結果", (sweep_id, key, identifier, *numbers, outcome, reason)))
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


def utc_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def iso_time(value):
    moment = datetime.fromisoformat(value)
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=timezone.utc)
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def hours_between(earlier, later):
    return (parse_time(later) - parse_time(earlier)).total_seconds() / 3600


def agent_groups():
    root = Path(__file__).resolve().parent.parent / "common" / "agents"
    groups = {}
    for group, names in ROLE_FILES:
        for name in names:
            match = ROLE_LINE.search((root / f"{name}.md").read_text(encoding="utf-8"))
            if match is None:
                raise ValueError(f"common/agents/{name}.md に role: の行がありません")
            groups[match.group(1).strip()] = group
    return groups


def squad_roster(squad):
    info = cli_json(["squad", "get", squad])
    members = cli_json(["squad", "member", "list", squad])
    groups = agent_groups()
    leader = info["leader_id"]
    roster = {leader: LEADER_GROUP}
    for member in members:
        if member["member_type"] == "agent" and member["member_id"] != leader:
            roster[member["member_id"]] = groups.get(member["role"], OTHER_GROUP)
    return roster


def take_lock(state):
    descriptor = os.open(state / LOCK_FILE, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(descriptor)
        return None
    return descriptor


def read_state(state):
    path = state / STATE_FILE
    if not path.exists():
        return None
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("store"), str) or not isinstance(data.get("watcher"), str):
        raise ValueError(f"{path} の形が違います。状態のディレクトリを作り直してください")
    return data


def write_state(state, data):
    path = state / STATE_FILE
    temporary = state / (STATE_FILE + ".tmp")
    descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.write(descriptor, json.dumps(data, ensure_ascii=False, sort_keys=True).encode("utf-8"))
        os.fsync(descriptor)
    finally:
        os.close(descriptor)
    os.replace(temporary, path)


def download_baseline(task, scratch):
    comments = cli_json(["issue", "comment", "list", task, "--full"])
    folder = Path(tempfile.mkdtemp(dir=scratch))
    found = {}
    for comment in sorted(comments, key=lambda item: (item["created_at"], item["id"])):
        for attachment in comment.get("attachments") or []:
            name = attachment.get("filename")
            if name in BASELINE_CHECKSUMS and UUID.fullmatch(attachment["id"]) is not None:
                found[name] = attachment["id"]
    for name, attachment in found.items():
        (folder / name).write_text(download_attachment(attachment, scratch), encoding="utf-8")
    return folder


def seed_from(baseline_task, scratch, log):
    if baseline_task is None:
        raise ValueError("記録を作るには --baseline-task（基準値の添付があるタスク）が要ります")
    seed(download_baseline(baseline_task, scratch), log, dict(BASELINE_CHECKSUMS))


def start(args, state, scratch):
    log = state / LOG_FILE
    data = read_state(state)
    if data is not None and (data["watcher"] != args.watcher or (args.store is not None and data["store"] != args.store)):
        raise ValueError("保存した記録のタスクまたは監視の ID が設定と違います")
    if log.exists():
        if data is None:
            raise ValueError(f"{log} があるのに {STATE_FILE} がありません。2 つを消して、記録のタスクの写しから立て直してください")
        return data, read_log(log), False
    staged = Path(scratch) / LOG_FILE
    if data is None:
        if args.store is None:
            if any(task.get("title") == STORE_TITLE and task.get("creator_id") == args.watcher
                   for task in list_tasks(args.project, metadata=("improve_store", "true"))):
                raise ValueError("既存の記録のタスクを --store で指定してください")
            seed_from(args.baseline_task, scratch, staged)
            created = cli_json(["issue", "create", "--project", args.project, "--status", "backlog", "--title", STORE_TITLE])
            task = cli_json(["issue", "get", created["id"]])
            if task.get("creator_id") != args.watcher:
                raise ValueError("記録のタスクの作り手が --watcher の ID と違います")
            cli(["issue", "metadata", "set", created["id"], "--key", "improve_store", "--value", "true"])
            store = created["id"]
            rebuilt = False
        else:
            store = args.store
            rebuilt = True
        data = {"store": store, "watcher": args.watcher, "copy_time": None, "copy_rows": 0, "read": []}
    else:
        rebuilt = True
    if rebuilt:
        check_store(cli_json(["issue", "get", data["store"]]), args.project, args.watcher)
        copies, _, _ = collect_copies(data["store"], data["watcher"], None, scratch)
        unique = list(dict.fromkeys(copies))
        if unique:
            write_copy(staged, unique)
        else:
            seed_from(args.baseline_task, scratch, staged)
        data["copy_rows"] = len(unique)
        data["copy_time"] = None
    rows = read_log(staged)
    write_state(state, data)
    os.replace(staged, log)
    return data, rows, rebuilt


def cursor_from(rows):
    ends = [fields[2] for kind, fields in rows if kind == "範囲"]
    return max(ends) if ends else BASELINE_CUTOFF


def pass_count(rows):
    return sum(kind == "範囲" for kind, _ in rows) + 1


def recorded_sources(rows):
    sources = set()
    for kind, fields in rows:
        if kind == "出来事":
            sources.add((kind, fields[3], fields[6]))
        elif kind == "未分類":
            sources.add((kind, fields[2]))
        elif kind == "数えない":
            sources.add((kind, fields[3]))
    return sources


def event_row(name, kind, group, what, source, task, time):
    return ("出来事", ("監視", class_key(name), name, kind, group, what, source, task, time))


def comment_lines(content):
    lines, fenced = [], False
    for line in content.splitlines():
        text = line.strip()
        if text.startswith("```"):
            fenced = not fenced
        elif not fenced:
            lines.append(LIST_MARK.sub("", text))
    return lines


def comment_picks(group, comment):
    if comment.get("author_type") == "member":
        text = MENTION.sub("", comment.get("content") or "").strip()
        return [] if not text or APPROVAL.fullmatch(text) else [("未分類", "人間の訂正と好み")]
    lines = comment_lines(comment.get("content") or "")
    picks = []
    if group == LEADER_GROUP:
        if any(RECURRENCE_LINE.fullmatch(line) for line in lines):
            picks.append(("出来事", "同じ誤りの再発"))
        if any(line.startswith("修正の依頼:") for line in lines):
            picks.append(("未分類", "差し戻し"))
    elif group == IMPLEMENT_GROUP:
        if any(CHECK_FAILED.match(line) for line in lines):
            picks.append(("出来事", "照合ができなかった"))
        if any(fixed_check(line) for line in lines):
            picks.append(("未分類", "照合で直したもの"))
    elif group == REVIEW_GROUP:
        if any(line.startswith(("❌", "⚠️")) for line in lines):
            picks.append(("未分類", "差し戻し"))
    return picks


def fixed_check(line):
    match = CHECK_FIXED.fullmatch(line)
    return match is not None and match.group(1).strip().rstrip("。.") not in ("", "なし")


def read_finished_tasks(project, roster, start, end, pass_number, rows):
    read = {fields[1] for kind, fields in rows if kind == "読んだ"}
    seen = recorded_sources(rows)
    new_rows, tasks = [], 0
    for status in CLOSED_STATUSES:
        offset = 0
        while True:
            page = cli_json(["issue", "list", "--project", project, "--status", status, "--limit", str(PAGE_SIZE),
                             "--offset", str(offset), "--updated-since", start, "--updated-until", end])
            batch = page["issues"]
            for task in batch:
                identifier = task["identifier"]
                if task.get("project_id") != project or identifier in read:
                    continue
                if (task.get("metadata") or {}).get("improve_log") is True:
                    continue
                read.add(identifier)
                tasks += 1
                time = iso_time(task["updated_at"])
                new_rows.append(("読んだ", (str(pass_number), identifier, time)))
                comments = cli_json(["issue", "comment", "list", task["id"], "--full"])
                for comment in sorted(comments, key=lambda item: (item["created_at"], item["id"])):
                    group = roster.get(comment.get("author_id")) if comment.get("author_type") == "agent" else None
                    if comment.get("author_type") != "member" and group is None:
                        continue
                    for kind, name in comment_picks(group, comment):
                        if kind == "出来事":
                            key = (kind, name, comment["id"])
                            what, class_name = PICK_EVENTS[name]
                            row = event_row(class_name, name, group, what, comment["id"], identifier, time)
                        else:
                            key = (kind, comment["id"])
                            row = ("未分類", (str(pass_number), name, comment["id"], identifier, time))
                        if key not in seen:
                            seen.add(key)
                            new_rows.append(row)
            if not page.get("has_more") or not batch:
                break
            offset += len(batch)
    return new_rows, tasks


def agent_runs(agent, floor):
    runs, before = [], None
    while True:
        arguments = ["agent", "tasks", agent, "--limit", "200", "--output", "json"]
        if before is not None:
            arguments += ["--before", before]
        output, notice = cli_result(arguments)
        page = json.loads(output)
        runs += page
        more = BEFORE_CURSOR.search(notice)
        if not page or more is None or min(run["created_at"] for run in page) < floor:
            return runs
        before = more.group(1)


def stop_directory(home):
    return Path(os.environ.get("SQUAD_KIT_STATE_DIR") or home / ".multica-agent" / "guard" / "state") / "run-stops"


def stop_rows(directory, month):
    path = directory / f"{month}.jsonl"
    try:
        info = path.lstat()
        parent = directory.lstat()
    except OSError:
        return []
    owner = os.geteuid()
    for item, kind in ((info, stat.S_ISREG), (parent, stat.S_ISDIR)):
        if not kind(item.st_mode) or item.st_uid != owner or item.st_mode & 0o077:
            return []
    if info.st_nlink != 1:
        return []
    rows = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and all(isinstance(row.get(name), str) for name in ("time", "task", "agent", "reason")):
            rows.append(row)
    return rows


def stop_reason(run, directory):
    created = parse_time(iso_time(run["created_at"]))
    ended = parse_time(iso_time(run_time(run)))
    low, high = created - timedelta(seconds=STOP_SLACK), ended + timedelta(seconds=STOP_SLACK)
    best = None
    for month in sorted({created.strftime("%Y-%m"), ended.strftime("%Y-%m")}):
        for row in stop_rows(directory, month):
            try:
                moment = parse_time(row["time"])
            except ValueError:
                continue
            if (row["task"] in (run["id"], run.get("issue_id")) and row["agent"] == run["agent_id"]
                    and low <= moment <= high and row["reason"] in STOP_REASONS and (best is None or moment >= best[0])):
                best = (moment, row["reason"])
    return best[1] if best else UNKNOWN_REASON


def run_time(run):
    return run.get("completed_at") or run.get("started_at") or run["created_at"]


def read_failed_runs(project, squad, roster, start, end, pass_number, rows, home):
    seen = recorded_sources(rows)
    directory = stop_directory(home)
    floor = (parse_time(start) - timedelta(hours=RUN_LOOKBACK_HOURS)).strftime("%Y-%m-%dT%H:%M:%SZ")
    tasks, new_rows, count = {}, [], 0
    for agent, group in roster.items():
        for run in agent_runs(agent, floor):
            when = iso_time(run_time(run))
            if (run.get("status") == "completed" or not run.get("completed_at") or not start <= when < end or not run.get("issue_id")
                    or (run.get("squad_id") and run["squad_id"] != squad)):
                continue
            if run["issue_id"] not in tasks:
                try:
                    tasks[run["issue_id"]] = cli_json(["issue", "get", run["issue_id"]])
                except ValueError:
                    tasks[run["issue_id"]] = None
            task = tasks[run["issue_id"]]
            if task is not None and task.get("project_id") != project:
                continue
            if task is None:
                key, row = ("数えない", run["id"]), ("数えない", ("監視", "読めない", "タスクを読めなかった", run["id"]))
            else:
                reason = stop_reason(run, directory)
                if reason in OUTSIDE_REASONS:
                    key = ("数えない", run["id"])
                    row = ("数えない", ("監視", "外の障害", f"実行が止まった理由は外の障害（{reason}）", run["id"]))
                else:
                    key = ("出来事", STOP_KIND, run["id"])
                    row = event_row(f"停止:{reason}", STOP_KIND, group, f"実行が {run['status']} で終わった（理由: {reason}）",
                                    run["id"], task["identifier"], when)
            if key not in seen:
                seen.add(key)
                new_rows.append(row)
                count += 1
    return new_rows, count


def read_sweeps(project, sweep_agent, rows, data, scratch):
    drift_seen = {drift_event_identity(fields) for kind, fields in rows
                  if kind == "出来事" and fields[3] == DRIFT_KIND}
    sources = {fields[6] for kind, fields in rows if kind == "出来事" and fields[0] == "掃除" and fields[3] != DRIFT_KIND}
    sources |= {fields[3] for kind, fields in rows if kind == "数えない" and fields[0] == "掃除"}
    pending = {}
    for kind, fields in rows:
        if kind == "未分類" and fields[2] not in sources:
            pending.setdefault(fields[2], fields)
    read = set(data.get("read") or [])
    new_rows, skipped, ignored, classified = [], [], 0, 0
    for task in list_sweep_tasks(project):
        sweep_id = task["identifier"]
        comments = cli_json(["issue", "comment", "list", task["id"], "--full"])
        for comment in sorted(comments, key=lambda item: (item["created_at"], item["id"])):
            if comment.get("author_id") != sweep_agent:
                continue
            for attachment in comment.get("attachments") or []:
                if attachment.get("filename") != LOG_ATTACHMENT or attachment["id"] in read:
                    continue
                where = {"task": task["id"], "comment": comment["id"], "attachment": attachment["id"]}
                try:
                    if UUID.fullmatch(attachment["id"]) is None:
                        raise ValueError("添付の ID の形が違います")
                    found = parse_log(download_attachment(attachment["id"], scratch), SWEEP_KINDS)
                    for kind, fields in found:
                        if kind in ("出来事", "数えない") and fields[0] != "掃除":
                            raise ValueError("掃除の行の書いたものが 掃除 ではありません")
                        if kind == "数えない" and fields[1] not in SWEEP_NOT_COUNTED_REASONS:
                            raise ValueError(f"掃除が選べない理由です: {fields[1]}")
                except ValueError as error:
                    skipped.append({**where, "reason": str(error)})
                    continue
                read.add(attachment["id"])
                gaps = {drift_source(fields[1], fields[2]) for kind, fields in found
                        if kind == "ずれ" and fields[0] == sweep_id}
                for kind, fields in found:
                    if kind not in ("出来事", "数えない"):
                        continue
                    if kind == "出来事" and fields[3] == DRIFT_KIND:
                        identity = drift_event_identity(fields)
                        if fields[2] != DRIFT_CLASS or identity[0] != sweep_id or identity[1] not in gaps:
                            ignored += 1
                        elif identity not in drift_seen:
                            drift_seen.add(identity)
                            new_rows.append((kind, fields))
                        continue
                    origin = fields[6] if kind == "出来事" else fields[3]
                    target = pending.get(origin)
                    if target is None or origin in sources or (
                            kind == "出来事" and (fields[3], fields[7], fields[8]) != (target[1], target[3], target[4])):
                        ignored += 1
                        continue
                    sources.add(origin)
                    classified += 1
                    new_rows.append((kind, fields))
    data["read"] = sorted(read)
    return new_rows, {"classified": classified, "ignored": ignored, "skipped": skipped}


def copy_out(data, state, now, scratch):
    lines = (state / LOG_FILE).read_text(encoding="utf-8").splitlines(keepends=True)
    fresh = lines[data["copy_rows"]:]
    if not fresh or (data.get("copy_time") and hours_between(data["copy_time"], now) < COPY_HOURS):
        return 0
    path = Path(scratch) / LOG_ATTACHMENT
    path.write_text("".join(fresh), encoding="utf-8")
    cli(["issue", "comment", "add", data["store"], "--content",
         f"監視の記録の写し（{data['copy_rows'] + 1} 行目から {len(lines)} 行目）",
         "--attachment", str(path), "--allow-external-file", "--output", "json"])
    data["copy_rows"] = len(lines)
    data["copy_time"] = now
    return len(fresh)


def gh_json(arguments):
    result = subprocess.run(["gh", *arguments], capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise ValueError(f"gh の呼び出しに失敗しました: {' '.join(arguments[:2])}")
    return json.loads(result.stdout)


def one_line(value):
    return " ".join(str(value).split())


def search_words(name):
    words = list(dict.fromkeys(word for word in SEARCH_SPLIT.split(name) if len(word) >= 2))
    return sorted(words, key=lambda word: -len(word))[:SEARCH_WORDS]


def recall_closed(project, key):
    closed = []
    for task in list_tasks(project, CLOSED_STATUSES, ("improve_class", key)):
        numbers = set(PULL_REQUEST.findall(task.get("description") or ""))
        for comment in cli_json(["issue", "comment", "list", task["id"], "--full"]):
            numbers.update(PULL_REQUEST.findall(comment.get("content") or ""))
        closed.append({"task": task["identifier"], "status": task["status"], "title": one_line(task.get("title") or ""),
                       "pull_requests": sorted(map(int, numbers))})
    return closed


def recall_origins(rows, key, at):
    times, start = read_times(rows), window_start(at)
    origins, numbers = {}, set()
    for kind, fields in rows:
        if kind != "出来事" or fields[1] != key:
            continue
        if fields[0] != "seed" and not start <= event_time(fields[3], fields[7], fields[8], times) <= at:
            continue
        numbers.update(int(match[1:]) for match in BASELINE_PR.findall(fields[6]))
        if TASK_IDENTIFIER.fullmatch(fields[7]):
            origins.setdefault(fields[7], set()).add(fields[6])
    return ([{"task": task, "sources": sorted(sources)} for task, sources in sorted(origins.items(), key=lambda item: task_order(item[0]))],
            sorted(numbers))


def recall_search(project, words):
    found = {}
    for word in words:
        for task in cli_json(["issue", "search", word, "--project", project, "--include-closed",
                              "--limit", str(SEARCH_LIMIT)])["issues"]:
            found.setdefault(task["identifier"], {"task": task["identifier"], "status": task["status"],
                                                  "title": one_line(task.get("title") or ""), "word": word})
    return sorted(found.values(), key=lambda item: task_order(item["task"]))


def recall(project, key, rows, at, name=None):
    if name is None:
        names = [fields[2] for kind, fields in rows if kind == "出来事" and fields[1] == key]
        if not names:
            raise ValueError("このキーの類が記録にありません")
        name = names[0]
    words = search_words(name)
    result = {"key": key, "name": name, "closed": [], "origins": [], "origin_pull_requests": [], "found": [],
              "pull_requests": [], "unreadable": []}
    result["origins"], result["origin_pull_requests"] = recall_origins(rows, key, at)
    for label, field, read in (
            ("同じキーの閉じた改善のタスク", "closed", lambda: recall_closed(project, key)),
            ("対策の言葉を含むタスク", "found", lambda: recall_search(project, words))):
        try:
            result[field] = read()
        except READ_ERRORS:
            result["unreadable"].append(label)
    numbers = set(result["origin_pull_requests"])
    for task in result["closed"]:
        numbers.update(task["pull_requests"])
    for number in sorted(numbers)[:SEARCH_LIMIT]:
        try:
            pull = gh_json(["pr", "view", str(number), "--repo", REPOSITORY, "--json", "number,title,state"])
            result["pull_requests"].append({"number": pull["number"], "title": one_line(pull.get("title") or ""),
                                            "state": pull["state"]})
        except READ_ERRORS:
            if "原本の PR" not in result["unreadable"]:
                result["unreadable"].append("原本の PR")
    return result


def recall_lines(found):
    lines = []
    for item in found["closed"]:
        numbers = "".join(f"、PR #{number}" for number in item["pull_requests"])
        lines.append(f"- 閉じた改善のタスク {item['task']}（{item['status']}{numbers}）{item['title']}")
    for item in found["origins"]:
        lines.append(f"- 出どころのタスク {item['task']}（{'、'.join(item['sources'])}）")
    for number in found["origin_pull_requests"]:
        lines.append(f"- 出どころの PR #{number}")
    for item in found["found"]:
        lines.append(f"- 言葉「{item['word']}」に当たったタスク {item['task']}（{item['status']}）{item['title']}")
    for item in found["pull_requests"]:
        lines.append(f"- 原本の PR #{item['number']}（{item['state']}）{item['title']}")
    return lines or ["- なし"]


def task_body(entry, events, start, at, read_count, tried, found):
    unreadable = "、".join(found["unreadable"])
    if unreadable:
        tried = f"確認できない:{unreadable}" if tried == "なし" else f"{tried}。確認できない:{unreadable}"
    per_task = ratio_text(entry["count"], read_count)
    ordered = sorted(events, key=lambda fields: (fields[8], fields[6]))
    lines = [f"類: {entry['name']}", f"類のキー: {entry['key']}",
             f"回数: {entry['count']}（{start} から {at} までの {WINDOW_DAYS} 日）",
             f"動くはずの数: 1 タスクあたり {per_task} 回（読んだタスク {read_count} 件）。対策が効けば下がる", "",
             "## 出どころ", ""]
    for fields in ordered[:ORIGIN_LIMIT]:
        lines.append(f"- {fields[5]}（種類: {fields[3]}、タスク: {fields[7]}、出どころ: {fields[6]}）")
    if len(ordered) > ORIGIN_LIMIT:
        lines.append(f"- ほか {len(ordered) - ORIGIN_LIMIT} 件")
    lines += ["", "## 前の試み", "", f"前に試した: {tried}", "",
              "同じ対策が却下されたか戻されたか、結果が 外れ なら、同じ対策は推さない。", ""]
    lines += recall_lines(found)
    lines += ["", "## 対策の表", "", "| 対策 | 使う、または使わない理由 |", "| --- | --- |"]
    lines += [f"| {level} | |" for level in LEVELS]
    lines += ["", "推す対策: 要件の合意で決める", "", "## 要件の合意で決めてほしいこと", "",
              "- 類の見つけ方が正しいか（同じ誤りが 2 回以上あったか）。決まったら `類の判定: 正しい` か `類の判定: 誤検出` の行をコメントに書く",
              "- 対策の表の各行を、使うか使わない理由で埋め、推す対策を 1 つ決める", "", "要件の合意: まだ", ""]
    return "\n".join(lines)


def find_partials(tasks, watcher, squad):
    found = {}
    for task in tasks:
        if (task["status"] != "backlog" or task.get("creator_id") != watcher
                or not (task.get("title") or "").startswith(IMPROVE_PREFIX)):
            continue
        keys = CLASS_LINE.findall(task.get("description") or "")
        if len(keys) != 1:
            continue
        key = keys[0]
        assignee = task.get("assignee_id")
        if assignee is None or (assignee == squad and marked(task, "improve_class", key)
                                and marked(task, "improve_auto", "true") and marked(task, "repository", REPOSITORY)):
            found[task["identifier"]] = (key, task)
    return found


def improve_tasks(tasks, keys, partials):
    entries = []
    for task in tasks:
        if (task["identifier"] in partials or task["status"] not in TASK_STATUSES
                or TASK_IDENTIFIER.fullmatch(task["identifier"]) is None):
            continue
        meta = task.get("metadata") or {}
        key = meta.get("improve_class")
        if meta.get("improve_auto") is not True and (not isinstance(key, str) or key not in keys):
            continue
        entry = {"identifier": task["identifier"], "status": task["status"],
                 "class": key if isinstance(key, str) and CLASS_KEY.fullmatch(key) else NO_CLASS,
                 "auto": meta.get("improve_auto") is True}
        if task["status"] in CLOSED_STATUSES:
            entry["closed_at"] = iso_time(task["updated_at"])
        entries.append(entry)
    return entries


def finish_task(task, key, squad):
    for name, value, kind in (("improve_class", key, "string"), ("improve_auto", "true", "bool"),
                              ("repository", REPOSITORY, "string")):
        if not marked(task, name, value):
            cli(["issue", "metadata", "set", task["id"], "--key", name, "--value", value, "--type", kind])
    if task.get("assignee_id") != squad:
        cli(["issue", "assign", task["id"], "--to-id", squad, "--no-start"])
    cli(["issue", "status", task["id"], "todo"])


def sweep_attempts(project, sweep_agent, scratch):
    rows = []
    for task in list_sweep_tasks(project):
        found, _, _ = collect_copies(task["id"], sweep_agent, SWEEP_KINDS, scratch)
        rows += found
    return failed_attempts(rows)


def improve_step(args, data, state, scratch, rows, now, number):
    log = state / LOG_FILE
    start = window_start(now)
    raw, _, _ = count_events(rows, read_times(rows), {}, start, now)
    keys = {key for key, count in raw.items() if count >= 2}
    if keys:
        snapshot = list_tasks(args.project)
        partials = find_partials(snapshot, data["watcher"], args.squad)
        tasks = improve_tasks(snapshot, keys, partials)
    else:
        partials, tasks = {}, []
    by_key = {}
    for identifier, (key, task) in sorted(partials.items(), key=lambda item: task_order(item[0])):
        by_key.setdefault(key, (identifier, task))
    attempts = []

    def tried(key):
        if not attempts:
            try:
                attempts.append(sweep_attempts(args.project, args.sweep_agent, scratch))
            except READ_ERRORS:
                attempts.append(None)
        return "確認できない:掃除の結果" if attempts[0] is None else attempts[0].get(key, "なし")

    result, events = decide(rows, [], tasks, memo(lambda: run_usage(args.usage_read)), tried, now, number,
                            full=False, partial={identifier: key for identifier, (key, _) in partials.items()},
                            finish=True)
    append_rows(log, result["rows"])
    read_count = sum(start <= when <= now for when in read_times(rows).values())
    recorded = {fields[2] for kind, fields in rows if kind == "作りかけ"}
    summary = {"judged": sum(kind == "判定" for kind, _ in result["rows"]),
               "held": sum(kind == "見送り" for kind, _ in result["rows"]),
               "created": [], "finished": [], "create_stopped": None}
    for entry in result["classes"]:
        if entry["conclusion"] != "作る":
            continue
        key, identifier, task = entry["key"], None, None
        try:
            if key in by_key:
                identifier, task = by_key[key]
            else:
                found = recall(args.project, key, rows, now, entry["name"])
                body = Path(scratch) / "body.md"
                body.write_text(task_body(entry, events.get(key, []), start, now, read_count, tried(key), found),
                                encoding="utf-8")
                task = cli_json(["issue", "create", "--project", args.project, "--status", "backlog",
                                 "--title", IMPROVE_PREFIX + entry["name"], "--description-file", str(body),
                                 "--allow-external-file"])
                identifier = task["identifier"]
            finish_task(task, key, args.squad)
        except READ_ERRORS as error:
            if identifier is not None and identifier not in recorded:
                append_rows(log, [("作りかけ", (str(number), key, identifier))])
            summary["create_stopped"] = f"{identifier or entry['name']}: {error}"
            break
        append_rows(log, [("作った", (str(number), key, identifier))])
        summary["finished" if key in by_key else "created"].append(identifier)
    return summary


def watch(args):
    state = args.state
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    if state.is_symlink() or state.stat().st_uid != os.geteuid():
        raise ValueError("状態のディレクトリが、シンボリックリンクか、ほかの利用者の持ち物です")
    lock = take_lock(state)
    if lock is None:
        return {"locked": True}
    now = args.at or utc_now()
    try:
        with tempfile.TemporaryDirectory(dir=state) as scratch:
            data, rows, rebuilt = start(args, state, scratch)
            start_time, number = cursor_from(rows), pass_count(rows)
            if now < start_time:
                raise ValueError("今の時刻が、前のパスの終わりより前です")
            roster = squad_roster(args.squad)
            task_rows, tasks = read_finished_tasks(args.project, roster, start_time, now, number, rows)
            run_rows, runs = read_failed_runs(args.project, args.squad, roster, start_time, now, number,
                                              rows + task_rows, Path(os.path.expanduser("~")))
            sweep_rows, sweeps = read_sweeps(args.project, args.sweep_agent, rows + task_rows + run_rows, data, scratch)
            append_rows(state / LOG_FILE, task_rows + run_rows + sweep_rows)
            improved = improve_step(args, data, state, scratch, rows + task_rows + run_rows + sweep_rows, now, number)
            copied = copy_out(data, state, now, scratch)
            write_state(state, data)
            append_rows(state / LOG_FILE, [("範囲", (str(number), start_time, now, str(tasks), str(runs)))])
    finally:
        os.close(lock)
    gap = hours_between(start_time, now) if any(kind == "範囲" for kind, _ in rows) else 0
    unclassified = sum(kind == "未分類" for kind, _ in task_rows)
    return {"pass": number, "from": start_time, "to": now, "rebuilt": rebuilt, "tasks": tasks, "runs": runs,
            "events": sum(kind == "出来事" for kind, _ in task_rows + run_rows),
            "unclassified": unclassified, "not_counted": sum(kind == "数えない" for kind, _ in run_rows),
            "copied": copied, "stopped_hours": round(gap, 1) if gap > STOP_HOURS else None, **sweeps, **improved}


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
    seeder.add_argument("--checksums", type=Path, help="SHA-256 の一覧（テスト用。監視は渡さない）")
    collector = subparsers.add_parser("logs", help="記録のタスクと掃除のタスクの写しを、書き手を検証して集める")
    collector.add_argument("--project", required=True, type=uuid_argument)
    collector.add_argument("--store", required=True, type=uuid_argument, help="記録のタスク")
    collector.add_argument("--watcher", required=True, type=uuid_argument, help="監視のアカウントの ID")
    collector.add_argument("--sweep-agent", required=True, type=uuid_argument, help="掃除の担当のエージェントの ID")
    collector.add_argument("--out", type=Path, required=True, help="写しを置くディレクトリ")
    collector.add_argument("--at", type=time_argument, help="監視が止まっているかを見る時刻（既定は今）")
    watcher_parser = subparsers.add_parser("watch", help="監視の 1 回のパス。終わったタスクと失敗した実行を拾って記録する")
    watcher_parser.add_argument("--project", required=True, type=uuid_argument)
    watcher_parser.add_argument("--squad", required=True, type=uuid_argument)
    watcher_parser.add_argument("--state", type=Path, required=True, help="状態のディレクトリ（ロックと判断の記録を置く）")
    watcher_parser.add_argument("--watcher", required=True, type=uuid_argument, help="監視を動かすアカウントの ID")
    watcher_parser.add_argument("--store", type=uuid_argument, help="記録のタスクの ID（最初に作るときだけ省く）")
    watcher_parser.add_argument("--sweep-agent", required=True, type=uuid_argument, help="掃除の担当のエージェントの ID")
    watcher_parser.add_argument("--usage-read", type=Path, required=True, help="使用率を JSON で出すスクリプト（squad-usage-read。bash で実行するので実行の権限は要らない）")
    watcher_parser.add_argument("--baseline-task", type=uuid_argument, help="基準値の添付があるタスク（記録がまだないときだけ要る）")
    watcher_parser.add_argument("--at", type=time_argument, help="パスの時刻（テスト用。既定は今）")
    selector = subparsers.add_parser("select", help="期間の中の出来事を類ごとに数え、作る・作らない・見送りを決める")
    selector.add_argument("--watcher", type=Path, required=True, help="監視の記録（seed の行を含む）")
    selector.add_argument("--sweep", type=Path, help="掃除の記録の写し")
    selector.add_argument("--snapshot", type=Path, required=True, help="改善のタスクの一覧（JSON）")
    selector.add_argument("--usage", type=Path, required=True, help="squad-usage-read の出力（JSON）")
    selector.add_argument("--at", type=time_argument, required=True, help="判定の時刻")
    selector.add_argument("--pass", dest="pass_number", type=pass_argument, required=True, help="パスの番号")
    recaller = subparsers.add_parser("recall", help="類の前の試みの候補を集めて JSON で出す")
    recaller.add_argument("key")
    recaller.add_argument("--project", required=True, type=uuid_argument)
    recaller.add_argument("--watcher", type=Path, required=True, help="監視の記録（seed の行を含む）")
    recaller.add_argument("--at", type=time_argument, help="期間の終わりの時刻（既定は今）")
    classifier = subparsers.add_parser("classify", help="期間の中の未分類に、分類の行がそろっているかを検証する")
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
    resulter = subparsers.add_parser("results", help="改善のタスクごとに類の判定と、対策の前後の率を出す")
    resulter.add_argument("--watcher", type=Path, required=True, help="監視の記録（seed の行を含む）")
    resulter.add_argument("--sweep", type=Path, help="掃除の記録の写し（前の判定と結果を読む）")
    resulter.add_argument("--snapshot", type=Path, required=True, help="改善のタスクの一覧（JSON。コメントと created_at を含む）")
    resulter.add_argument("--planner", required=True, action="append", type=uuid_argument,
                          help="要件を決めるロールのエージェントの ID。2 体なら繰り返す")
    resulter.add_argument("--sweep-id", required=True, help="この掃除の実行のタスク")
    resulter.add_argument("--at", type=time_argument, required=True, help="この掃除の時刻")
    resulter.add_argument("--out", type=Path, help="出した行を足す先")
    hitter = subparsers.add_parser("hits", help="類が当たっていた割合と、対策が効いた割合を数える")
    hitter.add_argument("--sweep", type=Path, required=True, help="掃除の記録の写し")
    args = parser.parse_args()
    try:
        if args.command == "key":
            print(class_key(args.name))
        elif args.command == "seed":
            print(json.dumps(seed(args.source, args.log, load_checksums(args.checksums)),
                             ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "logs":
            print(json.dumps(logs(args.project, args.store, args.watcher, args.sweep_agent, args.out, args.at),
                             ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "watch":
            print(json.dumps(watch(args), ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "select":
            result = select(args.watcher, args.sweep, args.snapshot, args.usage, args.at, args.pass_number)
            print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
        elif args.command == "recall":
            if CLASS_KEY.fullmatch(args.key) is None:
                raise ValueError("類のキーは c と 16 進数 10 桁にしてください")
            print(json.dumps(recall(args.project, args.key, read_log(args.watcher), args.at or utc_now()),
                             ensure_ascii=False, sort_keys=True, indent=2))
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
