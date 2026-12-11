#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n\n  > - 評価を再実行する\n\t* 一覧で検査する' "${N}: PR の注意の 2 行
- 評価を再実行する
- 一覧で検査する"
note_case $'## 注意\n\n評価を再実行する\n```bash\nmake eval\n```\n<details>\n~~~\n- x\n~~~\n- 手でする' "${N}: PR の注意の 3 行
- 評価を再実行する
- 手でする
- （コードの囲みや HTML は PR の本文の注意を読む）"
note_case $'## 注意\n\n```\nだけ' "${N}: （コードの囲みや HTML は PR の本文の注意を読む）"
drop='- （コードの囲みや HTML は PR の本文の注意を読む）'
note_case $'## 概要\n```md\n## 注意\n- 偽の作業\n```' "${N}: 読めない（PR の本文に注意の見出しがない）"
note_case $'## 注意\n```\n## サンプル\n```\n- マージの前に評価を再実行する' "${N}: PR の注意の 2 行
- マージの前に評価を再実行する
$drop"
note_case $'## 注意\n~~~\n## サンプル\n~~~\n- マージの前に評価を再実行する' "${N}: PR の注意の 2 行
- マージの前に評価を再実行する
$drop"
note_case $'## 注意\n```\n## サンプル\n- 例\n```\n- 作業\n## 確認\n- 確認' "${N}: PR の注意の 2 行
- 作業
$drop"
note_case $'## 注意\n````markdown\n```bash\n- 例\n```\nこのコードは例です\n````\n- 評価を再実行する' "${N}: PR の注意の 2 行
- 評価を再実行する
$drop"
note_case $'## 注意\n~~~~\n~~~\n- 例\n~~~\nこのコードは例です\n~~~~\n- 評価を再実行する' "${N}: PR の注意の 2 行
- 評価を再実行する
$drop"
note_case $'## 注意\n````\n- 例\n````\n- 評価を再実行する' "${N}: PR の注意の 2 行
- 評価を再実行する
$drop"
note_case $'## 注意\n```\n- 例\n`````\n- 評価を再実行する' "${N}: PR の注意の 2 行
- 評価を再実行する
$drop"
note_case $'## 注意\n```\n~~~\n- 例\n- 中\n```\n- 評価を再実行する' "${N}: PR の注意の 2 行
- 評価を再実行する
$drop"
note_case $'## 注意\n````\n- 例\n```\n## 確認\n- 中' "${N}: （コードの囲みや HTML は PR の本文の注意を読む）"
note_case $'## 注意\n<!--\n## 記入例\n-->\n- マージの前にバックアップする\n- 評価を再実行する' "${N}: PR の注意の 3 行
- マージの前にバックアップする
- 評価を再実行する
$drop"
note_case $'## 注意\n- 作業\n<!--\n## 確認\n- 例' "${N}: PR の注意の 2 行
- 作業
$drop"
note_case $'## 注意\n\n@する人 [@Agent](mention://agent/agent-9) に聞く\nmention://agent/agent-9 は残る' "${N}: PR の注意の 2 行
- @する人 @Agent に聞く
- mention: //agent/agent-9 は残る"
[[ $(grep -o 'mention://' <<<"$(posted_body)" | wc -l | tr -d ' ') == 1 ]] || fail "mention:// が 1 つでない: $(posted_body)"
[[ $(posted_body) != *'mention://agent/'* ]] || fail "エージェントへのメンションがある: $(posted_body)"
echo 'PASS review-next-decide: 注意の字下げ・引用・記号・コードの囲み・HTML・メンションのリンクを整え、写した本文にも mention:// が呼ぶ人間の 1 つだけ残る'
