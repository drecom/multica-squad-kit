#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-wait-scope-test.sh で実行する。
# squad-review-wait scope が、依頼の「読む範囲:」の行に従ってよいかを、待つ仕組みと同じ判定で返すことを確認する。
# コメントと名簿は CLI のスタブから読み、何も書かないことも確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

review=$SQUAD_READ_RANGE_REVIEW
rereview=$SQUAD_READ_RANGE_REREVIEW
final=$SQUAD_READ_RANGE_FINAL
design=$SQUAD_READ_RANGE_DESIGN
both=$SQUAD_READ_RANGE_DIAGNOSE_DESIGN
requirements=$SQUAD_READ_RANGE_REQUIREMENTS
diagnose=$SQUAD_READ_RANGE_DIAGNOSE
wait_line="返事を待つ役: [@review](mention://agent/$a) [@qa](mention://agent/$b)"

# 回（round）の本文を差し替えた一覧を comments.json に置く。引数は本文。リーダー（orchestrator）が書いた依頼になる。
put_round() {
	round_comments
	jq --arg content "$1" 'map(if .id == "round" then .content = $content else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
}

# scope を流し、終了コードと標準出力を確認し、何も書いていないことを確認する。引数は「期待する終了コード 期待する標準出力 役の ID 依頼の ID」。
run_scope() {
	local expect=$1 want=$2 role=$3 request=$4 code=0 output
	output=$(MULTICA_AGENT_ID=$role bash "$script" scope test-issue "$request" 2>"$test_dir/error") || code=$?
	if [[ $code != "$expect" || $output != "$want" ]]; then
		printf '終了 %s・出力「%s」を期待したが、終了 %s・出力「%s」（標準エラー: %s）\n' "$expect" "$want" "$code" "$output" "$(<"$test_dir/error")" >&2
		exit 1
	fi
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && -z $(<"$test_dir/sleeps.log") ]] \
		|| { echo 'scope が何かを書いた' >&2; exit 1; }
	# 呼んでよいのは、コメントと名簿を読む CLI だけ。
	[[ -z $(jq -c 'select(.[0:3] != ["issue","comment","list"] and .[0:2] != ["squad","list"] and .[0] != "version")' "$test_dir/calls.jsonl") ]] \
		|| { echo 'scope がコメントと名簿を読む以外の CLI を呼んだ' >&2; exit 1; }
}
follow='読む範囲: 従う'
refuse() { printf '読む範囲: 従わない（%s）' "$1"; }

# リーダーの依頼: 待つ役に入っている役が従う。
reset_calls
kinds=('観点: qa（テスト）' '見直しの種類: 最終レビュー' '見直しの種類: 設計の見直し' '見直しの種類: 設計と PR の見直し' '見直しの種類: 要件の見直し' '見直しの種類: 診断')
sentences=("$review" "$final" "$design" "$both" "$requirements" "$diagnose")
for n in "${!kinds[@]}"; do
	put_round "$wait_line"$'\n'"${kinds[$n]}"$'\n'"${sentences[$n]}"
	run_scope 0 "$follow" "$a" round
	run_scope 0 "$follow" "$b" round
done
echo 'PASS scope: リーダーの依頼の行は、回の種類ごとの定数と同じなら、待つ役が従う'

# 再確認の依頼を、初回の回（round）→ 修正の依頼（fix1）→ 再確認（rr1）→ 修正の依頼（fix2）→ 再確認（rr2）の順に置く。
# 引数は「再確認の rr1 の見る範囲の行」と「rr2 の見る範囲の行」。行は、依頼の本文にそのまま置く。
sha1=aaaaaaa1111
sha2=bbbbbbb2222
sha3=ccccccc3333
review_result=$'/note\n✅ reviewer: 指摘なし\n設計への指摘: なし\n返事の回: '
put_rereviews() {
	local range1=$1 range2=$2 sentence1=${3-$rereview} base
	put_round "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha1"
	base=$wait_line$'\n観点: qa（テスト）\nレビューの回: 再確認\n確認するコミット: '
	# 前の回の結果は、待つ役ごとに回と確認するコミットを付けて置く。結果のない役は、絞った範囲に従わない。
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

# 再確認の依頼の定数は、レビューの回だけが認める。ほかの回の種類は、行の文が違うとして従わない。
put_round "$wait_line"$'\n観点: qa（テスト）\nレビューの回: 再確認\n'"$rereview"
run_scope 0 "$follow" "$a" round
for kind in '見直しの種類: 最終レビュー' '見直しの種類: 設計の見直し' '見直しの種類: 要件の見直し' '見直しの種類: 診断'; do
	put_round "$wait_line"$'\n'"$kind"$'\n'"$rereview"
	run_scope 1 "$(refuse '行の文が違う')" "$a" round
done
# 古い REVIEW の文（承認された最新のコメント）は、定数の一覧になく、従わない。
put_round "$wait_line"$'\n観点: qa（テスト）\n'"${review/設計の確認が通った最新の設計の役のコメント/承認された最新のコメント}"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
echo 'PASS scope: レビューの回は再確認の定数を認め、ほかの回の種類は認めない。古いレビューの文は従わない'

# 再確認の見る範囲の 2 つのコミットが、その回の前の回と今の回のコミットと合うときだけ従う。前の回は、依頼より前の最新の修正の依頼の前の回: が指す回。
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
# 前の回が読めないか、修正の依頼がない回は、範囲を絞れない。範囲の行がない再確認の依頼（頼み直し）は、PR の全体を読む定数で従う。
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
jq 'map(if .id == "fix1" then .content = "修正の依頼: 1 回目\n前の回: なし" else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
jq 'map(select(.id != "fix1"))' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 1 "$(refuse "$mismatch")" "$a" rr1
put_round "$wait_line"$'\n観点: qa（テスト）\n確認するコミット: '"$sha1"$'\n見る範囲: '"$sha1..$sha2"$'\n'"$rereview"
run_scope 1 "$(refuse "$mismatch")" "$a" round
put_rereviews '' "見る範囲: $sha2..$sha3" "$review"
jq 'map(if .id == "rr1" then .content |= gsub("\n\n"; "\n") else . end)' "$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow" "$a" rr1
# 前の回に結果のない役（新しく呼ぶ役）は、絞った範囲に従わない。結果のある役は従う。
no_result_b=1
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
run_scope 0 "$follow" "$a" rr1
run_scope 1 "$(refuse '見る範囲の前の回に、その役の結果がない')" "$b" rr1
run_scope 0 "$follow" "$b" rr2
no_result_b=
for correction in "$sha2" "$sha1"$'\n未実行: 検証スキルが未記入'; do
	put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
	with_raw correction "$a" agent 65 "${review_result}round"$'\n確認したコミット: '"$correction" \
		<"$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
	run_scope 1 "$(refuse '見る範囲の前の回に、その役の結果がない')" "$a" rr1
	run_scope 0 "$follow" "$b" rr1
done
put_rereviews "見る範囲: $sha1..$sha2" "見る範囲: $sha2..$sha3"
with_raw correction "$a" agent 65 "${review_result}round"$'\n確認したコミット: '"$sha1"$'\n> 確認した箇所の補足' \
	<"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow" "$a" rr1
echo 'PASS scope: 前の回の結果がない役は、絞った範囲に従わない'
echo 'PASS scope: 再確認の見る範囲は、前の回と今の回のコミットに合うときだけ従い、合わない・形が違う・2 つある・前の回がないときは従わない'

# 設計の見直しの回は、設計の見直しの定数と、診断と重ねる設計と PR の見直しの定数のどちらも認める。
for kind in '設計の見直し' '設計と PR の見直し'; do
	for sentence in "$design" "$both"; do
		put_round "$wait_line"$'\n'"見直しの種類: $kind"$'\n'"$sentence"
		run_scope 0 "$follow" "$a" round
	done
	put_round "$wait_line"$'\n'"見直しの種類: $kind"$'\n'"$diagnose"
	run_scope 1 "$(refuse '行の文が違う')" "$a" round
done
echo 'PASS scope: 設計の見直しの回は設計の見直しの定数と設計と PR の見直しの定数を認め、診断の定数は認めない'

# 決める実行の役が書いた依頼: 決める記録を書いた役の依頼だけを認める。
reset_calls
retry=$'コミットが合わず頼み直す役: [@review]\n前の回: round\n'"$wait_line"$'\n'"$review"
build_comments decide:a:decide-a:30 | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 0 "$follow" "$b" retry-a
run_scope 0 "$follow" "$a" retry-a
build_comments decide:a:decide-a:30 | with_raw retry-b "$b" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$a" retry-b
# 決める記録がない役の依頼、決める記録より前に書いた依頼、前の回: がない依頼も認めない。
build_comments | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
build_comments decide:a:decide-a:90 | with_raw retry-a "$a" agent 60 "$retry" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
build_comments decide:a:decide-a:30 \
	| with_raw retry-a "$a" agent 60 "${retry/前の回: round/前の回: なし}" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" retry-a
echo 'PASS scope: 決める実行の役が書いた依頼は、決める記録を書いた役のものだけ従い、ほかの役・記録なし・順序違いは認める回でない'

# 手で書く依頼を、手順どおりに check が案内する行で書くと、check を通り、scope も従う（check と scope の分類が同じ）。
# 観点も頼み直しの行もない ZIP の初回の依頼を含め、手で書ける依頼の種類ごとに見る。
next="$root/common/monitor/squad-review-next"
jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
plain_role="返事を待つ役: [@review](mention://agent/$a)"
hand_kinds=(
	'確認するコミット: archive.zip sha256'
	'観点: code-reviewer（テスト）'
	'コミットが合わず頼み直す役: [@review](mention://agent/agent-a)'
	'見直しの種類: 最終レビュー'
	'見直しの種類: 設計の見直し'
	'見直しの種類: 設計と PR の見直し'
	'見直しの種類: 要件の見直し'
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

# 依頼がない・読めない。
reset_calls
put_round "$wait_line"$'\n'"観点: qa（テスト）"$'\n'"$review"
run_scope 1 "$(refuse '依頼がない')" "$a" missing
build_comments | with_json control-char orchestrator agent 60 "$(jq -n --arg body "$wait_line"$'\n観点: qa（テスト）\n'"$review" '$body + "\u0001"')" >"$test_dir/comments.json"
run_scope 1 "$(refuse '数えない行 3 行目: 制御文字')" "$a" control-char
echo 'PASS scope: 依頼のコメントがないと依頼がなく、読む範囲の行が制御文字などで数えない行なら、その行と理由で従わない'

# 認める回でない: 作者がリーダーでもなく、決める記録もない。
build_comments | with_raw by-role "$a" agent 60 "$wait_line"$'\n観点: qa（テスト）\n'"$review" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" by-role
# 人間のコメントは認める回でない。
build_comments | with_raw by-human human-1 member 60 "$wait_line"$'\n観点: qa（テスト）\n'"$review" >"$test_dir/comments.json"
run_scope 1 "$(refuse '認める回でない')" "$b" by-human
# 返事を待つ役: の行がない依頼も認める回でない。
put_round $'観点: qa（テスト）\n'"$review"
run_scope 1 "$(refuse '認める回でない')" "$a" round
# 役の結果（返事の回: の行がある）も認める回でない。
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"$'\n返事の回: x'
run_scope 1 "$(refuse '認める回でない')" "$a" round
echo 'PASS scope: リーダーでも決める記録の役でもない作者・人間・返事を待つ役のない依頼・役の結果は、認める回でない'

# 待つ役にいない: 回は認めるが、自分が返事を待つ役にいない。
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$review"
run_scope 1 "$(refuse '待つ役にいない')" other-agent round
run_scope 1 "$(refuse '待つ役にいない')" orchestrator round
echo 'PASS scope: 返事を待つ役にいない役は従わない'

# 行がない・2 つ以上ある・文が違う。囲みや項目の中の行は数えない。引用は本文が読めない。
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
# 数える行の `読む範囲:` が 1 つあれば、ほかの数えない行（字下げ・引用）があっても従う。数えない行は読む範囲の判定を止めない。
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
# 別の種類の定数は、回の種類に合わなければ文が違う。
put_round "$wait_line"$'\n観点: qa（テスト）\n'"$final"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n見直しの種類: 最終レビュー\n'"$review"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
put_round "$wait_line"$'\n見直しの種類: 診断\n'"$design"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
# 種類を示す行も観点もない回（ZIP の初回の依頼）は、check と同じくレビューとして扱う。ほかの定数は合わない。
put_round "$wait_line"$'\n'"$review"
run_scope 0 "$follow" "$a" round
put_round "$wait_line"$'\n'"$final"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
# 修正の依頼など、読む範囲の行を置かない種類は、レビューとして扱わない。
put_round "$wait_line"$'\n修正の依頼: 1 回目\n'"$review"
run_scope 1 "$(refuse '行の文が違う')" "$a" round
echo 'PASS scope: 行がない・2 つ以上・文が違う・種類に合わない定数は、理由つきで従わない。囲み・項目・引用の中の行は数えない行として従わない。数える行が 1 つあれば、ほかの数えない行があっても従う'

# 使い方の誤りと、コメントを読めないときは 2。標準エラーに理由を出し、標準出力は空。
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

# 書いた実行の欄（source_task_id）のないエージェントのコメントでも、欄のあるときと同じ判定になる。
reset_calls
put_round "$wait_line"$'\n'"${kinds[0]}"$'\n'"${sentences[0]}"
jq -e 'any(.[]; .author_type == "agent" and has("source_task_id"))' "$test_dir/comments.json" >/dev/null
jq 'map(del(.source_task_id))' "$test_dir/comments.json" >"$test_dir/comments.next.json" && mv "$test_dir/comments.next.json" "$test_dir/comments.json"
jq -e 'any(.[]; .author_type == "agent") and all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null
run_scope 0 "$follow" "$a" round
run_scope 0 "$follow" "$b" round
run_scope 1 "$(refuse '依頼がない')" "$a" missing
echo 'PASS scope: source_task_id のないエージェントのコメントでも、欄のあるときと同じ判定を返す'
