#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n- 評価を再実行する\n## 確認\n- ここは一覧に載せない' '評価を再実行する'
[[ $(merge_card_text) != *'ここは一覧に載せない'* ]] || fail '次のセクションを注意に含めた'
note_case $'## 概要\n変更だけ'
note_case $'## 注意\n\n## 確認\n確認だけ'
note_case $'## 注意\nなし'
note_case $'## 注意\nなし。'

note_case $'## 注意\nなし\n\n## 確認\n- 一覧から除く作業\n\n注意\n---\n- 設定を確認する\n\n## 注意 ###\n- 結果を記録する' \
	'設定を確認する' '結果を記録する'
[[ $(merge_card_text) == '設定を確認する結果を記録する' && $(posted_body) == *'PR の「注意」2 項目（下の一覧）'* ]] ||
	fail '複数の注意の内容・順序・件数が合わない'
echo 'PASS review-next-decide: 先頭の注意が「なし」でも、後の注意の作業を本文順に表示する'

reset
set_roster orchestrator code-reviewer qa security-reviewer
set_changed_files README.md
review_round round-1 "$sha" code-reviewer qa security-reviewer
for spec in 'code-reviewer 3' 'qa 2' 'security-reviewer 2'; do
	role=${spec% *} count=${spec#* }
	findings=$(printf '指摘の一覧: %s 件\n' "$count"
		for number in $(seq "$count"); do printf -- '- %s. 推奨: %s-%s。影響: 調査の結果\n' "$number" "$role" "$number"; done)
	result round-1 "$role" ⚠️ "$sha" なし 結果 "$findings"
	target=$(jq -r '.[-1].id' "$test_dir/comments.json")
	add "human-$role" human-1 'この指摘は直さず残してください'
	add "keep-$role" orchestrator "残す指摘: $target 指示: human-$role"
done
notes=$(printf '## 注意\n'
	for number in $(seq 12); do printf -- '- マージ前に作業 %02d を行う\n' "$number"; done)
set_pr_body "$notes"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '⚠️ demo-qa-test: 結果')"
for spec in 'code-reviewer 3' 'qa 2' 'security-reviewer 2'; do
	role=${spec% *} count=${spec#* }
	for number in $(seq "$count"); do expect_merge_detail "推奨: $role-${number}。影響: 調査の結果"; done
done
for number in $(seq 12); do expect_merge_detail "$(printf 'マージ前に作業 %02d を行う' "$number")"; done
[[ $(posted_body) != *'続きは'* ]] || fail '一覧の文が途切れた'
jq -e 'all(.args[]; . != "--attachment")' "$test_dir/posted.jsonl" >/dev/null || fail 'マージの依頼に添付がある'
echo 'PASS review-next-decide: 人間が残した 3 ロール 7 件の指摘と PR の注意全 12 項目が一覧にあり、添付を付けない'
