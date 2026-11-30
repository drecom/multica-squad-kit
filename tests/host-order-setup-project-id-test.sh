#!/usr/bin/env bash
# 配置先の確認のあとにプロジェクト ID がずれたときの停止と復旧を確認する。
set -euo pipefail
setup_order_case=setup-project-id-shift
source "${0%/*}/host-order-setup-fixture.sh"
