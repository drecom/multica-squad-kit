#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
runtime_selections=both
runtime_part=issues
source "$root/tests/setup-runtimes-test-lib.sh"
