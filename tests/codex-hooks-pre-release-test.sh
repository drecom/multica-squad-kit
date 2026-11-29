#!/usr/bin/env bash
# hooks/list が応答しない行を、形の表から確認する。
set -euo pipefail
source "$(dirname "$0")/codex-hooks-fixture.sh"

python3 - "$root" "$test_dir" <<'PYCODEX'
from pathlib import Path
import subprocess
import sys

root, test_dir = map(Path, sys.argv[1:])
forms = (root / "tests/fixtures/codex-hooks-forms.tsv").read_text(encoding="utf-8")
row, = [line.split("\t") for line in forms.splitlines() if line.startswith("hang\t")]
ident, mode, status, _detail, _disabled, _note = row
(test_dir / "codex-hooks").write_text(mode, encoding="utf-8")
done = subprocess.run(
    ["python3", root / "lib/codex-hooks.py", test_dir / "home", "/tmp/guard", "1"],
    capture_output=True, text=True, check=True,
)
lines = done.stdout.split("\n")
assert lines[0] == status and lines[2:] == ["[]", ""], (ident, lines)
print("PASS codex-hooks: hooks/list が応答しない行は時間切れになる")
PYCODEX
