#!/usr/bin/env bash
# ZIP のルートから bash tests/add-78-criteria-test.sh で実行する。
# add-78 の採点基準 2・3 が、入力の種類の表（tests/add-78-criteria-table.tsv）の行ごとに表の合否になることを確認する。
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B tests/add-78-criteria-check.py
