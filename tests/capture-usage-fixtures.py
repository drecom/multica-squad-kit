import argparse
import json
import os
import runpy
import selectors
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path


DESCRIPTION = """モデルを呼ばず使用量を採取する。保存済みの実応答は --response-dir でも渡せる。"""

CLAUDE_COMMAND = ["claude", "-p", "/usage", "--output-format", "stream-json", "--verbose"]
CLAUDE_FAILURE = "Claude の使用量の応答を読めなかった"
ROOT = Path(__file__).resolve().parents[1]
capture = runpy.run_path(str(ROOT / "tests/capture-cli-fixtures.py"))


def codex_response():
    process = subprocess.Popen(["codex", "app-server"], stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        requests = [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
                "clientInfo": {"name": "squad-usage-check", "version": "1.0.0"}}},
            {"jsonrpc": "2.0", "method": "initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "account/rateLimits/read"},
        ]
        for request in requests:
            process.stdin.write(json.dumps(request) + "\n")
        process.stdin.flush()
        with selectors.DefaultSelector() as selector:
            selector.register(process.stdout, selectors.EVENT_READ)
            line = bytearray()
            while selector.select(30):
                char = process.stdout.buffer.read1(1)
                if not char:
                    break
                line.extend(char)
                if char == b"\n":
                    value = json.loads(line)
                    line.clear()
                    if value.get("id") == 2:
                        return value["result"]
        raise ValueError("Codex の使用量の応答がなかった")
    finally:
        process.stdin.close()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def redact_usage(value, aliases):
    result = capture["redact"](value, id_aliases=aliases)

    def private_strings(item):
        if isinstance(item, dict):
            return {key: ("fixture" if key in ("accountId", "id", "title", "description")
                          and isinstance(child, str) and not child.startswith("fixture-id-")
                          else private_strings(child))
                    for key, child in item.items()}
        if isinstance(item, list):
            return [private_strings(child) for child in item]
        return item

    return private_strings(result)


def claude_stdout():
    result = subprocess.run(CLAUDE_COMMAND, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    if result.returncode:
        raise SystemExit(CLAUDE_FAILURE)
    return result.stdout


def claude_slots(stdout):
    with tempfile.TemporaryDirectory() as work:
        directory = Path(work)
        (directory / "response").write_text(stdout)
        stub = directory / "claude"
        stub.write_text('#!/bin/bash\ncat "$(dirname "$0")/response"\n')
        stub.chmod(0o755)
        result = subprocess.run(
            ["bash", "-c", 'source "$1"; read_claude_usage', "bash", str(ROOT / "common/monitor/squad-usage-lib")],
            capture_output=True, text=True, env=dict(os.environ, PATH=f"{work}:{os.environ['PATH']}"))
    if result.returncode:
        raise SystemExit(CLAUDE_FAILURE)
    slots = []
    for line in result.stdout.splitlines():
        kind, name, percent, epoch = line.split("\t")
        slots.append({"kind": kind, "name": name, "percent": int(percent), "epoch": int(epoch) if epoch else None})
    return slots


def has_usage_report(stdout):
    for line in stdout.splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and row.get("type") != "system" and "usage_report" in row:
            return True
    return False


def hour_after(epoch):
    return epoch + (-epoch) % 3600


def claude_fixture(stdout):
    slots = claude_slots(stdout)
    models = {}
    limits = []
    lines = []
    for slot in slots:
        name = slot["name"]
        if slot["kind"] == "weekly_scoped":
            model = models.setdefault(slot["name"][len("Current week ("):-1], f"fixture-model-{len(models) + 1}")
            name = f"Current week ({model})"
        limit = {"kind": slot["kind"], "percent": slot["percent"]}
        line = f"{name}: {slot['percent']}% used"
        if slot["kind"] == "weekly_all":
            line += " · day 1 of 7"
        if slot["epoch"] is not None:
            moment = datetime.fromtimestamp(hour_after(slot["epoch"]), timezone.utc)
            limit["resets_at"] = f"{moment:%Y-%m-%dT%H:00:00}+00:00"
            line += f" · resets {moment:%b} {moment.day} at {moment.hour % 12 or 12}{'am' if moment.hour < 12 else 'pm'} (UTC)"
        if slot["kind"] == "weekly_scoped":
            limit["scope"] = {"model": {"display_name": model}}
        limits.append(limit)
        lines.append(line)
    rows = []
    if has_usage_report(stdout):
        rows.append({"type": "assistant", "usage_report": {"rate_limits": {"limits": limits}}})
    rows.append({"type": "result", "subtype": "success", "is_error": False, "result": "\n".join(lines)})
    return rows


def main():
    parser = argparse.ArgumentParser(description=DESCRIPTION)
    parser.add_argument("--response-dir", type=Path)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "tests/fixtures/cli")
    args = parser.parse_args()
    versions = {name: subprocess.check_output([name, "--version"], text=True).splitlines()[0]
                for name in ("codex", "claude")}
    if args.response_dir:
        codex = json.loads((args.response_dir / "codex-rate-limits.json").read_text())
        stdout = (args.response_dir / "claude-usage.jsonl").read_text()
    else:
        codex = codex_response()
        stdout = claude_stdout()
    values = {"codex-rate-limits": codex}
    entry = capture["contracts"]()["codex-rate-limits"]
    result = subprocess.run(["bash", "-c", 'source "$1"; squad_cli_normalize codex-rate-limits "$2"',
                             "bash", str(ROOT / "common/monitor/squad-cli-lib"), versions["codex"]],
                            input=json.dumps(values["codex-rate-limits"]), capture_output=True, text=True)
    if result.returncode:
        raise ValueError(result.stderr)
    selected, coverage, absent = capture["select_samples"]([values["codex-rate-limits"]], entry)
    if absent:
        raise ValueError(f"見本の形がありません: {absent}")
    claude_rows = claude_fixture(stdout)
    values["codex-rate-limits"] = selected[0]
    args.output_dir.mkdir(parents=True, exist_ok=True)
    aliases = capture["uuid_aliases"](values)
    (args.output_dir / "codex-rate-limits.json").write_text(
        json.dumps([redact_usage(values["codex-rate-limits"], aliases)], ensure_ascii=False, indent=2) + "\n")
    (args.output_dir / "claude-usage.json").write_text(
        json.dumps([claude_rows], ensure_ascii=False, indent=2) + "\n")
    (args.output_dir / "USAGE-CAPTURE.json").write_text(json.dumps({
        "versions": versions,
        "sources": {"codex-rate-limits": "codex app-server: account/rateLimits/read の result",
                    "claude-usage": " ".join(CLAUDE_COMMAND)},
        "coverage": {"codex-rate-limits": coverage, "claude-usage": [
            {"name": "usage_report", "count": int(claude_rows[0]["type"] == "assistant")},
            {"name": "display", "count": 1}]},
    }, ensure_ascii=False, indent=2) + "\n")
    for record in coverage:
        if "unavailable" in record:
            print(f"見本なし: {record['name']}（0 件）: {record['unavailable']}")


if __name__ == "__main__":
    main()
