#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

next="$root/common/monitor/squad-review-next"
body_file="$test_dir/body.md"
role_line="返事を待つロール: [@review](mention://agent/$a) [@qa](mention://agent/$b)"

jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
reset_calls
export MULTICA_AGENT_ID=orchestrator

run_check() {
	code=0
	reset_calls
	out=$(bash "$next" check "$@" 2>"$test_dir/check-err") || code=$?
	err=$(<"$test_dir/check-err")
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl ]] || { echo 'check は何も書いてはいけない' >&2; exit 1; }
	assert_jq -s 'all(.[]; (.[0] == "squad" or .[0] == "agent") and (.[1] == "list" or .[1] == "member" or .[1] == "get"))' "$test_dir/calls.jsonl" \
		|| { echo "check はロールの一覧を読むだけでなければならない: $(<"$test_dir/calls.jsonl")" >&2; exit 1; }
}
fail() { printf '%s\n' "$*" >&2; exit 1; }

expect_check() {
	jq -j . <<<"$4" >"$body_file"
	run_check "$body_file"
	[[ $code == "$1" && $out == "$2" && -z $err ]] \
		|| fail "（$3）終了 $1・「$2」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $4"
}

expect_check 1 '返事を待つロール: にエージェントのメンションがない' '人間のメンション' '"返事を待つロール: [@someone](mention://member/m1)"'
expect_check 1 '返事の回: の行がある' '結果のマークの行' "$(jq -Rs . <<<"$role_line"$'\n返事の回: round')"
expect_check 1 '2 行目: 行頭の空白か書式文字（返事を待つロール:）' '制御の行の字下げ' '"確認するコミット: abc\n  返事を待つロール: [@qa](mention://agent/qa)"'
echo 'PASS review-next check: 待つロールにエージェントのメンションがない本文、返事の回: の行がある本文、回の行を字下げした本文は終了 1'

expect_check 0 '本文: 読める' '種類の行がなくても読める' "$(jq -Rs . <<<"$role_line"$'\n観点: qa（テスト）')"
echo 'PASS review-next check: 依頼の種類の行がなくても終了 0'

pr_line='対象の PR: https://github.com/demo/project/pull/7'
gate_missing='本文: レビュー前の検証の行がない'
expect_check 1 "$gate_missing" '対象の PR: の行があってレビュー前の検証の行がない' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line")"
expect_check 0 '本文: 読める' 'レビュー前の検証: 定義なし' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line"$'\nレビュー前の検証: 定義なし')"
expect_check 0 '本文: 読める' 'レビュー前の検証: 通った とコメントの URL' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line"$'\nレビュー前の検証: 通った https://github.com/demo/project/pull/7#issuecomment-9001')"
expect_check 1 "$gate_missing" 'レビュー前の検証: 失敗 は依頼に書かない' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line"$'\nレビュー前の検証: 失敗 https://github.com/demo/project/pull/7#issuecomment-9001')"
expect_check 1 "$gate_missing" 'レビュー前の検証: 通った の URL がコメントでない' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line"$'\nレビュー前の検証: 通った 結果')"
expect_check 1 "$gate_missing" 'レビュー前の検証: 定義なし のあとに文字がある' "$(jq -Rs . <<<"$role_line"$'\n'"$pr_line"$'\nレビュー前の検証: 定義なし（理由）')"
expect_check 0 '本文: 読める' '対象の PR: がない本文（ZIP の依頼）はレビュー前の検証の行を要らない' "$(jq -Rs . <<<"$role_line"$'\n対象の成果物: artifact.zip sha256:0000')"
echo 'PASS review-next check: 対象の PR: の行がある依頼は、レビュー前の検証の行（定義なし、または通ったとコメントの URL）がないと終了 1。PR のない依頼は要らない'

range_design='読む範囲: タスクの本文と、設計のロールが返したコメントと、PR の本文の `## 設計` と PR の差分を読む。タスクと PR のコメントは、それらと、この依頼のほかは読まない'
[[ $SQUAD_READ_RANGE_DESIGN == "$range_design" ]] || fail '設計の見直しの定数が変わっている'
for value in "$SQUAD_READ_RANGE_REVIEW" "$SQUAD_READ_RANGE_FINAL" "$SQUAD_READ_RANGE_DESIGN"; do
	[[ $value == '読む範囲: '* && $value != *$'\n'* && $value != *mention://* && $value != *'返事の回:'* ]] || fail "定数が行の決まりを満たさない: $value"
done
plain_role="返事を待つロール: [@review](mention://agent/$a)"
kind_lines=(
	'レビュー（観点の行）|観点: code-reviewer（テスト）|REVIEW'
	'レビューの頼み直し|コミットが合わず頼み直すロール: [@review](mention://agent/agent-a)|REVIEW'
	'ZIP のレビュー（種類の行がない）|確認するコミット: archive.zip sha256|REVIEW'
	'最終レビュー|見直しの種類: 最終レビュー\n前の回: previous|FINAL'
	'設計の見直し|見直しの種類: 設計の見直し|DESIGN'
	'設計と PR の見直し|見直しの種類: 設計と PR の見直し|DESIGN'
)
for entry in "${kind_lines[@]}"; do
	IFS='|' read -r label kind_line const <<<"$entry"
	name=SQUAD_READ_RANGE_$const
	line=${!name}
	kind_line=${kind_line//\\n/$'\n'}
	base=$'確認するコミット: abc\n'"$plain_role"$'\n'"$kind_line"
	expect_check 1 "読む範囲: の行がない。制御の行の最後に置く行: $line" "$label: 行がない" "$(jq -Rs . <<<"$base")"
	expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 文が違う" "$(jq -Rs . <<<"$base"$'\n読む範囲: 全部読む')"
	expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 2 つある" "$(jq -Rs . <<<"$base"$'\n'"$line"$'\n'"$line")"
	fence_row=$((3 + $(grep -c '' <<<"$kind_line") + 1))
	expect_check 1 "${fence_row} 行目: 囲み（読む範囲:）" "$label: 囲みの中の行は数えず、行と理由を出す" "$(jq -Rs . <<<"$base"$'\n```\n'"$line"$'\n```')"
	expect_check 0 '本文: 読める' "$label: 行が 1 つ" "$(jq -Rs . <<<"$base"$'\n'"$line")"
	for other in REVIEW FINAL DESIGN; do
		[[ $other != "$const" ]] || continue
		other_name=SQUAD_READ_RANGE_$other
		expect_check 1 "読む範囲: の行の文が違う。置き換える行: $line" "$label: 別の種類の文（${other}）" "$(jq -Rs . <<<"$base"$'\n'"${!other_name}")"
	done
	qa_base=$'確認するコミット: abc\n'"$role_line"$'\n'"$kind_line"
	expect_check 0 '本文: 読める' "$label: QA を待つ依頼に行がない" "$(jq -Rs . <<<"$qa_base")"
	expect_check 1 '読む範囲: の行がある。QA を待つ依頼には置かない' "$label: QA を待つ依頼に行がある" "$(jq -Rs . <<<"$qa_base"$'\n'"$line")"
	qa_only=$'確認するコミット: abc\n返事を待つロール: [@qa](mention://agent/'"$b"$')\n'"$kind_line"
	expect_check 0 '本文: 読める' "$label: QA だけを待つ依頼に行がない" "$(jq -Rs . <<<"$qa_only")"
	expect_check 1 '読む範囲: の行がある。QA を待つ依頼には置かない' "$label: QA だけを待つ依頼に行がある" "$(jq -Rs . <<<"$qa_only"$'\n'"$line")"
done
cp "$test_dir/agents.json" "$test_dir/agents.saved.json"
cp "$test_dir/members.json" "$test_dir/members.saved.json"
jq '. + [map(select(.name == "demo-qa-test" and .archived_at == null))[0] + {id: "agent-c", name: "demo-codex-qa-test"}]' "$test_dir/agents.saved.json" >"$test_dir/agents.json"
jq '. + [.[0] + {member_id: "agent-c"}]' "$test_dir/members.saved.json" >"$test_dir/members.json"
codex_qa_base=$'確認するコミット: abc\n返事を待つロール: [@qa](mention://agent/agent-c)\n見直しの種類: 設計の見直し'
expect_check 0 '本文: 読める' 'codex-qa を待つ依頼に行がない' "$(jq -Rs . <<<"$codex_qa_base")"
expect_check 1 '読む範囲: の行がある。QA を待つ依頼には置かない' 'codex-qa を待つ依頼に行がある' "$(jq -Rs . <<<"$codex_qa_base"$'\n'"$SQUAD_READ_RANGE_DESIGN")"
mv "$test_dir/agents.saved.json" "$test_dir/agents.json"
mv "$test_dir/members.saved.json" "$test_dir/members.json"
echo 'PASS review-next check: codex-qa を待つ依頼も、QA を待つ依頼として読む範囲: の行を置かせない'

final_base=$'確認するコミット: abc\n'"$plain_role"
missing_prev='前の回: の行がない。最終レビューの依頼に置く行: 前の回: <レビューと E2E の回のコメントの ID>'
for kind_line in '見直しの種類: 最終レビュー' '見直しの種類:最終レビュー' '見直しの種類:  最終レビュー（再確認）'; do
	expect_check 1 "$missing_prev" "最終レビューに前の回がない（${kind_line}）" "$(jq -Rs . <<<"$final_base"$'\n'"$kind_line"$'\n'"$SQUAD_READ_RANGE_FINAL")"
	expect_check 0 '本文: 読める' "最終レビューに前の回がある（${kind_line}）" "$(jq -Rs . <<<"$final_base"$'\n'"$kind_line"$'\n前の回: previous\n'"$SQUAD_READ_RANGE_FINAL")"
done
expect_check 1 '返事の回: の行がある' '最終レビューでも返事の回が先に見られる' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 最終レビュー\n返事の回: round')"
expect_check 1 '4 行目: 行頭の空白か書式文字（前の回:）' '字下げした前の回は数えない' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 最終レビュー\n  前の回: previous')"
expect_check 1 "$missing_prev" '別の行の値に前の回の語があるだけでは数えない' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 最終レビュー\n確認するコミット: 前の回: previous')"
expect_check 1 "$missing_prev" '最初の種類の行だけを見る' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 最終レビュー\n見直しの種類: 診断')"
expect_check 0 '本文: 読める' '最初の種類の行が最終レビューでなければ前の回を求めない' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 診断\n見直しの種類: 最終レビュー')"
expect_check 0 '本文: 読める' '最終レビューの語が値の先頭でなければ最終レビューでない' "$(jq -Rs . <<<"$final_base"$'\n見直しの種類: 診断（最終レビュー）')"
for record in $'修正の依頼: 1 回目\n見直しの種類: 最終レビュー' $'フロー: 通常\n見直しの種類: 最終レビュー'; do
	printf '%s\n' "$record" >"$body_file"
	run_check --record "$body_file"
	[[ $code == 0 && $out == '本文: 読める' && -z $err ]] || fail "check --record は前の回を求めない: $code $out $err"
done
echo 'PASS review-next check: 最終レビューの依頼は、前の回: の行がないと終了 1 で行を案内し、列 0 の行を足すと終了 0。ほかの種類と check --record は変わらない'

design_request_base=$'確認するコミット: abc\n見直しの種類: 設計の見直し\n画面や文言の判断: 当たらない。理由: 画面にも利用者向けの文言にも触れない'
design_roles_3="返事を待つロール: [@principal](mention://agent/principal) [@review](mention://agent/$a) [@security](mention://agent/security)"
design_roles_4="$design_roles_3 [@ux](mention://agent/ux)"
for roles in "$design_roles_3" "$design_roles_4"; do
	expect_check 0 '本文: 読める' "設計の見直しを 3 ロールか 4 ロールに頼む本文" "$(jq -Rs . <<<"$design_request_base"$'\n'"$roles"$'\n'"$SQUAD_READ_RANGE_DESIGN")"
	expect_check 1 "読む範囲: の行がない。制御の行の最後に置く行: $SQUAD_READ_RANGE_DESIGN" "設計の見直しを 3 ロールか 4 ロールに頼む本文に読む範囲の行がない" "$(jq -Rs . <<<"$design_request_base"$'\n'"$roles")"
done
echo 'PASS review-next check: 3 ロールと 4 ロールに頼む設計の見直しの依頼の本文は終了 0 で、読む範囲の行がなければ終了 1'
expect_check 0 '本文: 読める' '設計の見直しは対象の PR: があってもレビュー前の検証の行を要らない' \
	"$(jq -Rs . <<<"$design_request_base"$'\n'"$pr_line"$'\n'"$design_roles_3"$'\n'"$SQUAD_READ_RANGE_DESIGN")"
echo 'PASS review-next check: 設計の見直しは、対象の PR: の行があってもレビュー前の検証の行を要らない'

expect_check 0 '本文: 読める' '設計の確認の依頼に設計の変更の行を置ける' \
	"$(jq -Rs . <<<"$design_request_base"$'\n設計の版: 0123456789ab\n設計の変更: 実装を始めたあと\n返事を待つロール: [@planner](mention://agent/planner)\n'"$SQUAD_READ_RANGE_DESIGN")"
echo 'PASS review-next check: 返事を待つロール: の行がある確認の依頼は、設計の変更: の行があっても読める'

expect_check 0 '本文: 読める' '修正の依頼は行を見ない' "$(jq -Rs . <<<"$plain_role"$'\n修正の依頼: 指摘 1')"
expect_check 0 '本文: 読める' '診断の依頼は行を見ない' "$(jq -Rs . <<<"$plain_role"$'\n見直しの種類: 診断')"
jq -j . <<<"$(jq -Rs . <<<"$plain_role"$'\n返事の回: round')" >"$body_file"
env -u MULTICA_AGENT_ID bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 1 && $(<"$test_dir/out") == '返事の回: の行がある' && ! -s $test_dir/err ]] || fail "回として読めない本文の扱いが変わった: $code $(<"$test_dir/out") $(<"$test_dir/err")"
echo 'PASS review-next check: 読む範囲の行は、QA を待たない依頼で種類に合う定数と同じ 1 行だけを認め、QA を待つ依頼では置くと落ち、ほかの種類は見ない'

printf '%s\n観点: code-reviewer（テスト）\n' "$plain_role" >"$body_file"
env -u MULTICA_AGENT_ID bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "MULTICA_AGENT_ID がないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
MULTICA_AGENT_ID=nobody bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "リーダーのスクワッドがないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
printf 'squad member list' >"$test_dir/fail"
bash "$next" check "$body_file" >"$test_dir/out" 2>"$test_dir/err" && code=0 || code=$?
rm -f "$test_dir/fail"
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "ロールの一覧を読めないとき終了 2 でない: $code $(<"$test_dir/out") $(<"$test_dir/err")"
echo 'PASS review-next check: ロールの一覧を読めないときは、何も出さず標準エラーに理由を出して終了 2'

expect_usage() {
	local label=$1
	shift
	run_check "$@"
	[[ $code == 2 && -z $out && -n $err ]] || fail "（$label）終了 2・空の標準出力・標準エラーの理由を期待。実際は終了 ${code}・「${out}」・「${err}」"
}
printf '%s\n' "$role_line" >"$body_file"
expect_usage '引数なし'
expect_usage '引数が多い' "$body_file" test-issue extra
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

printf '%s\n観点: qa（テスト）\n' "$role_line" >"$body_file"
run_check "$body_file"
[[ $code == 0 && $out == '本文: 読める' ]] || fail "回の本文が check を通らない: $code $out $err"
reset_calls
fixture issue-comments agent | jq --arg a "$a" --arg b "$b" --arg time "$round_time" --rawfile content "$body_file" '. as $base | [$base + {
	id: "round", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' >"$test_dir/comments.json"
printf '[]' >"$test_dir/runs.json"
status_out=$(bash "$script" status test-issue 2>"$test_dir/status-err") || { cat "$test_dir/status-err" >&2; exit 1; }
[[ $status_out != *'回がないので何もしない'* ]] || fail "status が回と読まなかった: $status_out"
[[ $status_out == $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない\n\n返事の一覧:\n- code-reviewer: 返っていない\n- qa: 返っていない' ]] || fail "status の出力が回の待ちでない: $status_out"
reset_calls
fixture issue-comments agent | jq --arg a "$a" --arg b "$b" --arg time "$round_time" --rawfile content "$body_file" '. as $base | [$base + {
	id: "round", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' >"$test_dir/comments.json"
MULTICA_AGENT_ID=$a bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"
assert_jq -s 'length >= 1 and (.[0].body | contains("返事の回: round"))' "$test_dir/posted.jsonl" \
	|| fail "report が回の返事として書かなかった: $(<"$test_dir/posted.jsonl") $(<"$test_dir/error")"
assert_jq -s 'all(.[]; .body | contains("読めない制御記録") | not)' "$test_dir/posted.jsonl" || fail 'report が読めない候補の知らせを書いた'
echo 'PASS review-next check: check を通った本文を投稿すると、status と report が回と読む'

run_record() {
	code=0
	reset_calls
	out=$(env -u MULTICA_AGENT_ID bash "$next" check --record "$1" 2>"$test_dir/check-err") || code=$?
	err=$(<"$test_dir/check-err")
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && ! -s $test_dir/calls.jsonl ]] || fail 'check --record は何も書かず、ロールの一覧も読んではいけない'
}
expect_record() {
	printf '%s\n' "$4" >"$body_file"
	run_record "$body_file"
	[[ $code == "$1" && $out == "$2" && -z $err ]] \
		|| fail "（$3）check --record は終了 $1・「$2」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $4"
}
record_lines=(
	'修正の依頼|修正の依頼: 1 回目'
	'マージの依頼|マージの依頼: abc1234'
	'手戻りの見直し|手戻りの見直し: 要る'
	'設計の変更|設計の変更: 実装を始めたあと'
	'フロー|フロー: 短縮'
	'組み直し|組み直し: フェーズ 2'
	'使用率の待ち|使用率の待ち: 5 時間'
	'マージの前の CI の待ち|マージの前の CI の待ち: abc1234'
)
for entry in "${record_lines[@]}"; do
	IFS='|' read -r label line <<<"$entry"
	head=${line%%:*}:
	expect_record 0 '本文: 読める' "$label: 列 0" "$line"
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
		text=${entry2#*|*|}
		expected="${number} 行目: ${reason}（${head}）"
		printf '%s\n' "$text" >"$body_file"
		run_record "$body_file"
		[[ $code == 1 && $out == "$expected" && -z $err ]] || fail "（${label}: ${reason}）check --record は終了 1・「${expected}」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"$'\n'"本文: $text"
		rest=${line#"$head"}
		[[ $out != *"${rest# }"* ]] || fail "（${label}: ${reason}）本文の文字を写している: $out"
		printf '%s\n\n%s\n' "$role_line" "$text" >"$body_file"
		run_check "$body_file"
		[[ $code == 1 && $out == "$((number + 2)) 行目: ${reason}（${head}）" && -z $err ]] \
			|| fail "（${label}: ${reason}）check は「$((number + 2)) 行目: ${reason}（${head}）」で終了 1 を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"
	done
done
echo 'PASS review-next check と check --record: 修正の依頼・マージの依頼・手戻りの見直し・設計の変更・フロー・組み直し・使用率の待ち・CI の待ちの固定の行が、囲み・引用・項目・字下げ・HTML の位置にあれば、行・理由・固定の行の頭を出して終了 1'

expect_record 1 '返事を待つロール: の行がある。check を実行する' '返事を待つロール: の行がある' "$role_line"$'\n修正の依頼: 1 回目'
expect_record 1 '修正の依頼: の行の形が違う。置く行: 修正の依頼: <N> 回目（ちょうど 1 つ）' '修正の依頼の形' '修正の依頼: 指摘 1'
expect_record 1 '修正の依頼: の行の形が違う。置く行: 修正の依頼: <N> 回目（ちょうど 1 つ）' '修正の依頼が 2 つ' $'修正の依頼: 1 回目\n修正の依頼: 2 回目'
expect_record 0 '本文: 読める' '修正の依頼: 2 回目' $'修正の依頼: 2 回目\n前の回: round-1'
expect_record 1 'フロー: の行の形が違う。置く行: フロー: 短縮 か フロー: 通常（ちょうど 1 つ）' 'フローの形' 'フロー: 長い'
expect_record 1 'フロー: の行の形が違う。置く行: フロー: 短縮 か フロー: 通常（ちょうど 1 つ）' 'フローが 2 つ' $'フロー: 短縮\nフロー: 通常'
expect_record 0 '本文: 読める' 'フロー: 通常' 'フロー: 通常'
expect_record 1 'マージの依頼: の行の形が違う。置く行: マージの依頼: <head>' 'マージの依頼の head がない' 'マージの依頼:'
expect_record 0 '本文: 読める' 'マージの依頼: head' $'マージの依頼: abc1234\n前の回: round-1'
rework_shape='組み直し: の行の形が違う。置く行: 組み直し: フェーズ <N> か 組み直し: フェーズ <N>、<N> か 組み直し: なし（ちょうど 1 つ）'
rework_ok=('組み直し: なし' '組み直し: フェーズ 1' '組み直し: フェーズ 12' '組み直し: フェーズ 1、2' '組み直し: フェーズ 1、3、10')
for line in "${rework_ok[@]}"; do
	expect_record 0 '本文: 読める' "check --record: $line" "$line"
	expect_record 0 '本文: 読める' "check --record: 前の行があっても $line" $'確認するコミット: abc\n'"$line"
done
rework_bad=(
	'組み直し:'
	'組み直し: '
	'組み直し: フェーズ'
	'組み直し: フェーズ 1、'
	'組み直し: フェーズ 1、、2'
	'組み直し: フェーズ 一'
	'組み直し: フェーズ 1 2'
	'組み直し: フェーズ 1,2'
	'組み直し: フェーズ 1。'
	'組み直し: なし。'
	'組み直し: なし フェーズ 1'
	'組み直し: ない'
	'組み直し: フェーズ 1、なし'
	'組み直し: フェーズ１'
	'組み直し:なし'
)
for line in "${rework_bad[@]}"; do
	expect_record 1 "$rework_shape" "check --record: 形が違う「${line}」" "$line"
done
expect_record 1 "$rework_shape" 'check --record: 2 つある' $'組み直し: なし\n組み直し: フェーズ 1'
expect_record 1 "$rework_shape" 'check --record: 同じ行が 2 つある' $'組み直し: フェーズ 1\n組み直し: フェーズ 1'
expect_record 1 "$rework_shape" 'check --record: 良い行と形が違う行' $'組み直し: なし\n組み直し: フェーズ'
expect_record 0 '本文: 読める' 'check --record: 組み直しの記録の行は組み直しの行でない' $'組み直しの記録: フェーズ 1 依頼 comment-1'
expect_record 1 "$rework_shape" 'check --record: 組み直しの記録があっても組み直しの行の形を見る' $'組み直しの記録: フェーズ 1 依頼 comment-1\n組み直し: フェーズ'
expect_record 1 '返事を待つロール: の行がある。check を実行する' 'check --record: 返事を待つロール: があれば形の前に check を案内する' "$role_line"$'\n組み直し: フェーズ'
echo 'PASS review-next check --record: 組み直し: の行は、ちょうど 1 つで、フェーズ <N>・フェーズ <N>、<N>…・なし のどれかのときだけ読め、2 つある行・形が違う行・空の行は同じ文で終了 1'

for line in "${rework_ok[@]}"; do
	expect_check 0 '本文: 読める' "check: $line" "$(jq -Rs . <<<"$role_line"$'\n'"$line")"
done
for line in "${rework_bad[@]}"; do
	expect_check 1 "$rework_shape" "check: 形が違う「${line}」" "$(jq -Rs . <<<"$role_line"$'\n'"$line")"
done
expect_check 1 "$rework_shape" 'check: 2 つある' "$(jq -Rs . <<<"$role_line"$'\n組み直し: なし\n組み直し: フェーズ 1')"
expect_check 0 '本文: 読める' 'check: 組み直しの記録の行は組み直しの行でない' "$(jq -Rs . <<<"$role_line"$'\n組み直しの記録: フェーズ 1 依頼 comment-1')"
expect_check 0 '本文: 読める' 'check: 確認するコミットの次の行にも置ける' "$(jq -Rs . <<<$'確認するコミット: abc\n組み直し: なし\n'"$role_line")"
expect_check 1 '返事の回: の行がある' 'check: 返事の回の判定が先' "$(jq -Rs . <<<"$role_line"$'\n返事の回: round\n組み直し: フェーズ')"
expect_check 1 '3 行目: 行頭の空白か書式文字（組み直し:）' 'check: 字下げした組み直しは数えない' "$(jq -Rs . <<<$'確認するコミット: abc\n'"$role_line"$'\n  組み直し: なし')"
echo 'PASS review-next check: 返事を待つロール: の行がある依頼でも、組み直し: の行は check --record と同じ形と同じ文で読め、形が違えば終了 1'

omit_origin=0123456789abcdef0123456789abcdef01234567
omit_head=fedcba9876543210fedcba9876543210fedcba98
omit_line="最終レビューの省略: 起点: $omit_origin head: $omit_head 種類: 人が読む文書、OpenAPI の説明 判定: demo-code-reviewer-test"
omit_merge="マージの依頼: $omit_head"
omit_shape='最終レビューの省略: の行の形が違う。置く行: 最終レビューの省略: 起点: <40 桁の SHA> head: <マージの依頼: の SHA> 種類: <人が読む文書、コメント、OpenAPI の説明 のいくつか> 判定: <コードレビューのロールの名前>（ちょうど 1 つ）'
expect_record 0 '本文: 読める' '最終レビューの省略の行' "$omit_merge"$'\n前の回: round-1\n'"$omit_line"
expect_record 0 '本文: 読める' '種類が 1 つ' "$omit_merge"$'\n'"${omit_line/人が読む文書、OpenAPI の説明/コメント}"
expect_record 0 '本文: 読める' '最終レビューの省略がない本文' "$omit_merge"
expect_record 1 "$omit_shape" '最終レビューの省略が 2 つ' "$omit_merge"$'\n'"$omit_line"$'\n'"$omit_line"
expect_record 1 "$omit_shape" 'head が マージの依頼 と違う' "$omit_merge"$'\n'"${omit_line/head: $omit_head/head: $omit_origin}"
expect_record 1 "$omit_shape" 'マージの依頼がない' "$omit_line"
expect_record 1 "$omit_shape" '起点が 40 桁でない' "$omit_merge"$'\n'"${omit_line/起点: $omit_origin/起点: ${omit_origin:0:7}}"
expect_record 1 "$omit_shape" 'head が 40 桁でない' "マージの依頼: ${omit_head:0:7}"$'\n'"${omit_line/head: $omit_head/head: ${omit_head:0:7}}"
expect_record 1 "$omit_shape" '種類が知らない語' "$omit_merge"$'\n'"${omit_line/人が読む文書、OpenAPI の説明/コード}"
expect_record 1 "$omit_shape" '種類が同じ語の繰り返し' "$omit_merge"$'\n'"${omit_line/人が読む文書、OpenAPI の説明/コメント、コメント}"
expect_record 1 "$omit_shape" '種類がない' "$omit_merge"$'\n'"${omit_line/種類: 人が読む文書、OpenAPI の説明 /種類: }"
expect_record 1 "$omit_shape" '判定が空' "$omit_merge"$'\n'"${omit_line% demo-code-reviewer-test}"
expect_record 1 '3 行目: 囲み（最終レビューの省略:）' '最終レビューの省略が囲みの中' "$omit_merge"$'\n```\n'"$omit_line"$'\n```'
echo 'PASS review-next check --record: 最終レビューの省略: の行は、ちょうど 1 つ、起点と head が 40 桁、head が マージの依頼: と同じ、種類が決めた語の組み合わせ、判定が空でないときだけ読め、囲みの中は数えない'
run_record "$test_dir/none.md"
[[ $code == 2 && -z $out && $err == *'本文のファイルを読めません'* ]] || fail "check --record が存在しないファイルで終了 2 でない: $code $out $err"
code=0
bash "$next" check --record >"$test_dir/out" 2>"$test_dir/err" || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "check --record の引数なしで終了 2 でない: $code"
code=0
bash "$next" check --record "$body_file" "$body_file" >"$test_dir/out" 2>"$test_dir/err" || code=$?
[[ $code == 2 && ! -s $test_dir/out && -s $test_dir/err ]] || fail "check --record の引数が多いとき終了 2 でない: $code"
echo 'PASS review-next check --record: 返事を待つロール: の行があれば終了 1、修正の依頼・フロー・マージの依頼の形を見て、引数とファイルの誤りは終了 2'
