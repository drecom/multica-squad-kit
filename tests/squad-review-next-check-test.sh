#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-check-test.sh で実行する。
# squad-review-next check と check --record が、設計（docs/comment-line-reading.md）の「手で書く依頼の確認」の表どおりに、投稿の前の本文を読むかを確認する。
# 回の行に誤りがある本文、読む範囲の行が合わない本文、引数とファイルと名簿の誤り、check を通った本文を回として読む status と report を見る。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

next="$root/common/monitor/squad-review-next"
body_file="$test_dir/body.md"
role_line="返事を待つ役: [@review](mention://agent/$a) [@qa](mention://agent/$b)"

# 呼び出したリーダー（orchestrator）のスクワッドの名簿で QA を見分けるので、名簿の見本を置く。
jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
reset_calls
export MULTICA_AGENT_ID=orchestrator

# check を流し、終了コードを code、標準出力を out、標準エラーを err に置く。何も書かない（コメントも見張りも書かず、multica は名簿を読むだけ）ことも見る。
run_check() { # 引数（check のあとに渡すもの）
	code=0
	reset_calls
	out=$(bash "$next" check "$@" 2>"$test_dir/check-err") || code=$?
	err=$(<"$test_dir/check-err")
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl ]] || { echo 'check は何も書いてはいけない' >&2; exit 1; }
	assert_jq -s 'all(.[]; (.[0] == "squad" or .[0] == "agent") and (.[1] == "list" or .[1] == "member" or .[1] == "get"))' "$test_dir/calls.jsonl" \
		|| { echo "check は名簿を読むだけでなければならない: $(<"$test_dir/calls.jsonl")" >&2; exit 1; }
}
fail() { printf '%s\n' "$*" >&2; exit 1; }

# 本文の JSON 文字列をファイルに置き（NUL や単独の CR を含められる）、check を流して終了コードと標準出力を見る。
expect_check() { # 期待する終了コード 期待する出力 説明 本文の JSON 文字列
	jq -j . <<<"$4" >"$body_file"
	run_check "$body_file"
	[[ $code == "$1" && $out == "$2" && -z $err ]] \
		|| fail "（$3）終了 $1・「$2」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $4"
}

# 回の行に誤りがある本文は終了 1。
expect_check 1 '返事を待つ役: にエージェントのメンションがない' '人間のメンション' '"返事を待つ役: [@someone](mention://member/m1)"'
expect_check 1 '返事の回: の行がある' '結果の印の行' "$(jq -Rs . <<<"$role_line"$'\n返事の回: round')"
expect_check 1 '2 行目: 行頭の空白か書式文字（返事を待つ役:）' '制御の行の字下げ' '"確認するコミット: abc\n  返事を待つ役: [@qa](mention://agent/qa)"'
echo 'PASS review-next check: 待つ役にエージェントのメンションがない本文、返事の回: の行がある本文、回の行を字下げした本文は終了 1'

# 依頼の種類の行がなくても、回の行がそろえば終了 0。
expect_check 0 '本文: 読める' '種類の行がなくても読める' "$(jq -Rs . <<<"$role_line"$'\n観点: qa（テスト）')"
echo 'PASS review-next check: 依頼の種類の行がなくても終了 0'

# 読む範囲の行。QA を待たない依頼は、種類に合う定数の行が 1 つだけあれば終了 0。ないか、文が違うか、2 つあれば終了 1 で、置く行を添える。
# 定数は squad-cli-lib にだけある。設計の見直しと要件の見直しの文は、request・decide・diagnose の test が見ないので、ここで文を固定する。
range_design='読む範囲: タスクの本文と、設計の役が返したコメントと、設計の文書と PR の差分を読む。タスクと PR のコメントは、それらと、この依頼のほかは読まない'
range_requirements='読む範囲: タスクの本文と、この依頼が挙げたものを読む。タスクのコメントは、それらと、この依頼のほかは読まない'
[[ $SQUAD_READ_RANGE_DESIGN == "$range_design" && $SQUAD_READ_RANGE_REQUIREMENTS == "$range_requirements" ]] || fail '設計の見直しか要件の見直しの定数が変わっている'
for value in "$SQUAD_READ_RANGE_REVIEW" "$SQUAD_READ_RANGE_FINAL" "$SQUAD_READ_RANGE_DESIGN" "$SQUAD_READ_RANGE_REQUIREMENTS"; do
	[[ $value == '読む範囲: '* && $value != *$'\n'* && $value != *mention://* && $value != *'返事の回:'* ]] || fail "定数が行の決まりを満たさない: $value"
done
plain_role="返事を待つ役: [@review](mention://agent/$a)"
# 種類の行ごとに、合う定数と、その種類を決める行。
kind_lines=(
	'レビュー（観点の行）|観点: code-reviewer（テスト）|REVIEW'
	'レビューの頼み直し|コミットが合わず頼み直す役: [@review](mention://agent/agent-a)|REVIEW'
	'ZIP のレビュー（種類の行がない）|確認するコミット: archive.zip sha256|REVIEW'
	'最終レビュー|見直しの種類: 最終レビュー|FINAL'
	'設計の見直し|見直しの種類: 設計の見直し|DESIGN'
	'設計と PR の見直し|見直しの種類: 設計と PR の見直し|DESIGN'
	'要件の見直し|見直しの種類: 要件の見直し|REQUIREMENTS'
)
for entry in "${kind_lines[@]}"; do
	IFS='|' read -r label kind_line const <<<"$entry"
	name=SQUAD_READ_RANGE_$const
	line=${!name}
	base=$'確認するコミット: abc\n'"$plain_role"$'\n'"$kind_line"
	expect_check 1 "読む範囲: の行がない。制御の行の最後に置く行: $line" "$label: 行がない" "$(jq -Rs . <<<"$base")"
	expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 文が違う" "$(jq -Rs . <<<"$base"$'\n読む範囲: 全部読む')"
	expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 2 つある" "$(jq -Rs . <<<"$base"$'\n'"$line"$'\n'"$line")"
	expect_check 1 "5 行目: 囲み（読む範囲:）" "$label: 囲みの中の行は数えず、行と理由を出す" "$(jq -Rs . <<<"$base"$'\n```\n'"$line"$'\n```')"
	expect_check 0 '本文: 読める' "$label: 行が 1 つ" "$(jq -Rs . <<<"$base"$'\n'"$line")"
	# 別の種類の定数は合わない。
	for other in REVIEW FINAL DESIGN REQUIREMENTS; do
		[[ $other != "$const" ]] || continue
		other_name=SQUAD_READ_RANGE_$other
		expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 別の種類の文（${other}）" "$(jq -Rs . <<<"$base"$'\n'"${!other_name}")"
	done
	# QA を待つ依頼は、行があると終了 1、なければ終了 0。
	qa_base=$'確認するコミット: abc\n'"$role_line"$'\n'"$kind_line"
	expect_check 0 '本文: 読める' "$label: QA を待つ依頼に行がない" "$(jq -Rs . <<<"$qa_base")"
	expect_check 1 '読む範囲: の行がある。QA を待つ依頼には置かない' "$label: QA を待つ依頼に行がある" "$(jq -Rs . <<<"$qa_base"$'\n'"$line")"
	qa_only=$'確認するコミット: abc\n返事を待つ役: [@qa](mention://agent/'"$b"$')\n'"$kind_line"
	expect_check 0 '本文: 読める' "$label: QA だけを待つ依頼に行がない" "$(jq -Rs . <<<"$qa_only")"
	expect_check 1 '読む範囲: の行がある。QA を待つ依頼には置かない' "$label: QA だけを待つ依頼に行がある" "$(jq -Rs . <<<"$qa_only"$'\n'"$line")"
done
# 重要のタスクの設計の見直しは、3 役（最上位の役・code-reviewer・security-reviewer）か、画面や文言の判断が当たるときの 4 役（ux-reviewer を足す）を 1 つの依頼で待つ。どちらも check を通り、読む範囲の行は 1 つだけを認める。
design_request_base=$'確認するコミット: abc\n見直しの種類: 設計の見直し\n画面や文言の判断: 当たらない。理由: 画面にも利用者向けの文言にも触れない'
design_roles_3="返事を待つ役: [@principal](mention://agent/principal) [@review](mention://agent/$a) [@security](mention://agent/security)"
design_roles_4="$design_roles_3 [@ux](mention://agent/ux)"
for roles in "$design_roles_3" "$design_roles_4"; do
	expect_check 0 '本文: 読める' "設計の見直しを 3 役か 4 役に頼む本文" "$(jq -Rs . <<<"$design_request_base"$'\n'"$roles"$'\n'"$SQUAD_READ_RANGE_DESIGN")"
	expect_check 1 "読む範囲: の行がない。制御の行の最後に置く行: $SQUAD_READ_RANGE_DESIGN" "設計の見直しを 3 役か 4 役に頼む本文に読む範囲の行がない" "$(jq -Rs . <<<"$design_request_base"$'\n'"$roles")"
done
echo 'PASS review-next check: 3 役と 4 役に頼む設計の見直しの依頼の本文は終了 0 で、読む範囲の行がなければ終了 1'

# 修正の依頼・マージの依頼・診断のように、読む範囲の行を置かない種類は確認しない。
expect_check 0 '本文: 読める' '修正の依頼は行を見ない' "$(jq -Rs . <<<"$plain_role"$'\n修正の依頼: 指摘 1')"
expect_check 0 '本文: 読める' '診断の依頼は行を見ない' "$(jq -Rs . <<<"$plain_role"$'\n見直しの種類: 診断')"
# 回として読めない本文は、読む範囲の行より先に、今までの理由で終了 1 になり、名簿を読まない。
jq -j . <<<"$(jq -Rs . <<<"$plain_role"$'\n返事の回: round')" >"$body_file"
env -u MULTICA_AGENT_ID bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 1 && $(<"$test_dir/out") == '返事の回: の行がある' && ! -s $test_dir/err ]] || fail "回として読めない本文の扱いが変わった: $code $(<"$test_dir/out") $(<"$test_dir/err")"
echo 'PASS review-next check: 読む範囲の行は、QA を待たない依頼で種類に合う定数と同じ 1 行だけを認め、QA を待つ依頼では置くと落ち、ほかの種類は見ない'

# 名簿を読めないときは終了 2 で、標準エラーに理由を出し、標準出力は空にする。
printf '%s\n観点: code-reviewer（テスト）\n' "$plain_role" >"$body_file"
env -u MULTICA_AGENT_ID bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "MULTICA_AGENT_ID がないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
MULTICA_AGENT_ID=nobody bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "リーダーのスクワッドがないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
printf 'squad member list' >"$test_dir/fail"
bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
rm -f "$test_dir/fail"
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "名簿を読めないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
echo 'PASS review-next check: 名簿を読めないときは、何も出さず標準エラーに理由を出して終了 2'

# 引数の誤りとファイルを読めないときは終了 2。標準出力は空で、標準エラーに理由を出す。
expect_usage() { # 説明 引数...
	local label=$1
	shift
	run_check "$@"
	[[ $code == 2 && -z $out && -n $err ]] || fail "（$label）終了 2・空の標準出力・標準エラーの理由を期待。実際は終了 ${code}・「${out}」・「${err}」"
}
printf '%s\n' "$role_line" >"$body_file"
expect_usage '引数なし'
expect_usage '引数が多い' "$body_file" "$body_file"
expect_usage '存在しないファイル' "$test_dir/none.md"
expect_usage 'ディレクトリ' "$test_dir"
if [[ $(id -u) != 0 ]]; then
	cp "$body_file" "$test_dir/unreadable.md"
	chmod 000 "$test_dir/unreadable.md"
	expect_usage '読めないファイル' "$test_dir/unreadable.md"
	chmod 600 "$test_dir/unreadable.md"
fi
[[ $err == *'本文のファイルを読めません'* || $err == *'使い方'* ]] || fail "標準エラーに理由がない: $err"
echo 'PASS review-next check: 引数の誤りと読めないファイルは、何も出さず標準エラーに理由を出して終了 2'

# check を通った本文をリーダーが投稿すると、status と report が回と読む。
printf '%s\n観点: qa（テスト）\n' "$role_line" >"$body_file"
run_check "$body_file"
[[ $code == 0 && $out == '本文: 読める' ]] || fail "回の本文が check を通らない: $code $out $err"
reset_calls
fixture issue-comments agent | jq --arg a "$a" --arg b "$b" --arg time "$round_time" --rawfile content "$body_file" '. as $base | [$base + {
	id: "round", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' >"$test_dir/comments.json"
printf '[]' >"$test_dir/runs.json"
status_out=$(bash "$script" status test-issue 2>"$test_dir/status-err") || { cat "$test_dir/status-err" >&2; exit 1; }
[[ $status_out != *'回がないので何もしない'* ]] || fail "status が回と読まなかった: $status_out"
[[ $status_out == $'/note\n返事の待ち: 返っていない役は待ちか実行中なので何もしない' ]] || fail "status の出力が回の待ちでない: $status_out"
reset_calls
fixture issue-comments agent | jq --arg a "$a" --arg b "$b" --arg time "$round_time" --rawfile content "$body_file" '. as $base | [$base + {
	id: "round", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' >"$test_dir/comments.json"
MULTICA_AGENT_ID=$a bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"
assert_jq -s 'length >= 1 and (.[0].body | contains("返事の回: round"))' "$test_dir/posted.jsonl" \
	|| fail "report が回の返事として書かなかった: $(<"$test_dir/posted.jsonl") $(<"$test_dir/error")"
assert_jq -s 'all(.[]; .body | contains("読めない制御記録") | not)' "$test_dir/posted.jsonl" || fail 'report が読めない候補の知らせを書いた'
echo 'PASS review-next check: check を通った本文を投稿すると、status と report が回と読む'

# 固定の行が数えない位置にあれば、check も check --record も、行・理由・固定の行の頭を出して終了 1 にする。本文の文字は写さない。
# 修正の依頼と道: を含む、手で書くすべての種類の固定の行を、囲み・引用・項目・字下げ・HTML の位置に置いて確認する。
run_record() { # 本文のファイル
	code=0
	reset_calls
	out=$(env -u MULTICA_AGENT_ID bash "$next" check --record "$1" 2>"$test_dir/check-err") || code=$?
	err=$(<"$test_dir/check-err")
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && ! -s $test_dir/calls.jsonl ]] || fail 'check --record は何も書かず、名簿も読んではいけない'
}
expect_record() { # 期待する終了コード 期待する出力 説明 本文
	printf '%s\n' "$4" >"$body_file"
	run_record "$body_file"
	[[ $code == "$1" && $out == "$2" && -z $err ]] \
		|| fail "（$3）check --record は終了 $1・「$2」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $4"
}
# 行ごとに、列 0 の行は通り、数えない位置に置くと、check --record も check も同じ行・理由・頭で拒む。
record_lines=(
	'修正の依頼|修正の依頼: 1 回目'
	'マージの依頼|マージの依頼: abc1234'
	'手戻りの見直し|手戻りの見直し: 要る'
	'設計の変更|設計の変更: 実装を始めたあと'
	'道|道: 短い'
	'使用率の待ち|使用率の待ち: 5 時間'
	'マージの前の CI の待ち|マージの前の CI の待ち: abc1234'
)
for entry in "${record_lines[@]}"; do
	IFS='|' read -r label line <<<"$entry"
	head=${line%%:*}:
	expect_record 0 '本文: 読める' "$label: 列 0" "$line"
	# 位置ごとの本文と、期待する行番号と理由。
	cases=(
		"2|囲み|"$'```\n'"$line"$'\n```'
		"1|引用|> $line"
		"1|項目|- $line"
		"1|字下げ|    $line"
		"1|行頭の空白か書式文字|  $line"
		"2|項目|"$'- 項目\n'"$line"
		"2|HTML|"$'<div>\n'"$line"$'\n</div>'
	)
	for entry2 in "${cases[@]}"; do
		IFS='|' read -r number reason text <<<"$entry2"
		# 複数行の本文は read が 1 行目で切るので、ここでは本文を区切りの文字で渡し直す。
		text=${entry2#*|*|}
		expected="${number} 行目: ${reason}（${head}）"
		printf '%s\n' "$text" >"$body_file"
		run_record "$body_file"
		[[ $code == 1 && $out == "$expected" && -z $err ]] || fail "（${label}: ${reason}）check --record は終了 1・「${expected}」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $text"
		# 本文の文字は写さない。
		rest=${line#"$head"}
		[[ $out != *"${rest# }"* ]] || fail "（${label}: ${reason}）本文の文字を写している: $out"
		# 返事を待つ役: の行のある依頼は、check も同じ理由・頭で拒む（段落の続きにならないよう空行を挟む）。
		printf '%s\n\n%s\n' "$role_line" "$text" >"$body_file"
		run_check "$body_file"
		[[ $code == 1 && $out == "$((number + 2)) 行目: ${reason}（${head}）" && -z $err ]] \
			|| fail "（${label}: ${reason}）check は「$((number + 2)) 行目: ${reason}（${head}）」で終了 1 を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"
	done
done
echo 'PASS review-next check と check --record: 修正の依頼・マージの依頼・手戻りの見直し・設計の変更・道・使用率の待ち・CI の待ちの固定の行が、囲み・引用・項目・字下げ・HTML の位置にあれば、行・理由・固定の行の頭を出して終了 1'

# check --record は、返事を待つ役: の行があれば check を流すよう終了 1 にし、修正の依頼・道・マージの依頼の形を見る。
expect_record 1 '返事を待つ役: の行がある。check を流す' '返事を待つ役: の行がある' "$role_line"$'\n修正の依頼: 1 回目'
expect_record 1 '修正の依頼: の行の形が違う。置く行: 修正の依頼: <N> 回目（ちょうど 1 つ）' '修正の依頼の形' '修正の依頼: 指摘 1'
expect_record 1 '修正の依頼: の行の形が違う。置く行: 修正の依頼: <N> 回目（ちょうど 1 つ）' '修正の依頼が 2 つ' $'修正の依頼: 1 回目\n修正の依頼: 2 回目'
expect_record 0 '本文: 読める' '修正の依頼: 2 回目' $'修正の依頼: 2 回目\n前の回: round-1'
expect_record 1 '道: の行の形が違う。置く行: 道: 短い か 道: 通常（ちょうど 1 つ）' '道の形' '道: 長い'
expect_record 1 '道: の行の形が違う。置く行: 道: 短い か 道: 通常（ちょうど 1 つ）' '道が 2 つ' $'道: 短い\n道: 通常'
expect_record 0 '本文: 読める' '道: 通常' '道: 通常'
expect_record 1 'マージの依頼: の行の形が違う。置く行: マージの依頼: <head>' 'マージの依頼の head がない' 'マージの依頼:'
expect_record 0 '本文: 読める' 'マージの依頼: head' $'マージの依頼: abc1234\n前の回: round-1'
# 読めないファイルは check と同じ終了 2。
run_record "$test_dir/none.md"
[[ $code == 2 && -z $out && $err == *'本文のファイルを読めません'* ]] || fail "check --record が存在しないファイルで終了 2 でない: $code $out $err"
code=0
bash "$next" check --record >"$test_dir/out" 2>"$test_dir/err" || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "check --record の引数なしで終了 2 でない: $code"
code=0
bash "$next" check --record "$body_file" "$body_file" >"$test_dir/out" 2>"$test_dir/err" || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "check --record の引数が多いとき終了 2 でない: $code"
echo 'PASS review-next check --record: 返事を待つ役: の行があれば終了 1、修正の依頼・道・マージの依頼の形を見て、引数とファイルの誤りは終了 2'
