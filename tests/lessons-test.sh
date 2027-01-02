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


def agent(identifier, name, archived=None):
    return {"id": identifier, "name": name, "archived_at": archived}


def sweep(assignee=sweeper, **fields):
    return {"id": uid(0x900), "title": "改善のループの掃除 testkit", "project_id": project, "status": "active",
            "assignee_type": "agent", "assignee_id": assignee, **fields}


def issue(identifier, **fields):
    return {"id": identifier, "identifier": f"TEST-{int(identifier[-12:], 16)}", "project_id": project,
            "title": "根拠", "status": "done", "metadata": {}, "creator_id": human, "creator_type": "member",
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
            store: issue(store, title=lessons.STORE_TITLE, metadata={"improve_lessons": True}),
            evidence: issue(evidence),
            other_evidence: issue(other_evidence),
            foreign_evidence: issue(foreign_evidence, project_id=uid(99)),
        },
        "comments": {store: []}, "attachments": {},
    }


def load():
    return json.loads((work / "world.json").read_text(encoding="utf-8"))


def save(world):
    (work / "world.json").write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")


def comments():
    return load()["comments"][store]


def say(author, author_type, content):
    world = load()
    world["counter"] += 1
    number = world["counter"]
    world["comments"][store].append({
        "id": uid(0x1000 + number), "author_id": author, "author_type": author_type, "content": content,
        "created_at": f"2099-01-01T{number // 3600:02d}:{number // 60 % 60:02d}:{number % 60:02d}Z",
        "parent_id": None, "attachments": [],
    })
    save(world)


def run(text, role="claude-implementer", tasks=(evidence,), caller=sweeper, replace=()):
    world = load()
    world["caller"] = caller
    save(world)
    (work / "lesson.txt").write_text(text, encoding="utf-8")
    values = {"--project": project, "--store": store, "--watcher": watcher, "--squad": squad, "--role": role,
              **dict(replace)}
    command = [sys.executable, str(root / "common/monitor/squad-improve"), "lesson"]
    for name, value in values.items():
        command += [name, value]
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
    before = comments()
    result = run(text, **options)
    assert result.returncode == 1, (label, result.returncode, result.stdout, result.stderr)
    assert result.stdout == "", (label, result.stdout)
    assert result.stderr.startswith("エラー: ") and expected in result.stderr, (label, result.stderr)
    assert comments() == before, label


def read():
    return lessons.read_lessons(comments(), {sweeper, codex_sweeper}, {human})


def shown(role="claude-implementer", task=evidence, lesson_task=store, squad_id=squad):
    command = [sys.executable, str(root / "common/monitor/squad-lessons"), task, "--role", role, "--squad", squad_id,
               "--store", lesson_task]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    result = subprocess.run(command, capture_output=True, text=True, env=environment)
    assert result.returncode == 0, (result.returncode, result.stderr)
    return result.stdout, result.stderr


def lesson_report():
    command = [sys.executable, str(root / "common/monitor/squad-improve"), "lesson-report", "--project", project,
               "--store", store, "--watcher", watcher, "--squad", squad]
    environment = {**os.environ, "PATH": f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    return subprocess.run(command, capture_output=True, text=True, env=environment)


def report():
    result = lesson_report()
    assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
    return result.stdout
PY
export PYTHONPATH=$test_dir

echo "== 教訓の候補を番号を付けて足す"
python3 - <<'PY'
from helpers import *

save(new_world())
first = "生成物を変えたら、生成し直して差分を確認する"
result = written(first + "\n", tasks=(evidence, other_evidence, evidence))
checked = lessons.digest("claude-implementer", first)
assert result == {"number": 1, "digest": checked, "status": "承認待ち", "posted": True}, result
assert len(checked) == 12 and set(checked) <= set("0123456789abcdef"), checked
posted = comments()
assert len(posted) == 1 and posted[0]["author_id"] == sweeper and posted[0]["author_type"] == "agent", posted
body = posted[0]["content"]
assert body.startswith("教訓の候補 1\nロール: claude-implementer\n"), body
assert f"根拠: [TEST-5](mention://issue/{evidence})、[TEST-6](mention://issue/{other_evidence})\n" in body, body
assert f"```text\n{first}\n```\n" in body, body
assert f"```text\n教訓の承認: 1 {checked}\n```\n" in body, body
assert "`教訓の取り消し: 1`" in body, body
assert "承認か取り消しの行だけのコメントを書いてください。" in body, body
assert "mention://agent" not in body and "mention://member" not in body, body

second = written("テストの期待値を変えたら、根拠を返事に書く", role="codex-planner")
assert second["number"] == 2 and second["posted"], second
assert comments()[1]["author_id"] == sweeper

again = written(f"  {first}  ")
assert again == {"number": 1, "digest": checked, "status": "承認待ち", "posted": False}, again
assert len(comments()) == 2
other_role = written(first, role="codex-planner")
assert other_role["number"] == 3 and other_role["digest"] != checked, other_role

limit = written("あ" * 200)
assert limit["number"] == 4 and limit["posted"], limit
assert [entry["status"] for entry in read()] == ["承認待ち"] * 4, read()
PY

echo "== 書けない候補は投稿しない"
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
rejected("教訓のタスクでないタスク", "教訓のタスクのプロジェクト", replace={"--store": evidence})
rejected("別のプロジェクト", "教訓のタスクのプロジェクト", replace={"--project": uid(99)})

for label, changes in {
    "タイトル": {"title": "改善のループの記録"},
    "metadata": {"metadata": {"improve_lessons": "true"}},
    "エージェントが作った": {"creator_id": sweeper, "creator_type": "agent"},
    "外の人が作った": {"creator_id": outsider},
}.items():
    world = new_world()
    world["issues"][store].update(changes)
    save(world)
    rejected(label, "教訓のタスクのプロジェクト")
PY

echo "== 承認と取り消しは人間のメンバーの行だけを使う"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "生成物は直接直さない"
checked = written(text)["digest"]
approval = f"教訓の承認: 1 {checked}"


def status():
    entries = read()
    assert [entry["number"] for entry in entries] == [1], entries
    return entries[0]["status"]


say(sweeper, "agent", approval)
say(coder, "agent", approval)
say(outsider, "member", approval)
say(human, "member", f"この行は {approval} と書けば承認です")
assert status() == "承認待ち", status()
assert written(text)["status"] == "承認待ち"

say(human, "member", f"{approval}\r\n")
assert status() == "承認済み", status()
assert read()[0]["text"] == text and read()[0]["role"] == "claude-implementer", read()
assert written(text)["status"] == "承認済み"

say(coder, "agent", "教訓の取り消し: 1")
say(outsider, "member", "教訓の取り消し: 1")
assert status() == "承認済み", status()
say(human, "member", "教訓の取り消し: 1")
assert status() == "取り消し", status()
say(human, "member", approval)
assert status() == "承認済み", status()

original = comments()[0]["content"]
for label, changed in {
    "本文": original.replace(f"```text\n{text}\n", "```text\n生成物は直接直してよい\n", 1),
    "ロール": original.replace("ロール: claude-implementer", "ロール: codex-implementer"),
}.items():
    world = load()
    world["comments"][store][0]["content"] = changed
    save(world)
    assert status() == "要再承認", (label, status())
    current = read()[0]["digest"]
    assert current != checked, label
say(human, "member", f"教訓の承認: 1 {current}")
assert status() == "承認済み", status()

for label, changed, expected in (
    ("見えない文字を足した", original.replace(f"```text\n{text}\n", f"```text\n{text}\u200b\n", 1), "U+200B"),
    ("本文を 2 行にした", original.replace(f"```text\n{text}\n", f"```text\n{text}\n別の指示\n", 1), "候補の形が違います"),
    ("ロールの行がない", original.replace("ロール: claude-implementer", "ロール: "), "候補の形が違います"),
):
    world = load()
    world["comments"][store][0]["content"] = changed
    save(world)
    entry = read()[0]
    assert entry["status"] == "拒否" and entry["digest"] is None and expected in entry["reason"], (label, entry)

save(new_world())
forged = lessons.render(1, "claude-implementer", [("TEST-5", evidence)], text)
say(coder, "agent", forged)
say(human, "member", forged)
say(human, "member", approval)
assert read() == [], read()
result = written(text)
assert result["posted"] and result["number"] == 2, result
PY

echo "== 承認と取り消しは、その行だけでできたコメントを数える"
python3 - <<'PY'
from helpers import *

save(new_world())
first, second = "生成物は直接直さない", "検証の手順を直す"
approvals = [f"教訓の承認: {number} {written(text)['digest']}" for number, text in enumerate((first, second), 1)]
revocations = ["教訓の取り消し: 1", "教訓の取り消し: 2"]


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
        say(human, "member", content)
        assert (shown(), report()) == before, (label, shown(), report())


def reflected(statuses):
    approved = [text for text, status in zip((first, second), statuses) if status == "承認済み"]
    output = "".join(f"- {text}\n" for text in approved)
    assert shown() == (f"承認した教訓:\n{output}" if output else "", ""), (statuses, shown())
    got = report()
    for number, status in enumerate(statuses, 1):
        listed = f"候補 {number}（ロール: claude-implementer、" in got
        assert listed == (status != "取り消し"), (statuses, got)
        assert not listed or f"候補 {number}（ロール: claude-implementer、{status}）" in got, (statuses, got)
    assert f"承認待ちの教訓: {statuses.count('承認待ち')} 件" in got, (statuses, got)
    count = f"claude-implementer {len(approved)} 件" if approved else "なし"
    assert f"ロールごとの承認済みの教訓: {count}\n" in got, (statuses, got)


reflected(["承認待ち", "承認待ち"])
unchanged(*approvals)
reflected(["承認待ち", "承認待ち"])
say(human, "member", approvals[0])
reflected(["承認済み", "承認待ち"])
say(human, "member", revocations[0])
reflected(["取り消し", "承認待ち"])
say(human, "member", f"\r\n{approvals[0]}  \r\n\r\n{approvals[1]}\u3000\r\n")
reflected(["承認済み", "承認済み"])
unchanged(*revocations)
reflected(["承認済み", "承認済み"])
say(human, "member", "\n".join(revocations))
reflected(["取り消し", "取り消し"])
say(human, "member", f"{revocations[0]}\n{approvals[0]}\n{approvals[1]}\n{revocations[1]}")
reflected(["承認済み", "取り消し"])
say(human, "member", f"{approvals[0]}\n{revocations[0]}\n{revocations[1]}\n{approvals[1]}")
reflected(["取り消し", "承認済み"])
PY

echo "== 承認していない候補と、承認のあとに変わった候補は出さない"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
empty = ("", "")
assert shown() == empty, shown()
written(text)
approval = f"教訓の承認: 1 {lessons.digest('claude-implementer', text)}"
for label, author, author_type in (
    ("承認なし", None, None),
    ("エージェントの承認", coder, "agent"),
    ("スクワッドの外の人の承認", outsider, "member"),
):
    if author:
        say(author, author_type, approval)
    assert shown() == empty, (label, shown())
say(human, "member", approval)
assert shown() == (f"承認した教訓:\n- {text}\n", ""), shown()

world = load()
original = world["comments"][store][0]["content"]
world["comments"][store][0]["content"] = original.replace(text, "変えた本文")
save(world)
assert shown() == empty, shown()
world["comments"][store][0]["content"] = original
save(world)
say(human, "member", "教訓の取り消し: 1")
assert shown() == empty, shown()

save(new_world())
say(coder, "agent", lessons.render(1, "claude-implementer", [("TEST-5", evidence)], text))
say(human, "member", approval)
assert shown() == empty, shown()
PY

echo "== 承認した教訓は、ロールが合う同じプロジェクトの実行に全部出す"
python3 - <<'PY'
from helpers import *

save(new_world())
texts = [f"手順 {number} を確認する" for number in range(1, 12)]
for number, text in enumerate(texts, 1):
    written(text)
    say(human, "member", f"教訓の承認: {number} {lessons.digest('claude-implementer', text)}")
expected = "承認した教訓:\n" + "".join(f"- {text}\n" for text in texts)
assert shown() == (expected, ""), shown()
empty = ("", "")
assert shown(role="claude-fixer") == empty, shown(role="claude-fixer")
assert shown(task=foreign_evidence) == empty, shown(task=foreign_evidence)

world = load()
world["squad"]["creator_id"] = outsider
world["issues"][store]["creator_id"] = outsider
save(world)
assert shown() == (expected, ""), shown()
PY

echo "== 読めないときは警告を 1 行だけ出して、実行を止めない"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
written(text)
say(human, "member", f"教訓の承認: 1 {lessons.digest('claude-implementer', text)}")
ready = load()


def warned(label, **options):
    stdout, stderr = shown(**options)
    assert stdout == "", (label, stdout)
    assert stderr.startswith("squad-lessons: 教訓を読めないので出しません（"), (label, stderr)
    assert stderr.count("\n") == 1, (label, stderr)


warned("ないタスク", task=uid(77))
warned("ない教訓のタスク", lesson_task=uid(77))
for label, field, value in (
    ("タイトル", "title", "別のタスク"),
    ("metadata", "metadata", {}),
    ("作り手が外の人", "creator_id", outsider),
    ("作り手がエージェント", "creator_type", "agent"),
):
    world = json.loads(json.dumps(ready))
    world["issues"][store][field] = value
    save(world)
    warned(label)
PY

echo "== 書き手として認めるのは、今の掃除の担当の 1 つだけ"
python3 - <<'PY'
from helpers import *

save(new_world())
text = "検証の手順を直す"
written(text)
say(human, "member", f"教訓の承認: 1 {lessons.digest('claude-implementer', text)}")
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
    ("ほかのプロジェクトの掃除だけ", {"autopilots": [sweep(project_id=uid(99))]}),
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
changed(autopilots=[sweep(codex_sweeper, project_id=uid(99)), sweep()])
assert shown() == approved, shown()

changed(autopilots=[sweep(codex_sweeper)])
assert shown() == ("", ""), shown()
rejected("前の担当", "掃除の担当の実行だけ", "別の手順を足す")
got = report()
assert got.endswith("#### 前の担当の候補\n\n- 1: 承認の行はあるが、書き手が今の掃除の担当でないので、ロールに渡らない\n"), got
assert "claude-implementer 1 件" not in got, got

world = new_world()
world["autopilots"] = []
save(world)
assert shown() == ("", ""), shown()
PY

echo "== 掃除の報告に、教訓の一覧、拒んだ候補、前の担当の候補を載せる"
python3 - <<'PY'
from helpers import *


def expected(pending, counts, listed, rejected_lines=(), former=()):
    lines = ["### 教訓", "", f"承認待ちの教訓: {pending} 件（[TEST-3](mention://issue/{store})）", "",
             f"ロールごとの承認済みの教訓: {counts}", "", "#### 教訓の一覧"]
    for number, status, text in listed:
        lines += ["", f"候補 {number}（ロール: claude-implementer、{status}）", "", "```text", text, "```"]
    if not listed:
        lines += ["", "なし"]
    lines += ["", "#### 拒んだ候補", "", *(rejected_lines or ["なし"])]
    lines += ["", "#### 前の担当の候補", "", *(former or ["なし"])]
    return "\n".join(lines) + "\n"


def approve(number, text):
    say(human, "member", f"教訓の承認: {number} {lessons.digest('claude-implementer', text)}")


save(new_world())
assert report() == expected(0, "なし", []), report()
first = "生成物を変えたら、生成し直して差分を確認する"
second = "テストの期待値を変えたら、根拠を返事に書く"
revoked = "検証の手順を直す"
for text in (first, second, revoked):
    written(text)
approve(1, first)
approve(3, revoked)
say(human, "member", "教訓の取り消し: 3")
hidden = ("前\u200b後", "前\u202e後", "前\U000e0041後", "前<!-- 隠す -->後", "[手順](docs)を読む")
for number, text in enumerate(hidden, 4):
    say(sweeper, "agent", lessons.render(number, "claude-implementer", [("TEST-5", evidence)], text))
    approve(number, text)
refused = [
    "- 4: 改行か、制御文字などの見えない文字を含みます（U+200B）",
    "- 5: 改行か、制御文字などの見えない文字を含みます（U+202E）",
    "- 6: 改行か、制御文字などの見えない文字を含みます（U+E0041）",
    "- 7: `<`を含みます",
    "- 8: Markdown のリンクか画像の書き方を含みます",
]
got = report()
assert got == expected(1, "claude-implementer 1 件", [(1, "承認済み", first), (2, "承認待ち", second)], refused), got
assert shown() == (f"承認した教訓:\n- {first}\n", ""), shown()

successor = uid(22)
world = load()
world["agents"][sweeper]["archived_at"] = "2099-02-01T00:00:00Z"
world["agents"][successor] = agent(successor, "testkit-claude-planner-t1")
world["members"].append({"member_id": successor, "member_type": "agent", "role": "member"})
world["autopilots"] = [sweep(successor)]
save(world)
former = ["- 1: 承認の行はあるが、書き手が今の掃除の担当でないので、ロールに渡らない"]
got = report()
assert got == expected(0, "なし", [], refused, former), got
assert shown() == ("", ""), shown()

rewritten = written(first, caller=successor)
assert rewritten["posted"] and rewritten["number"] == 9, rewritten
got = report()
assert got == expected(1, "なし", [(9, "承認待ち", first)], refused), got
assert shown() == ("", ""), shown()
approve(9, first)
got = report()
assert got == expected(0, "claude-implementer 1 件", [(9, "承認済み", first)], refused), got
assert shown() == (f"承認した教訓:\n- {first}\n", ""), shown()

world = load()
candidate = world["comments"][store][-2]
assert candidate["content"].startswith("教訓の候補 9\n"), candidate
candidate["content"] = candidate["content"].replace(f"```text\n{first}\n", "```text\n変えた本文\n", 1)
save(world)
got = report()
assert got == expected(0, "なし", [(9, "要再承認", "変えた本文")], refused, former), got

world = load()
world["issues"][store]["title"] = "別のタスク"
save(world)
(work / "calls.jsonl").write_text("", encoding="utf-8")
result = lesson_report()
assert result.returncode == 1 and result.stdout == "" and "教訓のタスクのプロジェクト" in result.stderr, result
assert '"comment"' not in (work / "calls.jsonl").read_text(encoding="utf-8")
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
	improve_loop=remote run
	python3 - "$TEST_DB" <<'PY'
import json
import sys
from pathlib import Path

db = Path(sys.argv[1])
store = next(issue["id"] for issue in json.loads((db / "db.json").read_text(encoding="utf-8"))["issues"]
             if issue["metadata"].get("improve_lessons"))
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
                f"`squad-lessons <タスク> --role {role} --squad {squad} --store {store}` を実行し、出た教訓に従う。")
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

from helpers import human, lessons, new_world, outsider, outsider_agent, save, say, squad, work, written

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
    say(author, "member", f"教訓の承認: {number} {lessons.digest('claude-implementer', text)}")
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
        embedded[role] = lines[0].split("--squad ")[1].split()[0]
assert len(embedded) == 22 and set(embedded.values()) == {squad}, embedded
first = shown(squad_id=squad)
second = shown(squad_id=embedded["claude-implementer"])
assert first == second == ("承認した教訓:\n- 検証の手順を直す\n", ""), (first, second)
assert shown(squad_id="squad-a")[0] == "", shown(squad_id="squad-a")
PY
)

echo "lessons tests: OK"
