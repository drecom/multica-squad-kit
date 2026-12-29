#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"

reset_calls
(cd "$test_dir" && bash "$script" watch test-issue trigger-comment "$a" "$b") >"$test_dir/output"
jq -s '.' "$test_dir/calls.jsonl" >"$test_dir/watch-calls.json"
assert_jq '[.[] | select(.[0:3] == ["issue", "wakeup", "delete"]) | .[4]] == ["old-active", "old-disabled"]' "$test_dir/watch-calls.json"
assert_jq --arg a "$a" --arg b "$b" '
	def value($flag): . as $args | index($flag) as $i | if $i == null then null else $args[$i+1] end;
	[.[] | select(.[0:3] == ["issue", "wakeup", "create"])] as $creates
	| ($creates | length) == 3
	and ([$creates[] | select(value("--event") != null) | value("--filter-agent-id")] == [$a, $b])
	and (all($creates[]; .[3] == "test-issue" and value("--parent") == "trigger-comment"
		and value("--agent-id") == null and value("--mode") == null and value("--on-timeout") == null))
	and (all($creates[] | select(value("--event") != null);
		value("--event") == "task.failed,task.cancelled" and value("--expires-in") == "60m"))
	and ([$creates[] | select(value("--kind") == "at") | value("--after")] == ["60m"])
' "$test_dir/watch-calls.json"
assert_jq -s --arg mark "$mark" 'length == 3 and all(.[];
	(.instruction | startswith($mark + "\n"))
	and (.instruction | contains("squad-review-wait status test-issue")))
	and (.[0:2] | all(.[]; .instruction | contains("--timeout") | not))
	and (.[2].instruction | contains("status test-issue --timeout trigger-comment"))' "$test_dir/instructions.jsonl"
timeout_option=--timeout
while IFS= read -r path; do [[ ! -e $path ]]; done < <(jq -r .path "$test_dir/instructions.jsonl")
echo 'PASS watch: 古い規則だけを削除、ロールごとの once と上限 1 個、返信先と指示ファイルの片付け'

reset_calls
(cd "$test_dir" && bash "$script" watch test-issue trigger-comment --agent-id leader-id "$a" "$b") >"$test_dir/output"
jq -s '.' "$test_dir/calls.jsonl" >"$test_dir/watch-calls.json"
assert_jq '
	def value($flag): . as $args | index($flag) as $i | if $i == null then null else $args[$i+1] end;
	[.[] | select(.[0:3] == ["issue", "wakeup", "create"])] as $creates
	| ($creates | length) == 3 and all($creates[]; value("--agent-id") == "leader-id" and value("--parent") == "trigger-comment")
' "$test_dir/watch-calls.json"
echo 'PASS watch: --agent-id を、ロールごとの規則と上限の規則のすべてに渡す'

reset_calls
bash "$script" unwatch test-issue
assert_jq -s '[.[] | select(.[0:3] == ["issue", "wakeup", "delete"]) | .[4]] == ["old-active", "old-disabled"]' "$test_dir/calls.jsonl"
echo 'PASS unwatch: CI とコンフリクトの規則を保存'

cp "$test_dir/rules.json" "$test_dir/rules.current.json"
former=$(jq -rn '"レビューと E2E の返事の待ちの\u898b\u5f35\u308aで起きました。"')
early_instruction="$mark"$'\n''`squad-review-wait status test-issue --early trigger-comment` を実行し、`leader-review-request.md` の「他のきっかけで起きたとき」に従ってください。'
jq --arg mark "$mark" --arg former "$former" --arg early "$early_instruction" '
	. + [.[0] + {id: "former-early", instruction: $early}]
	| map(.instruction |= if startswith($mark) then $former + ltrimstr($mark) else . end)' "$test_dir/rules.current.json" >"$test_dir/rules.json"
reset_calls
bash "$script" unwatch test-issue
assert_jq -s '[.[] | select(.[0:3] == ["issue", "wakeup", "delete"]) | .[4]] == ["old-active", "old-disabled", "former-early"]' "$test_dir/calls.jsonl"
reset_calls
(cd "$test_dir" && bash "$script" watch test-issue trigger-comment "$a" "$b") >"$test_dir/output"
assert_jq -s '[.[] | select(.[0:3] == ["issue", "wakeup", "delete"]) | .[4]] == ["old-active", "old-disabled", "former-early"]' "$test_dir/calls.jsonl"
assert_jq -s --arg mark "$mark" 'length == 3 and all(.[]; .instruction | startswith($mark + "\n"))' "$test_dir/instructions.jsonl"
cp "$test_dir/rules.current.json" "$test_dir/rules.json"
echo 'PASS watch: 前の文の規則も新しい文の規則と同じに消し、残った 10 分後の予約も消し、新しい規則は新しい文で書く'

reset_calls
for invalid_id in missing-role archived; do
	if bash "$script" watch test-issue trigger-comment "$invalid_id" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
	assert_jq -s 'all(.[]; .[0:3] != ["issue", "wakeup", "delete"])' "$test_dir/calls.jsonl"
done
echo 'PASS watch: 不明なロールでは古い規則を削除せずエラー'

printf 'issue wakeup create' >"$test_dir/fail"
if (cd "$test_dir" && bash "$script" watch test-issue trigger-comment "$b") >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ $(<"$test_dir/error") == 'CLI mock failure' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ -z $(find "$test_dir/tmp" -name 'review-wait-watch.*' -print) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm "$test_dir/fail"
echo 'PASS watch: CLI 失敗を返し、指示ファイルを片付ける'

printf '[]' >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: 回がないので何もしない'
round_comments
printf '[]' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
echo 'PASS status: 回なし、実行なしで上限前'

with_raw raw-review "$a" agent 2 $'## 検証結果\n\n致命的な問題: 進められない。検証環境を起動できなかった。' \
	<"$test_dir/comments.json" | jq '.[-1] |= . + {parent_id: "round", source_task_id: "completed-review"}' >"$test_dir/direct-review.json"
with_raw wrong-thread "$b" agent 3 '✅ qa: 指摘なし' <"$test_dir/direct-review.json" \
	| with_raw status-only "$b" agent 4 '検証を続けています' \
	| with_raw human "$b" member 5 '✅ qa: 指摘なし' \
	| jq '.[-2:] |= map(.parent_id = "round")' >"$test_dir/comments.json"
{
	run_fixture "$a" completed "$((round_ts + 1))" | jq '.id = "completed-review"'
	run_fixture "$b" completed "$((round_ts + 3))" '' other-round
	run_fixture "$b" running "$((round_ts + 4))"
} | jq -s '.' >"$test_dir/runs.json"
recovery_status=$'返事の待ち: 集計できない結果の再報告を頼む\n`squad-review-wait recover test-issue <きっかけのコメント>` を実行する。'
check_status "$recovery_status" --early round
check_status "$recovery_status" --timeout round
check_status $'/note\n返事の待ち: 別の回の監視なので何もしない' --early previous-round
cp "$test_dir/comments.json" "$test_dir/round-comments.json"
jq 'map(if .parent_id == "round" then .parent_id = "trigger-comment" elif .id == "round" then .parent_id = "trigger-comment" else . end)' "$test_dir/round-comments.json" >"$test_dir/comments.json"
check_status "$recovery_status" --early trigger-comment
check_status "$recovery_status" --timeout trigger-comment
check_status $'/note\n返事の待ち: 別の回の監視なので何もしない' --early previous-round
cp "$test_dir/round-comments.json" "$test_dir/comments.json"
echo 'PASS status: きっかけの下に書いた新しい回も、きっかけを目印にした監視で見つけて待つ'
cp "$test_dir/runs.json" "$test_dir/recover-runs.json"
recover_as_leader() { (cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash "$script" recover test-issue trigger-comment); }
reply_run_json() {
	jq --arg trigger "$1" --arg id "$reply_run_id" --argjson ids "${2:-null}" \
		'map(select(.id == "completed-review")) + [(.[-1] | . + {id: $id, trigger_comment_id: $trigger}) | if $ids == null then . else . + {coalesced_comment_ids: $ids} end]' \
		"$test_dir/recover-runs.json" >"$test_dir/runs.json"
	export MULTICA_TASK_ID=$reply_run_id
}
reset_calls
reply_run_json other-trigger
status=0
recover_as_leader >"$test_dir/recover-output" 2>"$test_dir/recover-error" || status=$?
[[ $status == 5 && $(<"$test_dir/recover-output") == '返信先: 合わない 親: trigger-comment きっかけ: other-trigger まとめて届いた: なし' && ! -s $test_dir/posted.jsonl && ! -s $test_dir/instructions.jsonl && $(list_count) == 0 && -z $(slept) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS recover: 親が今の実行のきっかけと合わなければ、監視も投稿もせず終了 5 で合わない行を出す'

for spec in 'trigger-comment|' 'other-trigger|["trigger-comment"]'; do
	reset_calls
	reply_run_json "${spec%%|*}" "${spec#*|}"
	[[ $(recover_as_leader) == '再報告の依頼: posted-1' && $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS recover: 親がきっかけかまとめて届いたコメントなら、今までどおり再報告を頼む'

reset_calls
unset MULTICA_TASK_ID
cp "$test_dir/recover-runs.json" "$test_dir/runs.json"
reject_reply
status=0
recover_as_leader >"$test_dir/recover-output" 2>"$test_dir/recover-error" || status=$?
[[ $status == 5 && $(<"$test_dir/recover-output") == "返信先: 拒否 親: trigger-comment 示された親: $reply_uuid" && ! -s $test_dir/posted.jsonl && $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(jq -s length "$test_dir/instructions.jsonl") -ge 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm -f "$test_dir/reject-add"
[[ $(recover_as_leader) == '再報告の依頼: posted-1' && $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS recover: 監視を置いたあとの拒否は終了 5 で拒否の行を出し、やり直しで依頼を投稿する'
reset_calls
cp "$test_dir/recover-runs.json" "$test_dir/runs.json"

if bash "$script" recover test-issue trigger-comment >"$test_dir/recover-output" 2>"$test_dir/recover-error"; then exit 1; fi
[[ ! -s $test_dir/posted.jsonl ]]
(
	cd "$test_dir"
	MULTICA_AGENT_ID=orchestrator bash "$script" recover test-issue trigger-comment
) >"$test_dir/recover-output"
grep -Fxq '再報告の依頼: posted-1' "$test_dir/recover-output"
assert_jq -s --arg role "$a" 'any(.[]; .instruction | contains("--recovery-timeout round " + $role))' "$test_dir/instructions.jsonl"
assert_jq -s --arg role "$a" '
	length == 1 and (.[0] | (.args | index("--idempotency-key") as $index
		| $index != null and .[$index+1] == ("squad-review-recover-round-" + $role)
			and .[5] == "trigger-comment")
	and (.body | contains("mention://agent/" + $role)
		and contains("レビュー結果の再報告: round " + $role)
		and contains("raw-review") and contains("squad-review-wait report test-issue")))
' "$test_dir/posted.jsonl"
with_raw requested orchestrator agent 6 "レビュー結果の再報告: round $a" <"$test_dir/comments.json" \
	| jq '.[-1].parent_id = "trigger-comment"' >"$test_dir/requested.json"
cp "$test_dir/requested.json" "$test_dir/comments.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
[[ $(bash "$script" status test-issue --timeout round) != *'squad-review-wait recover'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
check_status $'返事の待ち: 再報告でも正式な結果が届いていません（回 round）\n- demo-code-reviewer-test（再報告の依頼 requested、実行 なし）: 実行なし' --recovery-timeout round "$a"
run_fixture "$a" failed "$((round_ts + 7))" '利用上限' requested | jq -s 'map(.id = "failed-recovery")' >"$test_dir/runs.json"
check_status $'返事の待ち: 再報告でも正式な結果が届いていません（回 round）\n- demo-code-reviewer-test（再報告の依頼 requested、実行 failed-recovery）: failed（利用上限）'
[[ $(bash "$script" recover test-issue trigger-comment) == $'再報告を頼まない: demo-code-reviewer-test は依頼済み（依頼 requested）\n再報告を頼まない: demo-qa-test の実行が終わっていない' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
with_result accepted "$a" 7 <"$test_dir/direct-review.json" >"$test_dir/comments.json"
[[ $(bash "$script" recover test-issue trigger-comment) == $'再報告を頼まない: demo-qa-test の実行が終わっていない\n再報告を頼まない: demo-code-reviewer-test の実行が終わっていない' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]]

reset_calls
{ with_result accepted-b "$b" 4 <"$test_dir/requested.json"; } >"$test_dir/comments.1.json"
with_raw accepted-a "$a" agent 7 $'/note\n確認したコミット: abc\n❌ reviewer: 要修正\n設計への指摘: なし\n\n返事の回: round\n' <"$test_dir/comments.1.json" \
	| jq '.[-1].parent_id = "requested"' >"$test_dir/comments.2.json"
with_raw deciding "$a" agent 8 $'/note\n返事の待ち: 次の依頼を決めます\n世代: requested' <"$test_dir/comments.2.json" \
	| jq '.[-1] |= . + {id: "posted-2", parent_id: "requested"}' >"$test_dir/comments.json"
printf '%s\n' '確認したコミット: abc' '❌ reviewer: 要修正' '設計への指摘: なし' >"$test_dir/recovered-result.md"
MULTICA_AGENT_ID="$a" bash "$script" report test-issue requested "$test_dir/recovered-result.md"
assert_jq -s 'length == 2 and all(.[]; .args[5] == "requested") and (.[0].body | endswith("返事の回: round\n"))' \
	"$test_dir/posted.jsonl"
grep -Fxq 'decide test-issue round' "$test_dir/decide-calls"
[[ $(MULTICA_AGENT_ID="$a" bash "$script" report test-issue requested "$test_dir/recovered-result.md") == '返事の待ち: この回の結果は保存済みです。' ]]
assert_jq -s 'length == 2' "$test_dir/posted.jsonl"
with_result accepted "$a" 7 <"$test_dir/direct-review.json" \
	| with_raw ordinary-qa "$b" agent 8 '✅ qa: 指摘なし' \
	| jq '.[-1].parent_id = "round"' >"$test_dir/comments.json"
{
	run_fixture "$b" completed "$((round_ts + 5))"
	run_fixture "$b" running "$((round_ts + 6))"
} | jq -s '.' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない' --early round
run_fixture "$b" completed "$((round_ts + 6))" '' other-round | jq -s '.' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない' --early round
run_fixture "$b" completed "$((round_ts + 6))" '' other-comment \
	| jq -s 'map(. + {id: "silent-run", delivered_comment_ids: ["round"]})' >"$test_dir/runs.json"
check_status "$recovery_status" --timeout round
(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash "$script" recover test-issue trigger-comment)
assert_jq -s '.[-1].body | contains("実行 silent-run は終わりましたが")' "$test_dir/posted.jsonl"
reset_calls
with_raw late-b "$b" agent 10 $'/note\n確認したコミット: abc\n✅ qa: 指摘なし\n設計への指摘: なし\n\n返事の回: round\n' <"$test_dir/comments.json" >"$test_dir/comments.2.json"
(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash "$script" recover test-issue trigger-comment)
[[ ! -s $test_dir/posted.jsonl && $(slept) == 10 ]]
reset_calls
round_comments
echo 'PASS status: 同じ回で未集計のロールに一度だけ再報告を頼み、集計済みのロールは呼ばない'

for state in failed cancelled; do
	run_fixture "$a" "$state" "$((round_ts + 1))" '利用上限' | jq -s '.' >"$test_dir/runs.json"
	check_status "返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す"$'\n'"- demo-code-reviewer-test: ${state}（利用上限）"$'\n- demo-qa-test: 実行なし\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
done
echo 'PASS status: 失敗・取り消しは 1 回だけ頼み直す、ロールの名前・理由・実行なしを表示'

for state in failed cancelled; do
	{
		run_fixture "$a" "$state" "$((round_ts + 1))" '利用上限'
		run_fixture "$a" failed "$((round_ts + 2))" '再実行も失敗'
	} | jq -s 'reverse' >"$test_dir/runs.json"
	check_status "返事の待ち: 頼み直しても失敗しました。致命的な問題（進められない）で止まる"$'\n- demo-code-reviewer-test: failed（再実行も失敗）\n- demo-qa-test: 実行なし'
done
echo 'PASS status: 同じロールが同じ回で 2 度失敗・取り消しになったら致命的な問題（進められない）で止める'

{
	run_fixture "$a" failed "$((round_ts - 60))" '' previous-round
	run_fixture "$a" failed "$((round_ts + 1))" '利用上限'
} | jq -s 'reverse' >"$test_dir/runs.json"
check_status "返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す"$'\n- demo-code-reviewer-test: failed（利用上限）\n- demo-qa-test: 実行なし\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
echo 'PASS status: 前の回の失敗は頼み直しの数に入れない'

{
	run_fixture "$a" failed "$((round_ts + 1))" '利用上限'
	run_fixture "$a" failed "$((round_ts + 2))" '別のコメントでの失敗' other-comment
} | jq -s 'reverse' >"$test_dir/runs.json"
check_status "返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す"$'\n- demo-code-reviewer-test: failed（利用上限）\n- demo-qa-test: 実行なし\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
echo 'PASS status: 別のきっかけの失敗は、頼み直しても失敗した数に入れない'

jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 1))" '$ts | todateiso8601')" '. + [
	$comment[0] + {id: "retry-1", parent_id: "round", author_type: "agent", author_id: "orchestrator", created_at: $time, content: "頼み直し"}
]' "$test_dir/comments.json" >"$test_dir/partial.json"
cp "$test_dir/partial.json" "$test_dir/comments.json"
{
	run_fixture "$a" failed "$((round_ts + 1))" '利用上限'
	run_fixture "$a" failed "$((round_ts + 2))" '再実行も失敗' retry-1
} | jq -s 'reverse' >"$test_dir/runs.json"
check_status "返事の待ち: 頼み直しても失敗しました。致命的な問題（進められない）で止まる"$'\n- demo-code-reviewer-test: failed（再実行も失敗）\n- demo-qa-test: 実行なし'
round_comments
echo 'PASS status: 依頼への返信の頼み直しの失敗は数える'

{
	run_fixture "$a" failed "$((round_ts + 1))"
	run_fixture "$a" queued "$((round_ts + 2))"
	run_fixture "$b" running "$((round_ts + 1))"
} | jq -s 'reverse' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
echo 'PASS status: 自動再試行の最新の待ち・実行中では何もしない'

{
	run_fixture "$a" failed "$((round_ts - 60))" '' previous-round
	run_fixture "$b" cancelled "$round_ts" '' previous-round | jq '.created_at |= sub("Z$"; ".100+00:00")'
} | jq -s '.' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
echo 'PASS status: 前の回の失敗と同じ秒の過去の取り消しを除外'

round_ts=$((now - 3660))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
round_comments
run_fixture "$b" running "$((round_ts + 1))" | jq -s '.' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 回から 61 分たっても返っていないロールがいます\n- demo-code-reviewer-test: 実行なし\n- demo-qa-test: running'
echo 'PASS status: 60 分の上限では /note でロールと実行状態を記録'

run_fixture "$b" failed "$((round_ts + 1))" | jq -s '.' >"$test_dir/runs.json"
check_status $'返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す\n- demo-code-reviewer-test: 実行なし\n- demo-qa-test: failed\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
echo 'PASS status: 上限を過ぎても失敗は 1 回だけ頼み直す'

after=$(jq -nr --argjson ts "$((round_ts + 2))" '$ts | todateiso8601')
{
	run_fixture "$a" failed "$((round_ts + 1))"
	run_fixture "$b" running "$((round_ts + 1))"
} | jq -s '.' >"$test_dir/runs.json"
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --arg time "$after" '. + [
	$comment[0] + {id: "added-1", author_type: "agent", author_id: $a, created_at: $time, content: "/note\nreview result\n返事の回: round"}
]' "$test_dir/comments.json" >"$test_dir/partial.json"
cp "$test_dir/partial.json" "$test_dir/comments.json"
check_status $'/note\n返事の待ち: 回から 61 分たっても返っていないロールがいます\n- demo-qa-test: running'
echo 'PASS status: 返したロールの失敗を除き、未返答のロールだけを記録'

jq --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --arg b "$b" --arg time "$after" '. + [
	$comment[0] + {id: "added-2", author_type: "agent", author_id: $a, created_at: $time, content: "/note\nreview result\n返事の回: round"},
	$comment[0] + {id: "added-3", author_type: "agent", author_id: $b, created_at: $time, content: "/note\nqa result\n返事の回: round"}
]' "$test_dir/comments.json" >"$test_dir/returned.json"
cp "$test_dir/returned.json" "$test_dir/comments.json"
check_status $'返事の待ち: 返事がそろっていて、まだ次へ回していない'
check_status $'返事の待ち: 返事がそろっていて、まだ次へ回していない' --timeout
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$after" '. + [$comment[0] + {id: "added-4", author_type: "agent", author_id: "orchestrator", created_at: $time, content: "返事がそろいました。"}]' \
	"$test_dir/comments.json" >"$test_dir/ready.json"
cp "$test_dir/ready.json" "$test_dir/comments.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 全員が返して記録がなければ、知らせの有無を問わず proceed へ進む'

reset_calls
round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
round_comments
with_raw saved "$a" agent 5 $'/note\n以前の結果\n返事の回: 未定（読めない依頼 round）' <"$test_dir/comments.json" \
	| with_claim_only nomination "$a" 6 round squad-test \
	| with_raw notice "$a" agent 7 $'[@squad](mention://squad/squad-test) 返事がそろいました。\n読めない制御記録: round 3 行目: 行頭の空白\n保存した結果: saved' \
	>"$test_dir/edited-round.json"
jq '.[0].content += "\n  読む範囲: 全部読む"' "$test_dir/edited-round.json" >"$test_dir/comments.json"
printf '[]' >"$test_dir/runs.json"
output=$(bash "$script" status test-issue 2>"$test_dir/status-err")
[[ $(without_reply_list "$output") == $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない' && $(<"$test_dir/status-err") == *'数えない行: round 3 行目: 行頭の空白か書式文字'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }

cp "$test_dir/edited-round.json" "$test_dir/comments.json"
printf '[]' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 待つ上限に達しても返っていないロールがいます\n- demo-code-reviewer-test: 実行なし\n- demo-qa-test: 実行なし' --timeout
[[ $(bash "$script" proceed test-issue notice) == $'/note\n返事の待ち: 返っていないロールがいるので何もしない' ]]
[[ ! -s $test_dir/posted.jsonl ]]

with_result new-a "$a" 8 <"$test_dir/edited-round.json" >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: 待つ上限に達しても返っていないロールがいます\n- demo-qa-test: 実行なし' --timeout
with_result new-b "$b" 9 <"$test_dir/comments.json" >"$test_dir/edited-round.json"
cp "$test_dir/edited-round.json" "$test_dir/comments.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 依頼をその場で直した回は、回に付けずに保存した結果・名乗り・読めない知らせを数えず、新しい返事を待つ'

round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
round_comments
for state in failed cancelled; do
	run_fixture "$a" "$state" "$round_ts" '利用上限' | jq -s 'map(. + {trigger_comment_id: "round"})' >"$test_dir/runs.json"
	check_status "返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す"$'\n'"- demo-code-reviewer-test: ${state}（利用上限）"$'\n- demo-qa-test: 実行なし\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
done
echo 'PASS status: 依頼と同じ秒に始まった当該実行の失敗・取り消しを検出'

run_fixture "$a" failed "$round_ts" | jq -s 'map(. + {trigger_comment_id: "previous-round"})' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
echo 'PASS status: 同じ秒の前の回の実行を除外'

run_fixture "$a" failed "$((round_ts - 1))" | jq -s 'map(. + {trigger_comment_id: "previous-round", delivered_comment_ids: ["round"]})' >"$test_dir/runs.json"
check_status $'返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す\n- demo-code-reviewer-test: failed\n- demo-qa-test: 実行なし\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
echo 'PASS status: 実行中に届いた依頼コメントとの対応も使用'

round_ts=$((now - 3590))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
round_comments
run_fixture "$b" running "$((round_ts + 1))" | jq -s '.' >"$test_dir/runs.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
check_status $'/note\n返事の待ち: 待つ上限に達しても返っていないロールがいます\n- demo-code-reviewer-test: 実行なし\n- demo-qa-test: running' ${timeout_option:+"$timeout_option"}
echo 'PASS status: 登録とコメントに 10 秒差があっても上限用の起床でロールと状態を記録'

run_fixture "$b" cancelled "$((round_ts + 1))" | jq -s '.' >"$test_dir/runs.json"
check_status $'返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す\n- demo-code-reviewer-test: 実行なし\n- demo-qa-test: cancelled\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。' --timeout
echo 'PASS status: 上限用の起床でも失敗・取り消しは 1 回だけ頼み直す'

jq --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --arg b "$b" --arg time "$(jq -nr --argjson ts "$((round_ts + 2))" '$ts | todateiso8601')" '. + [
 $comment[0] + {id: "added-5", author_type:"agent", author_id:$a, created_at:$time, content:"result\n返事の回: round"},
 $comment[0] + {id: "added-6", author_type:"agent", author_id:$b, created_at:$time, content:"result\n返事の回: round"},
 $comment[0] + {id: "added-7", author_type:"agent", author_id:"orchestrator", created_at:$time, content:"返事がそろいました。"}]' \
	"$test_dir/comments.json" >"$test_dir/ready.json"
cp "$test_dir/ready.json" "$test_dir/comments.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない' --timeout
printf '[]' >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: 回がないので何もしない' --timeout
echo 'PASS status: 上限用の起床でも未処理のそろった回は進み、回なしでは何もしない'

round_comments
printf 'issue runs test-issue' >"$test_dir/fail"
if bash "$script" status test-issue >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ $(<"$test_dir/error") == 'CLI mock failure' && ! -s $test_dir/output ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm "$test_dir/fail"
echo 'PASS status: CLI 失敗では誤った判定を出さずエラー'

round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
both='result:a:r1:5 result:b:r2:6'
printf '[]' >"$test_dir/runs.json"
reset_calls
build_comments $both decide:a:d1:90 >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: スクリプトが次の依頼を決めている'
REVIEW_WAIT_TEST_NOW=$((now + 869)) check_status $'/note\n返事の待ち: スクリプトが次の依頼を決めている'
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
REVIEW_WAIT_DECIDE_MINUTES=1 REVIEW_WAIT_TEST_NOW=$((now + 29)) check_status $'/note\n返事の待ち: スクリプトが次の依頼を決めている'
REVIEW_WAIT_DECIDE_MINUTES=1 REVIEW_WAIT_TEST_NOW=$((now + 30)) check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
[[ ! -s $test_dir/posted.jsonl && $(list_count) == 5 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS status: 決める記録から 15 分たつまでは待ち、15 分で拾い直しに回す（分は REVIEW_WAIT_DECIDE_MINUTES）'

reset_calls
build_comments $both decide:b:d2:100 decide:a:d1:60 >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 839)) check_status $'/note\n返事の待ち: スクリプトが次の依頼を決めている'
REVIEW_WAIT_TEST_NOW=$((now + 840)) check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 決める記録が複数あれば、いちばん早い記録の時刻で測る'

reset_calls
build_comments $both >"$test_dir/comments.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 決める記録がなければ、そろった回は拾い直しに回す'

for later in next:orch:n1:95 claim:orch:c1:95; do
	reset_calls
	build_comments $both decide:a:d1:90 "$later" >"$test_dir/comments.json"
	check_status $'/note\n返事の待ち: 次へ回し済みなので何もしない'
	REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status $'/note\n返事の待ち: 次へ回し済みなので何もしない'
done
reset_calls
build_comments $both next:orch:n1:95 >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: 次へ回し済みなので何もしない'
echo 'PASS status: 前の回で回を指すコメントがあれば、次へ回し済み'

reset_calls
build_comments $both decide:a:d1:90 >"$test_dir/comments.json"
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 95))" '$ts | todateiso8601')" \
	'. + [$comment[0] + {id: "n9", author_type: "agent", author_id: "orchestrator", created_at: $time, content: "次の依頼です。\n前の回: other-round"}]' \
	"$test_dir/comments.json" >"$test_dir/comments.tmp"
mv "$test_dir/comments.tmp" "$test_dir/comments.json"
check_status $'/note\n返事の待ち: スクリプトが次の依頼を決めている'
echo 'PASS status: 別の回を指す前の回では、この回を次へ回し済みにしない'

reset_calls
build_comments result:a:r1:5 decide:a:d1:90 >"$test_dir/comments.json"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
echo 'PASS status: 返っていないロールがいれば、決める記録があっても実行の状態で判定する'

noise=(
	"nr $a agent 95 $(printf '/note\n返事の回: round\n修正の依頼: 直してください\n前の回: round')"
	"nh human-1 member 95 $(printf '修正の依頼: 直してください\n前の回: round')"
	"nb orchestrator agent 95 $(printf '次の依頼です\n前の回: round')"
	"nf orchestrator agent 95 $(printf '```\n修正の依頼: 直してください\n前の回: round\n```')"
	"nf4 orchestrator agent 95 $(printf '````\n```\n修正の依頼: 直してください\n前の回: round\n```\n````')"
	"nc4 orchestrator agent 95 $(printf '````\n```\n返事の待ち: この回を次へ回します\n```\n````')"
	"ni4 orchestrator agent 95 $(printf '```\n    ```\n修正の依頼: 直してください\n前の回: round\n```')"
	"nd4 orchestrator agent 95 $(printf '````\n    ````\n返事の待ち: この回を次へ回します\n````')"
)
for spec in "${noise[@]}"; do
	read -r id who type sec content <<<"${spec%%$'\n'*}"
	body=${spec#"$id $who $type $sec "}
	reset_calls
	build_comments $both decide:a:d1:90 | with_raw "$id" "$who" "$type" "$sec" "$body" >"$test_dir/comments.json"
	REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
done
echo 'PASS status: 結果・人間・種類のない前の回:・囲みだけでは、次へ回し済みにしない'

reset_calls
build_comments $both decide:a:d1:90 \
	| with_raw nq orchestrator agent 95 "$(printf '> 修正の依頼: 直してください\n> 前の回: round')" >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status_noted '返事の待ち: 返事がそろっていて、まだ次へ回していない' '数えない行: nq 1 行目: 引用'
echo 'PASS status: この回を指す引用は数えず、理由を標準エラーに出して判定を続ける'

reset_calls
build_comments $both decide:a:d1:90 \
	| with_raw q2 "$a" agent 101 "$(printf '返事を待つロール: [@review](mention://agent/%s)\n観点: qa（テスト）' "$a")" \
	| with_raw q3 human-1 member 102 "$(printf '返事を待つロール: [@review](mention://agent/%s)' "$a")" >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 作者の違う回の形のコメントを、最新の回として読まない'

reset_calls
build_comments $both decide:a:d1:90 \
	| with_raw q1 orchestrator agent 100 "$(printf '> 返事を待つロール: [@review](mention://agent/%s)' "$a")" >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status_noted '返事の待ち: 返事がそろっていて、まだ次へ回していない' '数えない行: q1 1 行目: 引用'
echo 'PASS status: 最新の回より後の、返事を待つロールの行を引用した候補は数えず、理由を標準エラーに出す'

reset_calls
build_comments $both decide:orch:d1:100 >"$test_dir/comments.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
echo 'PASS status: 返事を待つロールでないロールの決める記録を、15 分の判定に使わない'

quoted_next=$'> 修正の依頼: 直してください\n> 前の回: round'
reset_calls
printf '[]' >"$test_dir/runs.json"
build_comments $both decide:a:d1:90 | with_raw uc orchestrator agent 95 "$quoted_next" >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status_noted '返事の待ち: 返事がそろっていて、まだ次へ回していない' '数えない行: uc 1 行目: 引用'
echo 'PASS status: 着手のない数えない制御記録は、次へ回し済みにしない'

run_fixture "$a" running "$((round_ts + 96))" | jq -s 'map(. + {trigger_comment_id: "uc"})' >"$test_dir/runs.json"
check_status_noted $'/note\n返事の待ち: 次へ回し済みなので何もしない' '数えない行: uc 1 行目: 引用'
echo 'PASS status: 実行の trigger_comment_id に当たる数えない制御記録は、次へ回し済みにする'

run_fixture "$a" running "$((round_ts + 96))" | jq -s 'map(. + {trigger_comment_id: "other", delivered_comment_ids: ["uc"]})' >"$test_dir/runs.json"
check_status_noted $'/note\n返事の待ち: 次へ回し済みなので何もしない' '数えない行: uc 1 行目: 引用'
echo 'PASS status: 実行の delivered_comment_ids に当たる数えない制御記録は、次へ回し済みにする'

printf '[]' >"$test_dir/runs.json"
build_comments $both decide:a:d1:90 \
	| with_raw uc orchestrator agent 95 "$(printf '> 修正の依頼: 直してください\n> 前の回: round\n[@review](mention://agent/%s) お願いします' "$a")" >"$test_dir/comments.json"
check_status_noted $'/note\n返事の待ち: 次へ回し済みなので何もしない' '数えない行: uc 1 行目: 引用'
echo 'PASS status: コードの外にメンションのある数えない制御記録は、次へ回し済みにする'

build_comments $both decide:a:d1:90 \
	| with_raw uc orchestrator agent 95 "$(printf '> 修正の依頼: 直してください\n> 前の回: round\n`[@review](mention://agent/%s)` と書く' "$a")" >"$test_dir/comments.json"
REVIEW_WAIT_TEST_NOW=$((now + 870)) check_status_noted '返事の待ち: 返事がそろっていて、まだ次へ回していない' '数えない行: uc 1 行目: 引用'
echo 'PASS status: コードの中だけのメンションは、着手と数えない'

reset_calls
build_comments $both decide:a:d1:90 >"$test_dir/comments.json"
jq -e 'any(.[]; .author_type == "agent" and has("source_task_id"))' "$test_dir/comments.json" >/dev/null
with_field=$(REVIEW_WAIT_TEST_NOW=$((now + 870)) bash "$script" status test-issue)
jq 'map(del(.source_task_id))' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
jq -e 'any(.[]; .author_type == "agent") and all(.[]; has("source_task_id") | not)' "$test_dir/comments.json" >/dev/null
[[ $(REVIEW_WAIT_TEST_NOW=$((now + 870)) bash "$script" status test-issue) == "$with_field" ]] || { printf '欄のないときの出力が違う\n' >&2; exit 1; }
[[ $(without_reply_list "$with_field") == '返事の待ち: 返事がそろっていて、まだ次へ回していない' ]] || { printf '欄のあるときの出力が想定と違う: %s\n' "$with_field" >&2; exit 1; }
echo 'PASS status: source_task_id のないエージェントのコメントでも、欄のあるときと同じ判定を返す'

reset_calls
round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
jq '.[0].name = "demo-test"' "$test_dir/squads.base.json" >"$test_dir/squads.json"
jq --arg a "$a" '. + [.[] | select(.id == $a) | . + {id: "agent-c", name: "demo-security-reviewer-test"}]' \
	"$test_dir/agents.json" >"$test_dir/agents.tmp" && mv "$test_dir/agents.tmp" "$test_dir/agents.json"
fixture squad-member-list | jq --arg a "$a" --arg b "$b" '. as $base | [$a, $b, "agent-c"] | map($base + {member_id: ., member_type: "agent"})' >"$test_dir/members.json"
printf '[]' >"$test_dir/runs.json"
round_body="返事を待つロール: [@security](mention://agent/agent-c) [@qa](mention://agent/$b) [@review](mention://agent/$a)"$'\n観点: qa（テスト）'
printf '[]' | with_raw round orchestrator agent 0 "$round_body" \
	| with_raw res-sec agent-c agent 5 $'/note\n返事の回: round\n確認したコミット: abc\n❌ demo-security-reviewer-test: 指摘\n設計への指摘: なし' \
	| with_raw res-qa "$b" agent 6 $'/note\n返事の回: round\n確認したコミット: abc' \
	| with_raw hidden "$a" agent 7 $'/note\n```\n返事の回: round\n```' >"$test_dir/mixed.json"
cp "$test_dir/mixed.json" "$test_dir/comments.json"
partial_list=$'返事の一覧:\n- code-reviewer: 返っていない（数えない位置の 返事の回 の行: コメント hidden の 3 行目、囲み）\n- qa: 読めない（欠けた行: マークの行、設計への指摘（あり か なし））、コメント res-qa\n- security-reviewer: ❌、確認したコミット abc、コメント res-sec'
listed() {
	local output
	output=$(bash "$script" status test-issue "$@" 2>"$test_dir/status-err")
	[[ $output == "$expected" ]] || { printf '期待した出力:\n%s\n実際の出力:\n%s\n' "$expected" "$output" >&2; exit 1; }
}
expected=$'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない\n\n'"$partial_list"
listed
expected=$'/note\n返事の待ち: 次へ回し済みなので何もしない\n\n'"$partial_list"
with_raw claimed orchestrator agent 20 $'/note\n返事の待ち: この回を次へ回します' <"$test_dir/mixed.json" >"$test_dir/comments.json"
listed
echo 'PASS status: ❌・読めない・返っていないの混ざった回は、全ロールの一覧を出し、次へ回し済みでも出す'

state=$(squad_cli_control state "$(<"$test_dir/mixed.json")" '["orchestrator"]' null)
jq -e --arg a "$a" --arg b "$b" '
	.unreadable == {($b): {comment: "res-qa", gaps: ["マークの行", "設計への指摘（あり か なし）"]}}
	and (.replies | map({(.role): .state}) | add) == {"agent-c": "read", ($b): "unreadable", ($a): "unreturned"}
	and (.replies[] | select(.role == $a) | .hidden == {comment: "hidden", line: 3, reason: "囲み"})' <<<"$state" >/dev/null \
	|| { printf 'state の replies か unreadable が違う: %s\n' "$state" >&2; exit 1; }
echo 'PASS state: replies にロールごとの状態を、unreadable に読めない返事の欠けた行を出す'

with_raw next orchestrator agent 20 $'/note\n修正の依頼: 直してください\n前の回: round' <"$test_dir/mixed.json" >"$test_dir/comments.json"
expected=$'/note\n返事の待ち: 次へ回し済みなので何もしない'
listed
cp "$test_dir/mixed.json" "$test_dir/comments.json"
expected=$'/note\n返事の待ち: 別の回の監視なので何もしない'
listed --early previous-round
printf '[]' >"$test_dir/comments.json"
expected=$'/note\n返事の待ち: 回がないので何もしない'
listed
echo 'PASS status: 次の依頼を書いた回、ほかの回の監視、回がないときは、一覧を出さない'
