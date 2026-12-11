#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n\nなし' "${N}: なし"
note_case $'## 注意\nなし。\n## 確認\n確認した' "${N}: なし"
note_case $'## 概要\n変更\n## 注意\n\n- マージの前に評価を再実行する\n\n## 確認\nOK' "${N}: マージの前に評価を再実行する"
note_case $'## 注意\n\n1. 評価を再実行する\n2. 一覧で混入を検査する' "${N}: PR の注意の 2 行
- 評価を再実行する
- 一覧で混入を検査する"
note_case $'## 注意\r\nなし\r\n' "${N}: なし"
note_case $'## 概要\nだけ\n' "${N}: 読めない（PR の本文に注意の見出しがない）"
note_case $'## 注意\n\n## 確認\n確認した' "${N}: 読めない（PR の本文の注意が空）"
note_case '' "${N}: 読めない（PR の本文に注意の見出しがない）"
ten=$(printf '手順 %s\n' 1 2 3 4 5 6 7 8 9 10)
note_case "## 注意"$'\n'"$ten" "${N}: PR の注意の 10 行
$(printf -- '- 手順 %s\n' 1 2 3 4 5 6 7 8 9 10 | sed '$d')
- 手順 10"
eleven=$(printf '手順 %s\n' 1 2 3 4 5 6 7 8 9 10 11)
note_case "## 注意"$'\n'"$eleven" "${N}: PR の注意の 11 行
$(printf -- '- 手順 %s\n' 1 2 3 4 5 6 7 8 9 10)
- 続きは PR の本文の注意を読む（残り 1 行）"
a300=$(printf 'あ%.0s' $(seq 300))
note_case "## 注意"$'\n'"$a300"$'\n'"$a300"$'\n'"$a300" "${N}: PR の注意の 3 行
- $a300
- $a300
- 続きは PR の本文の注意を読む（残り 1 行）"
a800=$(printf 'あ%.0s' $(seq 800))
note_case "## 注意"$'\n'"$a800" "${N}: $a800"
a799=$(printf 'あ%.0s' $(seq 799))
note_case "## 注意"$'\n'"${a800}あ" "${N}: ${a799}…"
echo 'PASS review-next-decide: マージの前に人間がすることは、PR の本文の注意から、なし・1 行・2 行以上・長い注意・見出しなし・空の形で、各ロールの結論の前に書く'
