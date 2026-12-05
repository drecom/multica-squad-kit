#!/usr/bin/env python3
"""改善のループが使う、類のキー・判断の記録・ハーネスの量・フェーズ 1 の基準値と写しを扱う。"""

import argparse
from datetime import datetime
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
TASK_STATUSES = ("backlog", "todo", "in_progress", "in_review", "blocked", "done", "cancelled")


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


def uuid_argument(value):
    if UUID.fullmatch(value) is None:
        raise argparse.ArgumentTypeError("ID は小文字の UUID にしてください")
    return value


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
        else:
            print(json.dumps(harness(args.repository, args.commit), ensure_ascii=False, sort_keys=True, indent=2))
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"エラー: {error}\n")
    except (KeyError, TypeError, AttributeError):
        parser.exit(1, "エラー: Multica の応答の形が想定と違います\n")


if __name__ == "__main__":
    main()
