#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
runtime_selections=both
runtime_part=main
source "$root/tests/setup-runtimes-test-lib.sh"
