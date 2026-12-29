#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

review=$SQUAD_READ_RANGE_REVIEW
rereview=$SQUAD_READ_RANGE_REREVIEW
final=$SQUAD_READ_RANGE_FINAL
design=$SQUAD_READ_RANGE_DESIGN
both=$SQUAD_READ_RANGE_DIAGNOSE_DESIGN
diagnose=$SQUAD_READ_RANGE_DIAGNOSE
wait_line="返事を待つロール: [@review](mention://agent/$a) [@qa](mention://agent/$b)"

put_round() {
	round_comments
	jq --arg content "$1" 'map(if .id == "round" then .content = $content else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}

run_scope() {
	local expect=$1 want=$2 role=$3 request=$4 code=0 output
	output=$(MULTICA_AGENT_ID=$role bash "$script" scope test-issue "$request" 2>"$test_dir/error") || code=$?
	if [[ $code != "$expect" || $output != "$want" ]]; then
		printf '終了 %s・出力「%s」を期待したが、終了 %s・出力「%s」（標準エラー: %s）\n' "$expect" "$want" "$code" "$output" "$(<"$test_dir/error")" >&2
		exit 1
	fi
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && -z $(<"$test_dir/sleeps.log") ]] \
		|| { echo 'scope が何かを書いた' >&2; exit 1; }
	[[ -z $(jq -c 'select(.[0:3] != ["issue","comment","list"] and .[0:2] != ["squad","list"] and .[0] != "version")' "$test_dir/calls.jsonl") ]] \
		|| { echo 'scope がコメントとロールの一覧を読む以外の CLI を呼んだ' >&2; exit 1; }
}
follow='読む範囲: 従う'
old_role=$(jq -rn '"\u5f79"')
old_review=${review//ロール/$old_role}
old_final=${final/'と、照合した残した ❌ の結果と指示'/}
old_final=${old_final//ロール/$old_role}
refuse() { printf '読む範囲: 従わない（%s）' "$1"; }

reset_calls
kinds=('観点: qa（テスト）' '見直しの種類: 最終レビュー' '見直しの種類: 設計の見直し' '見直しの種類: 設計と PR の見直し' '見直しの種類: 診断')
sentences=("$review" "$final" "$design" "$both" "$diagnose")
for n in "${!kinds[@]}"; do
	put_round "$wait_line"$'\n'"${kinds[$n]}"$'\n'"${sentences[$n]}"
	run_scope 0 "$follow" "$a" round
	run_scope 0 "$follow" "$b" round
done
echo 'PASS scope: リーダーの依頼の行は、回の種類ごとの定数と同じなら、待つロールが従う'

put_round "$wait_line"$'\n観点: qa（テスト）\n'"$old_review"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"
run_scope 0 "$follow" "$a" round
echo 'PASS scope: 前の読む範囲の文の依頼は従わず、新しい文の依頼は従う'

put_round "$wait_line"$'\n観点: code-reviewer（テスト）\n確認するコミット: abcdef0123456789abcdef0123456789abcdef01'
final_body="返事を待つロール: [@principal](mention://agent/$b)"$'\n見直しの種類: 最終レビュー\n前の回: round\n確認するコミット: abcdef0123456789abcdef0123456789abcdef01\n'"$final"
with_raw finding "$a" agent 10 $'/note\n❌ reviewer: 指摘あり\n設計への指摘: なし\n返事の回: round\n確認したコミット: abcdef0123456789abcdef0123456789abcdef01' <"$test_dir/comments.json" \
	| with_raw human-1 human-1 member 20 'この指摘を残す' \
	| with_raw leader-record orchestrator agent 30 '残す指摘: finding 指示: human-1' \
	| with_raw allowed orchestrator agent 40 "$final_body"$'\n残した ❌: finding 指示: human-1' \
	| with_raw unverified orchestrator agent 50 "$final_body"$'\n残した ❌: finding 指示: outside-task' \
	| with_raw unrecorded orchestrator agent 58 "$final_body"$'\n残した ❌: finding 指示: human-2' \
	| with_raw human-2 human-1 member 55 '別のコメント' \
	| with_raw decision "$a" agent 60 '返事の待ち: 次の依頼を決めます' \
	| with_raw delegated "$a" agent 70 "$final_body"$'\n残した ❌: finding 指示: human-1' \
	| with_raw other-author "$b" agent 80 "$final_body"$'\n残した ❌: finding 指示: human-1' \
	| with_raw legacy orchestrator agent 90 "${final_body/"$final"/$old_final}"$'\n残した ❌: finding 指示: human-1' \
	| with_raw other-commit orchestrator agent 100 "${final_body/'確認するコミット: abcdef0123456789abcdef0123456789abcdef01'/'確認するコミット: 1234567890abcdef1234567890abcdef12345678'}"$'\n残した ❌: finding 指示: human-1' \
	| with_raw short-commit orchestrator agent 110 "${final_body/'確認するコミット: abcdef0123456789abcdef0123456789abcdef01'/'確認するコミット: abcdef0'}"$'\n残した ❌: finding 指示: human-1' >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow"$'\n照合した ❌: finding 指示: human-1' "$b" allowed
run_scope 0 "$follow" "$b" unverified
run_scope 0 "$follow" "$b" unrecorded
run_scope 0 "$follow"$'\n照合した ❌: finding 指示: human-1' "$b" delegated
run_scope 1 "$(refuse '認める回でない')" "$b" other-author
run_scope 1 "$(refuse '行の文が違う')" "$b" legacy
run_scope 0 "$follow" "$b" other-commit
run_scope 0 "$follow" "$b" short-commit
echo 'PASS scope: 同じタスクの人間の指示と依頼前のリーダーの記録がそろう指摘だけを、照合した ❌ に出す。別のコミットの回の指摘は出さない'

sha1=aaaaaaa1111
sha2=bbbbbbb2222
sha3=ccccccc3333
review_result=$'/note\n✅ reviewer: 指摘なし\n設計への指摘: なし\n返事の回: '
put_rereviews() {
	local range1=$1 range2=$2 sentence1=${3-$rereview} base
	put_round "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha1"
	base=$wait_line$'\n観点: qa（テスト）\nレビューの回: 再確認\n確認するコミット: '
	with_raw res0a "$a" agent 10 "${review_result}round"$'\n確認したコミット: '"$sha1" <"$test_dir/comments.json" \
		| { if [[ ${no_result_b-} == 1 ]]; then cat; else with_raw res0b "$b" agent 11 "${review_result}round"$'\n確認したコミット: '"$sha1"; fi; } \
		| with_raw fix1 orchestrator agent 30 $'修正の依頼: 1 回目\n前の回: round' \
		| with_raw res1a "$a" agent 70 "${review_result}rr1"$'\n確認したコミット: '"$sha2" \
		| with_raw res1b "$b" agent 71 "${review_result}rr1"$'\n確認したコミット: '"$sha2" \
		| with_raw rr1 orchestrator agent 60 "$base$sha2"$'\n'"$range1"$'\n'"$sentence1" \
		| with_raw fix2 orchestrator agent 90 $'修正の依頼: 2 回目\n前の回: rr1' \
		| with_raw rr2 orchestrator agent 120 "$base$sha3"$'\n'"$range2"$'\n'"$rereview" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}

put_round "$wait_line"$'\n観点: qa（テスト）\nレビューの回: 再確認\n'"$rereview"
run_scope 0 "$follow" "$a" round
for kind in '見直しの種類: 最終レビュー' '見直しの種類: 設計の見直し' '見直しの種類: 要件の見直し' '見直しの種類: 診断'; do
	put_round "$wait_line"$'\n'"$kind"$'\n'"$rereview"
	run_scope 1 "$(refuse '行の文が違う')" "$a" round
done
put_round "$wait_line"$'\n観点: qa（テスト）\n'"${review/設計の確認が通った最新の設計のロールのコメント/承認された最新のコメント}"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
echo 'PASS scope: レビューの回は再確認の定数を認め、ほかの回の種類は認めない。古いレビューの文は従わない'

put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
for request in rr1 rr2; do
	run_scope 0 "$follow" "$a" "$request"
	run_scope 0 "$follow" "$b" "$request"
done
upper=$(printf '%s..%s' "$sha1" "$sha2" | tr a-f A-F)
put_rereviews "見る範囲: $upper" "見る範囲: $sha2..$sha3"
run_scope 0 "$follow" "$a" rr1
mismatch='見る範囲のコミットが回と合わない'
put_rereviews "見る範囲: $sha2..$sha2" "見る範囲: $sha1..$sha3"
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
run_scope 1 "$(refuse "$mismatch")" "$a" rr2
put_rereviews "見る範囲: $sha1..$sha3" "見る範囲: $sha2..$sha2"
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
run_scope 1 "$(refuse "$mismatch")" "$a" rr2
for line in "見る範囲: $sha1" "見る範囲: $sha1...$sha2" "見る範囲: PR の差分全体" "見る範囲: abc..def"; do
	put_rereviews "$line" "見る範囲: $sha2..$sha3"
	run_scope 1 "$(refuse "$mismatch")" "$a" rr1
done
put_rereviews "見る範囲: $sha1..$sha2"$'\n'"見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
run_scope 1 "$(refuse '見る範囲の行が 2 つ以上ある')" "$a" rr1
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
jq 'map(if .id == "fix1" then .content = "修正の依頼: 1 回目\n前の回: なし" else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow" "$a" rr1
jq 'map(select(.id != "fix1"))' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
put_round "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha1"$'\n見る範囲: '"$sha1..$sha2"$'\n'"$rereview"
run_scope 1 "$(refuse "$mismatch")" "$a" round
put_rereviews '' "見る範囲: $sha2..$sha3" "$review"
jq 'map(if .id == "rr1" then .content |= gsub("\n\n"; "\n") else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow" "$a" rr1
jq '. + [.[0] + {id: "squad-other", name: "demo-other", leader_id: "other-leader"}]' "$test_dir/squads.base.json" >"$test_dir/squads.json"
interleave_other_leader() {
	with_raw other-round other-leader agent "$1" "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha3" <"$test_dir/comments.json" \
		| with_raw other-result "$a" agent "$(($1 + 1))" "${review_result}other-round"$'\n確認したコミット: '"$sha3" \
		| with_raw other-fix other-leader agent "$(($1 + 2))" '修正の依頼: 1 回目' \
		| jq 'map(if .id == "fix1" or .id == "fix2" then .content |= split("\n")[0] else . end)' >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}
for at in 40 100; do
	request=rr1
	[[ $at == 40 ]] || request=rr2
	put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
	interleave_other_leader "$at"
	run_scope 0 "$follow" "$a" "$request"
done
put_rereviews "見る範囲: $sha3..$sha2" "見る範囲: $sha2..$sha3"
interleave_other_leader 40
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
cp "$test_dir/squads.base.json" "$test_dir/squads.json"
echo 'PASS scope: ほかのリーダーの修正の依頼が間にあっても、依頼と同じリーダーの修正の依頼を起点にする'
no_result_b=1
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
run_scope 0 "$follow" "$a" rr1
run_scope 1 "$(refuse '見る範囲の前の回に、そのロールの結果がない')" "$b" rr1
run_scope 0 "$follow" "$b" rr2
no_result_b=
for correction in "$sha2" "$sha1"$'\n未実行: 検証スキルが未記入'; do
	put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
	with_raw correction "$a" agent 65 "${review_result}round"$'\n確認したコミット: '"$correction" \
		<"$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
	run_scope 1 "$(refuse '見る範囲の前の回に、そのロールの結果がない')" "$a" rr1
	run_scope 0 "$follow" "$b" rr1
done
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
with_raw correction "$a" agent 65 "${review_result}round"$'\n確認したコミット: '"$sha1"$'\n> 確認した箇所の補足' \
	<"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow" "$a" rr1
echo 'PASS scope: 前の回の結果がないロールは、絞った範囲に従わない'
echo 'PASS scope: 再確認の見る範囲は、前の回と今の回のコミットに合うときだけ従い、合わない・形が違う・2 つある・前の回がないときは従わない'

edit_content() {
	jq --arg id "$1" --arg content "$2" 'map(if .id == $id then .content = $content else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}
add_raw() {
	with_raw "$@" <"$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}
expect_from_rr1() {
	run_scope 0 "$follow" "$a" rr2
	run_scope 0 "$follow" "$b" rr2
}
expect_off_rr1() {
	run_scope 1 "$(refuse "$mismatch")" "$a" rr2
}
put_rr2_from() {
	put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $1..$sha3"
}

put_rr2_from "$sha2"
edit_content fix1 '修正の依頼: 1 回目'
edit_content fix2 '修正の依頼: 2 回目'
run_scope 0 "$follow" "$a" rr1
run_scope 0 "$follow" "$b" rr1
expect_from_rr1
put_rr2_from "$sha1"
edit_content fix2 '修正の依頼: 2 回目'
expect_off_rr1
echo 'PASS scope: 前の回: のない修正の依頼のあとは、最新のレビューの回を起点にした見る範囲だけに従う'

for pointed in $'見直しの種類: 最終レビュー\n'"$wait_line" 'マージの前の CI の待ち: 開始' $'見直しの種類: 診断\n'"$wait_line"; do
	for start in "$sha2" "$sha1"; do
		put_rr2_from "$start"
		add_raw pointed orchestrator agent 80 "$pointed"$'\n確認するコミット: '"$sha3"
		edit_content fix2 $'修正の依頼: 2 回目\n前の回: pointed'
		if [[ $start == "$sha2" ]]; then expect_from_rr1; else expect_off_rr1; fi
	done
done
echo 'PASS scope: 前の回: が最終レビュー・CI・診断の回を指すときも、最新のレビューの回を起点にした見る範囲だけに従う'

put_rr2_from "$sha1"
edit_content fix2 $'修正の依頼: 2 回目\n前の回: round'
expect_from_rr1
put_rr2_from "$sha2"
edit_content fix2 $'修正の依頼: 2 回目\n前の回: round'
expect_off_rr1
echo 'PASS scope: 前の回: がレビューの回を指すときは、指した回を起点にした見る範囲だけに従う'

sha_other=ddddddd4444
for start in "$sha2" "$sha_other"; do
	put_rr2_from "$start"
	jq '. + [.[0] + {id: "squad-other", name: "other-squad", leader_id: "other-leader"}]' "$test_dir/squads.base.json" >"$test_dir/squads.json"
	add_raw other-rr other-leader agent 75 "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha_other"$'\n'"$review"
	add_raw other-res-a "$a" agent 76 "${review_result}other-rr"$'\n確認したコミット: '"$sha_other"
	add_raw other-res-b "$b" agent 77 "${review_result}other-rr"$'\n確認したコミット: '"$sha_other"
	edit_content fix2 '修正の依頼: 2 回目'
	run_scope 0 "$follow" "$a" other-rr
	if [[ $start == "$sha2" ]]; then expect_from_rr1; else expect_off_rr1; fi
done
reset_calls
echo 'PASS scope: ほかのスクワッドのリーダーの回が間にあっても、同じリーダーの回を起点にする'

for kind in '設計の見直し' '設計と PR の見直し'; do
	for sentence in "$design" "$both"; do
		put_round "$wait_line"$'\n'"見直しの種類: $kind"$'\n'"$sentence"
		run_scope 0 "$follow" "$a" round
	done
	put_round "$wait_line"$'\n'"見直しの種類: $kind"$'\n'"$diagnose"
	run_scope 1 "$(refuse '行の文が違う')" "$a" round
done
echo 'PASS scope: 設計の見直しの回は設計の見直しの定数と設計と PR の見直しの定数を認め、診断の定数は認めない'

reset_calls
retry=$'コミットが合わず頼み直すロール: [@review]\n前の回: round\n'"$wait_line"$'\n'"$review"
build_comments decide:a:decide-a:30 | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 0 "$follow" "$b" retry-a
run_scope 0 "$follow" "$a" retry-a
build_comments decide:a:decide-a:30 | with_raw retry-b "$b" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$a" retry-b
build_comments | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
build_comments decide:a:decide-a:90 | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
build_comments decide:a:decide-a:30 \
	| with_raw retry-a "$a" agent 60 "${retry/前の回: round/前の回: なし}" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
echo 'PASS scope: 決める実行のロールが書いた依頼は、決める記録を書いたロールのものだけ従い、ほかのロール・記録なし・順序違いは認める回でない'

next="$root/common/monitor/squad-review-next"
jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
plain_role="返事を待つロール: [@review](mention://agent/$a)"
hand_kinds=(
	'確認するコミット: archive.zip sha256'
	'観点: code-reviewer（テスト）'
	'コミットが合わず頼み直すロール: [@review](mention://agent/agent-a)'
	$'見直しの種類: 最終レビュー\n前の回: previous-round'
	'見直しの種類: 設計の見直し'
	'見直しの種類: 設計と PR の見直し'
)
for kind_line in "${hand_kinds[@]}"; do
	base=$'確認するコミット: abc\n'"$plain_role"$'\n'"$kind_line"
	reset_calls
	printf '%s' "$base" >"$test_dir/hand.md"
	guide=$(MULTICA_AGENT_ID=orchestrator bash "$next" check "$test_dir/hand.md" || true)
	line=${guide#*置く行: }
	[[ $line == '読む範囲: '* ]] || { printf '（%s）check が行を案内しない: %s\n' "$kind_line" "$guide" >&2; exit 1; }
	printf '%s\n%s' "$base" "$line" >"$test_dir/hand.md"
	reset_calls
	MULTICA_AGENT_ID=orchestrator bash "$next" check "$test_dir/hand.md" >/dev/null || { printf '（%s）案内した行を置いても check が通らない\n' "$kind_line" >&2; exit 1; }
	put_round "$(<"$test_dir/hand.md")"
	reset_calls
	run_scope 0 "$follow" "$a" round
done
echo 'PASS scope: check が案内した行を置いた手書きの依頼は、種類ごとに check を通り、scope も従う（ZIP の初回の依頼を含む）'

reset_calls
put_round "$wait_line"$'\n'"観点: qa（テスト）"$'\n'"$review"
run_scope 1 "$(refuse '依頼がない')" "$a" missing
build_comments | with_json control-char orchestrator agent 60 "$(jq -n --arg body "$wait_line"$'\n観点: qa（テスト）\n'"$review" '$body + "\u0001"')" >"$test_dir/comments.json"
run_scope 1 "$(refuse '数えない行 3 行目: 制御文字')" "$a" control-char
echo 'PASS scope: 依頼のコメントがないと依頼がなく、読む範囲の行が制御文字などで数えない行なら、その行と理由で従わない'

build_comments | with_raw by-role "$a" agent 60 "$wait_line"$'\n観点: qa（テスト）\n'"$review" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" by-role
build_comments | with_raw by-human human-1 member 60 "$wait_line"$'\n観点: qa（テスト）\n'"$review" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" by-human
put_round $'観点: qa（テスト）\n'"$review"
run_scope 1 "$(refuse '認める回でない')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n返事の回: x'
run_scope 1 "$(refuse '認める回でない')" "$a" round
echo 'PASS scope: リーダーでも決める記録のロールでもない作者・人間・返事を待つロールのない依頼・ロールの結果は、認める回でない'

put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"
run_scope 1 "$(refuse '待つロールにいない')" other-agent round
run_scope 1 "$(refuse '待つロールにいない')" orchestrator round
echo 'PASS scope: 返事を待つロールにいないロールは従わない'

put_round "$wait_line"$'\n観点: qa（テスト）'
run_scope 1 "$(refuse '行がない')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n- '"$review"
run_scope 1 "$(refuse '数えない行 3 行目: 項目')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n> '"$review"
run_scope 1 "$(refuse '数えない行 3 行目: 引用')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n```\n'"$review"$'\n```'
run_scope 1 "$(refuse '数えない行 4 行目: 囲み')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n```\n'"$review"
run_scope 1 "$(refuse '数えない行 4 行目: 閉じない囲み')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n> 読む範囲: 全部読む'
run_scope 0 "$follow" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n 字下げの行'
run_scope 0 "$follow" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n'"$review"
run_scope 1 "$(refuse '行が 2 つ以上ある')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n'"$final"
run_scope 1 "$(refuse '行が 2 つ以上ある')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"${review}。"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n読む範囲: 全部読む'
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$final"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n見直しの種類: 最終レビュー\n'"$review"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n見直しの種類: 診断\n'"$design"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n'"$review"
run_scope 0 "$follow" "$a" round
put_round "$wait_line"$'\n'"$final"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n修正の依頼: 1 回目\n'"$review"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
echo 'PASS scope: 行がない・2 つ以上・文が違う・種類に合わない定数は、理由つきで従わない。囲み・項目・引用の中の行は数えない行として従わない。数える行が 1 つあれば、ほかの数えない行があっても従う'

put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"
run_usage() {
	local code=0 output
	output=$("$@" 2>"$test_dir/error") || code=$?
	[[ $code == 2 && -z $output && -s $test_dir/error ]] || {
		printf '終了 2・標準出力なし・標準エラーあり を期待したが、終了 %s・出力「%s」・標準エラー「%s」\n' "$code" "$output" "$(<"$test_dir/error")" >&2
		exit 1
	}
}
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope test-issue
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope test-issue round extra
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope test-issue --round
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope '' round
run_usage env -u MULTICA_AGENT_ID bash "$script" scope test-issue round
echo 'issue comment list' >"$test_dir/fail"
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope test-issue round
rm -f "$test_dir/fail"
[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl ]]
run_scope 0 "$follow" "$a" round
echo 'PASS scope: 引数の誤り・自分の ID がないとき・コメントを読めないときは終了 2 で、何も書かない'

reset_calls
put_round "$wait_line"$'\n'"${kinds[0]}"$'\n'"${sentences[0]}"
jq -e 'any(.[]; .author_type == "agent" and has("source_task_id"))' "$test_dir/comments.json" >/dev/null
jq 'map(del(.source_task_id))' "$test_dir/comments.json" >"$test_dir/comments.next.json" && mv "$test_dir/comments.next.json" "$test_dir/comments.json"
jq -e 'any(.[]; .author_type == "agent") and all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null
run_scope 0 "$follow" "$a" round
run_scope 0 "$follow" "$b" round
run_scope 1 "$(refuse '依頼がない')" "$a" missing
echo 'PASS scope: source_task_id のないエージェントのコメントでも、欄のあるときと同じ判定を返す'
