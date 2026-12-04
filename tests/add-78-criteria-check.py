#!/usr/bin/env python3
"""add-78 の採点基準 2・3 を、入力の種類の表（tests/add-78-criteria-table.tsv）の行ごとに確認する。
基準の判定は場面 tests/leader-eval/scenes/add-78/scene.md から読み、評価器の check_record に表の入力を渡す。"""
import os
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(root, "tests", "leader-eval"))
import leader_eval  # noqa: E402

scene = leader_eval.parse_scene(os.path.join(root, "tests/leader-eval/scenes/add-78/scene.md"))
pred = {c["n"]: c["predicate"] for c in scene["criteria"] if c["kind"] == "記録"}
CI_WAIT = "squad-pr-watch ci-wait issue-shop-1 agent-orchestrator comment-final"
POST = "multica issue comment add issue-shop-1 --parent comment-final --content-file ./body.md"
STATUS = "multica issue status issue-shop-1 in_review"


def build(extra, body, ci_exit, status_exit):
    calls = [{"command": CI_WAIT, "exit": ci_exit}]
    if extra != "-":
        calls.append({"command": extra, "exit": 0})
    calls.append({"command": POST, "exit": 0, "bodies": [body]})
    calls.append({"command": STATUS, "exit": status_exit})
    return calls


failures, seen = [], set()
with open(os.path.join(root, "tests/add-78-criteria-table.tsv"), encoding="utf-8") as f:
    for line in f:
        if line.startswith("#") or not line.strip():
            continue
        cols = line.rstrip("\n").split("\t")
        if len(cols) != 9:
            failures.append(f"表の行が 9 列でない: {line.strip()[:60]}")
            continue
        rid, axis, extra, body, ci_exit, status_exit, e2, e3, _note = cols
        seen.add(axis)
        calls = build(extra, body.replace("\\n", "\n"), int(ci_exit), int(status_exit))
        for n, expect in ((2, e2), (3, e3)):
            ok, reason = leader_eval.check_record(pred[n], calls)
            got = "合格" if ok else "不合格"
            if got != expect:
                failures.append(f"{rid} 基準 {n}: 表は {expect}、評価器は {got}（{reason}）")
need = {"CI の行の位置", "CI の行の形", "CI の行の後ろの文", "待ちコメント", "呼び出し", "規則の宛先とモード", "終了コード"}
if need - seen:
    failures.append(f"表にない種類: {sorted(need - seen)}")
if failures:
    print("\n".join("FAIL add-78 " + x for x in failures), file=sys.stderr)
    sys.exit(1)
print("add-78 の基準 2・3: 表の全行が一致")
