#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-disposition-test.sh で実行する。
# squad-review-next decide が、⚠️ の結果の `指摘の一覧:` の `扱い:` を、マージの依頼の前に照らすことを確認する。準備は tests/review-next-decide-common.sh にある。
# 照らす条件は docs/severity-autonomy.md の「直さない扱いを確認する」。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$(dirname "$0")/review-next-decide-merge-note-lib.sh"

reason_head='直さない扱いを照らせない'
skip='。扱い: 直さない（要件の外: 別のタスクで扱う）。影響:'
depth_line() { # 指摘の件数
	printf '読む深さ: このコメントと PR の注意（重要でない。注意なし、残した指摘 %s 件、前からある不具合 0 件）' "$1"
}
two_roles_round() {
	reset
	set_roster orchestrator code-reviewer qa
	base_round
}
# ⚠️ の結果 1 件を返し、もう 1 つの役は ✅ にして、decide を流す。
warn_run() { # 指摘の一覧の本文（改行を含めてよい）
	two_roles_round
	result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$1"
	result round-1 qa ✅ "$sha" なし
	run round-1
}
# マージの依頼を書かずに、理由の行 `直さない扱いを照らせない（<役>: <条件>）` でリーダーへ止まる。
expect_stopped() { # 条件に含まれる文字列
	expect_leader "${reason_head}（demo-code-reviewer-test: "
	expect_leader "$1"
	expect_nothing_written
	expect_no_calls status-calls
}

# ---- 4-1: 直すは ❌ で修正の依頼になり、直さないは理由を添えてマージの依頼に残る。
# 直す推奨を含む結果は ❌。扱いの確認は ⚠️ だけに行い、修正の依頼を書く。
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

# 設計への指摘を含んでも、すべて理由つきで直さない ⚠️ はマージの依頼に残す。
design_item="1. 推奨: docs/cart.md${skip} 表示の説明が長い"
design_list=$'指摘の一覧: 1 件\n- '"$design_item"
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$design_list"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 1)
merge_findings=$'直さずに残した指摘: 1 件\n- demo-code-reviewer-test '"$design_item"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"

# 短い道では、設計への指摘があれば従来どおり通常の道へ戻す。
two_roles_round
add path orchestrator '道: 短い'
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$design_list"
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '設計への指摘: あり（code-reviewer）'
expect_nothing_written

# 最終レビューの返事を直接受けたときも、通常レビューから済んだ最終レビューを読むときも同じ。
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
reset
set_merge_roster
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ⚠️ "$sha" あり 結果 $'指摘の一覧: 1 件\n- 1. 推奨: docs/cart.md。扱い: 直さない（要件の外: ）。影響: 表示の説明が長い'
run round-1
expect_leader '直さない扱いを照らせない（demo-claude-principal-test:'
expect_nothing_written
echo 'PASS review-next-decide: 設計への指摘がある ⚠️ も、扱いを確認できたときだけマージの依頼に残る'

# 3 つの種類のどれでも、直さない扱いは理由ごとマージの依頼の「直さずに残した指摘」に残る。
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

# ---- 4-2: 扱いがないか種類が違う ⚠️ では、マージの依頼を書かずに `直さない扱いを照らせない` で止まる。
# 扱いがない。
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。影響: 値がずれる"
expect_stopped '扱いがない'
# 扱いが 直す（⚠️ は、指摘がすべて 直さない のときだけ）。
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直す。影響: 値がずれる"
expect_stopped '扱いが 直さない（'
# 種類が 3 つのどれでもない・種類がない・コロンがない・種類の途中までしかない。
for kind in '性能の都合' '' '要件の外' '要件' '別のタスク: x'; do
	warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない（${kind}。影響: 値がずれる"
	expect_stopped '扱いが 直さない（'
done
# 括弧が全角でない・直さないの語がない。
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない(要件の外: 別のタスク)。影響: 値がずれる"
expect_stopped '扱いが 直さない（'
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 後で直す（要件の外: 別のタスク）。影響: 値がずれる"
expect_stopped '扱いが 直さない（'
# 扱いの括弧が閉じない。
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない（要件の外: 別のタスク。影響: 値がずれる"
expect_stopped '扱いの括弧が閉じない'
# 理由が空・空白だけのときは、扱いを照らせない。
for empty in '' ' ' '　'; do
	warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3。扱い: 直さない（要件の外:${empty}）。影響: 値がずれる"
	expect_stopped '直さない扱いを照らせない'
done
# 2 件のうち後の項目だけが悪いとき、その結果で止まる。良い項目があっても依頼を書かない。
warn_run "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 推奨: b.js。影響: 順序が違う"
expect_stopped '扱いがない'
# 一覧がない・2 回ある・件数が読めない・0 件。2 つの頭は項目の続きにならないよう空行で区切る。
for head in '' '指摘の一覧: 0 件' '指摘の一覧: 多い 件' '指摘の一覧:'; do
	two_roles_round
	if [[ -n $head ]]; then
		result round-1 code-reviewer ⚠️ "$sha" なし 結果 "$head"$'\n'"- 1. 推奨: a.js${skip} x"
	else
		result round-1 code-reviewer ⚠️ "$sha" なし 結果
	fi
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_stopped '指摘の一覧がない、2 回以上ある、件数が読めない'
done
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 1 件
- 1. 推奨: x${skip} y

指摘の一覧: 1 件
- 1. 推奨: z${skip} w"
result round-1 qa ✅ "$sha" なし
run round-1
expect_stopped '指摘の一覧がない、2 回以上ある、件数が読めない'
# 件数と項目の数が合わない（多い・少ない）。
warn_run "指摘の一覧: 3 件
- 1. 推奨: a.js:3${skip} 値がずれる"
expect_stopped '件数 3 件と項目の数 1 が合わない'
warn_run "指摘の一覧: 1 件
- 1. 推奨: a.js:3${skip} 値がずれる
- 2. 推奨: b.js${skip} 順序が違う"
expect_stopped '件数 1 件と項目の数 2 が合わない'
# 2 つの役の両方が当たるとき、理由の行に両方の役を並べる。
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 推奨: a.js。影響: x'
result round-1 qa ⚠️ "$sha" なし 結果
run round-1
expect_leader "${reason_head}（demo-code-reviewer-test: 扱いがない、demo-qa-test: 指摘の一覧がない"
expect_nothing_written
echo 'PASS review-next-decide: 扱いがない・直す・種類が違う・括弧が閉じない・一覧がない・件数が合わない ⚠️ は、マージの依頼を書かずに 直さない扱いを照らせない で止まる'

# ---- 4-3: 扱いの閉じ括弧までが 200 字を超える項目か捨てた項目があると止まり、11 件目からの直さない項目も理由つきで写る。
# 項目の始めから扱いの閉じ括弧までを数える。ちょうど 200 字は通り、201 字は止まる。
head_part='1. 推奨: a.js。扱い: 直さない（要件の外: '
tail_part='）'
fill_to() { # 扱いの閉じ括弧までの字数
	local want=$1 pad_len=$(($1 - ${#head_part} - ${#tail_part}))
	printf '%s%s%s' "$head_part" "$(printf 'あ%.0s' $(seq "$pad_len"))" "$tail_part"
}
item200=$(fill_to 200)
item201=$(fill_to 201)
[[ ${#item200} == 200 && ${#item201} == 201 ]] || fail "見本の字数が違う: ${#item200} ${#item201}"
warn_run "指摘の一覧: 1 件
- ${item201}。影響: x"
expect_stopped '扱いの閉じ括弧までが 200 字を超える'
# 理由の中に入れ子の全角括弧があっても、外側の閉じ括弧までを数える。内側の閉じ括弧で数え終えない。
nested_head='1. 推奨: a.js。扱い: 直さない（要件の外: 外（内'
nested_pad=$(printf 'あ%.0s' $(seq $((198 - ${#nested_head}))))
warn_run "指摘の一覧: 1 件
- ${nested_head}${nested_pad}）あ）。影響: x"
expect_stopped '扱いの閉じ括弧までが 200 字を超える'
# 200 字ちょうどの項目は通る。1 行が 200 字を超えて切れるときも、扱いは切れず、欠けるのは影響の側だけになる。
item150=$(fill_to 150)
long_effect=$(printf 'い%.0s' $(seq 100))
two_roles_round
result round-1 code-reviewer ⚠️ "$sha" なし 結果 "指摘の一覧: 2 件
- ${item200}。影響: x
- ${item150}。影響: ${long_effect}"
result round-1 qa ✅ "$sha" なし
merge_depth=$(depth_line 2)
cut="${item150}。影響: ${long_effect}"
merge_findings="直さずに残した指摘: 2 件
- demo-code-reviewer-test ${item200}…
- demo-code-reviewer-test ${cut:0:200}…"
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" '⚠️ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')"
[[ ${cut:0:200} == "${item150}。影響: "* && ${#cut} -gt 200 ]] || fail "見本が、影響の側で切れる形でない"
# 捨てた項目（コードの囲み・囲みの中・< で始まる項目）があると、件数が合っていても止まる。
warn_run "指摘の一覧: 5 件
- 1. 推奨: a.js:3${skip} 値がずれる
- \`\`\`js
- const x = 1
- \`\`\`
- <b>html</b>"
expect_stopped '囲みか < で始まる項目があり、捨てた項目がある'
warn_run "指摘の一覧: 2 件
- 1. 推奨: a.js:3${skip} 値がずれる
- <b>html</b>"
expect_stopped '囲みか < で始まる項目があり、捨てた項目がある'
# 11 件は、10 件で切らず、11 件目からも理由つきで写す。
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
[[ $(posted_body) != *'各役の結果を読む'* ]] || fail "10 件で切る行が残っている: $(posted_body)"
echo 'PASS review-next-decide: 扱いの閉じ括弧までが 201 字・捨てた項目で止まり、200 字ちょうどと 11 件目からの項目は理由つきで写る'
