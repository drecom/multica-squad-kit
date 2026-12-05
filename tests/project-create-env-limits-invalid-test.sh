#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

source "$root/tests/project-create-env-limits-fixture.sh"
check_env_limits 0:abc 1.5:-5 0010:'' ' 3000':'3000 '
echo 'PASS env limits: 0、数でない値、空、空白つきの値はキットの値にする'
