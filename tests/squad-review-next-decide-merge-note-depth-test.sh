#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n\n[>](mention://agent/agent-9) 確認\n評価を再実行する' '[>](mention://agent/agent-9) 確認' '評価を再実行する'

reset
set_roster orchestrator code-reviewer qa
ok_round
touch "$test_dir/body-fail"
run round-1
expect_leader "PR の本文を読めない（${pr_url}）"
rm "$test_dir/body-fail"
set_pr_body $'## 注意\n- 評価を再実行する\n- 結果を記録する'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
expect_merge_detail '評価を再実行する'
expect_merge_detail '結果を記録する'
echo 'PASS review-next-decide: PR の本文を取得できないときは止め、取得できてから同じ回で全項目を表示する'

note_case $'## 概要\n注意のセクションなし'
note_case $'## 注意\n\n## 確認\n確認する'
echo 'PASS review-next-decide: 注意のセクションがないか空のときは、注意なしで通った行を表示し一覧を出さない'

reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ✅ "$sha" なし '前からある不具合 2 件'
result round-1 qa ✅ "$sha" なし '前からある不具合 1 件'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
[[ $(posted_body) == *'コード（前からある不具合 2 件）'*'実機確認（前からある不具合 1 件）'* ]] ||
	fail '前からある不具合の件数がロールの行と合わない'

reset
final_ok
set_issue_labels label-dev label-imp
run final-1
expect_status 0
[[ $(posted_body) == *'重要のタスク。PR の概要と本文の設計も読む'* ]] || fail '重要の補足が判断表にない'
[[ $(merge_outside <<<"$(posted_body)") != *'重要のタスク'* ]] || fail '重要の補足がカードの外にある'
echo 'PASS review-next-decide: 前からある不具合の件数と重要の補足を判断表に置く'
