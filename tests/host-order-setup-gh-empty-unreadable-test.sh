#!/usr/bin/env bash
# 空の gh の置き場を読めないときの停止と復旧を確認する。
set -euo pipefail
setup_order_case=setup-gh-empty-unreadable
source "${0%/*}/host-order-setup-fixture.sh"
