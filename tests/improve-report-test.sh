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

echo "OK"
