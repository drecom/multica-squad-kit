#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

skip='。扱い: 直さない（要件の外: 別のタスクで扱う）。影響:'
depth_line() {
	printf '読む深さ: このコメントと PR の注意（重要でない。注意なし、残した指摘 %s 件、前からある不具合 0 件）' "$1"
}
two_roles_round() {
	reset
	set_roster orchestrator code-reviewer qa
	base_round
}
warn_run() {
	two_roles_round
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$1"
	result round-1 qa ✅ "$sha" なし
	run round-1
}
expect_merges() {
	expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' "$@")"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 推奨 "指摘の一覧: 2 件
- 1. 推奨: a.js:3。扱い: 直す。影響: 値がずれる
- 2. 推奨: b.js${skip} 順序が違う"
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 修正 "$(printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: 1 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: code-reviewer（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention claude-fixer)" "$pr_url")"
expect_no_calls status-calls
echo 'PASS review-next-decide: 扱い: 直す を含む ❌ の結果は、修正の依頼を書き、マージの依頼を書かない'

design_item="1. 推奨: docs/cart.md${skip} 表示の説明が長い"
design_list=$'指摘の一覧: 1 件\n- '"$design_item"
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$design_list"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 1)
merge_findings=$'直さずに残した指摘: 1 件\n- demo-code-reviewer-test '"$design_item"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"

two_roles_round
add path orchestrator 'フロー: 短縮'
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$design_list"
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '設計への指摘: あり（code-reviewer）'
expect_nothing_written

for trigger in final-1 round-1; do
	reset
	set_merge_roster
	ok_round
	previous=round-1
	[[ $trigger == final-1 ]] || previous=older
	final_round final-1 "$sha" "$previous"
	result final-1 claude-principal ⚠️ "$sha" あり 結果 "$design_list"
	merge_depth=$(depth_line 1)
	merge_findings=$'直さずに残した指摘: 1 件\n- demo-claude-principal-test '"$design_item"
	run "$trigger"
	closing='⚠️ demo-claude-principal-test: 結果'
	if [[ $trigger == final-1 ]]; then
		expect_merge_posted "$(merge_body "$trigger" "$sha" "$conf_line" "$closing" "${plain_lines[@]}")" "$trigger"
	else
		expect_merge_posted "$(merge_body "$trigger" "$sha" "$conf_line" "${plain_lines[@]}" "$closing")" "$trigger"
	fi
done
echo 'PASS review-next-decide: 設計への指摘がある ⚠️ も、直さずに残す行としてマージの依頼に残る'

two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- 1. 推奨: a.js:3。扱い: 直さない（基準と食い違う: 設計の 3 章）。影響: 値がずれる
- 2. 推奨: b.js。扱い: 直さない（直すと悪くなる: 読みやすさが下がる。危うさは中）。影響: 順序が違う"
result round-1 qa ⚠️ "$sha" なし 結果 "指摘の一覧: 1 件
- 1. 推奨: c.js${skip} 文言が古い"
merge_depth=$(depth_line 3)
merge_findings="直さずに残した指摘: 3 件
- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 直さない（基準と食い違う: 設計の 3 章）。影響: 値がずれる
- demo-code-reviewer-test 2. 推奨: b.js。扱い: 直さない（直すと悪くなる: 読みやすさが下がる。危うさは中）。影響: 順序が違う
- demo-qa-test 1. 推奨: c.js${skip} 文言が古い"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '⚠️ demo-qa-test: 結果')"
echo 'PASS review-next-decide: 要件の外・基準と食い違う・直すと悪くなるの直さない扱いは、理由つきでマージの依頼の直さずに残した指摘に残る'

dropped_row='- （コードの囲みや HTML は PR の本文の注意を読む）'
warn_row() {
	local list=$1 count=$2 rows=${3-}
	warn_run "$list"
	merge_depth=$(depth_line "$count")
	merge_findings="直さずに残した指摘: ${count} 件${rows:+$nl$rows}"
	expect_merges '✅ demo-qa-test: 結果'
}
unread_row() { printf -- '- demo-%s-test: 指摘の行を読めない。結果を読む%s' "$1" "$(link_of "$1")"; }
warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。影響: 値がずれる" 1 '- demo-code-reviewer-test 1. 推奨: a.js:3。影響: 値がずれる'
warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直す。影響: 値がずれる" 1 '- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 直す。影響: 値がずれる'
for kind in '性能の都合' '' '要件の外' '要件' '別のタスク: x'; do
	warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない（${kind}。影響: 値がずれる" 1 "- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 直さない（${kind}。影響: 値がずれる"
done
warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない(要件の外: 別のタスク)。影響: 値がずれる" 1 '- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 直さない(要件の外: 別のタスク)。影響: 値がずれる'
warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 後で直す（要件の外: 別のタスク）。影響: 値がずれる" 1 '- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 後で直す（要件の外: 別のタスク）。影響: 値がずれる'
for empty in '' ' ' '　'; do
	warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない（要件の外:${empty}）。影響: 値がずれる" 1 "- demo-code-reviewer-test 1. 推奨: a.js:3。扱い: 直さない（要件の外:${empty}）。影響: 値がずれる"
done
warn_row "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 推奨: b.js。影響: 順序が違う" 2 "- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
- demo-code-reviewer-test 2. 推奨: b.js。影響: 順序が違う"
for head in '' '指摘の一覧: 0 件' '指摘の一覧: 多い 件' '指摘の一覧:'; do
	two_roles_round
	if [[ -n $head ]]; then
		result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$head"$'\n'"- 1. 推奨: a.js${skip} x"
	else
		result round-1 code-reviewer ⚠️ "$sha" なし 結果
	fi
	result round-1 qa ✅ "$sha" なし
	merge_depth=$(depth_line 1)
	merge_findings="直さずに残した指摘: 1 件
$(unread_row code-reviewer)"
	run round-1
	expect_merges '✅ demo-qa-test: 結果'
done
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 1 件
- 1. 推奨: x${skip} y

指摘の一覧: 1 件
- 1. 推奨: z${skip} w"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 1)
merge_findings="直さずに残した指摘: 1 件
$(unread_row code-reviewer)"
run round-1
expect_merges '✅ demo-qa-test: 結果'
warn_row "指摘の一覧: 3 件
- 1. 推奨: a.js:3${skip} 値がずれる" 3 "- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
- demo-code-reviewer-test: ほか 2 件は結果を読む$(link_of code-reviewer)"
warn_row "指摘の一覧: 1 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 推奨: b.js${skip} 順序が違う" 2 "- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
- demo-code-reviewer-test 2. 推奨: b.js${skip} 順序が違う"
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: a.js。影響: x'
result round-1 qa ⚠️ "$sha" なし 結果
merge_depth=$(depth_line 2)
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test 1. 推奨: a.js。影響: x
$(unread_row qa)"
run round-1
expect_merges '⚠️ demo-qa-test: 結果'
echo 'PASS review-next-decide: 扱いがない・直す・種類が違う・括弧が閉じない・一覧がない・件数が合わない ⚠️ も、修正へ回さず、マージの依頼の直さずに残した指摘に番号と結果のリンクで並ぶ'

chars() { python3 -I -c 'import sys; print(len(sys.argv[1]))' "$1"; }
first_chars() { python3 -I -c 'import sys; sys.stdout.write(sys.argv[1][:int(sys.argv[2])])' "$1" "$2"; }

head_part='1. 推奨: a.js。扱い: 直さない（要件の外: '
tail_part='）'
fill_to() {
	local want=$1 pad_len=$(($1 - $(chars "$head_part") - $(chars "$tail_part")))
	printf '%s%s%s' "$head_part" "$(printf 'あ%.0s' $(seq "$pad_len"))" "$tail_part"
}
item200=$(fill_to 200)
item201=$(fill_to 201)
item200_chars=$(chars "$item200")
item201_chars=$(chars "$item201")
[[ $item200_chars == 200 && $item201_chars == 201 ]] || fail "見本の字数が違う: $item200_chars $item201_chars"
item201_cut=$(first_chars "${item201}。影響: x" 200)
warn_row "指摘の一覧: 1 件
- ${item201}。影響: x" 1 "- demo-code-reviewer-test ${item201_cut}…"
nested_head='1. 推奨: a.js。扱い: 直さない（要件の外: 外（内'
nested_pad=$(printf 'あ%.0s' $(seq $((198 - $(chars "$nested_head")))))
nested_item="${nested_head}${nested_pad}）あ）。影響: x"
nested_cut=$(first_chars "$nested_item" 200)
warn_row "指摘の一覧: 1 件
- ${nested_item}" 1 "- demo-code-reviewer-test ${nested_cut}…"
item150=$(fill_to 150)
long_effect=$(printf 'い%.0s' $(seq 100))
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- ${item200}。影響: x
- ${item150}。影響: ${long_effect}"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 2)
cut="${item150}。影響: ${long_effect}"
cut200=$(first_chars "$cut" 200)
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test ${item200}…
- demo-code-reviewer-test ${cut200}…"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ $cut200 == "${item150}。影響: "* && $(chars "$cut") -gt 200 ]] || fail "見本が、影響の側で切れる形でない"
warn_row "指摘の一覧: 5 件
- 1. 推奨: a.js:3${skip} 値がずれる
- \`\`\`js
- const x = 1
- \`\`\`
- <b>html</b>" 5 "- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
${dropped_row}"
warn_row "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- <b>html</b>" 2 "- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
${dropped_row}"
items=$(for n in 1 2 3 4 5 6 7 8 9 10 11; do printf -- '- %s. 推奨: f%s.js。扱い: 直さない（要件の外: 別のタスク %s）。影響: x\n' "$n" "$n" "$n"; done)
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 11 件\n'"$items"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 11)
merge_findings="直さずに残した指摘: 11 件
$(for n in 1 2 3 4 5 6 7 8 9 10 11; do printf -- '- demo-code-reviewer-test %s. 推奨: f%s.js。扱い: 直さない（要件の外: 別のタスク %s）。影響: x\n' "$n" "$n" "$n"; done | sed '$d')
- demo-code-reviewer-test 11. 推奨: f11.js。扱い: 直さない（要件の外: 別のタスク 11）。影響: x"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ $(posted_body) == *'11. 推奨: f11.js。扱い: 直さない（要件の外: 別のタスク 11）'* ]] || fail "11 件目が理由つきで写っていない: $(posted_body)"
[[ $(posted_body) != *'各ロールの結果を読む'* ]] || fail "10 件で切る行が残っている: $(posted_body)"
echo 'PASS review-next-decide: 200 字を超える項目は 200 字で切り、捨てた項目は注意の行を添え、200 字ちょうどと 11 件目からの項目も写る'

design_review_round() {
	two_roles_round
	set_roster orchestrator designer code-reviewer qa
	add design-round orchestrator $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions designer)"
	[[ -z ${1-} ]] || result design-round designer ⚠️ "$sha" あり 設計 "$1"
	add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った claude-principal 0123456789ab' ""
	printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
	echo 0 >"$test_dir/dv-status"
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 1 件
- 1. 推奨: a.js:3${skip} 値がずれる"
	result round-1 qa ✅ "$sha" なし
	merge_depth=$(depth_line 1)
}
design_review_round $'指摘の一覧: 2 件\n- 1. 推奨: 設計の 3 章。扱い: 直す。影響: 表がずれる\n- 2. 推奨: 設計の 5 章。影響: 語が違う'
merge_findings="直さずに残した指摘: 1 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
設計の確認の指摘: 2 件
- demo-designer-test 1. 推奨: 設計の 3 章。扱い: 直す。影響: 表がずれる
- demo-designer-test 2. 推奨: 設計の 5 章。影響: 語が違う"
run round-1
expect_merges '✅ demo-qa-test: 結果'
echo 'PASS review-next-decide: 設計の見直しの ⚠️ は、設計の確認の指摘として番号と結果のリンクで並び、マージの依頼を止めない'

design_review_round $'指摘の一覧: 3 件\n- 1. 推奨: 設計の 3 章。影響: 表がずれる'
merge_findings="直さずに残した指摘: 1 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
設計の確認の指摘: 3 件
- demo-designer-test 1. 推奨: 設計の 3 章。影響: 表がずれる
- demo-designer-test: ほか 2 件は結果を読む$(link_of designer)"
run round-1
expect_merges '✅ demo-qa-test: 結果'

design_review_round 指摘なしの文
merge_findings="直さずに残した指摘: 1 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
設計の確認の指摘: 1 件
- demo-designer-test: 指摘の行を読めない。結果を読む$(link_of designer)"
run round-1
expect_merges '✅ demo-qa-test: 結果'

design_review_round
merge_findings="直さずに残した指摘: 1 件
- demo-code-reviewer-test 1. 推奨: a.js:3${skip} 値がずれる
設計の確認の指摘: 読めない（返事の結果がない: designer）"
run round-1
expect_merges '✅ demo-qa-test: 結果'
echo 'PASS review-next-decide: 設計の確認の指摘は、件数が合わなければ結果を読む行を添え、読めなければ 読めない（理由） と書いてマージの依頼を止めない'

two_roles_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った claude-principal 0123456789ab' ""
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
echo 0 >"$test_dir/dv-status"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ $(posted_body) != *'設計の確認の指摘'* ]] || fail "設計の見直しの回がないのに設計の確認の指摘が出た: $(posted_body)"
echo 'PASS review-next-decide: 設計の見直しの回がなければ、設計の確認の指摘の行を書かない'
