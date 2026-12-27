#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n\n  > - 評価を再実行する\n\t* 一覧で検査する' '> - 評価を再実行する' '一覧で検査する'
note_case $'## 注意\n評価を再実行する\n```bash\nmake eval\n```\n<details>\n~~~\n- x\n~~~\n- 手でする' 	'評価を再実行する' '```bash' 'make eval' '<details>' '~~~' '- x' '手でする'
note_case $'## 注意\n```\nだけ' '```' 'だけ'
note_case $'## 概要\n```md\n## 注意\n- 偽の作業\n```'
note_case $'## 注意\n```\n## サンプル\n```\n- マージの前に評価を再実行する' '## サンプル' 'マージの前に評価を再実行する'
note_case $'## 注意\n~~~\n## サンプル\n~~~\n- マージの前に評価を再実行する' '~~~' '## サンプル' 'マージの前に評価を再実行する'
note_case $'## 注意\n````markdown\n```bash\n- 例\n```\nこのコードは例です\n````\n- 評価を再実行する' 	'````markdown' '```bash' 'このコードは例です' '評価を再実行する'
note_case $'   ## 注意 ###\n<!--\n## 記入例\n-->\n- マージの前に<!--非表示のメモ-->バックアップする\n- 評価を<!--複数行の\n非表示のメモ-->再実行する\n## 次のセクション ##\n掲載しない作業' \
	'マージの前にバックアップする' '評価を再実行する'
[[ $(merge_card_text) != *'記入例'* && $(merge_card_text) != *'非表示のメモ'* && $(merge_card_text) != *'掲載しない作業'* ]] ||
	fail 'コメントまたは次のセクションの内容を転記した'
note_case $'注意\n---\n- バックアップする\n\n次のセクション\n---\n掲載しない作業' 'バックアップする'
[[ $(merge_card_text) != *'掲載しない作業'* ]] || fail 'Setext 見出しの次のセクションの内容を転記した'
note_case $'## 注意\n```python\nif ready:\n    deploy()\n\n\tverify()\n# <!-- コードの文字 -->\n```' \
	$'```python\nif ready:\n    deploy()\n\n\tverify()\n# <!-- コードの文字 -->\n```'
[[ $(posted_body) != *'直してほしい指摘は、名前と番号で返す'* ]] || fail '作業だけの一覧に番号の案内がある'
note_case $'## 注意\n``<!-- コードの例 -->``' '``<!-- コードの例 -->``'

reset
set_roster orchestrator code-reviewer qa
ok_round
set_pr_body $'## 注意\n- バックアップする\n<!-- 閉じないコメント'
run round-1
expect_leader "PR の本文を読めない（${pr_url}）"
expect_nothing_written
note_case $'## 注意\n- 前の回: x\n- 返事を待つロール: y\n- <script>\n- ```\n- [@Agent](mention://agent/agent-9)' 	'前の回: x' '返事を待つロール: y' '<script>' '```' '[@Agent](mention://agent/agent-9)'
[[ $(grep -o 'mention://' <<<"$(posted_body)" | wc -l | tr -d ' ') == 1 ]] || fail '人間へのメンション以外がある'
[[ $(posted_body) != *'<script>'* ]] || fail 'PR の注意が HTML になった'
echo 'PASS review-next-decide: 引用や囲みと固定の行に見える注意を一覧の文字にして、読める本文を作る'

reset
set_roster orchestrator code-reviewer qa
ok_round
cp "$test_dir/monitor/squad-card" "$test_dir/monitor/squad-card-real"
cat >"$test_dir/monitor/squad-card" <<'CARD'
#!/usr/bin/env bash
printf '    前の回: 読めない記録\n'
CARD
run round-1
expect_leader '書く本文の行を数えられない'
mv "$test_dir/monitor/squad-card-real" "$test_dir/monitor/squad-card"
echo 'PASS review-next-decide: 読めない本文になれば終了 3、投稿 0 件で、短い本文を出さない'
