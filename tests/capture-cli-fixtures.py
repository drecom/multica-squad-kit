import argparse
import copy
import json
import re
import subprocess
import sys
from pathlib import Path


DESCRIPTION = """実物の CLI 応答を、欄の約束が求める形ごとに選んで匿名化する。

各 JSON ファイルは CLI 応答の配列。配列を返す CLI なら二重配列になる。
書き込みを自動では実行しない。応答は --write-samples のディレクトリに
<読み取りの名前>.json として用意する。生の応答は公開先に保存しない。
"""


ROOT = Path(__file__).resolve().parents[1]
UUID = re.compile(r'[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}', re.I)


def uuid_aliases(value):
    ids = set()

    def collect(item):
        if isinstance(item, dict):
            for child in item.values():
                collect(child)
        elif isinstance(item, list):
            for child in item:
                collect(child)
        elif isinstance(item, str):
            ids.update(UUID.findall(item))

    collect(value)
    width = max(6, len(str(len(ids))))
    return {value: f'fixture-id-{index:0{width}d}'
            for index, value in enumerate(sorted(ids), 1)}


def command_json(command):
    result = subprocess.run(command, check=True, capture_output=True, text=True)
    return json.loads(result.stdout)


def contracts():
    return command_json([
        "bash", "-c", 'source "$1"; squad_cli_contracts', "bash",
        str(ROOT / "common/monitor/squad-cli-lib"),
    ])["entries"]


def target_items(response, entry):
    if entry["shape"] == "array":
        if not isinstance(response, list):
            raise ValueError("配列でない応答です")
        return response
    if not isinstance(response, dict):
        raise ValueError("オブジェクトでない応答です")
    if "items" not in entry:
        return [response]
    items = response
    for key in entry["items"]["path"]:
        items = items[key]
    if not isinstance(items, list):
        raise ValueError("items.path の値が配列ではありません")
    return items


def matches(value, expression):
    result = subprocess.run(
        ["jq", "-e", expression], input=json.dumps(value),
        capture_output=True, text=True,
    )
    if result.returncode not in (0, 1, 4):
        raise ValueError(f"見本の条件が不正です: {expression}")
    return result.returncode == 0


def select_samples(responses, entry):
    selected = []
    coverage = []
    missing = []
    for sample in entry["samples"]:
        found = None
        found_item = None
        count = 0
        for response in responses:
            items = [response] if sample.get("scope") == "response" else target_items(response, entry)
            for item in items:
                if matches(item, sample["where"]):
                    count += 1
                    if found is None:
                        found = item if entry["shape"] == "array" else response
                        found_item = item
        record = {"name": sample["name"], "count": count}
        if found is None:
            if "unavailable" in sample:
                record["unavailable"] = sample["unavailable"]
            else:
                missing.append(sample["name"])
        elif sample.get("keep_items") and entry["shape"] == "object" and "items" in entry:
            trimmed = copy.deepcopy(found)
            parent = trimmed
            for key in entry["items"]["path"][:-1]:
                parent = parent[key]
            parent[entry["items"]["path"][-1]] = [copy.deepcopy(found_item)]
            if trimmed not in selected:
                selected.append(trimmed)
        elif found not in selected:
            selected.append(copy.deepcopy(found))
        coverage.append(record)
    if entry["shape"] == "array":
        selected = [selected] if selected else []
    return selected, coverage, missing


def redact(value, reading="", path=(), person=False, id_aliases=None):
    if id_aliases is None:
        id_aliases = uuid_aliases(value)
    if isinstance(value, dict):
        person = person or "email" in value or "user_id" in value
        return {k: redact(v, reading, path + (k,), person, id_aliases)
                for k, v in value.items()}
    if isinstance(value, list):
        return [redact(item, reading, path, person, id_aliases) for item in value]
    if not isinstance(value, str) or value == "":
        return value
    key = path[-1] if path else ""
    if key == "email":
        return "fixture@example.invalid"
    if key in {"avatar_url", "avatarUrl"}:
        return "https://example.invalid/avatar"
    if (key == "name" and person) or key in {
        "created_by_name", "filter_actor_name", "member_name", "owner_name",
    }:
        return "Fixture Person"
    if key in {"work_dir", "relative_work_dir", "working_dir", "cwd"}:
        return "fixture/workdir"
    if key in {
        "content", "description", "instructions", "instruction", "output", "summary",
        "trigger_summary", "handoff_note", "error", "title", "filename", "conversation_starters",
    } or any(part in {"mcp_config", "custom_args", "source_context"} for part in path):
        return "fixture"
    value = re.sub(r"[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}", "fixture@example.invalid", value)
    return UUID.sub(lambda match: id_aliases[match.group()], value)


def reduce_skill_get(samples):
    reduced = []
    for sample in samples:
        item = {key: sample[key] for key in ("id", "name", "content_hash") if key in sample}
        origin = (sample.get("config") or {}).get("origin")
        item["config"] = {}
        if isinstance(origin, dict):
            item["config"]["origin"] = {
                key: "https://example.invalid/skill-source" if key == "source_url" and isinstance(value, str) else value
                for key, value in origin.items() if key in ("type", "source_url")}
        if isinstance(sample.get("files"), list):
            item["files"] = [
                {"path": f"references/fixture-{number}.md", "content_hash": file["content_hash"]}
                if "content_hash" in file else {"path": f"references/fixture-{number}.md"}
                for number, file in enumerate(sample["files"], 1)]
        reduced.append(item)
    return reduced


def reduce_skill_get_content(samples):
    return [{key: sample[key] for key in ("id", "name", "content") if key in sample}
            for sample in samples]


AGENT_TASK_KEYS = (
    "id", "agent_id", "issue_id", "workspace_id", "runtime_id", "squad_id", "kind", "status",
    "attempt", "max_attempts", "priority", "failure_reason", "error", "usage",
    "created_at", "dispatched_at", "started_at", "completed_at",
)


def reduce_agent_tasks(samples):
    return [[{key: task[key] for key in AGENT_TASK_KEYS if key in task} for task in response]
            for response in samples]


def reduce_runtime_list(samples):
    return [[{"id": runtime["id"], "provider": runtime["provider"], "name": "fixture",
              "status": runtime.get("status", "online"), "daemon_id": runtime.get("daemon_id")} for runtime in response]
            for response in samples]


def capture(issue_ids, entries, write_samples, read_samples=None):
    responses = {name: [] for name in entries}
    issues = [command_json(["multica", "issue", "get", issue, "--output", "json"])
              for issue in issue_ids]
    pr_urls = {issue["metadata"]["pr_url"] for issue in issues if issue.get("metadata", {}).get("pr_url")}
    agents = set()
    squads = set()
    skills = set()
    for name, entry in entries.items():
        if entry.get("capture") == "manual":
            continue
        if entry.get("capture") == "external":
            if read_samples is not None:
                path = read_samples / f"{name}.json"
                if path.exists():
                    responses[name].extend(json.loads(path.read_text()))
            continue
        if entry.get("capture") == "response-file":
            if write_samples is not None:
                path = write_samples / f"{name}.json"
                if path.exists():
                    responses[name].append(json.loads(path.read_text()))
            continue
        tokens = entry["command"]
        if "{agent}" in tokens:
            contexts = [{"agent": agent} for agent in sorted(agents)]
        elif "{squad}" in tokens:
            contexts = [{"squad": squad} for squad in sorted(squads)]
        elif "{skill}" in tokens:
            contexts = [{"skill": skill} for skill in sorted(skills)]
        elif "{pr}" in tokens:
            contexts = [{"pr": url} for url in sorted(pr_urls)]
        elif "{metadata}" in tokens:
            contexts = [{"metadata": f"pr_url={url}", "offset": 0} for url in sorted(pr_urls)]
            contexts += [{"metadata": f"usage_answer_squad={squad}", "offset": 0} for squad in sorted(squads)]
        elif "{offset}" in tokens:
            contexts = [{"offset": 0}]
        elif "{issue}" in tokens or "{query}" in tokens:
            contexts = [{"issue": issue["id"], "query": issue["identifier"]}
                        for issue in issues]
        else:
            contexts = [{}]
        for context in contexts:
            if name == "issue-get":
                response = next(issue for issue in issues if issue["id"] == context["issue"])
            else:
                response = command_json([token.format(**context) for token in tokens])
            responses[name].append(response)
            if name == "issue-runs":
                agents.update(run["agent_id"] for run in response if run.get("agent_id"))
            elif name == "squad-list":
                squads.update(squad["id"] for squad in response)
            elif name == "agent-get":
                skills.update(skill["id"] for skill in response.get("skills") or [] if skill.get("id"))
    return responses


def main():
    parser = argparse.ArgumentParser(description=DESCRIPTION)
    parser.add_argument("issues", nargs="+")
    parser.add_argument("--write-samples", type=Path)
    parser.add_argument("--read-samples", type=Path)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "tests/fixtures/cli")
    args = parser.parse_args()
    entries = contracts()
    responses = capture(args.issues, entries, args.write_samples, args.read_samples)
    fixtures = {}
    coverage = {}
    missing = []
    for name, entry in entries.items():
        if entry.get("capture") == "manual":
            continue
        selected, coverage[name], absent = select_samples(responses[name], entry)
        fixtures[name] = selected
        missing.extend(f"{name}: {shape}" for shape in absent)
        for record in coverage[name]:
            if "unavailable" in record:
                print(f"見本なし: {name} の {record['name']}（0 件）: {record['unavailable']}")
    if missing:
        for shape in missing:
            print(f"見本の形がありません: {shape}", file=sys.stderr)
        return 1
    aliases = uuid_aliases(fixtures)
    fixtures = {name: redact(value, name, id_aliases=aliases)
                for name, value in fixtures.items()}
    fixtures["skill-get"] = reduce_skill_get(fixtures["skill-get"])
    fixtures["skill-get-content"] = reduce_skill_get_content(fixtures["skill-get-content"])
    fixtures["agent-tasks"] = reduce_agent_tasks(fixtures["agent-tasks"])
    fixtures["runtime-list"] = reduce_runtime_list(fixtures["runtime-list"])
    versions = []
    for command in (["multica", "version"], ["gh", "--version"]):
        result = subprocess.run(command, check=True, capture_output=True, text=True)
        versions.append(result.stdout.splitlines()[0])
    args.output_dir.mkdir(parents=True, exist_ok=True)
    for name, fixture in fixtures.items():
        (args.output_dir / f"{name}.json").write_text(
            json.dumps(fixture, ensure_ascii=False, indent=2) + "\n")
    (args.output_dir / "VERSION").write_text("\n".join(versions) + "\n")
    (args.output_dir / "CAPTURE.json").write_text(
        json.dumps(coverage, ensure_ascii=False, indent=2) + "\n")
    count = sum(bool(value) for value in fixtures.values())
    print(f"見本の出力: {len(fixtures)} 項目（採取 {count}、見本なし {len(fixtures) - count}）")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"見本の採取に失敗しました: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
