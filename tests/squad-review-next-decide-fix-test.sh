#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

fix_body() {
	printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$1" "$2" "$3" "$pr_url"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_posted 修正 "$(fix_body "$(mention claude-fixer)" 1 'code-reviewer、qa')"
expect_calls pick-calls 'pick test-issue fix --round round-1'
expect_no_calls watch-calls
reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ✅ "$sha" なし '前からある不具合 2 件'
result round-1 qa ✅ "$sha" なし
merge_depth='読む深さ: このコメントと PR の注意（重要でない。注意なし、残した指摘 0 件、前からある不具合 2 件）'
merge_pre='前からある不具合: 2 件（demo-code-reviewer-test 2 件）'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "コンフリクト: MERGEABLE head: $sha" '✅ demo-code-reviewer-test: 前からある不具合 2 件' '✅ demo-qa-test: 結果')"
expect_no_calls pick-calls
echo 'PASS review-next-decide: ✅ で前からある不具合の件数だけの結果は、修正の依頼を書かずマージの依頼へ進む'
expect_auto_fix() {
	expect_posted 修正 "$(fix_body "$(mention claude-fixer)" "$1" "$2")"
	expect_calls pick-calls 'pick test-issue fix --round round-1'
}
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_auto_fix 2 code-reviewer
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_auto_fix 3 'code-reviewer、qa'
reset
base_round
for i in 1 2 3; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
three_reason='修正の依頼が 3 回に達している（手戻りの見直しか続行の確認）'
design_stop='設計の変更が実装を始めたあとで、マークも 手戻りの見直し: もない（手戻りの見直しの判断）'
expect_leader "$three_reason"
[[ $(<"$test_dir/out") != *'（共通 4）'* ]] || fail "古い理由の行のまま: $(<"$test_dir/out")"
[[ $(<"$test_dir/out") != *'数えの行き先'* ]] || fail "3 回の理由に数えの理由が混ざった: $(<"$test_dir/out")"
expect_no_calls pick-calls
reset
add pr-made orchestrator "PR を作りました $pr_url" ""
for i in 1 2 3; do
	review_round "older-$i" "$old" code-reviewer qa
	result "older-$i" code-reviewer ❌ "$old" なし
	result "older-$i" qa ✅ "$old" なし
	add "decide-$i" qa $'/note\n返事の待ち: 次の依頼を決めます'
	add "fix-$i" qa "$(mention claude-fixer) PR の ❌ の指摘を直してください。"$'\n'"前の回: older-$i"$'\n'"修正の依頼: $i 回目"
done
review_round round-1 "$sha" code-reviewer qa
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$three_reason"
expect_no_calls pick-calls
echo 'PASS review-next-decide: 修正の依頼は 2 回目と 3 回目も自動で出し、3 回に達すると QA が出した依頼を含めて同じ理由で止まる'
reset
base_round
add conflict-fix orchestrator $'コンフリクトを解消してください。\n修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_auto_fix 2 code-reviewer
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: decide の修正の依頼\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ誤り: 同じ入力で同じ箇所が落ちる\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_auto_fix 3 code-reviewer

expect_diagnosis() {
	local round=$1 times=$2 body failure
	shift 2
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: 診断\n依頼: posted-comment' ]] || fail "診断の依頼の出力が違う: $(<"$test_dir/out")"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
	body=$(posted_body)
	for failure; do
		grep -qxF "診断の依頼: $times 回目。失敗: $failure" <<<"$body" || fail "診断の依頼に「$failure」がない: $body"
	done
	[[ $(grep -c '^診断の依頼:' <<<"$body") == "$#" ]] || fail "診断の依頼の行の数が違う: $body"
	grep -qxF "返事を待つロール: $(mention claude-principal)" <<<"$body" || fail "最上位に頼んでいない: $body"
	grep -qxF "前の回: $round" <<<"$body" || fail "回が書かれていない: $body"
	[[ $body != *'修正の依頼:'* ]] || fail "診断と一緒に修正を頼んだ: $body"
	expect_calls pick-calls "pick test-issue principal 診断 --round $round"
	expect_calls watch-calls "watch test-issue $round --agent-id orchestrator claude-principal"
}

finding() {
	printf '指摘の一覧: 1 件\n- 1. 修正対象: 場所。影響: 失敗する\n\n指摘の箇所: 1 %s' "$1"
}
counted_body() {
	printf '%s PR の ❌ の指摘を直してください。\n前の回: %s\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n%s\n直す指摘: code-reviewer（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention claude-fixer)" "$1" "$2" "$3" "$pr_url"
}
next_round() {
	add "fix-$1" orchestrator "$(posted_body)"
	: >"$test_dir/posted.jsonl"
	review_round "round-$2" "$sha" code-reviewer qa
	result "round-$2" code-reviewer ❌ "$sha" なし 結果 "$(finding "$3")"
	result "round-$2" qa ✅ "$sha" なし
}
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 修正 "$(counted_body round-1 1 '同じ箇所: a.js:total 1 回目')"
next_round 1 2 'a.js:total 新しい'
run round-2
range_ask='種類単位の対応: 箇所が受ける入力の種類と規則を表にして、扱いを決めてください。表を入力とするテストを置き、指摘の 2 件も表に入れてください。表の場所は結果に書いてください。'
expect_posted 修正 "$(counted_body round-2 2 $'同じ箇所: a.js:total 2 回目\n頼む範囲: 種類単位（a.js:total）\n'"$range_ask")" round-2
next_round 2 3 'a.js:total 新しい'
: >"$test_dir/pick-calls"
: >"$test_dir/watch-calls"
run round-3
expect_diagnosis round-3 1 '同じ箇所 a.js:total'
echo 'PASS review-next-decide: 同じ箇所は 2 回目を種類単位の修正で頼み、3 回目は 1 回の実行で診断を頼む'
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: round-0'
result round-1 code-reviewer ❌ "$sha" なし 結果 $'指摘の一覧: 1 件\n- 1. 修正対象: 場所。影響: 失敗する'
result round-1 qa ✅ "$sha" なし
run round-1
expect_posted 修正 "$(counted_body round-1 2 '数えなかった回: round-1')"
echo 'PASS review-next-decide: 指摘の箇所がない回は数えず、数えなかった回を残して修正を頼む'

two_findings() {
	printf '指摘の一覧: 2 件\n- 1. 修正対象: 場所。影響: 失敗する\n- 2. 修正対象: 場所。影響: 失敗する\n\n指摘の箇所: 1 %s\n指摘の箇所: 2 %s' "$1" "$2"
}
repeated_findings() {
	local first
	base_round
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(two_findings 'a.js:total 新しい' 'b.js:sum 新しい')"
	result round-1 qa ✅ "$sha" なし
	first=$(jq -r '[.[] | select(.id | startswith("res-code-reviewer"))][0].id' "$test_dir/comments.json")
	run round-1
	add fix-1 orchestrator "$(posted_body)"
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/pick-calls"
	: >"$test_dir/watch-calls"
	review_round round-2 "$sha" code-reviewer qa
	result round-2 code-reviewer ❌ "$sha" なし 結果 "$(two_findings "a.js:total 同じ $first#1" "b.js:sum 同じ $first#2")"
	result round-2 qa ✅ "$sha" なし
}
reset
repeated_findings
run round-2
expect_diagnosis round-2 1 '同じ誤り a.js:total' '同じ誤り b.js:sum'
echo 'PASS review-next-decide: 診断が 2 つ重なる回は、両方の対象を 1 件の依頼にまとめる'
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
result round-1 qa ✅ "$sha" なし
first=$(jq -r '[.[] | select(.id | startswith("res-code-reviewer"))][0].id' "$test_dir/comments.json")
run round-1
add fix-1 orchestrator "$(posted_body)"
: >"$test_dir/posted.jsonl"
: >"$test_dir/pick-calls"
: >"$test_dir/watch-calls"
review_round round-2 "$sha" code-reviewer qa
result round-2 code-reviewer ✅ "$sha" なし
result round-2 qa ❌ "$sha" なし 結果 "$(finding "a.js:total 同じ $first#1")"
MULTICA_AGENT_ID=qa run round-2
expect_diagnosis round-2 1 '同じ誤り a.js:total'
expect_calls watch-calls 'watch test-issue round-2 --agent-id orchestrator claude-principal'
echo 'PASS review-next-decide: 同じ誤りは 1 回で診断を頼み、QA が決定を担う回も同じになる'

expect_overlap() {
	local reason=$1 round=$2 want=$3 times=${4:-1} line
	expect_status 3
	[[ $(head -n 1 "$test_dir/out") == "次の依頼を決められません: $reason" ]] || fail "停止の理由が変わった: $(<"$test_dir/out")"
	line=$(sed -n 2p "$test_dir/out")
	[[ $line == "重なった診断: squad-review-next diagnose test-issue auto $sha auto auto --round $round --times $times $want" ]] || fail "重なった診断: の行が違う: $(<"$test_dir/out")"
	expect_nothing_written
	expect_no_calls pick-calls
}
run_overlap() {
	local line status=0 out
	line=$(sed -n 's/^重なった診断: //p' "$test_dir/out")
	out=$(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator PATH="$test_dir/monitor:$PATH" bash -c "$line" 2>"$test_dir/err") || status=$?
	[[ $status == 0 && $out == '依頼: posted-comment' ]] || fail "行のとおりに実行できない: $status $out $(<"$test_dir/err")"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
	expect_calls pick-calls 'pick test-issue principal 診断'
}
three_hits() {
	base_round
	add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: a.js:total 1 回目\n前の回: older-1'
	add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: a.js:total 2 回目\n前の回: older-2'
	add fix-3 orchestrator $'修正の依頼: 3 回目\n前の回: older-3'
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
	result round-1 qa ✅ "$sha" なし
}
sign_four="--with-design-review sign '修正の依頼が 4 回目' '修正の依頼の回数が 4 回目になる'"
reset
three_hits
run round-1
expect_overlap "$three_reason" round-1 "--failure '同じ箇所' a.js:total $sign_four"
run_overlap
overlapped=$(posted_body)
for line in '見直しの種類: 設計と PR の見直し' '診断の依頼: 1 回目。失敗: 同じ箇所 a.js:total' '前の回: round-1' '手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目。理由: 修正の依頼の回数が 4 回目になる'; do
	grep -qxF -- "$line" <<<"$overlapped" || fail "重なった依頼に「$line」がない: $overlapped"
done
add diag-1 orchestrator "$overlapped"
: >"$test_dir/posted.jsonl"
: >"$test_dir/watch-calls"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "出した診断の依頼を書き済みにしない: $(<"$test_dir/out")"
reset
set_issue_labels label-imp
three_hits
run round-1
expect_overlap "$three_reason" round-1 "--failure '同じ箇所' a.js:total"
design_change_hits() {
	base_round
	add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
	add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: a.js:total 1 回目\n前の回: older-1'
	add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: a.js:total 2 回目\n前の回: older-2'
	result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
	result round-1 qa ✅ "$sha" なし
}
sign_design="--with-design-review sign '実装を始めたあとの設計の変更' '実装を始めたあとに設計の変更がある'"
reset
design_change_hits
run round-1
expect_overlap "$design_stop" round-1 "--failure '同じ箇所' a.js:total $sign_design"
run_overlap
grep -qx '手戻りの見直し: 頼んだ。兆候: 実装を始めたあとの設計の変更。理由: 実装を始めたあとに設計の変更がある' <<<"$(posted_body)" || fail "手戻りの見直しの行がない: $(posted_body)"
reset
set_issue_labels label-imp
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: a.js:total 1 回目\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: a.js:total 2 回目\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
result round-1 qa ✅ "$sha" なし
run round-1
expect_overlap 'マークがあり、最上位のロールの結果がタスクにない（設計と PR の見直しが要る）' round-1 "--failure '同じ箇所' a.js:total --with-design-review plain"
run_overlap
grep -qx '見直しの種類: 設計と PR の見直し' <<<"$(posted_body)" || fail "見直しを重ねていない: $(posted_body)"
[[ $(posted_body) != *'手戻りの見直し:'* ]] || fail "手戻りの見直しの行は要らない: $(posted_body)"
echo 'PASS review-next-decide: 変えない停止に診断が重なる回は、理由を変えずに 重なった診断: の行を出し、そのまま実行すると依頼が 1 件出る'

for stop in three design; do
	for reply in complete incomplete mismatch missing diagnosis; do
		reset
		if [[ $stop == three ]]; then
			three_hits
			reason=$three_reason sign=$sign_four
		else
			design_change_hits
			reason=$design_stop sign=$sign_design
		fi
		design_body="見直しの種類: 設計と PR の見直し"$'\n'"確認するコミット: $old"$'\n'"返事を待つロール: $(mentions claude-principal codex-principal)"
		if [[ $reply == diagnosis ]]; then
			design_body+=$'\n診断の依頼: 1 回目。失敗: 同じ誤り 実行 別の失敗'
		fi
		add design-r orchestrator "$design_body"
		result design-r claude-principal ✅ "$old" なし
		case $reply in
		complete | diagnosis) result design-r codex-principal ✅ "$old" なし ;;
		incomplete) add bad-result codex-principal '返事の回: design-r' ;;
		mismatch) result design-r codex-principal ✅ "$sha" なし ;;
		esac
		run round-1
		want="--failure '同じ箇所' a.js:total"
		times=1
		if [[ $reply == diagnosis ]]; then times=2; fi
		if [[ $reply != complete ]]; then want+=" $sign"; fi
		expect_overlap "$reason" round-1 "$want" "$times"
	done
done
echo 'PASS review-next-decide: 2 つの停止で、最上位の結果がそろいコミットが合った見直しだけを済みとして扱う'

fixes() {
	local i
	for ((i = 1; i <= $1; i++)); do
		add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"
	done
}
seen_principal() {
	add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
	result design-r claude-principal ✅ "$old" なし
}
reset
seen_principal
fixes 6
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '数えの行き先が修正でない（修正の依頼 7 回目: 見直し）'
expect_no_calls pick-calls
for count in 7 8 10 11; do
	reset
	seen_principal
	fixes "$count"
	base_round
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_status 0
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	grep -qx "修正の依頼: $((count + 1)) 回目" <<<"$(posted_body)" || fail "$((count + 1)) 回目の修正の依頼でない: $(posted_body)"
	expect_calls pick-calls 'pick test-issue fix --round round-1'
done
for count in 9 12; do
	reset
	seen_principal
	fixes "$count"
	base_round
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_diagnosis round-1 1 "同じ誤り 修正の依頼の回数（$((count + 1)) 回目）"
done
echo 'PASS review-next-decide: 7 回目は見直しか診断、10 回目と以後 3 回ごとは診断、ほかの回は修正になる'
reset
seen_principal
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: a.js:total 1 回目\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: a.js:total 2 回目\n前の回: older-2'
for i in 3 4 5 6; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
base_round
result round-1 code-reviewer ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
result round-1 qa ✅ "$sha" なし
run round-1
expect_diagnosis round-1 1 '同じ箇所 a.js:total'
for line in '見直しの種類: 設計と PR の見直し' '手戻りの見直し: 頼んだ。兆候: 修正の依頼が 7 回目。理由: 修正の依頼の回数が 7 回目になる'; do
	grep -qxF -- "$line" <<<"$(posted_body)" || fail "見直しを重ねた依頼に「$line」がない: $(posted_body)"
done
echo 'PASS review-next-decide: 見直しと診断が重なる回は、1 件の依頼に両方を入れる'
jq 'map(if .id == "orchestrator" then .instructions += "\n\n## 重要の基準\n\n4. 共通 4: 手戻りが起きた" else . end)' \
	"$test_dir/agents.json" >"$test_dir/agents.new" && mv "$test_dir/agents.new" "$test_dir/agents.json"
: >"$test_dir/posted.jsonl"
run round-1
expect_status 3
grep -qF -- "--with-design-review sign '修正の依頼が 7 回目'" "$test_dir/out" || fail "共通 4 の指示で重なった診断の行が違う: $(<"$test_dir/out")"
[[ ! -s $test_dir/posted.jsonl ]] || fail '共通 4 を持つ指示で、7 回目の見直しと診断の依頼を自動で出した'
echo 'PASS review-next-decide: 共通 4 を持つ指示では、重なる回の依頼を自動で出さず、重なった診断の行を返す'
reset
set_issue_labels label-imp
add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result design-r claude-principal ✅ "$old" なし
for i in 1 2 3 4 5 6; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_diagnosis round-1 1 '同じ誤り 修正の依頼の回数（7 回目）'
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
expect_no_calls pick-calls
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
add rework-review orchestrator $'手戻りの見直し: 頼まない。兆候: 設計の変更。理由: 見直しの結果が PR にある'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "リーダーの 手戻りの見直し: があるのに修正でない: $(<"$test_dir/out")"

current_reviewers=(claude-code-reviewer claude-ux-reviewer claude-security-reviewer claude-performance-reviewer qa)
historical_reviewers=()
for i in 1 2 3 4 5 6; do
	historical_reviewers+=("$(printf '%s-%012d' "${reply_uuid%-*}" "$i")")
done
short_pr_url=$pr_url
long_repo=$(printf '%039d/%0100d' 0 0 | tr 0 p)
while read -r roles names url form; do
	pr_url=$short_pr_url
	reset
	case $roles in
	one) reviewers=(qa);;
	current) reviewers=("${current_reviewers[@]}");;
	mixed) reviewers=("${historical_reviewers[@]:0:4}" qa);;
	*) reviewers=("${historical_reviewers[@]:0:$roles}");;
	esac
	set_roster orchestrator claude-implementer claude-fixer "${current_reviewers[@]}"
	jq --arg fixer "$reply_uuid" 'map(if .member_id == "claude-fixer" then .member_id = $fixer else . end)' \
		"$test_dir/members.json" >"$test_dir/members.new"
	mv "$test_dir/members.new" "$test_dir/members.json"
	jq --arg fixer "$reply_uuid" --arg names "$names" 'map(
		if $names == "long" then .name = ("marketfront2-" + .id + "-maintainer01") else . end
		| if .id == "claude-fixer" then .id = $fixer else . end)' \
		"$test_dir/agents.json" >"$test_dir/agents.new"
	mv "$test_dir/agents.new" "$test_dir/agents.json"
	jq --arg names "$names" 'map(if .id == "squad-test" then
		.name = (if $names == "long" then "MARKETFRONT2-MAINTAINER01" else "DEMO-TEST" end)
		else . end)' "$test_dir/squads.json" >"$test_dir/squads.new"
	mv "$test_dir/squads.new" "$test_dir/squads.json"
	if [[ $url == long ]]; then
		pr_url="https://github.com/$long_repo/pull/12345"
		set_metadata repository "$long_repo"
		set_metadata pr_url "$pr_url"
		printf '紐付け: 紐付いている pr: %s\n' "$pr_url" >"$test_dir/link-out"
	fi
	set_metadata ci_wait_head "$sha"
	add pr-made orchestrator "PR を作りました $pr_url" ""
	[[ $form != range ]] || add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: a.js:total 1 回目\n前の回: older-1'
	review_round round-1 "$sha" "${reviewers[@]}"
	for reviewer in "${reviewers[@]}"; do
		if [[ $form == range && $reviewer == "${reviewers[0]}" ]]; then
			result round-1 "$reviewer" ❌ "$sha" なし 結果 "$(finding 'a.js:total 新しい')"
		else
			result round-1 "$reviewer" ❌ "$sha" なし
		fi
	done
	keys=''
	for reviewer in "${reviewers[@]}"; do keys+="${keys:+、}$reviewer"; done
	echo "CASE review-next-decide: 修正依頼 $roles / 名前 $names / PR URL $url / $form"
	run round-1
	case $form in
	full)
		fixer_mention=$(printf '[@demo-claude-fixer-test](mention://agent/%s)' "$reply_uuid")
		expect_posted 修正 "$(fix_body "$fixer_mention" 1 "$keys")"
		;;
	short)
		expect_status 0
		expected=$(printf '[@修正担当](mention://agent/%s) ❌ を直してください。前の回の返事とタスクの PR を確認してください。\n前の回: round-1\n修正の依頼: 1 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s' "$reply_uuid" "$keys")
		expect_posted 修正 "$expected"
		;;
	range)
		expect_status 0
		expected=$(printf '[@修正担当](mention://agent/%s) ❌ を直してください。前の回の返事とタスクの PR を確認してください。\n前の回: round-1\n修正の依頼: 2 回目\n振り分け: Claude で足りる。工程: fix\n同じ箇所: a.js:total 2 回目\n頼む範囲: 種類単位（a.js:total）\n%s\n直す指摘: %s' "$reply_uuid" "$range_ask" "$keys")
		expect_posted 修正 "$expected"
		;;
	stop)
		expect_leader '修正の依頼が 300 字に収まらない（直す指摘 6 件）'
		expect_call_lacks pr-watch-calls ci-wait-clear
		continue
		;;
	esac
	posted_body | "$test_dir/monitor/squad-card" count -
	expect_call_has pr-watch-calls 'ci-wait-clear test-issue'
done <<'CASES'
one short short full
5 long long short
current long long short
4 short short short
4 long short short
4 short long short
5 short short short
5 long long range
mixed long long short
6 long long stop
CASES
echo 'PASS review-next-decide: 名前と URL が長くても、5 件の ID までを残して投稿し、字数を超えたら CI の待ちを保って止まる'

pr_url=$short_pr_url
jq 'map(if .id == "squad-test" then .name = "DEMO-TEST" else . end)' "$test_dir/squads.json" >"$test_dir/squads.new"
mv "$test_dir/squads.new" "$test_dir/squads.json"

state() { (cd "$test_dir" && bash monitor/squad-task-state "$@"); }
fixture_fix_id() { printf '%s-%s-%s-%s-%012d' 11111111 0000 4000 8000 "$1"; }
request_round() {
	local parent=$1
	echo orchestrator >"$test_dir/report-author"
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next request test-issue "$parent" "$sha") \
		>"$test_dir/out" 2>"$test_dir/err" || status=$?
}
posted_id() {
	jq -r --arg author "$1" '[.[] | select(.author_id == $author and (.id | startswith("aaaaaaaa-")))] | last | .id' \
		"$test_dir/comments.json"
}
expect_return_rows() {
	local ids=$1 earlier=${2:-0}
	state returns test-issue --output json |
		jq -e --arg ids "$ids" --argjson earlier "$earlier" '
			($ids | split(" ")) as $want
			| .count == ($want | length) and [.returns[].comment] == $want
			and all(.returns[]; .to == "実装" and .from == ["レビュー", "E2E"]
				and .reason == "code-reviewer、qa の ❌（修正の依頼 \(.turn + $earlier) 回目）")
		' >/dev/null || fail "戻りの表が違う: $(state returns test-issue)"
}
start_state_round() {
	local earlier=${1:-0}
	reset
	touch "$test_dir/real-state"
	cp "$root/common/monitor/squad-task-state" "$test_dir/monitor/squad-task-state"
	printf '%s\n' demo/project >"$test_dir/allowed-repos"
	export SQUAD_KIT_ALLOWED_REPOS=$test_dir/allowed-repos
	jq '.description = "" | .description_revision = 1' "$test_dir/issue.json" >"$test_dir/issue.new"
	mv "$test_dir/issue.new" "$test_dir/issue.json"
	set_roster orchestrator claude-code-reviewer qa claude-fixer claude-implementer
	printf '%s\n' 'ロール: code-reviewer claude-code-reviewer' 'ロール: qa qa' >"$test_dir/review-pick-out"
	set_changed_files web/App.tsx
	state stage test-issue 実装 ▶ >/dev/null
	add phase-entry orchestrator "PR を作りました $pr_url" ""
	if ((earlier > 0)); then
		review_round old-review "$sha" claude-code-reviewer qa
		reject_review old-review
		add "$(fixture_fix_id 1)" qa \
			$'前の回: old-review\n修正の依頼: 1 回目\n直す指摘: claude-code-reviewer、qa' old-review
	fi
	request_round phase-entry
	expect_status 0
	first_review=$(posted_id orchestrator)
}
reject_review() {
	local review=$1
	result "$review" claude-code-reviewer ❌ "$sha" なし
	result "$review" qa ❌ "$sha" なし
	add "decide-$review" qa $'/note\n返事の待ち: 次の依頼を決めます' "$review"
	echo qa >"$test_dir/report-author"
}

start_state_round
reject_review "$first_review"
run "$first_review"
expect_status 0
first_fix=$(posted_id qa)
expect_return_rows "$first_fix"
request_round "$first_fix"
expect_status 0
second_review=$(posted_id orchestrator)
reject_review "$second_review"
run "$second_review"
expect_status 0
second_fix=$(posted_id qa)
expect_return_rows "$first_fix $second_fix"
run "$second_review"
expect_status 0
expect_return_rows "$first_fix $second_fix"
[[ $(jq -s length "$test_dir/posted.jsonl") == 4 ]] || fail '同じ回の依頼を重ねた'
echo 'PASS review-next-decide: 自動の修正で 2 往復すると、レビューと E2E の並行でも戻りは各 1 行になる'

for resume in request decide; do
	earlier=0
	if [[ $resume == request ]]; then earlier=1; fi
	start_state_round "$earlier"
	reject_review "$first_review"
	touch "$test_dir/description-fail"
	run "$first_review"
	expect_status 0
	first_fix=$(posted_id qa)
	[[ $(<"$test_dir/out") == *'今の状態のセクションを書けない:'* ]] || fail '本文の書き込み失敗が出ない'
	[[ $(state returns test-issue --output json | jq .count) == 0 ]] || fail '書けない回で戻りを記録した'
	foreign_fix=$(fixture_fix_id 3)
	add "$foreign_fix" claude-code-reviewer \
		"前の回: $first_review"$'\n修正の依頼: 3 回目\n直す指摘: qa' "$first_review"
	request_round "$first_fix"
	expect_status 1
	grep -qF "数えない行: $foreign_fix " "$test_dir/err" || fail '決定を担ったロール以外の依頼を知らせない'
	[[ $(jq -s length "$test_dir/posted.jsonl") == 2 ]] || fail '補いに失敗してから次のレビューを頼んだ'
	rm "$test_dir/description-fail"
	expected_posts=2
	if [[ $resume == request ]]; then
		request_round "$first_fix"
		expected_posts=3
	else
		run "$first_review"
	fi
	expect_status 0
	expect_return_rows "$first_fix" "$earlier"
	run "$first_review"
	expect_status 0
	expect_return_rows "$first_fix" "$earlier"
	[[ $(jq -s length "$test_dir/posted.jsonl") == "$expected_posts" ]] || fail '戻りの補いで依頼を重ねた'
done
echo 'PASS review-next-decide: 本文を書けなかった回は次の request と decide で 1 行だけ補う'
