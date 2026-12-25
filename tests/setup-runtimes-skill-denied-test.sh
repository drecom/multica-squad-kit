#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
runtime_selections=claude
runtime_part=skill-denied
source "$root/tests/setup-runtimes-test-lib.sh"
