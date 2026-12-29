#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

next="$root/common/monitor/squad-review-next"
body_file="$test_dir/body.md"

jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
reset_calls
export MULTICA_AGENT_ID=orchestrator

fail() { printf '%s\n' "$*" >&2; exit 1; }

recheck='読む範囲: 前の回からの設計の差分と、自分の前の回の結果と、前の回のあとの設計のロールのコメントを読む。差分で返せるのは ❌ だけで、✅ か ⚠️ を返すときは、返す前に PR の本文の `## 設計` の全体を読む。タスクと PR のコメントは、それらと、この依頼のほかは読まない'
[[ $SQUAD_READ_RANGE_DESIGN_RECHECK == "$recheck" ]] || fail '設計の再確認の定数が変わっている'
[[ $recheck == '読む範囲: '* && $recheck != *$'\n'* && $recheck != *mention://* && $recheck != *'返事の回:'* ]] || fail '定数が行の決まりを満たさない'
[[ $SQUAD_READ_RANGE_DESIGN_RECHECK != "$SQUAD_READ_RANGE_DESIGN" ]] || fail '再確認の定数が今の設計の定数と同じ'

version=0123456789ab
all_whole="設計を読んだ範囲: 全体 ${version}"
mismatch_line="設計を読んだ範囲: $(printf '\xe7\x89\x88')が違う ${version}"
unreadable_line='設計を読んだ範囲: 読めない'
upper_version=0123456789AB
older=aaaaaaaaaaaa
roles="返事を待つロール: [@principal](mention://agent/principal) [@review](mention://agent/$a) [@security](mention://agent/security)"
role_ids=(principal "$a" security)
replace="置き換える行: $SQUAD_READ_RANGE_DESIGN"

previous_request() {
	printf '確認するコミット: abc1234\n見直しの種類: 設計の見直し\n設計の版: %s\n%s\n%s' "$1" "$roles" "$SQUAD_READ_RANGE_DESIGN"
}
result_body() {
	printf '返事の回: %s\n確認したコミット: abc1234\n❌ %s: 指摘がある\n設計への指摘: あり' "$1" "$2"
	[[ -z ${3-} ]] || printf '\n%s' "$3"
}
build_comments() {
	local request=$1 round=$2 sec=$((${round_sec:-10} + 10)) who line out
	shift 2
	case ${1-} in
	@whole) set -- "$all_whole" "$all_whole" "$all_whole" ;;
	@none) set -- - - - ;;
	esac
	out=$(with_raw "$round" "${round_author:-orchestrator}" agent "${round_sec:-10}" "$request" <<<"${prior:-[]}")
	for who in "${role_ids[@]}"; do
		line=${1-}
		shift || true
		sec=$((sec + 1))
		[[ $line != - ]] || continue
		out=$(with_raw "result-${round}-${who}-${sec}" "$who" agent "$sec" "$(result_body "$round" "$who" "$line")" <<<"$out")
	done
	printf '%s' "$out"
}
confirmed_comments() {
	build_comments "$(previous_request "${version}")" prev "$@" >"$test_dir/comments.json"
}
all_diff="設計を読んだ範囲: 差分 ${older}..${version}"
all_both="設計を読んだ範囲: 差分と全体 ${older}..${version}"

request_body() {
	printf '確認するコミット: abc1234\n見直しの種類: 設計の見直し\n画面や文言の判断: 当たらない。理由: 画面にも利用者向けの文言にも触れない\n%s\n%s\n' "$roles" "$1"
}

list_calls() {
	jq -s '[.[] | select(.[0:3] == ["issue", "comment", "list"])] | length' "$test_dir/calls.jsonl"
}

run_check() {
	code=0
	reset_calls
	out=$(bash "$next" check "$@" 2>"$test_dir/check-err") || code=$?
	err=$(<"$test_dir/check-err")
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl ]] || fail 'check は何も書いてはいけない'
}

expect() {
	local label=$1 want_code=$2 want_out=$3
	shift 3
	run_check "$@"
	[[ $code == "$want_code" && $out == "$want_out" && -z $err ]] \
		|| fail "（${label}）終了 ${want_code}・「${want_out}」を期待。実際は終了 ${code}・「${out}」・標準エラー「${err}」"
}

follow() {
	printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK")" >"$body_file"
	expect "$1" 1 "読む範囲: 従わない（$2）。$replace" "$body_file" test-issue
}

passes() {
	printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK")" >"$body_file"
	expect "$1" 0 '本文: 読める' "$body_file" test-issue
	[[ $(list_calls) == 1 ]] || fail "（$1）コメントを 1 回読むはず: $(<"$test_dir/calls.jsonl")"
}

confirmed_comments "$all_whole" "$all_diff" "$all_both"
passes '前の回がそろい、全体と差分と差分と全体を確認した'
confirmed_comments "$all_both" "$all_both" "$all_both"
passes '3 つとも差分と全体'
confirmed_comments "$all_diff" "$all_diff" "$all_diff"
passes '3 つとも差分'
echo 'PASS review-next check: 前の回がそろい、どのロールの結果にも確認した設計の版があれば、再確認の行は終了 0'

confirmed_comments @whole
crlf_body=$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK")
printf '%s\r\n' "${crlf_body//$'\n'/$'\r\n'}" >"$body_file"
expect 'CRLF の依頼' 0 '本文: 読める' "$body_file" test-issue
[[ $(list_calls) == 1 ]] || fail "CRLF の依頼でコメントを 1 回読むはず: $(<"$test_dir/calls.jsonl")"
crlf_body=$(printf '対象の PR: https://github.com/example/repo/pull/1\n%s' "$crlf_body")
printf '%s\r\n' "${crlf_body//$'\n'/$'\r\n'}" >"$body_file"
expect 'CRLF の対象の PR のある依頼' 0 '本文: 読める' "$body_file" test-issue
echo 'PASS review-next check: 改行が CRLF の依頼も、LF の依頼と同じ結果になる'

confirmed_comments - - -
follow '3 ロールとも結果がない' "前の回にロール principal の結果がない"
confirmed_comments "$all_whole" "$all_whole" -
follow '1 ロールの結果がない' "前の回にロール security の結果がない"
confirmed_comments - "$all_whole" "$all_whole"
follow '先頭のロールの結果がない' "前の回にロール principal の結果がない"
printf '[]' >"$test_dir/comments.json"
follow '前の回がない' '前の設計の見直しの回がない'
echo 'PASS review-next check: 前の回がないか、待つロールの結果が前の回に欠けていれば、再確認の行は従わず、今の行を案内して終了 1'

lacking() { echo "前の回のロール $1 の結果に確認した設計の版がない"; }
confirmed_comments "$all_whole" "$mismatch_line" "$all_whole"
follow '確認できなかったとの行' "$(lacking "$a")"
confirmed_comments "$all_whole" "$unreadable_line" "$all_whole"
follow '読めないの行' "$(lacking "$a")"
confirmed_comments "$all_whole" "$all_whole" ""
follow '行がない' "$(lacking security)"
confirmed_comments "設計を読んだ範囲: 全体 ffffffffffff" "$all_whole" "$all_whole"
follow '全体のバージョンが前の回の依頼と違う' "$(lacking principal)"
confirmed_comments "$all_whole" "設計を読んだ範囲: 差分 ${older}..ffffffffffff" "$all_whole"
follow '差分のバージョンが前の回の依頼と違う' "$(lacking "$a")"
confirmed_comments "$all_whole" "$all_whole" "設計を読んだ範囲: 差分と全体 ${older}..ffffffffffff"
follow '差分と全体のバージョンが前の回の依頼と違う' "$(lacking security)"
confirmed_comments "$all_whole" "$all_whole" "$all_whole"$'\n'"$all_whole"
follow '行が 2 つある' "$(lacking security)"
confirmed_comments "$all_whole" "$all_whole" "$all_whole"$'\n'"$mismatch_line"
follow '確認した行と確認できなかったとの行が並ぶ' "$(lacking security)"
for wrong in "設計を読んだ範囲: ${version}" "設計を読んだ範囲: 全体 ${older}..${version}" "設計を読んだ範囲: 差分 ${version}" "設計を読んだ範囲: 差分 ${older}...${version}" \
	"設計を読んだ範囲: 全体 ${upper_version}" "設計を読んだ範囲: 全体 0123456789a" "設計を読んだ範囲: 全体 0123456789abc" "設計を読んだ範囲: 全体 ${version}（理由）" \
	"設計を読んだ範囲: 差分 ${older}..${version} 余分" "設計を読んだ範囲: 前の回 ${version}" "設計を読んだ範囲: 全体  ${version}"; do
	confirmed_comments "$all_whole" "$wrong" "$all_whole"
	follow "形が違う（${wrong}）" "$(lacking "$a")"
done
confirmed_comments "$all_whole" "$all_whole" "  $all_whole"
follow '字下げした行は数えない' "$(lacking security)"
confirmed_comments "$all_whole" "$all_whole" $'```\n'"$all_whole"$'\n```'
follow '囲みの中の行は数えない' "$(lacking security)"
echo 'PASS review-next check: 確認した設計の版がない結果（確認できなかったとの行、読めないの行、行なし、バージョンの不一致、2 つ以上、形の違い、字下げ、囲み）が 1 ロールでもあれば、再確認の行は従わず終了 1'

with_malformed_version() {
	build_comments "$1" prev "$all_whole" "$all_whole" "$all_whole" >"$test_dir/comments.json"
}
with_malformed_version "$(previous_request "${version}" | grep -v '^設計の版:')"
follow '前の回の依頼に設計の版の行がない' '前の回の依頼に設計の版の行がない'
for wrong in "設計の版: ${upper_version}" '設計の版: 0123456789a' '設計の版: 0123456789abc' "設計の版: ${version}（理由）" '設計の版: 読めない（本文に ## 設計 の行がない）'; do
	with_malformed_version "$(previous_request "${version}" | sed "s/^設計の版:.*/$wrong/")"
	follow "前の回の設計の版の行の形が違う（${wrong}）" '前の回の依頼に設計の版の行がない'
done
with_malformed_version "$(previous_request "${version}"$'\n'"設計の版: ${older}")"
follow '前の回の設計の版の行が 2 つある' '前の回の依頼に設計の版の行がない'
with_malformed_version "$(previous_request "${version}" | sed 's/^設計の版:/  設計の版:/')"
follow '前の回の設計の版の行を字下げした' '前の回の依頼に設計の版の行がない'
echo 'PASS review-next check: 前の回の依頼に列 0 の 12 桁の設計の版の行がちょうど 1 つなければ、再確認の行は従わず終了 1'

confirmed_comments @whole
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK"$'\n'"代わりのロール: principal $a")" >"$body_file"
expect 'この依頼に代わりのロールの行がある' 1 "読む範囲: 従わない（代わりのロールの行がある）。$replace" "$body_file" test-issue
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg who orchestrator --arg time "$(jq -nr --argjson ts "$((round_ts + 15))" '$ts | todateiso8601')" \
	--arg content "代わりのロール: security $a" \
	'. + [$comment[0] + {id: "swap", author_type: "agent", author_id: $who, parent_id: "prev", created_at: $time, content: $content}]' "$test_dir/comments.json" >"$test_dir/comments.swap.json"
mv "$test_dir/comments.swap.json" "$test_dir/comments.json"
follow '前の回に代わりのロールの行がある' '代わりのロールの行がある'
for swapped in "principal $a" 'qa performance'; do
	build_comments "$(previous_request "${version}")"$'\n'"代わりのロール: ${swapped}" prev @whole >"$test_dir/comments.json"
	follow "前の回の依頼本文だけに代わりのロールの行がある（${swapped}）" '代わりのロールの行がある'
done
echo 'PASS review-next check: この依頼か前の回に代わりのロールの行があれば、再確認の行は従わず終了 1'

confirmed_comments @whole
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK")" >"$body_file"
expect 'タスクがない' 1 "読む範囲: 従わない（タスクが指定されていない）。$replace" "$body_file"
[[ $(list_calls) == 0 ]] || fail 'タスクがないときコメントを読んではいけない'
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN")" >"$body_file"
expect 'タスクがなく、今の行' 0 '本文: 読める' "$body_file"
expect 'タスクがあり、今の行' 0 '本文: 読める' "$body_file" test-issue
[[ $(list_calls) == 0 ]] || fail '今の行はコメントを読まない'
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN")" >"$body_file"
echo 'PASS review-next check: タスクがなければ再確認の行は従わず終了 1。今の行は、タスクがあってもなくても終了 0 で、コメントを読まない'

confirmed_comments @whole
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK" | sed 's/見直しの種類: 設計の見直し/見直しの種類: 設計と PR の見直し/')" >"$body_file"
expect '設計と PR の見直しに再確認の行' 1 "読む範囲: の行の文が違う。$replace" "$body_file" test-issue
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN" | sed 's/見直しの種類: 設計の見直し/見直しの種類: 設計と PR の見直し/')" >"$body_file"
expect '設計と PR の見直しに今の行' 0 '本文: 読める' "$body_file" test-issue
review_body=$'確認するコミット: abc1234\n観点: code-reviewer（テスト）\n'"$roles"$'\n'"$SQUAD_READ_RANGE_DESIGN_RECHECK"
printf '%s' "$review_body" >"$body_file"
expect 'レビューの依頼に再確認の行' 1 "読む範囲: の行の文が違う。置き換える行: $SQUAD_READ_RANGE_REVIEW" "$body_file" test-issue
final_body=$'確認するコミット: abc1234\n'"$roles"$'\n見直しの種類: 最終レビュー\n前の回: previous\n'"$SQUAD_READ_RANGE_DESIGN_RECHECK"
printf '%s' "$final_body" >"$body_file"
expect '最終レビューに再確認の行' 1 "読む範囲: の行の文が違う。置き換える行: $SQUAD_READ_RANGE_FINAL" "$body_file" test-issue
qa_body=$'確認するコミット: abc1234\n見直しの種類: 設計の見直し\n返事を待つロール: [@qa](mention://agent/'"$b"$')\n'"$SQUAD_READ_RANGE_DESIGN_RECHECK"
printf '%s' "$qa_body" >"$body_file"
expect 'QA を待つ依頼に再確認の行' 1 '読む範囲: の行がある。QA を待つ依頼には置かない' "$body_file" test-issue
echo 'PASS review-next check: 再確認の行は、見直しの種類が設計の見直しの依頼だけが通り、設計と PR の見直し・レビュー・最終レビュー・QA を待つ依頼では従わない'

two_rounds() {
	prior=$(build_comments "$(previous_request "$1")" prev "$2")
	round_sec=30 prior=$prior build_comments "$3" prev2 "$4" >"$test_dir/comments.json"
}
two_rounds "${version}" @whole "$(previous_request "${older}")" @none
follow '最新の前の回に結果がない（その前の回はそろっている）' '前の回にロール principal の結果がない'
two_rounds "${older}" @none "$(previous_request "${version}")" @whole
passes '最新の前の回がそろっていれば、その前の回に結果がなくてもよい'
two_rounds "${version}" @whole $'確認するコミット: abc1234\n見直しの種類: 設計と PR の見直し\n設計の版: '"${older}"$'\n'"$roles"$'\n'"$SQUAD_READ_RANGE_DESIGN" @none
passes '設計と PR の見直しの回は前の回に数えない'
echo 'PASS review-next check: 前の回は、この依頼より前で最新の設計の見直しの回で、設計と PR の見直しの回は数えない'

jq '. + [.[0] + {id: "squad-other", name: "other-squad", leader_id: "other-leader"}]' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
reset_calls
mixed() {
	local own=$1 theirs=$2
	prior=''
	prior=$(build_comments "$(previous_request "${version}")" prev "$own")
	round_author=other-leader round_sec=30 prior=$prior build_comments "$(previous_request "${version}")" theirs "$theirs" >"$test_dir/comments.json"
}
mixed @whole @none
passes '新しいほかのリーダーの回に結果がなくても、自分の回がそろう'
mixed @none @whole
follow '新しいほかのリーダーの回がそろっていても、自分の回に結果がない' '前の回にロール principal の結果がない'
prior='' round_author=other-leader build_comments "$(previous_request "${version}")" theirs @whole >"$test_dir/comments.json"
follow 'ほかのリーダーの回しかない' '前の設計の見直しの回がない'
echo 'PASS review-next check: 2 つのスクワッドのリーダーの回が混じるタスクでは、実行したリーダーの最新の回だけを前の回にする'

confirmed_comments @whole
for case_name in agent-not-leader human other-round other-author missing-round-line; do
	case $case_name in
	agent-not-leader) jq '(.[] | select(.id == "prev")) |= (.author_id = "someone")' "$test_dir/comments.json" >"$test_dir/mutated.json" ;;
	human) jq '(.[] | select(.id == "prev")) |= (.author_type = "member")' "$test_dir/comments.json" >"$test_dir/mutated.json" ;;
	other-round) jq '(.[] | select(.id == "result-prev-security-23")) |= (.content |= sub("返事の回: prev"; "返事の回: other"))' "$test_dir/comments.json" >"$test_dir/mutated.json" ;;
	other-author) jq '(.[] | select(.id == "result-prev-security-23")) |= (.author_id = "stranger")' "$test_dir/comments.json" >"$test_dir/mutated.json" ;;
	missing-round-line) jq '(.[] | select(.id == "result-prev-security-23")) |= (.content |= sub("返事の回: prev\n"; ""))' "$test_dir/comments.json" >"$test_dir/mutated.json" ;;
	esac
	cp "$test_dir/mutated.json" "$test_dir/comments.json"
	case $case_name in
	agent-not-leader | human) follow "前の回の入力の信頼（${case_name}）" '前の設計の見直しの回がない' ;;
	*) follow "前の回の結果の入力の信頼（${case_name}）" '前の回にロール security の結果がない' ;;
	esac
	confirmed_comments @whole
done
echo 'PASS review-next check: 作者がリーダーでない回、別の回に付いた結果、待つロール以外の作者の結果、返事の回の行がない結果は、前の回の結果に数えず終了 1'

confirmed_comments @whole
printf '%s' "$(request_body "$SQUAD_READ_RANGE_DESIGN_RECHECK")" >"$body_file"
reset_calls
printf 'issue comment list' >"$test_dir/fail"
code=0
out=$(bash "$next" check "$body_file" test-issue 2>"$test_dir/check-err") || code=$?
rm -f "$test_dir/fail"
[[ $code == 2 && -z $out && -s $test_dir/check-err ]] || fail "コメントを読めないとき、何も出さず終了 2 でない: $code $out $(<"$test_dir/check-err")"
echo 'PASS review-next check: タスクのコメントを読めないときは、何も出さず標準エラーに理由を出して終了 2'

run_check "$body_file" test-issue extra
[[ $code == 2 && -z $out && -n $err ]] || fail "引数が 3 つを超えたとき終了 2 でない: $code $out $err"
echo 'PASS review-next check: 引数が 3 つを超えると終了 2'
