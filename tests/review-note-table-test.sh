#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
python3 -I - "$root" <<'PY'
import ast
import contextlib
import io
import json
from pathlib import Path
import re
import subprocess
import sys

root = Path(sys.argv[1])
source = (root / "common/monitor/squad-review-next").read_text(encoding="utf-8")
library = (root / "common/monitor/squad-cli-lib").read_text(encoding="utf-8")
TABLE = "tests/review-note-table.tsv"


def extract(source, variable, marker):
    match = re.search(
        rf"^read -r -d '' {variable} <<'{marker}' \|\| true\n(.*?)^{marker}$",
        source, re.MULTILINE | re.DOTALL,
    )
    assert match, f"{variable} の処理を取り出せない"
    return match[1]


markup = extract(library, "SQUAD_CLI_REVIEW_MARKUP_PY", "MARKUPPY")
note_parser = extract(library, "SQUAD_CLI_COMMENT_LEAF_PY", "SQUADCLICOMMENTLEAFPY")
note_code = compile(note_parser + "\n" + extract(source, "NOTE_PY", "NOTEPY"), "squad-review-next:NOTE_PY", "exec")

tree = ast.parse(extract(source, "DECIDE_PY", "DECIDEPY"))
picked = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == "finding_list"]
assert len(picked) == 1, "DECIDE_PY から finding_list を取り出せない"
list_namespace = {}
exec(compile(markup, "squad-cli-lib:SQUAD_CLI_REVIEW_MARKUP_PY", "exec"), list_namespace)
exec(compile(ast.Module(body=picked, type_ignores=[]), "squad-review-next:DECIDE_PY", "exec"), list_namespace)


def run_note(body):
    output = io.StringIO()
    previous = sys.stdin
    try:
        sys.stdin = io.StringIO(body + "\n")
        with contextlib.redirect_stdout(output):
            try:
                exec(note_code, {})
            except ValueError as error:
                if str(error) != "閉じない HTML コメント":
                    raise
                return None
            except SystemExit as error:
                assert error.code == 0, f"NOTE_PY が失敗した: {error.code}"
    finally:
        sys.stdin = previous
    return json.loads(output.getvalue())


def read_judge(reply):
    comment = {"id": "reply", "author_id": "qa", "author_type": "agent", "content": reply["content"],
               "created_at": "2026-11-10T12:00:01Z", "parent_id": None, "source_task_id": "run-reply"}
    analyzed = subprocess.run(
        ["bash", "-c", 'source "$1/common/monitor/squad-cli-lib" && squad_cli_control analyze "$2" \'["L"]\' null',
         "bash", str(root), json.dumps([comment])],
        check=True, capture_output=True, text=True)
    result = json.loads(analyzed.stdout)
    return {"lines": result.get("lines") or {}, "raw": result.get("raw") or {}}


def run_list(lines):
    reply = {"id": "reply", "content": f"指摘の一覧: {len(lines)} 件\n" + "\n".join("- " + line for line in lines)}
    list_namespace["judge"] = read_judge(reply)
    listed = list_namespace["finding_list"](reply)
    assert listed is not None, "finding_list が None を返した"
    _, items, dropped = listed
    return [items, dropped]


rows = []
for number, line in enumerate((root / "tests/review-note-table.tsv").read_text(encoding="utf-8").splitlines(), 1):
    if not line.strip() or line.startswith("#"):
        continue
    cells = line.split("\t")
    assert len(cells) == 6, f"表の {number} 行目の列が 6 つでない: {len(cells)}"
    rows.append(cells)
assert rows, "表が空"

table_ids = [cells[0] for cells in rows]
assert len(set(table_ids)) == len(table_ids), "表に重なった番号がある"

failures = []
for number, kind, label, text, note_expect, list_expect in rows:
    assert kind in ("共通", "本文"), f"{number}: 種類が不明: {kind}"
    given = json.loads(text)
    if kind == "共通":
        assert list_expect != "-", f"{number}: 共通の行に一覧の期待がない"
        note_input = "## 注意\n" + given
    else:
        assert list_expect == "-", f"{number}: 本文の行に一覧の期待がある"
        note_input = given
    problems = []
    got_note = run_note(note_input)
    if got_note != json.loads(note_expect):
        problems.append(f"注意の写し方\n  期待: {json.loads(note_expect)!r}\n  実際: {got_note!r}")
    if kind == "共通":
        got_list = run_list(given.split("\n"))
        if got_list != json.loads(list_expect):
            problems.append(f"指摘の一覧の読み方\n  期待: {json.loads(list_expect)!r}\n  実際: {got_list!r}")
    if problems:
        failures.append(f"FAIL review-note-table: {number} {label}（表: {TABLE}）\n" + "\n".join(problems))
    else:
        print(f"PASS review-note-table: {number} {label}（表: {TABLE}）")

wrappers = {
    "逆引用符の囲み": ["```md", "## 注意", "- 偽の作業", "```"],
    "チルダの囲み": ["~~~", "## 注意", "- 偽の作業", "~~~"],
    "コメント": ["<!--", "## 注意", "- 偽の作業", "-->"],
    "引用の中の囲み": ["> ```", "> ## 注意", "> - 偽の作業", "> ```"],
    "箇条書きの中の囲み": ["- ```", "  ## 注意", "  - 偽の作業", "  ```"],
}
for tag in ("pre", "script", "style", "textarea", "div", "table", "details", "section", "blockquote", "p"):
    wrappers[f"HTML ブロック {tag}"] = [f"<{tag}>", "## 注意", "- 偽の作業", f"</{tag}>"]
for name, sample in wrappers.items():
    before = "\n".join(["## 概要", "", *sample, "", "## 注意", "- 本物の作業"])
    after = "\n".join(["## 注意", "なし", "## 確認", "", *sample])
    if run_note(before) != ["本物の作業"] or run_note(after) != []:
        failures.append(f"FAIL review-note-table: {name}の見本の見出しを注意の見出しと混同した")
print(f"PASS review-note-table: {len(wrappers)} 種類の見本を本物の注意の前後に置いて確認した")

if failures:
    print("\n".join(failures), file=sys.stderr)
    sys.exit(1)
print(f"PASS review-note-table: 表の全 {len(rows)} 行を確認した（表: {TABLE}）")
PY
