#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/improve-report.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
improve=$root/common/monitor/squad-improve
project=$(printf '00000000-0000-4000-8000-%012x' 1)
small=$(printf '00000000-0000-4000-8000-%012x' 2)

fail() {
	echo "失敗: $*" >&2
	exit 1
}

mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$IMPROVE_TEST_DIR" multica calls.jsonl world "$IMPROVE_TEST_DIR/world.json" "$@" -- "$@"
MOCK
chmod +x "$test_dir/bin/multica"

python3 - "$test_dir" <<'PY'
import json
import sys
from pathlib import Path

work = Path(sys.argv[1])
uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, small = uid(1), uid(2)
names = ("claude-implementer", "claude-security-reviewer", "claude-code-reviewer", "orchestrator",
         "claude-principal", "claude-planner", "codex-designer")
agents = {name: uid(0x10 + number) for number, name in enumerate(names)}
leader, human, stranger = agents["orchestrator"], uid(0x90), uid(0x91)
world = {"counter": 0, "watcher": human, "issues": {}, "comments": {}, "attachments": {}, "issue_runs": {},
         "agents": {identifier: {"id": identifier, "name": f"demo-{name}-ghq", "archived_at": None}
                    for name, identifier in agents.items()}}
world["agents"][stranger] = {"id": stranger, "name": "ほかのエージェント", "archived_at": None}


def returns_table(rows):
    lines = ["## 今の状態", "", "今の状態: エージェントが作業中", "",
             "| 回 | 日時 | 戻す前 | 戻した先 | 理由 | きっかけ |", "| --- | --- | --- | --- | --- | --- |"]
    lines += [f"| {turn} | 12/10 10:00 | {origin} | 実装 | 指摘 | [コメント](mention://comment/{uid(0x700)}) |"
              for turn, origin in rows]
    return "\n".join(lines) + "\n"


def task(number, identifier, description, project_id=project, status="done", updated="2026-12-10T00:00:00Z",
         metadata=None):
    issue = {"id": uid(number), "identifier": identifier, "title": identifier, "status": status,
             "project_id": project_id, "metadata": metadata or {}, "created_at": "2026-12-01T00:00:00Z",
             "updated_at": updated, "creator_id": human, "creator_type": "member", "description": description,
             "assignee_id": None, "assignee_type": None, "status_category": status}
    world["issues"][issue["id"]] = issue
    world["issue_runs"][issue["id"]] = []
    world["comments"][issue["id"]] = []
    return issue["id"]


def comment(task_id, author, content, author_type="agent"):
    world["counter"] += 1
    identifier = uid(0x800 + world["counter"])
    world["comments"][task_id].append({"id": identifier, "author_id": author, "author_type": author_type,
                                       "content": content, "type": "comment",
                                       "created_at": "2026-12-09T00:00:00Z", "attachments": []})
    return identifier


def run(task_id, agent, tokens, started="2026-12-09T10:00:00Z", completed="2026-12-09T10:01:00Z", trigger=None):
    world["counter"] += 1
    row = {"id": uid(0x900 + world["counter"]), "issue_id": task_id, "agent_id": agent, "status": "completed",
           "created_at": "2026-12-09T09:00:00Z", "started_at": started, "completed_at": completed,
           "trigger_comment_id": trigger}
    if tokens is not None:
        row["usage"] = [{"provider": "claude", "model": "m", "input_tokens": tokens // 6, "cache_write_tokens": 0,
                         "cache_read_tokens": tokens - tokens // 6 - tokens // 6,
                         "output_tokens": tokens // 6}]
    world["issue_runs"][task_id].append(row)


def usual(task_id):
    run(task_id, agents["claude-implementer"], 600, completed="2026-12-09T10:10:00Z")
    run(task_id, agents["claude-security-reviewer"], 200)
    run(task_id, agents["claude-code-reviewer"], 100)
    comment(task_id, agents["claude-security-reviewer"], "✅ 指摘はない\n確認したコミット: abcdef1")


usual(task(0x101, "DEMO-1", returns_table([(1, "レビュー")])))
usual(task(0x102, "DEMO-2", returns_table([(1, "レビュー・E2E")])))
usual(task(0x103, "DEMO-3", returns_table([(1, "レビュー")])))
usual(task(0x104, "DEMO-4", "要件だけの本文\n"))
usual(task(0x105, "DEMO-5", "", status="cancelled"))
mixed = task(0x106, "DEMO-6", returns_table([(9, "レビュー")]))
final = comment(mixed, leader, "見直しの種類: 最終レビュー")
forged = comment(mixed, human, "見直しの種類: 最終レビュー", "member")
run(mixed, leader, 50)
run(mixed, agents["claude-principal"], 50, trigger=final)
run(mixed, agents["claude-principal"], None, trigger=forged)
run(mixed, agents["claude-planner"], 10, started="2026-12-28T23:59:00Z", completed=None)
run(mixed, agents["codex-designer"], 20)
run(mixed, stranger, 30)
run(mixed, leader, 9000, started="2026-12-29T00:00:01Z", completed="2026-12-29T00:01:00Z")
run(mixed, leader, 9000, started=None, completed=None)
for number, identifier, extra in ((0x107, "DEMO-7", {"updated": "2026-11-30T23:59:59Z"}),
                                  (0x108, "DEMO-8", {"metadata": {"improve_log": True}}),
                                  (0x109, "DEMO-9", {"project_id": uid(3)})):
    run(task(number, identifier, "", **extra), leader, 9000)
for number in range(4):
    usual(task(0x201 + number, f"SMALL-{number + 1}", returns_table([(1, "レビュー")]), project_id=small))
(work / "world.json").write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")
PY

report() {
	(cd "$test_dir" && env IMPROVE_TEST_DIR="$test_dir" IMPROVE_TEST_ROOT="$root" PATH="$test_dir/bin:$PATH" \
		SQUAD_KIT_ALLOWED_REPOS="$test_dir/allowed-repos" python3 "$improve" costs --project "$1" \
		--project-key demo --member-key ghq --at 2026-12-29T00:00:00Z)
}
snapshot() {
	python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1], encoding="utf-8")), sort_keys=True))' "$test_dir/world.json"
}

echo "== 工程ごとの表と構成の案"
before=$(snapshot)
report "$project" >"$test_dir/report.md" || fail "報告が出ません"
cat >"$test_dir/expected.md" <<'EXPECTED'
### 工程ごとの戻りと費用（直近 28 日）

対象の終わったタスク: 6 件

ループが作ったタスクを除いた数: 0 件

| 工程 | 戻りの数 | 実行の回数 | 実行の時間（秒） | トークンの数 |
| --- | --- | --- | --- | --- |
| 要件 | 0 | 1 | 60 | 10 |
| 設計 | 0 | 1 | 60 | 20 |
| 実装 | 0 | 5 | 3000 | 3000 |
| レビュー | 3 | 11 | 660 | 1550 |
| E2E | 1 | 0 | 0 | 0 |
| マージの判断 | 0 | 0 | 0 | 0 |
| 進行 | 0 | 1 | 60 | 50 |
| 不明 | 0 | 2 | 120 | 30 |

戻りの表が読めないタスク: DEMO-6（戻りの数と割合に入らない）

使用量が分からない実行: 1 回（トークンの数に入らない）

### 構成の案

- 条件: レビューの工程からの戻りが、終わったタスクの半分以上で起きた。根拠の値: 5 件中 3 件。案: 実装の工程のロールのモデルか、思考の強さを上げる
- 条件: security-reviewer のレビューの指摘が 0 件で、トークンが全体の 1 割以上。根拠の値: 指摘 0 件（結果のあるタスク 5 件）、トークン 1000 / 4660（21.5%）。案: security-reviewer を頼む条件を狭める
- 条件: claude-implementer のトークンが全体の 4 割以上で、戻りが 1 割未満。根拠の値: トークン 3000 / 4660（64.4%）、戻りのあるタスク 0 / 5 件。案: claude-implementer を軽いモデルで試す
EXPECTED
diff "$test_dir/expected.md" "$test_dir/report.md" || fail "報告が期待と違います"
[[ $(snapshot) == "$before" ]] || fail "報告の実行でタスクやコメントが変わりました"

echo "== 同じプロジェクトの別のスクワッドの実行と返事も、同じロールに数える（7-1）"
cp "$test_dir/world.json" "$test_dir/world-one-squad.json"
python3 - "$test_dir/world.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
world = json.loads(path.read_text(encoding="utf-8"))
uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
reviewer, task_id = uid(0x60), uid(0x101)
world["agents"][reviewer] = {"id": reviewer, "name": "demo-codex-security-reviewer-abc", "archived_at": None}
world["issue_runs"][task_id].append({
    "id": uid(0x9f0), "issue_id": task_id, "agent_id": reviewer, "status": "completed",
    "created_at": "2026-12-09T09:00:00Z", "started_at": "2026-12-09T10:00:00Z",
    "completed_at": "2026-12-09T10:01:00Z", "trigger_comment_id": None,
    "usage": [{"provider": "codex", "model": "m", "input_tokens": 20, "cache_write_tokens": 0,
               "cache_read_tokens": 100, "output_tokens": 20}]})
world["comments"][task_id].append({
    "id": uid(0x8f0), "author_id": reviewer, "author_type": "agent", "content": "❌ 指摘がある\n確認したコミット: abcdef1",
    "type": "comment", "created_at": "2026-12-09T00:00:00Z", "attachments": []})
path.write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")
PY
report "$project" >"$test_dir/report-two-squads.md" || fail "報告が出ません"
grep -qF -- '| レビュー | 3 | 12 | 720 | 1690 |' "$test_dir/report-two-squads.md" || fail "別のスクワッドの実行がレビューの工程に入っていません"
grep -qF -- '| 不明 | 0 | 2 | 120 | 30 |' "$test_dir/report-two-squads.md" || fail "別のスクワッドの実行が不明に入りました"
if grep -qF -- '指摘が 0 件' "$test_dir/report-two-squads.md"; then fail "別のスクワッドの指摘が構成の案に反映されていません"; fi
cp "$test_dir/world-one-squad.json" "$test_dir/world.json"

echo "== ループが作ったタスクは、作り手によらず数えと費用に入れない（7-3）"
cp "$test_dir/world.json" "$test_dir/world-before-loop.json"
cp "$test_dir/report.md" "$test_dir/report-before-loop.md"
cat >"$test_dir/loop.py" <<'PY'
import json
import sys
from pathlib import Path

path, sample = Path(sys.argv[1]), sys.argv[2]
world = json.loads(path.read_text(encoding="utf-8"))
uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, moved_from, old_sweeper, sweeper, watcher = uid(1), uid(2), uid(0x60), uid(0x61), uid(0x90)


def add(number, title, first_line, creator, creator_type="agent"):
    world["issues"][uid(number)] = {
        "id": uid(number), "identifier": f"LOOP-{number}", "title": title, "status": "done", "project_id": project,
        "metadata": {}, "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-10T00:00:00Z",
        "creator_id": creator, "creator_type": creator_type, "description": first_line + "\n\n本文\n",
        "assignee_id": None, "assignee_type": None, "status_category": "done"}
    world["issue_runs"][uid(number)] = [{
        "id": uid(0xa00 + number), "issue_id": uid(number), "agent_id": uid(0x13), "status": "completed",
        "created_at": "2026-12-09T09:00:00Z", "started_at": "2026-12-09T10:00:00Z",
        "completed_at": "2026-12-09T10:01:00Z", "trigger_comment_id": None,
        "usage": [{"provider": "claude", "model": "m", "input_tokens": 9000, "cache_write_tokens": 0,
                   "cache_read_tokens": 0, "output_tokens": 0}]}]
    world["comments"][uid(number)] = []


if sample == "loop":
    number = 0x500
    for creator, creator_type, stated in ((old_sweeper, "agent", project), (sweeper, "agent", project),
                                          (watcher, "member", project), (old_sweeper, "agent", moved_from)):
        for title, kind in (("改善のループの記録の写し 1〜2 行目", "写し"),
                            ("改善のループの掃除の記録 LOOP-1 1〜2 行目", "記録"),
                            ("改善のループの掃除の報告 LOOP-1", "報告"),
                            ("改善のループの教訓の候補: demo", "教訓の候補")):
            number += 1
            add(number, title, f"改善のループ: {kind} {stated}", creator, creator_type)
else:
    add(0x600, "改善のループの掃除の報告の見直し", f"改善のループ: 報告 {project}", sweeper)
    add(0x601, "改善のループの掃除の報告 LOOP-2", "掃除の報告を直す", sweeper)
    add(0x602, "改善のループの掃除の記録 LOOP-2 1〜2 行目", f"改善のループ: 写し {project}", sweeper)
path.write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")
PY
python3 "$test_dir/loop.py" "$test_dir/world.json" loop
report "$project" >"$test_dir/report.md" || fail "ループのタスクがあると報告が出ません"
sed 's/^ループが作ったタスクを除いた数: 0 件$/ループが作ったタスクを除いた数: 16 件/' "$test_dir/report-before-loop.md" >"$test_dir/expected.md"
diff "$test_dir/expected.md" "$test_dir/report.md" || fail "ループが作ったタスクが数えか費用に入りました"
python3 "$test_dir/loop.py" "$test_dir/world.json" similar
report "$project" >"$test_dir/report.md" || fail "似たタイトルのタスクがあると報告が出ません"
grep -qxF "対象の終わったタスク: 9 件" "$test_dir/report.md" || fail "似たタイトルのふつうのタスクを数えていません: $(<"$test_dir/report.md")"
grep -qxF "ループが作ったタスクを除いた数: 16 件" "$test_dir/report.md" || fail "除いた件数が違います: $(<"$test_dir/report.md")"
cp "$test_dir/world-before-loop.json" "$test_dir/world.json"

echo "== 分母が 5 件未満なら案を出さない"
report "$small" >"$test_dir/report.md" || fail "小さいプロジェクトの報告が出ません"
grep -qxF "対象の終わったタスク: 4 件" "$test_dir/report.md" || fail "件数が違います: $(<"$test_dir/report.md")"
[[ $(tail -n 3 "$test_dir/report.md") == $'### 構成の案\n\n案なし' ]] || fail "分母が 4 件なのに案が出ました: $(<"$test_dir/report.md")"

echo "== 指摘がある観点には条件を狭める案を出さない"
python3 - "$test_dir/world.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
world = json.loads(path.read_text(encoding="utf-8"))
first = next(rows for rows in world["comments"].values() if rows)[0]
first["content"] = "❌ 指摘 1\n確認したコミット: abcdef1"
path.write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")
PY
report "$project" >"$test_dir/report.md" || fail "指摘のある報告が出ません"
! grep -qF "頼む条件を狭める" "$test_dir/report.md" || fail "指摘があるのに狭める案が出ました"
grep -qF "claude-implementer を軽いモデルで試す" "$test_dir/report.md" || fail "ほかの案が消えました"

echo "== 監視・掃除の準備・報告は自分のプロジェクトだけを呼び、指示と構成を変えない"
scope_dir=$test_dir/scope
mkdir -p "$scope_dir/bin" "$scope_dir/guard" "$scope_dir/pylib" "$scope_dir/checkout/.agents/rules" "$scope_dir/checkout/.claude"
chmod 700 "$scope_dir/guard"
ln -s "$improve" "$scope_dir/pylib/improve.py"
printf '%s\n' '# 決まり' >"$scope_dir/checkout/AGENTS.md"
printf '%s\n' '# コードの決まり' >"$scope_dir/checkout/.agents/rules/code.md"
printf '%s\n' '{}' >"$scope_dir/checkout/.claude/settings.json"
cp "$test_dir/bin/multica" "$scope_dir/bin/multica"
cat >"$scope_dir/bin/gh" <<'MOCK'
#!/bin/bash
set -euo pipefail
python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$IMPROVE_TEST_DIR" gh gh-calls.jsonl gh "$IMPROVE_TEST_DIR/world.json" "$@" -- "$@"
MOCK
chmod +x "$scope_dir/bin/gh"
printf '%s\n' 'cat "$IMPROVE_TEST_DIR/usage.json"' >"$scope_dir/usage-read"
printf '%s' '{"claude":{"week":{"used_percent":5},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}' >"$scope_dir/usage.json"
cat >"$scope_dir/scope.py" <<'PY'
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

root = Path(os.environ["IMPROVE_TEST_ROOT"])
work = Path(os.environ["IMPROVE_TEST_DIR"])
sys.dont_write_bytecode = True
sys.path.insert(0, str(work / "pylib"))
import improve

uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, other, squad = uid(1), uid(2), uid(3)
leader, implementer, watcher, sweeper = uid(4), uid(5), uid(9), uid(10)
lesson_store, own_task, second_task, foreign_task, earlier = (uid(number) for number in range(0x30, 0x35))
repository, source = "demo/app", "drecom/multica-squad-kit"
environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}",
               "SQUAD_KIT_STATE_DIR": str(work / "guard"), "SQUAD_KIT_ALLOWED_REPOS": str(work / "allowed-repos"),
               "MULTICA_AGENT_ID": sweeper}


def task(identifier, number, project_id, status="done", updated="2026-12-10T01:00:00Z", metadata=None,
         title=None, description=""):
    return {"id": identifier, "identifier": number, "title": title or number, "status": status,
            "status_category": status, "project_id": project_id, "metadata": metadata or {},
            "created_at": "2026-12-01T00:00:00Z", "updated_at": updated, "creator_id": watcher,
            "creator_type": "member", "description": description, "assignee_id": None, "assignee_type": None}


def seed():
    class_name = improve.PICK_EVENTS["同じ誤りの再発"][1]
    issues = [
        task(own_task, "DEMO-1", project), task(second_task, "DEMO-2", project),
        task(foreign_task, "OTHER-1", other),
        task(earlier, "DEMO-3", project, updated="2026-11-01T00:00:00Z",
             metadata={"improve_class": improve.class_key(class_name), "improve_auto": True},
             description=f"https://github.com/{repository}/pull/7 https://github.com/{source}/pull/40"),
        task(lesson_store, "DEMO-4", project, status="backlog", metadata={"improve_lessons": True},
             title="改善のループの教訓"),
    ]
    mistake = {"author_id": leader, "author_type": "agent", "content": "同じ誤り: 手順の飛ばし 2 回目",
               "created_at": "2026-12-10T00:30:00Z", "attachments": []}
    agents = {identifier: {"id": identifier, "name": f"demo-{name}-ghq", "archived_at": None}
              for identifier, name in ((leader, "orchestrator"), (implementer, "claude-implementer"),
                                       (sweeper, "claude-planner"))}
    members = [{"member_id": identifier, "member_type": "agent", "role": "member"} for identifier in agents]
    world = {"counter": 0, "serial": 0, "run_page": 2, "watcher": watcher, "caller": sweeper,
             "squad": {"id": squad, "name": "DEMO-GHQ", "leader_id": leader, "creator_id": watcher},
             "members": members + [{"member_id": watcher, "member_type": "member", "role": "member"}],
             "agents": agents, "runs": {}, "issue_runs": {}, "attachments": {},
             "autopilots": [{"id": uid(0x900), "title": "改善のループの掃除 demo", "project_id": project,
                             "status": "active", "assignee_type": "agent", "assignee_id": sweeper}],
             "issues": {item["id"]: item for item in issues}, "comments": {item["id"]: [] for item in issues},
             "repository": repository, "pulls": [{"number": 7, "title": "前の対策", "state": "MERGED"}]}
    for number, identifier in enumerate((own_task, second_task, foreign_task)):
        world["comments"][identifier].append({**mistake, "id": uid(0x700 + number)})
    (work / "world.json").write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")


def command(*arguments):
    result = subprocess.run([sys.executable, str(root / "common/monitor/squad-improve"), *arguments],
                            capture_output=True, text=True, env=environment, cwd=work / "checkout")
    assert result.returncode == 0, (arguments[0], result.stdout, result.stderr)
    return result.stdout


def recorded(name):
    path = work / name
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []


def outside(calls, gh_calls, issues):
    reads = (["squad", "get"], ["squad", "member"], ["agent", "get"], ["agent", "list"], ["agent", "tasks"],
             ["issue", "get"], ["issue", "runs"], ["attachment", "download"], ["autopilot", "list"])
    found = []
    for call in calls:
        if call[:2] in (["issue", "list"], ["issue", "search"], ["issue", "create"]):
            allowed = "--project" in call and call[call.index("--project") + 1] == project
        elif call[:2] in (["issue", "assign"], ["issue", "status"]):
            allowed = issues.get(call[2], {}).get("project_id") == project
        elif call[:3] in (["issue", "metadata", "set"], ["issue", "comment", "add"]):
            allowed = issues.get(call[3], {}).get("project_id") == project
        else:
            allowed = call[:2] in reads or call[:3] == ["issue", "comment", "list"]
        if not allowed:
            found.append(call)
    for call in gh_calls:
        if call[:2] != ["pr", "view"] or "--repo" not in call or call[call.index("--repo") + 1] != repository:
            found.append(call)
    return found


def contents():
    files = [root / "setup.sh"]
    for folder in (root / "common", root / "lib", root / "skeleton", work / "checkout"):
        files += [path for path in folder.rglob("*") if path.is_file() and "__pycache__" not in path.parts]
    world = json.loads((work / "world.json").read_text(encoding="utf-8"))
    registered = json.dumps([world["agents"], world["squad"], world["members"]], sort_keys=True, ensure_ascii=False)
    return registered, {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in sorted(files)}
PY
(
	export IMPROVE_TEST_DIR="$scope_dir" IMPROVE_TEST_ROOT="$root" PYTHONPATH="$scope_dir" PYTHONDONTWRITEBYTECODE=1
	python3 - <<'PY'
from scope import *

seed()
state = work / "state"
watch = ["watch", "--project", project, "--squad", squad, "--state", str(state), "--watcher", watcher,
         "--sweep-agent", sweeper, "--usage-read", str(work / "usage-read"), "--repo", repository]
command(*watch, "--at", "2026-12-10T00:00:00Z")
got = json.loads(command(*watch, "--at", "2026-12-10T02:00:00Z"))
assert got["tasks"] == 2 and got["events"] == 2 and len(got["created"]) == 1, got
command("logs", "--project", project, "--watcher", watcher,
        "--sweep-agent", sweeper, "--out", str(work / "out"), "--at", "2026-12-10T02:00:00Z")
(work / "lesson.txt").write_text("手順を飛ばさずに確認する", encoding="utf-8")
lesson = ["--project", project, "--watcher", watcher, "--squad", squad]
(work / "report.md").write_text("掃除の結果の本文", encoding="utf-8")
(work / "records.tsv").write_text("ずれ\tDEMO-9\tscripts/old.sh\tAGENTS.md\n", encoding="utf-8")
command("report", "--project", project, "--watcher", watcher, "--sweep-agent", sweeper, "--sweep-id", "DEMO-9",
        "--text-file", str(work / "report.md"), "--records", str(work / "records.tsv"))
command("lesson", *lesson, "--role", "claude-implementer", "--evidence", own_task,
        "--text-file", str(work / "lesson.txt"))
before = contents()
assert "手順を飛ばさずに確認する" in command("lesson-report", *lesson)
assert "工程ごとの戻りと費用" in command("costs", "--project", project, "--project-key", "demo",
                                         "--member-key", "ghq", "--at", "2026-12-11T00:00:00Z")
after = contents()
assert after == before, {path for path in set(before[1]) | set(after[1]) if before[1].get(path) != after[1].get(path)}
calls, gh_calls = recorded("calls.jsonl"), recorded("gh-calls.jsonl")
kinds = {" ".join(call[:2]) for call in calls}
assert {"issue list", "issue search", "issue create", "issue metadata", "issue comment"} <= kinds, sorted(kinds)
assert not {"issue assign", "issue status"} & kinds, sorted(kinds)
assert gh_calls, "gh を呼んでいません"
issues = json.loads((work / "world.json").read_text(encoding="utf-8"))["issues"]
assert outside(calls, gh_calls, issues) == [], outside(calls, gh_calls, issues)
for sample in (
    ["issue", "list", "--project", other, "--status", "done"],
    ["issue", "list", "--status", "done"],
    ["issue", "search", "手順", "--project", other],
    ["issue", "create", "--project", other, "--title", "件数"],
    ["issue", "comment", "add", foreign_task, "--content", "件数"],
    ["issue", "status", foreign_task, "todo"],
    ["chat", "send", "件数"],
):
    assert outside(calls + [sample], gh_calls, issues) == [sample], sample
for sample in (
    ["pr", "view", "40", "--repo", source, "--json", "number,title,state"],
    ["issue", "create", "--repo", source, "--title", "件数"],
):
    assert outside(calls, gh_calls + [sample], issues) == [sample], sample
PY
) || fail "自分のプロジェクトの外を呼んだか、指示や構成が変わりました"

echo "OK"
