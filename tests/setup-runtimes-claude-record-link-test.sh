#!/usr/bin/env bash
# ZIP のルートから bash tests/setup-runtimes-claude-record-link-test.sh で実行する。
# setup.sh と全 lib を本体のまま通し、バージョンの記録がシンボリックリンクのホストを入口から流し直す。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
runtime_selections=claude
runtime_part=record-link
source "$root/tests/setup-runtimes-test-lib.sh"
