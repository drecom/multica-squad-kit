#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
cp "$root/tests/clock-stub.sh" "$test_dir/package/lib/clock.sh"
manifest
export TEMPLATE_STATE_ROOT="$test_dir/ui-state"

# D: 実物の標準入力の端末の確認と行の規律を、完全な入力行で対話して確認する。
python3 - "$test_dir/setup-script" <<'SCRIPT'
from pathlib import Path
import sys
queries=[('› ',''),('› ','x'),('› ','1'),('› ','Shop'),('› shop ',''),('› ','1,2'),('› owner ',''),('› 1 ',''),('› 1 ','1'),('› 0 ',''),('› 1 ',''),('› no ','no')]
Path(sys.argv[1]).write_text(''.join('expect '+prompt+'\nsend '+answer+'\n' for prompt,answer in queries))
SCRIPT
setup_status=0
TERM=xterm-256color python3 "$root/tests/tty-session.py" --script "$test_dir/setup-script" --output "$test_dir/setup-terminal" --error "$test_dir/setup-err" -- /bin/bash "$test_dir/package/setup.sh" || setup_status=$?
[[ $setup_status == 1 ]]
grep -qF '中止しました' "$test_dir/setup-terminal"
no_state
