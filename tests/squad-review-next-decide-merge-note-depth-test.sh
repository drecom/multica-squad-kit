#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

note_case $'## 注意\n\n[>](mention://agent/agent-9) 確認\n評価を流し直す' "${N}: PR の注意の 2 行"$'\n- > 確認\n- 評価を流し直す'
echo 'PASS review-next-decide: 写した行が引用の形でも、固定の行が数える行なら、注意をそのまま写して書く'

reset
set_roster orchestrator code-reviewer qa
ok_round
touch "$test_dir/body-fail"
merge_note="${N}: 読めない（PR の本文を読めなかった）"
merge_depth=$(depth_of "$merge_note")
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
echo 'PASS review-next-decide: PR の本文を読めないときも、読めない旨の行を添えてマージの依頼を書く'

reset
final_ok
printf 'コンフリクト: CONFLICTING head: %s\n' "$sha" >"$test_dir/conf-out"
run final-1
expect_leader 'コンフリクト: CONFLICTING'
expect_no_calls body-calls
echo 'PASS review-next-decide: 確認で止まるときは、PR の本文を読まない'

two_roles_round() {
	reset
	set_roster orchestrator code-reviewer qa
	base_round
}
# ⚠️ の項目は、扱いを影響の前に置く。扱いは `decide` が照らす（tests/squad-review-next-decide-disposition-test.sh）。
skip='。扱い: 直さない（要件の外: 別のタスクで扱う）。影響:'
depth_line() {
	printf '読む深さ: %s（%s。%s、残した指摘 %s 件、前からある不具合 %s 件）' "$1" "$2" "$3" "$4" "$5"
}
two_roles_round
all_ok round-1 "$sha" code-reviewer qa
merge_depth=$(depth_line このコメントだけ 重要でない 注意なし 0 0)
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
two_roles_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし '前からある不具合 2 件'
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 0 2)
merge_pre='前からある不具合: 2 件（demo-qa-test 2 件）'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 前からある不具合 2 件')"
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: a.js:3'"$skip"' 値がずれる'
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 1 0)
merge_findings="直さずに残した指摘: 1 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
two_roles_round
set_issue_labels label-imp
all_ok round-1 "$sha" code-reviewer qa
merge_depth=$(depth_line 'PR の概要と本文の設計まで' 重要のタスク 注意なし 0 0)
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
two_roles_round
set_issue_labels label-imp
set_pr_body $'## 注意\n\n評価を流し直す'
all_ok round-1 "$sha" code-reviewer qa
merge_depth=$(depth_line 'PR の概要と本文の設計まで' 重要のタスク 注意あり 0 0)
merge_note='マージの前に人間がすること: 評価を流し直す'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
echo 'PASS review-next-decide: 読む深さは、重要・注意・指摘・前からある不具合で、PR の概要まで・注意まで・コメントだけの 3 つが決まった順で出て、4 つの行が固定の順で並ぶ'

# 3-2: ⚠️ の要約の `指摘の一覧:` を 1 件 1 行で、扱いまで書く。件数が項目と合わない・一覧がない結果は、`decide` が止まる。11 件以上もすべて写す。
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 軽微: b.js${skip} 文言が古い
成果物: PR のコメント"
result round-1 qa ⚠️ "$sha" なし 結果 "指摘の一覧: 1 件
- 1. 推奨: c.js${skip} 順序が違う"
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 3 0)
merge_findings="直さずに残した指摘: 3 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
- demo-code-reviewer-test 2. 軽微: b.js${skip} 文言が古い
- demo-qa-test 1. 推奨: c.js${skip} 順序が違う"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '⚠️ demo-qa-test: 結果')"
# 11 件は、10 件で切らず、すべて写す。
eleven_items=$(for n in 1 2 3 4 5 6 7 8 9 10 11; do printf -- '- %s. 軽微: f.js%s x\n' "$n" "$skip"; done)
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 11 件\n'"$eleven_items"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 11 0)
merge_findings="直さずに残した指摘: 11 件
$(for n in 1 2 3 4 5 6 7 8 9 10 11; do printf -- '- demo-code-reviewer-test %s. 軽微: f.js%s x\n' "$n" "$skip"; done | sed '$d')
- demo-code-reviewer-test 11. 軽微: f.js${skip} x"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
# 1 つの項目が 200 字を超えたら、200 字で切って … を添える。扱いは 200 字の内にあるので、欠けるのは影響の側だけ。字下げや引用の記号は外す。
a250=$(printf 'あ%.0s' $(seq 250))
long_item="1. 重大: c.js${skip} ${a250}"
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- ${long_item}
-   > 2. 重大: d.js${skip} 落ちる"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 2 0)
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test ${long_item:0:200}…
- demo-code-reviewer-test 2. 重大: d.js${skip} 落ちる"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ ${long_item:0:200} == *'扱い: 直さない（要件の外: 別のタスクで扱う）'* ]] || fail "切った行に扱いの全体が残っていない"
echo 'PASS review-next-decide: ⚠️ の要約の指摘を扱いまで 1 件 1 行で書き、11 件以上もすべて写し、長い項目は 200 字で切って扱いを残す'

two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし '推奨 1 件、前からある不具合 2 件。マージは止めない' $'指摘の一覧: 1 件\n- 1. 推奨: a.js:3'"$skip"$' 値がずれる\n成果物: PR のコメント '"$pr_url"$'#issuecomment-1\n前からある不具合: 2 件'
result round-1 qa ⚠️ "$sha" なし '推奨 1 件、前からある不具合 1 件。マージは止めない' $'指摘の一覧: 1 件\n- 1. 推奨: 画面 b'"$skip"' 文言が古い'
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 2 3)
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
- demo-qa-test 1. 推奨: 画面 b${skip} 文言が古い"
merge_pre='前からある不具合: 3 件（demo-code-reviewer-test 2 件、demo-qa-test 1 件）'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 推奨 1 件、前からある不具合 2 件。マージは止めない' '⚠️ demo-qa-test: 推奨 1 件、前からある不具合 1 件。マージは止めない')"
if grep -q 'comments' "$test_dir/calls-gh.jsonl"; then fail "gh で PR のコメントを読んでいる: $(<"$test_dir/calls-gh.jsonl")"; fi
echo 'PASS review-next-decide: PR とタスクの分け方でも、タスクの要約から 2 役の指摘と前からある不具合の合計を書き、PR のコメントは読まない'

two_roles_round
add stray-ux ux-reviewer $'/note\n返事の回: round-1\n確認したコミット: '"$sha"$'\n⚠️ demo-ux-reviewer-test: 前からある不具合 5 件\n設計への指摘: なし\n指摘の一覧: 2 件\n- 1. 推奨: 無関係 A\n- 2. 推奨: 無関係 B'
result older-1 qa ⚠️ "$sha" なし '前からある不具合 4 件' $'指摘の一覧: 1 件\n- 1. 推奨: 前の回'
result round-1 qa ⚠️ "$old" なし '前からある不具合 3 件' $'指摘の一覧: 1 件\n- 1. 推奨: 違うコミット'
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line このコメントだけ 重要でない 注意なし 0 0)
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
echo 'PASS review-next-decide: 頼まれていない役・前の回・違うコミットの一覧と件数は、読む深さにも指摘にも前からある不具合にも出ない'

reset
set_merge_roster
base_round
result round-1 code-reviewer ✅ "$sha" なし '前からある不具合 2 件'
result round-1 qa ✅ "$sha" なし
set_principal_pick claude-principal
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし '前からある不具合 1 件'
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 0 3)
merge_pre='前からある不具合: 3 件（demo-claude-principal-test 1 件、demo-code-reviewer-test 2 件）'
run final-1
expect_merge_posted "$(merge_body final-1 "$sha" "$conf_line" '✅ demo-claude-principal-test: 前からある不具合 1 件' '✅ demo-code-reviewer-test: 前からある不具合 2 件' '✅ demo-qa-test: 結果')" final-1
echo 'PASS review-next-decide: 前からある不具合は、組の結果と最終レビューの結果から足し、役ごとの内訳を出し、件数のない結果は 0 件にする'

two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- 1. 推奨: [@Agent](mention://agent/agent-9) に聞く${skip} x
- 2. 軽微: mention://agent/agent-9 は残る${skip} y"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 'このコメントと PR の注意' 重要でない 注意なし 2 0)
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test 1. 推奨: @Agent に聞く${skip} x
- demo-code-reviewer-test 2. 軽微: mention: //agent/agent-9 は残る${skip} y"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ $(grep -o 'mention://' <<<"$(posted_body)" | wc -l | tr -d ' ') == 1 ]] || fail "mention:// が 1 つでない: $(posted_body)"
[[ $(posted_body) != *'mention://agent/'* ]] || fail "エージェントへのメンションがある: $(posted_body)"
echo 'PASS review-next-decide: 写した指摘のメンションのリンクは文字だけになり、mention:// が呼ぶ人間の 1 つだけ残る'
