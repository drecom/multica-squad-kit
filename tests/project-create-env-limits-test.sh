#!/usr/bin/env bash
# 既存の Claude の手数の上限と時間切れの既定を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

source "$root/tests/project-create-env-limits-fixture.sh"
check_env_limits 3000:700000 2500:600000 100:10
echo 'PASS env limits: 上限より大きい正の整数は残し、同じか小さい値はキットの値にする'
