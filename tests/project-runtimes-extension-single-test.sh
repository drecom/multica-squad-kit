#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"
source "$root/tests/project-runtimes-extension-test-lib.sh"
[[ $(command -v multica) == "$test_dir/bin/multica" ]]

check_legacy_extension_keys claude codex
