#!/usr/bin/env bash
set -euo pipefail
setup_order_case=setup-shell-parent-readonly
source "${0%/*}/host-order-setup-fixture.sh"

expected=$(awk -F '\t' '$2=="setup" {print $1}' "$root/tests/fixtures/host-update-order.tsv" | LC_ALL=C sort)
assigned=$(sed -n 's/^setup_order_case=//p' "$root"/tests/host-order-setup*-test.sh | LC_ALL=C sort)
[[ $assigned == "$expected" ]] || { echo '更新の表の setup の行と、テストの割り当てが一致しません' >&2; exit 1; }
echo 'PASS host: setup の全行がそれぞれ 1 本のテストに割り当てられている'
