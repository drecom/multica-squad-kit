#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"

round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
both='result:a:r1:5 result:b:r2:6'
own_record='decide:a:posted-2:90'

for read_at in 2 3; do
	for failure in cli json round; do
		reset_calls
		build_comments $both >"$test_dir/comments.json"
		case $failure in
		cli) echo "$read_at" >"$test_dir/fail-list-at" ;;
		json) printf 'invalid json' >"$test_dir/comments.$read_at.json" ;;
		round) jq '.[0].content = null' "$test_dir/comments.json" >"$test_dir/comments.$read_at.json" ;;
		esac
		if bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
		[[ -s $test_dir/error && ! -s $test_dir/output && $(list_count) == "$read_at" && -z $(decide_calls) && -z $(slept) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
		if [[ $failure == cli ]]; then [[ $(<"$test_dir/error") == 'CLI mock comment list failure' ]]; fi
		assert_jq -s --argjson n "$((read_at - 1))" 'length == $n and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
		echo "PASS report: 読み直し ${read_at} 回目の ${failure} 失敗を返し、結果を再投稿せず、決めない"
	done
done

reset_calls
build_comments $both >"$test_dir/comments.json"
echo 2 >"$test_dir/fail-add-at"
if bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ $(<"$test_dir/error") == 'CLI mock comment add failure' && ! -s $test_dir/output && $(list_count) == 2 && -z $(decide_calls) && -z $(slept) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
assert_jq -s 'length == 1 and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
assert_jq -s '[.[] | select(.[0:3] == ["issue", "comment", "add"])] | length == 2' "$test_dir/calls.jsonl"
echo 'PASS report: 決める記録の投稿の失敗を返し、再投稿せず、決めない'

reset_calls
build_comments $both >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments $both $own_record >"$test_dir/comments.json"
echo 3 >"$test_dir/decide-status"
printf '次の依頼を決められません: テスト\n' >"$test_dir/decide-out"
echo 3 >"$test_dir/fail-add-at"
if bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
grep -qxF 'CLI mock comment add failure' "$test_dir/error"
[[ ! -s $test_dir/output && $(decide_calls) == 'decide test-issue round' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
assert_jq -s 'length == 2' "$test_dir/posted.jsonl"
echo 'PASS report: 知らせの投稿の失敗を返し、再投稿しない'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == '返事の待ち: 次に進む' && $(slept) == 20 && $(deleted_rules) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
assert_jq -s 'length == 2 and all(.[]; .args | index("--parent") as $i | .[$i+1] == "watch-trigger")
	and (.[0].body | startswith("返事がそろいました（監視で拾い直しました）。\n\n成果物: 添付 orchestrator-review-stop.txt\n"))
	and (.[0].body | contains("mention://") | not)
	and .[1].body == "/note\n返事の待ち: この回を次へ回します\n"' "$test_dir/posted.jsonl"
echo 'PASS proceed: 知らせがなければ拾い直しの知らせと記録を書き、監視を消して次に進む'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 0 && $(posted_claim_count) == 1 && $(slept) == 20 && $(deleted_rules) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 知らせで起きた実行は、記録だけを書いて次に進む'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == $'/note\n返事の待ち: 回ごと済み' && ! -s $test_dir/posted.jsonl && -z $(slept) && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 記録が残った回では、書かずに回ごと済み'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:9 \
	| with_raw example orchestrator agent 8 "$(printf '````\n```\n/note\n返事の待ち: この回を次へ回します\n```\n````')" >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == '返事の待ち: 次に進む' && $(posted_claim_count) == 1 && $(slept) == 20 && $(deleted_rules) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 4 個の囲みの中の例にある次へ回す記録は数えず、記録を書いて次に進む'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:9 \
	| with_raw example orchestrator agent 8 "$(printf '/note\n```\n    ```\n返事の待ち: この回を次へ回します\n```')" >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == '返事の待ち: 次に進む' && $(posted_claim_count) == 1 && $(slept) == 20 && $(deleted_rules) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 字下げ 4 個の終了風の行のあとの次へ回す記録は数えず、記録を書いて次に進む'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:c0:8 claim:orch:posted-1:9 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == $'/note\n返事の待ち: 回ごと済み' && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 記録が重なったら、早い記録の実行だけが進む'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 claim:orch:zz:8 >"$test_dir/comments.json"
[[ $(bash "$script" proceed test-issue k1) == '返事の待ち: 次に進む' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 claim:orch:a0:8 >"$test_dir/comments.json"
[[ $(bash "$script" proceed test-issue k1) == $'/note\n返事の待ち: 回ごと済み' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 同じ時刻の記録は ID の順'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.json"
if bash "$script" proceed test-issue k1 >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ ! -s $test_dir/output && $(<"$test_dir/error") == *'posted-1'* && $(slept) == '20,20' && $(list_count) == 3 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(posted_claim_count) == 1 && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 記録が 2 回とも見えなければ、ID を添えて失敗する'

reset_calls
build_comments result:a:r1:5 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == $'/note\n返事の待ち: 返っていないロールがいるので何もしない' && ! -s $test_dir/posted.jsonl && -z $(slept) && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
printf '[]' >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == $'/note\n返事の待ち: 回がないので何もしない' && -z $(slept) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 返していないロールがいる回と回なしでは何もしない'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.base.json"
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --arg time "$(jq -nr --argjson ts "$((round_ts + 30))" '$ts | todateiso8601')" \
	'. + [$comment[0] + {id: "round2", author_type: "agent", author_id: "orchestrator", created_at: $time, content: ("返事を待つロール: [@review](mention://agent/" + $a + ")")}]' "$test_dir/comments.base.json" >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == $'/note\n返事の待ち: 新しい回があるので何もしない' && $(deleted_rules) == 0 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 待つ間に新しい回が書かれたら何もしない'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 >"$test_dir/comments.json"
printf 'issue wakeup list' >"$test_dir/fail"
if bash "$script" proceed test-issue k1 >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ ! -s $test_dir/output ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm "$test_dir/fail"
echo 'PASS proceed: CLI 失敗では次に進むと答えずエラー'

reset_calls
build_comments $both decide:a:d1:90 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == $'/note\n返事の待ち: スクリプトが次の依頼を決めている' && ! -s $test_dir/posted.jsonl && -z $(slept) && $(deleted_rules) == 0 && $(list_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
output=$(REVIEW_WAIT_TEST_NOW=$((now + 869)) bash "$script" proceed test-issue watch-trigger)
[[ $output == $'/note\n返事の待ち: スクリプトが次の依頼を決めている' && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 決める記録から 15 分たっていなければ、何も書かずに待つ'

reset_calls
build_comments $both decide:a:d1:90 >"$test_dir/comments.1.json"
build_comments $both decide:a:d1:90 ready:orch:posted-1:91 claim:orch:posted-2:92 >"$test_dir/comments.json"
output=$(REVIEW_WAIT_TEST_NOW=$((now + 870)) bash "$script" proceed test-issue watch-trigger)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 1 && $(posted_claim_count) == 1 && $(posted_decide_count) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 15 分以上たった決める記録は拾い直しを止めず、自分の次へ回す記録だけが数えられる'

reset_calls
build_comments $both decide:a:d1:90 ready:orch:k1:95 >"$test_dir/comments.1.json"
build_comments $both decide:a:d1:90 ready:orch:k1:95 claim:orch:posted-1:96 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue k1)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 0 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 決める記録が新しくても、知らせで起きた実行は次へ回す記録を書いて進む'

reset_calls
build_comments $both decide:a:d1:90 next:orch:n1:95 >"$test_dir/comments.json"
for at in "$now" $((now + 870)); do
	output=$(REVIEW_WAIT_TEST_NOW=$at bash "$script" proceed test-issue watch-trigger)
	[[ $output == $'/note\n返事の待ち: 回ごと済み' && ! -s $test_dir/posted.jsonl && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS proceed: 次の依頼が書かれた回は、何も書かずに回ごと済み'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 | with_raw n-q orchestrator agent 8 $'> 修正の依頼: 直してください\n> 前の回: round' >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 | with_raw n-q orchestrator agent 8 $'> 修正の依頼: 直してください\n> 前の回: round' >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger 2>"$test_dir/error")
[[ $output == '返事の待ち: 次に進む' && $(<"$test_dir/error") == *'数えない行: n-q 1 行目: 引用'* && $(deleted_rules) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認: $(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS proceed: 着手のない引用の前の回: は数えず、理由を標準エラーに出して次に進む'

reset_calls
run_fixture "$a" running "$((round_ts + 9))" | jq -s 'map(. + {trigger_comment_id: "n-q"})' >"$test_dir/runs.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 | with_raw n-q orchestrator agent 8 $'> 修正の依頼: 直してください\n> 前の回: round' >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue watch-trigger 2>"$test_dir/error")
[[ $output == $'/note\n返事の待ち: 回ごと済み' && ! -s $test_dir/posted.jsonl && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認: $output" >&2; exit 1; }
printf '[]' >"$test_dir/runs.json"
echo 'PASS proceed: 実行が始まった数えない制御記録は、次へ回し済みで回ごと済み'

for spec in "r|$a|agent|/note"$'\n'"返事の回: round"$'\n'"前の回: round" \
	"h|human-1|member|修正の依頼: 直してください"$'\n'"前の回: round" \
	"b|orchestrator|agent|次の依頼です"$'\n'"前の回: round"; do
	IFS='|' read -r id who type body <<<"$(printf '%s' "$spec" | tr '\n' '\001')"
	body=$(printf '%s' "$body" | tr '\001' '\n')
	reset_calls
	build_comments result:a:r1:5 result:b:r2:6 | with_raw "n-$id" "$who" "$type" 8 "$body" >"$test_dir/comments.1.json"
	build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 | with_raw "n-$id" "$who" "$type" 8 "$body" >"$test_dir/comments.json"
	output=$(bash "$script" proceed test-issue watch-trigger)
	[[ $output == '返事の待ち: 次に進む' ]] || { echo "回ごと済みにした: $id → $output" >&2; exit 1; }
done
echo 'PASS proceed: 結果・人間・種類のない前の回: だけでは、回ごと済みにしない'

strip_field() { jq 'map(del(.source_task_id))'; }
outputs=()
for strip in no yes; do
	reset_calls
	if [[ $strip == yes ]]; then filter=strip_field; else filter=cat; fi
	build_comments result:a:r1:5 result:b:r2:6 | $filter >"$test_dir/comments.1.json"
	build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 | $filter >"$test_dir/comments.json"
	if [[ $strip == yes ]]; then
		jq -e 'any(.[]; .author_type == "agent") and all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null || { echo '欄を消せていません' >&2; exit 1; }
	else
		jq -e 'any(.[]; .author_type == "agent" and has("source_task_id"))' "$test_dir/comments.json" >/dev/null || { echo '見本に欄がありません' >&2; exit 1; }
	fi
	outputs+=("$(bash "$script" proceed test-issue watch-trigger)")
done
[[ ${outputs[0]} == "${outputs[1]}" && ${outputs[1]} == '返事の待ち: 次に進む' ]] || { echo "欄のないコメントで結果が変わった: ${outputs[*]}" >&2; exit 1; }
echo 'PASS proceed: source_task_id のないエージェントのコメントでも、欄のあるときと同じ結果を返す'

proceed_ready() {
	reset_calls
	build_comments result:a:r1:5 result:b:r2:6 >"$test_dir/comments.1.json"
	build_comments result:a:r1:5 result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 >"$test_dir/comments.json"
}
mismatch_line='返信先: 合わない 親: watch-trigger きっかけ: other-trigger まとめて届いた: なし'

proceed_ready
set_reply_run other-trigger
status=0
bash "$script" proceed test-issue watch-trigger >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == "$mismatch_line" && ! -s $test_dir/posted.jsonl && $(list_count) == 0 && -z $(slept) && $(deleted_rules) == 0 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 親が今の実行のきっかけと合わなければ、何も読まず書かず終了 5 で合わない行を出す'

proceed_ready
set_reply_run other-trigger '["watch-trigger","second-comment"]'
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 1 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
status=0
proceed_ready
set_reply_run other-trigger '["second-comment"]'
bash "$script" proceed test-issue watch-trigger >"$test_dir/output" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == '返信先: 合わない 親: watch-trigger きっかけ: other-trigger まとめて届いた: second-comment' && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: まとめて届いたコメントの ID を親にすれば通り、合わないときはその一覧を出す'

proceed_ready
set_reply_run watch-trigger
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 1 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 親が今の実行のきっかけなら、今までどおり書いて次に進む'

proceed_ready
clear_reply_run
reject_reply
status=0
bash "$script" proceed test-issue watch-trigger >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == "返信先: 拒否 親: watch-trigger 示された親: $reply_uuid" && ! -s $test_dir/posted.jsonl && $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm -f "$test_dir/reject-add"
echo 0 >"$test_dir/list-count"
output=$(bash "$script" proceed test-issue watch-trigger)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 1 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 最初の投稿の拒否は終了 5 で拒否の行を出し、やり直しで書いて次に進む'

proceed_ready
reject_reply
echo 2 >"$test_dir/reject-add-at"
status=0
bash "$script" proceed test-issue watch-trigger >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && $(posted_ready_count) == 1 && $(posted_claim_count) == 0 && $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(<"$test_dir/output") != *'返信先:'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS proceed: 最初の投稿のあとの拒否は終了 5 にせず、失敗として返す'

reset_calls
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 result:b:r2:6 ready:orch:k1:7 claim:orch:posted-1:8 >"$test_dir/comments.json"
reject_reply
status=0
bash "$script" proceed test-issue k1 >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == "返信先: 拒否 親: k1 示された親: $reply_uuid" && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm -f "$test_dir/reject-add"
echo 'PASS proceed: 知らせが済んでいて記録が最初の投稿のときも、その拒否は終了 5'

for kind in line noline; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	echo 5 >"$test_dir/decide-status"
	case $kind in
	line) printf '返信先: 合わない 親: round きっかけ: other まとめて届いた: なし\n' >"$test_dir/decide-out" ;;
	noline) printf '経過\n' >"$test_dir/decide-out" ;;
	esac
	bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output"
	if [[ $kind == line ]]; then
		jq -s -e '.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: 返信先: 合わない 親: round きっかけ: other まとめて届いた: なし\n\n")' "$test_dir/posted.jsonl" >/dev/null
	else
		jq -s -e '.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: squad-review-next decide が 5 で終わった\n\n")' "$test_dir/posted.jsonl" >/dev/null
	fi
done
echo 'PASS report: 決める実行が終了 5 で返ったら、返信先の行を理由に知らせを書き、report は終了 5 にならない'
clear_reply_run
