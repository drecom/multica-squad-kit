#!/usr/bin/env bash
# 実時間で hooks/list の時間切れに達する new-hang の行を確認する。
source "${0%/*}/host-order-body.sh" 1/1 host-update-order-pre-release.tsv
[[ $order_rows == 1 ]]
