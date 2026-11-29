#!/usr/bin/env bash
# 列挙できる空の gh の置き場で更新が進むことを確認する。
set -euo pipefail
setup_order_case=setup-gh-empty-readable
source "${0%/*}/host-order-setup-fixture.sh"
