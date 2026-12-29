#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
python3 - "$root" <<'PY'
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
import metrics


def counts(content):
    marks = {mark["kind"]: mark["value"] for mark in metrics.read_marks(content, "comment")}
    return marks.get("finding_counts")


new = counts("❌ 指摘あり。修正対象 2 件、記録のみ 3 件")
assert new == {"required": 2, "recommended": 3}, new
old = counts("❌ 指摘あり。必須 2 件、推奨 3 件")
assert old == new, old
security = counts("❌ 高 1 件、中 2 件、低 4 件")
assert security == {"high": 1, "medium": 2, "low": 4}, security
print("PASS metrics-finding-words: 新旧の区分の語の件数を同じ欄に数える")

row = {"task_count": 1, "results": 1, "with_findings": 1,
       "finding_counts": {"blocking": 2, "non_blocking": 3, "unreadable_results": 0}}
lines = metrics.findings_markdown({"processes": {}, "other_review_roles": {"sample": row},
                                   "fix_requests": {"total": 0, "review": 0, "non_review": 0}})
assert "| 工程 | 結果 | 件数を読めなかった結果 | 修正対象・高・中の件数 | 記録のみ・低の件数 |" in lines, lines
assert "| sample | 1 | 0 | 2 | 3 |" in lines, lines
print("PASS metrics-finding-words: 指摘の表の見出しが新しい区分の名前になる")
PY
