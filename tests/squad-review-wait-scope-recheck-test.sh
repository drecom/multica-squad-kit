#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

fail() { printf '%s\n' "$*" >&2; exit 1; }

recheck=$SQUAD_READ_RANGE_DESIGN_RECHECK
design=$SQUAD_READ_RANGE_DESIGN
version=0123456789ab
newer=fedcba987654
older=aaaaaaaaaaaa
all_whole="設計を読んだ範囲: 全体 ${version}"
all_diff="設計を読んだ範囲: 差分 ${older}..${version}"
all_both="設計を読んだ範囲: 差分と全体 ${older}..${version}"
mismatch_line="設計を読んだ範囲: $(printf '\xe7\x89\x88')が違う ${version}"
unreadable_line='設計を読んだ範囲: 読めない'
roles="返事を待つロール: [@principal](mention://agent/principal) [@review](mention://agent/$a) [@security](mention://agent/security)"
role_ids=(principal "$a" security)
follow='読む範囲: 従う'
refuse() { printf '読む範囲: 従わない（%s）' "$1"; }
lacking() { echo "前の回のロール $1 の結果に確認した設計の版がない"; }

run_scope() {
	local expect=$1 want=$2 role=$3 request=$4 code=0 output
	reset_calls
	output=$(MULTICA_AGENT_ID=$role bash "$script" scope test-issue "$request" 2>"$test_dir/error") || code=$?
	if [[ $code != "$expect" || $output != "$want" ]]; then
		printf '終了 %s・出力「%s」を期待したが、終了 %s・出力「%s」（標準エラー: %s）\n' "$expect" "$want" "$code" "$output" "$(<"$test_dir/error")" >&2
		exit 1
	fi
	[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && -z $(<"$test_dir/sleeps.log") ]] \
		|| fail 'scope が何かを書いた'
}

previous_request() {
	printf '見直しの種類: 設計の見直し\n設計の版: %s\n%s\n%s' "$1" "$roles" "$design"
}
current_request() {
	printf '見直しの種類: %s\n設計の版: %s\n%s\n%s' "${3:-設計の見直し}" "$1" "${4-$roles}" "$2"
}
result_body() {
	printf '返事の回: %s\n確認したコミット: abc1234\n❌ %s: 指摘がある\n設計への指摘: あり' "$1" "$2"
	[[ -z ${3-} ]] || printf '\n%s' "$3"
}
add_results() {
	local out=$1 round=$2 sec=$3 who line
	shift 3
	case ${1-} in
	@whole) set -- "$all_whole" "$all_whole" "$all_whole" ;;
	@none) set -- - - - ;;
	esac
	for who in "${role_ids[@]}"; do
		line=${1-}
		shift || true
		sec=$((sec + 1))
		[[ $line != - ]] || continue
		out=$(with_raw "result-${round}-${who}" "$who" agent "$sec" "$(result_body "$round" "$who" "$line")" <<<"$out")
	done
	printf '%s' "$out"
}
put() {
	local request=$1
	shift
	local out
	out=$(with_raw prev orchestrator agent 10 "$(previous_request "$version")" <<<'[]')
	out=$(add_results "$out" prev 10 "$@")
	printf '%s' "$(with_raw now orchestrator agent 100 "$request" <<<"$out")" >"$test_dir/comments.json"
}
now=$(current_request "$newer" "$recheck")

put "$now" "$all_whole" "$all_diff" "$all_both"
for role in principal "$a" security; do
	run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$role" now
done
put "$now" "$all_diff" "$all_diff" "$all_diff"
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
echo 'PASS scope: 再確認の行は、待つロールのすべての前の結果に確認した設計の版があれば従い、前の依頼の設計の版を前の設計の版として出す（今の依頼の設計の版は写さない）'

put "$now" "$all_whole" "$all_whole" -
for role in principal "$a" security; do
	run_scope 1 "$(refuse '前の回にロール security の結果がない')" "$role" now
done
put "$now" - "$all_whole" "$all_whole"
run_scope 1 "$(refuse '前の回にロール principal の結果がない')" "$a" now
put "$now" @none
run_scope 1 "$(refuse '前の回にロール principal の結果がない')" security now
echo 'PASS scope: 実行しているロール以外の結果が前の回に欠けていても、再確認の行は従わない'

put "$now" "$all_whole" "$mismatch_line" "$all_whole"
run_scope 1 "$(refuse "$(lacking "$a")")" principal now
run_scope 1 "$(refuse "$(lacking "$a")")" "$a" now
put "$now" "$all_whole" "$unreadable_line" "$all_whole"
run_scope 1 "$(refuse "$(lacking "$a")")" principal now
run_scope 1 "$(refuse "$(lacking "$a")")" "$a" now
put "$now" "$all_whole" "$all_whole" ""
run_scope 1 "$(refuse "$(lacking security)")" principal now
put "$now" "設計を読んだ範囲: 全体 ffffffffffff" "$all_whole" "$all_whole"
run_scope 1 "$(refuse "$(lacking principal)")" security now
put "$now" "$all_whole" "$all_whole" "設計を読んだ範囲: 差分と全体 ${older}..ffffffffffff"
run_scope 1 "$(refuse "$(lacking security)")" principal now
put "$now" "$all_whole" "$all_whole" "$all_whole"$'\n'"$all_whole"
run_scope 1 "$(refuse "$(lacking security)")" principal now
put "$now" "$all_whole" "$all_whole" "$all_whole"$'\n'"$mismatch_line"
run_scope 1 "$(refuse "$(lacking security)")" "$a" now
for wrong in "設計を読んだ範囲: ${version}" "設計を読んだ範囲: 全体 ${older}..${version}" "設計を読んだ範囲: 差分 ${version}" "設計を読んだ範囲: 全体 0123456789AB" "設計を読んだ範囲: 全体 ${version}（理由）"; do
	put "$now" "$all_whole" "$wrong" "$all_whole"
	run_scope 1 "$(refuse "$(lacking "$a")")" principal now
done
put "$now" "$all_whole" "$all_whole" "  $all_whole"
run_scope 1 "$(refuse "$(lacking security)")" principal now
echo 'PASS scope: 確認した設計の版がない前の結果（確認できなかったとの行・読めないの行・行なし・バージョンの不一致・2 つ以上・形の違い・字下げ）が 1 ロールでもあれば従わない'

previous_without=$(previous_request "$version" | grep -v '^設計の版:')
for variant in "$previous_without" "$(previous_request "$version" | sed 's/^設計の版:.*/設計の版: 0123456789AB/')" "$(previous_request "$version"; printf '\n設計の版: %s' "$older")"; do
	out=$(with_raw prev orchestrator agent 10 "$variant" <<<'[]')
	out=$(add_results "$out" prev 10 @whole)
	printf '%s' "$(with_raw now orchestrator agent 100 "$now" <<<"$out")" >"$test_dir/comments.json"
	run_scope 1 "$(refuse '前の回の依頼に設計の版の行がない')" "$a" now
done
printf '%s' "$(with_raw now orchestrator agent 100 "$now" <<<'[]')" >"$test_dir/comments.json"
run_scope 1 "$(refuse '前の設計の見直しの回がない')" "$a" now
echo 'PASS scope: 前の回がないか、前の回の依頼に列 0 の 12 桁の設計の版の行がちょうど 1 つなければ従わない'

put "$(current_request "$newer" "$recheck" 設計の見直し "$roles"$'\n'"代わりのロール: principal $a")" @whole
run_scope 1 "$(refuse '代わりのロールの行がある')" "$a" now
put "$now" @whole
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 50))" '$ts | todateiso8601')" \
	'. + [$comment[0] + {id: "swap", author_type: "agent", author_id: "orchestrator", parent_id: "prev", created_at: $time, content: "代わりのロール: security principal"}]' \
	"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 1 "$(refuse '代わりのロールの行がある')" "$a" now
put "$now" @whole
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 120))" '$ts | todateiso8601')" \
	'. + [$comment[0] + {id: "swap-now", author_type: "agent", author_id: "orchestrator", parent_id: "now", created_at: $time, content: "代わりのロール: security principal"}]' \
	"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 1 "$(refuse '代わりのロールの行がある')" "$a" now
for swapped in "principal $a" 'qa performance'; do
	out=$(with_raw prev orchestrator agent 10 "$(previous_request "$version")"$'\n'"代わりのロール: ${swapped}" <<<'[]')
	out=$(add_results "$out" prev 10 @whole)
	printf '%s' "$(with_raw now orchestrator agent 100 "$now" <<<"$out")" >"$test_dir/comments.json"
	run_scope 1 "$(refuse '代わりのロールの行がある')" "$a" now
done
echo 'PASS scope: この依頼か前の回に代わりのロールの行があれば従わない'

put "$now" @whole
run_scope 1 "$(refuse '待つロールにいない')" other-agent now
run_scope 1 "$(refuse '待つロールにいない')" orchestrator now
put "$(current_request "$newer" "$recheck" '設計と PR の見直し')" @whole
run_scope 1 "$(refuse '行の文が違う')" "$a" now
put "$(printf '観点: qa（テスト）\n設計の版: %s\n%s\n%s' "$newer" "$roles" "$recheck")" @whole
run_scope 1 "$(refuse '行の文が違う')" "$a" now
put "$(current_request "$newer" "$recheck"$'\n'"$recheck")" @whole
run_scope 1 "$(refuse '行が 2 つ以上ある')" "$a" now
put "$(current_request "$newer" "$recheck"$'\n'"$design")" @whole
run_scope 1 "$(refuse '行が 2 つ以上ある')" "$a" now
put "$(current_request "$newer" "${recheck}。")" @whole
run_scope 1 "$(refuse '行の文が違う')" "$a" now
echo 'PASS scope: 待つロールにいないロール・設計と PR の見直し・レビューの依頼・2 つ以上の行・文の違いは、今までどおりの理由で従わない'

for line in "$design" "$SQUAD_READ_RANGE_DIAGNOSE_DESIGN"; do
	for kind in 設計の見直し '設計と PR の見直し'; do
		put "$(current_request "$newer" "$line" "$kind")" @none
		run_scope 0 "$follow" "$a" now
		printf '[]' >"$test_dir/comments.json"
		put "$(current_request "$newer" "$line" "$kind")" "$all_whole" "$mismatch_line" -
		run_scope 0 "$follow" principal now
	done
done
echo 'PASS scope: 今の設計の見直しの行は、前の回がそろわなくても今までどおり従い、前の設計の版を出さない'

two_rounds() {
	local out
	out=$(with_raw prev orchestrator agent 10 "$(previous_request "$1")" <<<'[]')
	out=$(add_results "$out" prev 10 "$2")
	out=$(with_raw prev2 orchestrator agent 40 "$(previous_request "$3")" <<<"$out")
	out=$(add_results "$out" prev2 40 "$4")
	printf '%s' "$(with_raw now orchestrator agent 100 "$now" <<<"$out")" >"$test_dir/comments.json"
}
two_rounds "$version" @whole "$newer" @none
run_scope 1 "$(refuse '前の回にロール principal の結果がない')" "$a" now

two_rounds "$older" @none "$version" @whole
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
echo 'PASS scope: 前の回は、この依頼より前で最も新しい設計の見直しの回で、その前の回の結果は見ない'

put "$now" @whole
with_raw later orchestrator agent 200 "$(previous_request "$newer")" <"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
echo 'PASS scope: この依頼より後の設計の見直しの回は、前の回に数えない'

jq '. + [.[0] + {id: "squad-other", name: "other-squad", leader_id: "other-leader"}]' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
their_whole="設計を読んだ範囲: 全体 ${older}"
mixed() {
	local request_author=$1 first=$2 second=$3 out='[]' sec=10 spec who round_version
	for spec in "$first" "$second"; do
		who=${spec%%:*}
		case $who in
		orchestrator) round_version=$version ;;
		*) round_version=$older ;;
		esac
		out=$(with_raw "$who" "$who" agent "$sec" "$(previous_request "$round_version")" <<<"$out")
		case ${spec#*:} in
		whole) out=$(add_results "$out" "$who" "$sec" "設計を読んだ範囲: 全体 ${round_version}" "設計を読んだ範囲: 全体 ${round_version}" "設計を読んだ範囲: 全体 ${round_version}") ;;
		none) out=$(add_results "$out" "$who" "$sec" @none) ;;
		esac
		sec=$((sec + 30))
	done
	printf '%s' "$(with_raw now "$request_author" agent 100 "$now" <<<"$out")" >"$test_dir/comments.json"
}
only_theirs() {
	local out
	out=$(with_raw other-leader other-leader agent 10 "$(previous_request "$older")" <<<'[]')
	out=$(add_results "$out" other-leader 10 "$their_whole" "$their_whole" "$their_whole")
	printf '%s' "$(with_raw now orchestrator agent 100 "$now" <<<"$out")" >"$test_dir/comments.json"
}
mixed orchestrator orchestrator:whole other-leader:none
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
mixed orchestrator orchestrator:none other-leader:whole
run_scope 1 "$(refuse '前の回にロール principal の結果がない')" "$a" now
only_theirs
run_scope 1 "$(refuse '前の設計の見直しの回がない')" "$a" now
mixed other-leader other-leader:whole orchestrator:whole
run_scope 0 "$follow"$'\n'"前の設計の版: ${older}" "$a" now
mixed other-leader other-leader:none orchestrator:whole
run_scope 1 "$(refuse '前の回にロール principal の結果がない')" "$a" now
echo 'PASS scope: 2 つのスクワッドのリーダーの回が混じるタスクでは、依頼と同じリーダーの最新の回だけを前の回にする'

mixed orchestrator orchestrator:whole other-leader:whole
jq 'map(select(.id != "now"))' "$test_dir/comments.json" >"$test_dir/comments.next.json"
review_round="$roles"$'\n観点: qa（テスト）\n'"$SQUAD_READ_RANGE_REVIEW"
with_raw now orchestrator agent 100 "$review_round" <"$test_dir/comments.next.json" \
	| with_raw decide-a "$a" agent 110 '返事の待ち: 次の依頼を決めます' \
	| with_raw retry "$a" agent 120 $'コミットが合わず頼み直すロール: [@review]\n前の回: now\n'"$now" >"$test_dir/comments.json"
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" retry
echo 'PASS scope: 作者がリーダーでない頼み直しの依頼は、前の回: をたどって着いたリーダーの回を前の回にする'

put "$now" @whole
run_usage() {
	local code=0 output
	output=$("$@" 2>"$test_dir/error") || code=$?
	[[ $code == 2 && -z $output && -s $test_dir/error ]] || fail "終了 2・標準出力なし・標準エラーあり を期待したが、終了 ${code}・出力「${output}」"
}
echo 'issue comment list' >"$test_dir/fail"
run_usage env MULTICA_AGENT_ID="$a" bash "$script" scope test-issue now
rm -f "$test_dir/fail"
run_scope 0 "$follow"$'\n'"前の設計の版: ${version}" "$a" now
echo 'PASS scope: コメントを読めないときは終了 2 で何も出さない'
