#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-wait-scope-test.sh で実行する。
# squad-review-wait scope が、依頼の「読む範囲:」の行に従ってよいかを、待つ仕組みと同じ判定で返すことを確認する。
# コメントと名簿は CLI のスタブから読み、何も書かないことも確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

review=$SQUAD_READ_RANGE_REVIEW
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
