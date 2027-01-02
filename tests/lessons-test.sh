#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/lessons.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export LESSONS_TEST_ROOT=$root LESSONS_TEST_DIR=$test_dir
mkdir -p "$test_dir/bin"
cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
second=$LESSONS_TEST_DIR/second-host.json
if [[ -f $second && $1 == squad ]]; then
	own=$(jq -r .squad.id "$second")
	case "$2 $3 ${4-}" in
	"get $own "*) jq -c .squad "$second"; exit ;;
	"member list $own") jq -c .members "$second"; exit ;;
	esac
fi
python3 "$LESSONS_TEST_ROOT/tests/cli-stub.py" improve "$LESSONS_TEST_DIR" multica calls.jsonl world "$LESSONS_TEST_DIR/world.json" "$@" -- "$@"
MOCK
chmod +x "$test_dir/bin/multica"

cat >"$test_dir/helpers.py" <<'PY'
import hashlib
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

root = Path(os.environ["LESSONS_TEST_ROOT"])
work = Path(os.environ["LESSONS_TEST_DIR"])
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("squad_lessons", str(root / "common/monitor/squad-lessons"))
lessons = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(lessons)

uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, squad, store, watcher = uid(1), uid(2), uid(3), uid(4)
evidence, other_evidence, foreign_evidence = uid(5), uid(6), uid(7)
sweeper, codex_sweeper, coder, leader, retired, outsider_agent = (uid(number) for number in range(16, 22))
human, outsider = uid(32), uid(33)
elsewhere = uid(99)


def agent(identifier, name, archived=None):
    return {"id": identifier, "name": name, "archived_at": archived}


def sweep(assignee=sweeper, **fields):
    return {"id": uid(0x900), "title": "改善のループの掃除 testkit", "project_id": project, "status": "active",
            "assignee_type": "agent", "assignee_id": assignee, **fields}


def issue(task, **fields):
    return {"id": task, "identifier": f"TEST-{int(task[-12:], 16)}", "project_id": project,
            "title": "根拠", "status": "done", "metadata": {}, "creator_id": human, "creator_type": "member",
            "created_at": "2098-01-01T00:00:00Z", "updated_at": "2098-01-01T00:00:00Z", "description": "",
            **fields}


def new_world():
    agents = [
        agent(sweeper, "testkit-claude-planner-t1"),
        agent(codex_sweeper, "testkit-codex-planner-t1"),
        agent(coder, "testkit-claude-implementer-t1"),
        agent(leader, "testkit-orchestrator-t1"),
        agent(retired, "testkit-retired-t1", "2026-01-01T00:00:00Z"),
    ]
    members = [{"member_id": item["id"], "member_type": "agent", "role": "member"} for item in agents]
    members.append({"member_id": human, "member_type": "member", "role": "member"})
    return {
        "counter": 0, "serial": 0, "watcher": watcher, "caller": sweeper,
        "squad": {"id": squad, "name": "TESTKIT-T1", "leader_id": leader, "creator_id": human},
        "members": members, "agents": {item["id"]: item for item in agents}, "autopilots": [sweep()],
        "issues": {
            evidence: issue(evidence),
            other_evidence: issue(other_evidence),
            foreign_evidence: issue(foreign_evidence, project_id=elsewhere),
        },
        "comments": {}, "attachments": {},
    }


def load():
    return json.loads((work / "world.json").read_text(encoding="utf-8"))


def save(world):
    (work / "world.json").write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")


def candidates(world=None):
    issues = (world or load())["issues"].values()
    found = [item for item in issues if item["title"].startswith(lessons.TITLE_PREFIX)]
    return sorted(found, key=lambda item: (item["created_at"], item["id"]))


def candidate(number):
    return candidates()[number - 1]


def change(number, **fields):
    world = load()
    world["issues"][candidate(number)["id"]].update(fields)
    save(world)


def stamp(world):
    world["counter"] += 1
    number = world["counter"]
    return number, f"2099-01-01T{number // 3600:02d}:{number // 60 % 60:02d}:{number % 60:02d}Z"


def plant(description, creator=sweeper, creator_type="agent", **fields):
    world = load()
    number, created = stamp(world)
    identifier = uid(0x2000 + number)
    world["issues"][identifier] = issue(identifier, **{
        "identifier": f"NEW-{len(world['issues']) + 1}", "title": f"{lessons.TITLE_PREFIX}claude-implementer",
        "status": "backlog", "creator_id": creator, "creator_type": creator_type, "created_at": created,
        "description": description, **fields})
    save(world)
    return identifier


def body(text, owner=project, role="claude-implementer"):
    return (f"改善のループ: 教訓の候補 {owner}\n\n"
            + lessons.render(owner, role, [("TEST-5", evidence)], text))


def approval(text, role="claude-implementer", owner=project):
    return f"教訓の承認: {lessons.digest(owner, role, text)}"


def say(number, author, author_type, content):
    task = number if isinstance(number, str) else candidate(number)["id"]
    world = load()
    count, created = stamp(world)
    world["comments"].setdefault(task, []).append({
        "id": uid(0x1000 + count), "author_id": author, "author_type": author_type, "content": content,
        "created_at": created, "parent_id": None, "attachments": [],
    })
    save(world)


def writes():
    path = work / "calls.jsonl"
    calls = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []
    return [call for call in calls
            if call[:2] in (["issue", "create"], ["issue", "assign"], ["issue", "status"], ["issue", "update"])
            or call[:3] in (["issue", "comment", "add"], ["issue", "metadata", "set"])]


def forget():
    (work / "calls.jsonl").write_text("", encoding="utf-8")


def rewrite(source, caller, squad_id=squad, extra=()):
    world = load()
    world["caller"] = caller
    save(world)
    command = [sys.executable, str(root / "common/monitor/squad-improve"), "lesson", "--project", project,
               "--squad", squad_id, "--from", source, *extra]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}",
                   "MULTICA_AGENT_ID": caller}
    return subprocess.run(command, capture_output=True, text=True, env=environment)


def run(text, role="claude-implementer", tasks=(evidence,), caller=sweeper, replace=()):
    world = load()
    world["caller"] = caller
    save(world)
    (work / "lesson.txt").write_text(text, encoding="utf-8")
    values = {"--project": project, "--watcher": watcher, "--squad": squad, "--role": role,
              **dict(replace)}
    command = [sys.executable, str(root / "common/monitor/squad-improve"), "lesson"]
    for name, value in values.items():
        command += [name, value] if value is not None else []
    for task in tasks:
        command += ["--evidence", task]
    command += ["--text-file", str(work / "lesson.txt")]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    environment.pop("MULTICA_AGENT_ID", None)
    if caller is not None:
        environment["MULTICA_AGENT_ID"] = caller
    return subprocess.run(command, capture_output=True, text=True, env=environment)


def written(text, **options):
    result = run(text, **options)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def rejected(label, expected, text="検証の手順を直す", **options):
    before = load()["issues"]
    forget()
    result = run(text, **options)
    assert result.returncode == 1, (label, result.returncode, result.stdout, result.stderr)
    assert result.stdout == "", (label, result.stdout)
    assert result.stderr.startswith("エラー: ") and expected in result.stderr, (label, result.stderr)
    assert load()["issues"] == before, label
    assert [call for call in writes() if call[:2] != ["issue", "create"]] == [], (label, writes())


def read():
    comments = load()["comments"]
    found = lessons.read_candidates(candidates(), project)
    return [{**item, "status": "拒否" if item["reason"] else lessons.candidate_status(
        item, {human}, lambda arguments: comments.get(arguments[3], []))} for item in found]


def shown(role="claude-implementer", task=evidence, squad_id=squad):
    command = [sys.executable, str(root / "common/monitor/squad-lessons"), task, "--role", role, "--squad", squad_id]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    result = subprocess.run(command, capture_output=True, text=True, env=environment)
    assert result.returncode == 0, (result.returncode, result.stderr)
    return result.stdout, result.stderr


def lesson_report(squad_id=squad):
    command = [sys.executable, str(root / "common/monitor/squad-improve"), "lesson-report", "--project", project,
               "--watcher", watcher, "--squad", squad_id]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    return subprocess.run(command, capture_output=True, text=True, env=environment)


def report(squad_id=squad):
    result = lesson_report(squad_id)
    assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
    return result.stdout
PY
export PYTHONPATH=$test_dir

echo "== 教訓の候補は、1 つずつ backlog のタスクにする"
python3 - <<'PY'
from helpers import *

save(new_world())
forget()
first = "生成物を変えたら、生成し直して差分を確認する"
result = written(first + "\n", tasks=(evidence, other_evidence, evidence))
checked = lessons.digest(project, "claude-implementer", first)
assert result == {"task": "NEW-4", "digest": checked, "status": "承認待ち", "posted": True}, result
assert len(checked) == 12 and set(checked) <= set("0123456789abcdef"), checked
assert len(candidates()) == 1 and load()["comments"] == {}, load()
made = candidate(1)
assert (made["title"], made["status"], made["project_id"]) == (
    "改善のループの教訓の候補: claude-implementer", "backlog", project), made
assert (made["creator_id"], made["creator_type"], made["assignee_id"], made["metadata"]) == (
    sweeper, "agent", None, {}), made
text = made["description"]
assert text.startswith(f"改善のループ: 教訓の候補 {project}\n\nロール: claude-implementer\n"), text
assert f"根拠: [TEST-5](mention://issue/{evidence})、[TEST-6](mention://issue/{other_evidence})\n" in text, text
assert f"```text\n{first}\n```\n" in text, text
assert f"```text\n教訓の承認: {checked}\n```\n" in text, text
assert "`教訓の取り消し`" in text, text
assert "承認か取り消しの行だけのコメントを書いてください。" in text, text
assert "承認しても `backlog` のまま置いてください。" in text, text
assert "mention://agent" not in text and "mention://member" not in text, text
assert [call[:2] for call in writes()] == [["issue", "create"]], writes()
assert writes()[0][writes()[0].index("--project") + 1] == project, writes()

second = written("テストの期待値を変えたら、根拠を返事に書く", role="codex-planner")
assert second["task"] == "NEW-5" and second["posted"], second
assert candidate(2)["title"] == "改善のループの教訓の候補: codex-planner", candidate(2)

again = written(f"  {first}  ")
assert again == {"task": "NEW-4", "digest": checked, "status": "承認待ち", "posted": False}, again
change(1, status="cancelled")
say(1, human, "member", "教訓の取り消し")
assert written(first) == {"task": "NEW-4", "digest": checked, "status": "取り消し", "posted": False}
assert len(candidates()) == 2
other_role = written(first, role="codex-planner")
assert other_role["task"] == "NEW-6" and other_role["digest"] != checked, other_role

limit = written("あ" * 200)
assert limit["task"] == "NEW-7" and limit["posted"], limit
assert [entry["status"] for entry in read()] == ["取り消し", "承認待ち", "承認待ち", "承認待ち"], read()

ignored = written("監視の指定は使わない", replace={"--watcher": None})
assert ignored["posted"], ignored

world = load()
world["move_after_get"] = {evidence: elsewhere}
save(world)
forget()
moved = written("根拠が移っても自分のプロジェクトに作る")
assert moved["posted"], moved
assert [call[:2] for call in writes()] == [["issue", "create"]], writes()
assert writes()[0][writes()[0].index("--project") + 1] == project, writes()
PY

echo "== 書けない候補は作らない"
python3 - <<'PY'
from helpers import *

save(new_world())
hidden = {
    "空": ("   ", "本文が空です"),
    "201 字": ("あ" * 201, "200 字を超えています"),
    "2 行": ("1 行目\n2 行目", "U+000A"),
    "タブ": ("前\t後", "U+0009"),
    "方向の制御": ("前\u202e後", "U+202E"),
    "幅のない空白": ("前\u200b後", "U+200B"),
    "タグの文字": ("前\U000e0041後", "U+E0041"),
    "私用の文字": ("前\ue000後", "U+E000"),
    "割り当てのない文字": ("前\u0378後", "U+0378"),
    "異体字セレクタ": ("葛\U000e0100", "異体字セレクタ"),
    "絵文字の表示の指定": ("前\ufe0f後", "異体字セレクタ"),
    "全角の空白": ("前\u3000後", "U+3000"),
    "改行しない空白": ("前\u00a0後", "U+00A0"),
    "行の区切り": ("前\u2028後", "U+2028"),
    "空白に見える字": ("前\u3164後", "U+3164"),
    "タグ": ("<!-- 隠す -->", "`<`を含みます"),
    "コードブロック": ("前```後", "バッククォート"),
    "リンク": ("[手順](docs)を読む", "Markdown のリンクか画像"),
    "参照のリンク": ("[手順][1]を読む", "Markdown のリンクか画像"),
    "参照の定義": ("[1]: docs", "Markdown のリンクか画像"),
    "画像": ("![図]を見る", "Markdown のリンクか画像"),
    "URL": ("HTTPS://example.com を読む", "URL かメンション"),
    "www": ("www.example.com を読む", "URL かメンション"),
    "メール": ("mailto:a@example.com へ送る", "URL かメンション"),
    "メンション": ("mention://agent/x を呼ぶ", "URL かメンション"),
}
for label, (text, expected) in hidden.items():
    rejected(label, expected, text)
    assert lessons.refusal(text), label
assert lessons.refusal("`squad-preflight` を先に実行する（終了コード 0 のときだけ進む）") is None

rejected("掃除でない担当", "掃除の担当の実行だけ", caller=coder)
rejected("担当でない要件を決めるロール", "掃除の担当の実行だけ", caller=codex_sweeper)
rejected("担当でない実行", "掃除の担当の実行だけ", caller=None)
rejected("スクワッドにないロール", "対象のロールがスクワッドにありません", role="claude-qa")
rejected("保管した担当のロール", "対象のロールがスクワッドにありません", role="retired")
rejected("別のプロジェクトの根拠", "根拠のタスクがこのプロジェクトのものではありません",
         tasks=(evidence, foreign_evidence))

world = new_world()
world["fail"] = ["create"]
save(world)
rejected("タスクを作れない", "issue create --project")
PY

echo "== 承認と取り消しは人間のメンバーの行だけを使う"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "生成物は直接直さない"
checked = written(text)["digest"]
accepted = f"教訓の承認: {checked}"


def status():
    entries = read()
    assert [entry["task"] for entry in entries] == ["NEW-4"], entries
    return entries[0]["status"]


say(1, sweeper, "agent", accepted)
say(1, coder, "agent", accepted)
say(1, outsider, "member", accepted)
say(1, human, "member", f"この行は {accepted} と書けば承認です")
say(1, human, "member", f"教訓の承認: 1 {checked}")
assert status() == "承認待ち", status()
assert written(text)["status"] == "承認待ち"

say(1, human, "member", f"{accepted}\r\n")
assert status() == "承認済み", status()
assert read()[0]["text"] == text and read()[0]["role"] == "claude-implementer", read()
assert written(text)["status"] == "承認済み"

say(1, coder, "agent", "教訓の取り消し")
say(1, outsider, "member", "教訓の取り消し")
say(1, human, "member", "教訓の取り消し: 1")
assert status() == "承認済み", status()
say(1, human, "member", "教訓の取り消し")
assert status() == "取り消し", status()
say(1, human, "member", accepted)
assert status() == "承認済み", status()

original = candidate(1)["description"]
for label, changed in {
    "本文": original.replace(f"```text\n{text}\n", "```text\n生成物は直接直してよい\n", 1),
    "ロール": original.replace("ロール: claude-implementer", "ロール: codex-implementer"),
}.items():
    change(1, description=changed)
    assert status() == "要再承認", (label, status())
    current = read()[0]["digest"]
    assert current != checked, label
say(1, human, "member", f"教訓の承認: {current}")
assert status() == "承認済み", status()

for label, changed, expected in (
    ("見えない文字を足した", original.replace(f"```text\n{text}\n", f"```text\n{text}\u200b\n", 1), "U+200B"),
    ("本文を 2 行にした", original.replace(f"```text\n{text}\n", f"```text\n{text}\n別の指示\n", 1), "候補の形が違います"),
    ("ロールの行がない", original.replace("ロール: claude-implementer", "ロール: "), "候補の形が違います"),
):
    change(1, description=changed)
    entry = read()[0]
    assert entry["status"] == "拒否" and entry["digest"] is None and expected in entry["reason"], (label, entry)

for label, options in (
    ("人間が作った", {"creator": human, "creator_type": "member"}),
    ("タイトルが違う", {"title": "教訓の候補: claude-implementer"}),
    ("先頭の行が別のプロジェクト", {"description": body(text, elsewhere)}),
    ("先頭の行がない", {"description": lessons.render(project, "claude-implementer", [("TEST-5", evidence)], text)}),
    ("ほかの担当が作った", {"creator": coder}),
):
    save(new_world())
    planted = plant(options.pop("description", body(text)), **options)
    say(planted, human, "member", accepted)
    assert shown() == ("", ""), (label, shown())
    result = written(text)
    assert result["posted"] and result["task"] == "NEW-5", (label, result)
PY

echo "== 承認と取り消しは、その行だけでできたコメントを数える"
python3 - <<'PY'
from helpers import *

save(new_world())
first, second = "生成物は直接直さない", "検証の手順を直す"
accepted = [f"教訓の承認: {written(text)['digest']}" for text in (first, second)]
revocation = "教訓の取り消し"


def mixed(line, other):
    mention = f"[@担当](mention://agent/{coder})"
    return {
        "前に説明の行": f"確認した。\n{line}",
        "後ろに説明の行": f"{line}\n確認した。",
        "同じ行に説明": f"{line} で確認した",
        "並べた行に説明": f"{line}\n{other}\n以上",
        "メンションの行": f"{mention}\n{line}",
        "同じ行にメンション": f"{mention} {line}",
        "引用の記号": f"> {line}",
        "引用の行を添える": f"> 候補を見た\n\n{line}",
        "コードブロックの囲み": f"```text\n{line}\n```",
        "空白の字下げ": f"    {line}",
        "タブの字下げ": f"\t{line}",
        "全角の空白の字下げ": f"\u3000{line}",
        "2 行目の字下げ": f"{line}\n {other}",
    }


def unchanged(line, other):
    before = shown(), report()
    for label, content in mixed(line, other).items():
        say(1, human, "member", content)
        assert (shown(), report()) == before, (label, shown(), report())


def reflected(statuses):
    texts = (first, second)
    approved = [text for text, status in zip(texts, statuses) if status == "承認済み"]
    output = "".join(f"- {text}\n" for text in approved)
    assert shown() == (f"承認した教訓:\n{output}" if output else "", ""), (statuses, shown())
    got = report()
    for number, status in enumerate(statuses, 1):
        task = candidate(number)
        head = f"[{task['identifier']}](mention://issue/{task['id']})（ロール: claude-implementer、"
        assert (head in got) == (status != "取り消し"), (statuses, got)
        assert head not in got or f"{head}{status}）" in got, (statuses, got)
    pending = [f"[{candidate(number)['identifier']}](mention://issue/{candidate(number)['id']})"
               for number, status in enumerate(statuses, 1) if status == "承認待ち"]
    linked = f"（{'、'.join(pending)}）" if pending else ""
    assert f"承認待ちの教訓: {len(pending)} 件{linked}\n" in got, (statuses, got)
    count = f"claude-implementer {len(approved)} 件" if approved else "なし"
    assert f"ロールごとの承認済みの教訓: {count}\n" in got, (statuses, got)


reflected(["承認待ち", "承認待ち"])
unchanged(accepted[0], revocation)
reflected(["承認待ち", "承認待ち"])
say(2, human, "member", accepted[0])
reflected(["承認待ち", "要再承認"])
say(2, human, "member", revocation)
reflected(["承認待ち", "取り消し"])
say(1, human, "member", accepted[0])
reflected(["承認済み", "取り消し"])
unchanged(revocation, accepted[0])
reflected(["承認済み", "取り消し"])
say(1, human, "member", revocation)
reflected(["取り消し", "取り消し"])
say(1, human, "member", f"\r\n{accepted[0]}  \r\n\r\n{accepted[0]}\u3000\r\n")
say(2, human, "member", f"{revocation}\n{accepted[1]}")
reflected(["承認済み", "承認済み"])
say(1, human, "member", f"{accepted[0]}\n{revocation}")
reflected(["取り消し", "承認済み"])
say(1, human, "member", f"{accepted[0]}\n{accepted[1]}")
reflected(["要再承認", "承認済み"])
PY

echo "== 承認していない候補、承認のあとに変わった候補、backlog でない候補は出さない"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
empty = ("", "")
assert shown() == empty, shown()
written(text)
accepted = approval(text)
for label, author, author_type in (
    ("承認なし", None, None),
    ("エージェントの承認", coder, "agent"),
    ("スクワッドの外の人の承認", outsider, "member"),
):
    if author:
        say(1, author, author_type, accepted)
    assert shown() == empty, (label, shown())
old = "教訓の承認: " + hashlib.sha256(f"claude-implementer\n{text}".encode("utf-8")).hexdigest()[:12]
assert old != accepted, old
say(1, human, "member", old)
assert shown() == empty, shown()
say(1, human, "member", accepted)
approved = (f"承認した教訓:\n- {text}\n", "")
assert shown() == approved, shown()

original = candidate(1)["description"]
change(1, description=original.replace(text, "変えた本文"))
assert shown() == empty, shown()
change(1, description=original)
assert shown() == approved, shown()
for status in ("todo", "in_review", "done", "cancelled"):
    change(1, status=status)
    assert shown() == empty, (status, shown())
    got = report()
    assert "#### 教訓の一覧\n\nなし\n" in got, (status, got)
    assert got.endswith("#### `backlog` でない承認済みの候補\n\n"
                        "- NEW-4: 承認の行はあるが、`backlog` でないので、ロールに渡らない\n"), (status, got)
change(1, status="backlog")
assert report().endswith("#### `backlog` でない承認済みの候補\n\nなし\n"), report()

world = load()
world["autopilots"] = [sweep(), sweep(id=uid(0x902), project_id=elsewhere)]
save(world)
assert shown(task=foreign_evidence) == empty, shown(task=foreign_evidence)
change(1, project_id=elsewhere)
assert shown() == empty, shown()
assert shown(task=foreign_evidence) == empty, shown(task=foreign_evidence)
change(1, description=original.replace(f"改善のループ: 教訓の候補 {project}", f"改善のループ: 教訓の候補 {elsewhere}", 1))
assert shown(task=foreign_evidence) == empty, shown(task=foreign_evidence)
say(1, human, "member", approval(text, owner=elsewhere))
assert shown(task=foreign_evidence) == approved, shown(task=foreign_evidence)

save(new_world())
plant(body(text), creator=coder)
say(1, human, "member", accepted)
assert shown() == empty, shown()
PY

echo "== 承認した教訓は、ロールが合う同じプロジェクトの実行に全部出す"
python3 - <<'PY'
from helpers import *

save(new_world())
texts = [f"手順 {number} を確認する" for number in range(1, 12)]
for number, text in enumerate(texts, 1):
    written(text)
    say(number, human, "member", approval(text))
expected = "承認した教訓:\n" + "".join(f"- {text}\n" for text in texts)
assert shown() == (expected, ""), shown()
empty = ("", "")
assert shown(role="claude-fixer") == empty, shown(role="claude-fixer")
assert shown(task=foreign_evidence) == empty, shown(task=foreign_evidence)

world = load()
world["page_cap"] = 3
save(world)
assert shown() == (expected, ""), shown()
PY

echo "== 読めないときは警告を 1 行だけ出して、実行を止めない"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
written(text)
say(1, human, "member", approval(text))


def warned(label, **options):
    stdout, stderr = shown(**options)
    assert stdout == "", (label, stdout)
    assert stderr.startswith("squad-lessons: 教訓を読めないので出しません（"), (label, stderr)
    assert stderr.count("\n") == 1, (label, stderr)


warned("ないタスク", task=uid(77))
assert shown() == (f"承認した教訓:\n- {text}\n", ""), shown()
world = load()
world["members"] = None
save(world)
warned("メンバーを読めない")
PY

echo "== 書き手として認めるのは、今の掃除の担当の 1 つだけ"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
written(text)
say(1, human, "member", approval(text))
ready = load()
approved = (f"承認した教訓:\n- {text}\n", "")


def changed(**fields):
    world = json.loads(json.dumps(ready))
    world.update(fields)
    save(world)
    return world


def unverified(label):
    stdout, stderr = shown()
    assert stdout == "", (label, stdout)
    assert stderr.startswith("squad-lessons: 教訓を読めないので出しません（今の掃除の担当を確認できません: "), (label, stderr)
    assert stderr.endswith("。担当のスクワッドを替えたときはセットアップを再実行する）\n"), (label, stderr)
    assert stderr.count("\n") == 1, (label, stderr)
    rejected(label, "今の掃除の担当を確認できません", "別の手順を足す")
    result = lesson_report()
    assert result.returncode == 1 and result.stdout == "", (label, result)
    assert "今の掃除の担当を確認できません" in result.stderr, (label, result.stderr)


moved = uid(23)
for label, fields in (
    ("掃除がない", {"autopilots": []}),
    ("掃除が 2 つ", {"autopilots": [sweep(), sweep(id=uid(0x901), status="paused")]}),
    ("掃除を読めない", {"fail": ["autopilot-list"]}),
    ("ほかのプロジェクトの掃除だけ", {"autopilots": [sweep(project_id=elsewhere)]}),
    ("タイトルが違う", {"autopilots": [sweep(title="改善のループの掃除 other")]}),
    ("担当がエージェントでない", {"autopilots": [sweep(assignee_type="squad")]}),
    ("要件を決めるロールでない担当", {"autopilots": [sweep(coder)]}),
    ("別のスクワッドの担当", {"autopilots": [sweep(moved)],
                              "agents": {**ready["agents"], moved: agent(moved, "testkit-claude-planner-t2")}}),
):
    changed(**fields)
    unverified(label)

changed(autopilots=[sweep(status="paused")])
assert shown() == approved, shown()
changed(autopilots=[sweep(codex_sweeper, project_id=elsewhere), sweep()])
assert shown() == approved, shown()

changed(autopilots=[sweep(codex_sweeper)])
assert shown() == ("", ""), shown()
rejected("前の担当", "掃除の担当の実行だけ", "別の手順を足す")
got = report()
assert ("#### 書き直す候補\n\n- NEW-4: 承認の行はあるが、書き手が今の掃除の担当でないので、ロールに渡らない\n\n"
        "#### 人間が選ぶ候補\n\nなし\n\n" in got), got
assert "claude-implementer 1 件" not in got, got

world = new_world()
world["autopilots"] = []
save(world)
assert shown() == ("", ""), shown()
PY

echo "== 掃除の報告に、教訓の一覧、拒んだ候補、書き直す候補を載せる"
python3 - <<'PY'
from helpers import *


def link(identifier):
    task = next(item for item in candidates() if item["identifier"] == identifier)
    return f"[{identifier}](mention://issue/{task['id']})"


def expected(pending, counts, listed, rejected_lines=(), former=()):
    links = "、".join(link(identifier) for identifier in pending)
    lines = ["### 教訓", "", f"承認待ちの教訓: {len(pending)} 件{f'（{links}）' if pending else ''}", "",
             f"ロールごとの承認済みの教訓: {counts}", "", "#### 教訓の一覧"]
    for identifier, status, text in listed:
        lines += ["", f"{link(identifier)}（ロール: claude-implementer、{status}）", "", "```text", text, "```"]
    if not listed:
        lines += ["", "なし"]
    lines += ["", "#### 拒んだ候補", "", *(rejected_lines or ["なし"])]
    lines += ["", "#### 書き直す候補", "", *(former or ["なし"])]
    lines += ["", "#### 人間が選ぶ候補", "", "なし"]
    lines += ["", "#### `backlog` でない承認済みの候補", "", "なし"]
    return "\n".join(lines) + "\n"


def approve(number, text):
    say(number, human, "member", approval(text))


save(new_world())
assert report() == expected([], "なし", []), report()
first = "生成物を変えたら、生成し直して差分を確認する"
second = "テストの期待値を変えたら、根拠を返事に書く"
revoked = "検証の手順を直す"
for text in (first, second, revoked):
    written(text)
approve(1, first)
approve(3, revoked)
say(3, human, "member", "教訓の取り消し")
hidden = ("前\u200b後", "前\u202e後", "前\U000e0041後", "前<!-- 隠す -->後", "[手順](docs)を読む")
for number, text in enumerate(hidden, 4):
    plant(body(text))
    approve(number, text)
refused = [
    "- NEW-7: 改行か、制御文字などの見えない文字を含みます（U+200B）",
    "- NEW-8: 改行か、制御文字などの見えない文字を含みます（U+202E）",
    "- NEW-9: 改行か、制御文字などの見えない文字を含みます（U+E0041）",
    "- NEW-10: `<`を含みます",
    "- NEW-11: Markdown のリンクか画像の書き方を含みます",
]
got = report()
assert got == expected(["NEW-5"], "claude-implementer 1 件",
                       [("NEW-4", "承認済み", first), ("NEW-5", "承認待ち", second)], refused), got
assert shown() == (f"承認した教訓:\n- {first}\n", ""), shown()
change(4, status="done")
assert report() == got, report()

successor = uid(22)
world = load()
world["agents"][sweeper]["archived_at"] = "2099-02-01T00:00:00Z"
world["agents"][successor] = agent(successor, "testkit-claude-planner-t1")
world["members"].append({"member_id": successor, "member_type": "agent", "role": "member"})
world["autopilots"] = [sweep(successor)]
save(world)
former = ["- NEW-4: 承認の行はあるが、書き手が今の掃除の担当でないので、ロールに渡らない"]
got = report()
assert got == expected([], "なし", [], refused, former), got
assert shown() == ("", ""), shown()

rewritten = written(first, caller=successor)
assert rewritten["posted"] and rewritten["task"] == "NEW-12", rewritten
got = report()
assert got == expected(["NEW-12"], "なし", [("NEW-12", "承認待ち", first)], refused), got
assert shown() == ("", ""), shown()
approve(9, first)
forget()
got = report()
assert got == expected([], "claude-implementer 1 件", [("NEW-12", "承認済み", first)], refused), got
assert writes() == [], writes()
assert shown() == (f"承認した教訓:\n- {first}\n", ""), shown()

change(9, description=candidate(9)["description"].replace(f"```text\n{first}\n", "```text\n変えた本文\n", 1))
got = report()
assert got == expected([], "なし", [("NEW-12", "要再承認", "変えた本文")], refused, former), got
PY

echo "== 掃除を別のスクワッドへ替えると、前の候補を 2 つの一覧に分け、識別子で書き直す"
python3 - <<'PY'
from helpers import *

next_squad, next_sweeper, next_coder, next_human, both = (uid(number) for number in (50, 51, 52, 53, 54))
world = new_world()
world["members"].append({"member_id": both, "member_type": "member", "role": "member"})
save(world)
old_only, shared, unapproved, revoked, closed = ("前の人だけが承認した手順", "両方の人が承認した手順", "承認のない手順",
                                                 "取り消した手順", "閉じた手順")
for text in (old_only, shared, unapproved, revoked, closed):
    written(text)
for number, author, text in ((1, human, old_only), (2, both, shared), (4, human, revoked), (5, both, closed)):
    say(number, author, "member", approval(text))
say(4, human, "member", "教訓の取り消し")
hidden = plant(body("前\u200b後"))
say(hidden, human, "member", approval("前\u200b後"))
outside_revoked, own_revoked = "外の人が取り消した手順", "今の人が取り消した手順"
written(outside_revoked)
say(7, both, "member", approval(outside_revoked))
say(7, human, "member", "教訓の取り消し")
written(own_revoked)
say(8, both, "member", approval(own_revoked))
say(8, both, "member", "教訓の取り消し")
say(8, human, "member", approval(own_revoked))
change(5, status="done")

world = load()
world["agents"][next_sweeper] = agent(next_sweeper, "testkit-claude-planner-t2")
world["agents"][next_coder] = agent(next_coder, "testkit-claude-implementer-t2")
world["autopilots"] = [sweep(next_sweeper)]
save(world)
(work / "second-host.json").write_text(json.dumps({
    "squad": {"id": next_squad, "name": "TESTKIT-T2", "leader_id": next_coder, "creator_id": next_human},
    "members": [{"member_id": identifier, "member_type": kind, "role": "member"} for identifier, kind in (
        (next_sweeper, "agent"), (next_coder, "agent"), (next_human, "member"), (both, "member"))],
}), encoding="utf-8")

rewritable = "承認の行はあるが、書き手が今の掃除の担当でないので、ロールに渡らない"
choosable = "書き手が今の掃除の担当でなく、承認したのは掃除を持つスクワッドの外の人だけなので、ロールに渡らない"
closed_line = "- NEW-8: 承認の行はあるが、`backlog` でないので、ロールに渡らない"


def sections(got):
    return {part.split("\n", 1)[0]: part.split("\n", 1)[1].strip() for part in got.split("#### ")[1:]}


def refused(label, source, expected, caller=next_sweeper, extra=()):
    before = load()["issues"]
    forget()
    result = rewrite(source, caller, next_squad, extra)
    assert result.returncode == 1 and result.stdout == "", (label, result.returncode, result.stdout, result.stderr)
    assert result.stderr.startswith("エラー: ") and expected in result.stderr, (label, result.stderr)
    assert load()["issues"] == before and writes() == [], (label, writes())


def rewritten(source):
    result = rewrite(source, next_sweeper, next_squad)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


forget()
got = report(next_squad)
parts = sections(got)
assert parts["書き直す候補"] == f"- NEW-5: {rewritable}\n- NEW-8: {rewritable}\n- NEW-10: {rewritable}", got
assert parts["人間が選ぶ候補"] == f"- NEW-4: {choosable}", got
assert parts["`backlog` でない承認済みの候補"] == closed_line, got
assert parts["教訓の一覧"] == "なし" and "承認待ちの教訓: 0 件\n" in got, got
assert shown(squad_id=next_squad) == ("", "") and writes() == [], (shown(squad_id=next_squad), writes())

refused("一覧にない識別子", "NEW-99", "NEW-99 はこのプロジェクトの教訓の候補ではありません")
refused("候補でないタスク", "TEST-5", "TEST-5 はこのプロジェクトの教訓の候補ではありません")
refused("承認がない", "NEW-6", "NEW-6 には、今の本文とロールに合う人間の承認がないか")
refused("取り消した", "NEW-7", "NEW-7 には、今の本文とロールに合う人間の承認がないか")
refused("検査で拒む", "NEW-9", "NEW-9 は検査に通りません")
refused("今のスクワッドが取り消した", "NEW-11", "NEW-11 には、今の本文とロールに合う人間の承認がないか")
refused("担当でない実行", "NEW-4", "掃除の担当の実行だけ", caller=sweeper)
for extra in (("--role", "claude-implementer"), ("--evidence", evidence), ("--text-file", str(work / "lesson.txt"))):
    refused(extra[0], "NEW-4", "--from は、--role、--evidence、--text-file と一緒に渡せません", extra=extra)

chosen = rewritten("NEW-4")
checked = lessons.digest(project, "claude-implementer", old_only)
assert chosen == {"task": "NEW-12", "digest": checked, "status": "承認待ち", "posted": True}, chosen
made = candidate(9)
assert (made["identifier"], made["creator_id"], made["status"]) == ("NEW-12", next_sweeper, "backlog"), made
assert made["description"] == candidate(1)["description"], made
assert rewritten("NEW-4") == {**chosen, "posted": False} and len(candidates()) == 9, candidates()
assert all(rewritten(source)["posted"] for source in ("NEW-5", "NEW-8", "NEW-10")), candidates()
refused("今の担当の候補", "NEW-12", "NEW-12 は今の掃除の担当が書いた候補です")

got = report(next_squad)
parts = sections(got)
assert parts["書き直す候補"] == parts["人間が選ぶ候補"] == parts["`backlog` でない承認済みの候補"] == "なし", got
assert "承認待ちの教訓: 4 件" in got, got
say(9, human, "member", approval(old_only))
assert shown(squad_id=next_squad) == ("", ""), shown(squad_id=next_squad)
say(9, next_human, "member", approval(old_only))
assert shown(squad_id=next_squad) == (f"承認した教訓:\n- {old_only}\n", ""), shown(squad_id=next_squad)
(work / "second-host.json").unlink()
PY

echo "== 使うホストは、監視の 3 ロールを除く全部のロールの指示に行を 1 つ付ける"
(
	source "$root/tests/project-test-lib.sh"
	mv "$test_dir/bin/multica" "$test_dir/bin/multica-project"
	cat >"$test_dir/bin/multica" <<'STUB'
#!/bin/bash
first=$TEST_DB/first-host.json
if [[ -f $first ]]; then
	sweep=$(jq -r .squad.id "$first")
	case "$1 $2 $3 ${4-}" in
	"agent get first-sweeper "*) jq -c .sweeper "$first"; exit ;;
	"squad get $sweep "*) jq -c .squad "$first"; exit ;;
	"squad member list $sweep") jq -c .members "$first"; exit ;;
	"squad member list squad-a") echo '[]'; exit ;;
	"squad list "*)
		"$(dirname "$0")/multica-project" "$@" | jq -c --slurpfile first "$first" '. + [$first[0].squad]'
		exit
		;;
	esac
fi
[[ $1 == issue ]] || exec "$(dirname "$0")/multica-project" "$@"
jq -nc --args '$ARGS.positional' -- "$@" >>"$TEST_DB/calls"
exec python3 "$TEST_ISSUE_STUB" "$TEST_DB" "$@"
STUB
	chmod +x "$test_dir/bin/multica"
	export TEST_ISSUE_STUB="$root/tests/setup-runtime-cli.py"
	awk '{print} $0=="source \"$root/lib/project.sh\"" {print "source \"$root/lib/setup-issues.sh\""}' "$test_dir/driver" >"$test_dir/driver-stores"
	mv "$test_dir/driver-stores" "$test_dir/driver"
	make_extension
	mkdir -p "$test_dir/extension/agents"
	printf '%s\n' '---' 'name: "{{project_key}}-extra-check-{{member_key}}"' 'model: claude-sonnet-5-6' 'thinking_level: high' 'role: Project checks' '---' '## このプロジェクトの値' '' 'Check the project.' >"$test_dir/extension/agents/extra-check.md"
	export TEST_EXTENSION_DIR="$test_dir/extension" TEST_ROLE_COUNT=25 TEST_LESSON_SQUAD=yes

	reset_db
	echo '{"issues":[]}' >"$TEST_DB/db.json"
	echo '[]' >"$TEST_DB/autopilots.json"
	: >"$TEST_DB/calls"
	improve_loop=remote run
	jq -es '[.[] | select(.[0]=="issue" and (.[1]=="create" or .[1]=="update" or .[1]=="metadata") and (join(" ") | test("改善のループの(記録|教訓)|improve_store|improve_lessons")))] == []' "$TEST_DB/calls" >/dev/null
	: >"$TEST_DB/calls"
	improve_loop=remote run
	jq -es '[.[] | select(.[0]=="issue" and (.[1]=="create" or .[1]=="update" or (.[1]=="metadata" and .[2]=="set")))] == []' "$TEST_DB/calls" >/dev/null
	jq -n --arg project "$(jq -rs '.[] | select(.title!="Other") | .id' "$TEST_DB"/projects/*.json)" '{issues:[
		["improve_store","改善のループの記録"],["improve_lessons","改善のループの教訓"] |
		{id:.[0],identifier:.[0],title:.[1],status:"backlog",project_id:$project,creator_id:"first-person",creator_type:"member",metadata:{(.[0]):true},labels:[]}]}' >"$TEST_DB/db.json"
	echo '[]' >"$TEST_DB/roster.json"
	: >"$TEST_DB/calls"
	improve_loop=remote run
	jq -es '[.[] | select(.[0]=="issue" and (.[1]=="create" or .[1]=="update" or (.[1]=="metadata" and .[2]=="set")))] == []' "$TEST_DB/calls" >/dev/null
	echo '{"issues":[]}' >"$TEST_DB/db.json"
	python3 - "$TEST_DB" <<'PY'
import json
import sys
from pathlib import Path

db = Path(sys.argv[1])
squad = json.loads((db / "squad.json").read_text(encoding="utf-8"))["id"]
agents = [json.loads(path.read_text(encoding="utf-8")) for path in (db / "agents").glob("*.json")]
found = {agent["name"][len("demo-"):-len("-owner")]: agent["instructions"]
         for agent in agents if agent["name"].startswith("demo-")}
monitors = {"ci-monitor", "usage-monitor", "dependabot-merger"}
assert len(found) == 25 and monitors < set(found) and "extra-check" in found, sorted(found)
for role, instructions in found.items():
    lines = [line for line in instructions.split("\n") if "squad-lessons" in line]
    if role in monitors:
        assert lines == [], (role, lines)
        continue
    expected = ("タスクのある実行では、コメントだけを書く実行も含め、最初に "
                f"`squad-lessons <タスク> --role {role} --squad {squad}` を実行し、出た教訓に従う。")
    assert lines == [expected], (role, lines)
    assert instructions.rstrip("\n").endswith(expected), role
    assert instructions.index("このプロジェクトの値") < instructions.index(expected), role
PY

	improve_loop=off run
	jq -es 'all(.[] | select(.name|startswith("demo-")); .instructions | contains("squad-lessons") | not)' "$TEST_DB"/agents/*.json >/dev/null

	echo "== 監視は別のホストでは、掃除を持つスクワッドの ID を埋め、1 台目で承認した教訓を同じ内容で出す"
	python3 - "$TEST_DB" <<'PY'
import json
import sys
from pathlib import Path

from helpers import approval, human, new_world, outsider, outsider_agent, save, say, squad, work, written

db = Path(sys.argv[1])
(db / "first-host.json").write_text(json.dumps({
    "squad": {"id": squad, "name": "DEMO-FIRST", "creator_id": "first-person"},
    "members": [{"member_id": "first-sweeper", "member_type": "agent"},
                {"member_id": "first-person", "member_type": "member"}],
    "sweeper": {"id": "first-sweeper", "name": "demo-codex-planner-first", "archived_at": None},
}), encoding="utf-8")
(db / "autopilots.json").write_text(json.dumps([{
    "id": "auto-1", "title": "改善のループの掃除 demo", "project_id": "project-a",
    "assignee_type": "agent", "assignee_id": "first-sweeper", "status": "paused",
}]), encoding="utf-8")
issues = json.loads((db / "db.json").read_text(encoding="utf-8"))
for issue in issues["issues"]:
    issue["creator_id"] = "first-person"
(db / "db.json").write_text(json.dumps(issues), encoding="utf-8")

(work / "second-host.json").write_text(json.dumps({
    "squad": {"id": "squad-a", "name": "DEMO-OWNER", "creator_id": outsider},
    "members": [{"member_id": outsider_agent, "member_type": "agent", "role": "member"},
                {"member_id": outsider, "member_type": "member", "role": "member"}],
}), encoding="utf-8")
save(new_world())
for number, author, text in ((1, human, "検証の手順を直す"), (2, outsider, "2 台目だけの人が承認する")):
    written(text)
    say(number, author, "member", approval(text))
PY
	improve_loop=remote run
	python3 - "$TEST_DB" <<'PY'
import json
import sys
from pathlib import Path

from helpers import shown, squad

db = Path(sys.argv[1])
monitors = {"ci-monitor", "usage-monitor", "dependabot-merger"}
embedded = {}
for path in (db / "agents").glob("*.json"):
    agent = json.loads(path.read_text(encoding="utf-8"))
    if not agent["name"].startswith("demo-"):
        continue
    role = agent["name"][len("demo-"):-len("-owner")]
    lines = [line for line in agent["instructions"].split("\n") if "squad-lessons" in line]
    assert len(lines) == (0 if role in monitors else 1), (role, lines)
    if lines:
        embedded[role] = lines[0].split("--squad ")[1].split("`")[0]
assert len(embedded) == 22 and set(embedded.values()) == {squad}, embedded
first = shown(squad_id=squad)
second = shown(squad_id=embedded["claude-implementer"])
assert first == second == ("承認した教訓:\n- 検証の手順を直す\n", ""), (first, second)
assert shown(squad_id="squad-a")[0] == "", shown(squad_id="squad-a")
PY
)

echo "lessons tests: OK"
