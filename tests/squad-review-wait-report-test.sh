#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"
cat >"$test_dir/monitor/squad-pr-watch" <<'EOF'
#!/usr/bin/env bash
dir=$REVIEW_WAIT_TEST_DIR
printf '%s\n' "$*" >>"$dir/fold-calls"
jq -s length "$dir/posted.jsonl" >>"$dir/fold-posted-at"
[[ ! -f $dir/fail-fold ]] || exit 1
echo '畳んだ古い結果: 1 件'
EOF

round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
both='result:a:r1:5 result:b:r2:6'
own_record='decide:a:posted-2:90'

reset_calls
build_comments result:a:r1:5 plain-result:b:r2:6 >"$test_dir/comments.json"
printf '[]' >"$test_dir/runs.json"
check_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'
[[ ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS status: /note 付きとふつうのコメントで返した回も、知らせがなければ拾い直す'

reset_calls
build_comments result:a:r1:5 plain-result:b:r2:6 >"$test_dir/comments.1.json"
build_comments result:a:r1:5 plain-result:b:r2:6 ready:orch:posted-1:90 claim:orch:posted-2:91 >"$test_dir/comments.json"
output=$(bash "$script" proceed test-issue r2)
[[ $output == '返事の待ち: 次に進む' && $(posted_ready_count) == 1 && $(posted_claim_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
assert_jq -s 'length == 2 and (.[0].body | startswith("返事がそろいました（監視で拾い直しました）。\n"))' "$test_dir/posted.jsonl"
echo 'PASS proceed: /note 付きとふつうのコメントの回を拾い直し、知らせを 1 つ書いて次に進む'

reset_calls
build_comments result:a:r1:5 >"$test_dir/comments.json"
for state in failed cancelled; do
	{
		run_fixture "$a" completed "$round_ts"
		run_fixture "$b" "$state" "$round_ts" '利用上限'
	} | jq -s 'map(. + {trigger_comment_id: "round"})' >"$test_dir/runs.json"
	check_status $'返事の待ち: 集計できない結果の再報告を頼む\n`squad-review-wait recover test-issue <きっかけのコメント>` を実行する。\n'"返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す"$'\n'"- demo-qa-test: ${state}（利用上限）"$'\n`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。'
done
echo 'PASS status: 同じ秒に始まった 2 ロールのうち、返したロールを除いて失敗・取り消しのロールだけを頼み直す'

{
	run_fixture "$a" completed "$round_ts" | jq '. + {trigger_comment_id: "round"}'
	run_fixture "$b" failed "$round_ts" | jq '. + {trigger_comment_id: "previous-round"}'
} | jq -s '.' >"$test_dir/runs.json"
check_status $'返事の待ち: 集計できない結果の再報告を頼む\n`squad-review-wait recover test-issue <きっかけのコメント>` を実行する。'
echo 'PASS status: 同じ秒に始まったロールが返し済みでも、前の回の失敗を除外'

reset_calls
build_comments $both >"$test_dir/comments.1.json"
jq '.[0].parent_id = "request-parent"' "$test_dir/comments.1.json" >"$test_dir/comments.with-parent.json"
mv "$test_dir/comments.with-parent.json" "$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments $both $own_record | jq '.[0].parent_id = "request-parent"' >"$test_dir/comments.json"
cp "$test_dir/rules.json" "$test_dir/rules.backup.json"
jq --arg mark "$mark" '.[0] as $rule
	| . + [$rule + {id: "early-check", instruction: ($mark + "\n`squad-review-wait status test-issue --early request-parent` を実行し、`leader-review-request.md` の「他のきっかけで起きたとき」に従ってください。\n")}]' \
	"$test_dir/rules.backup.json" >"$test_dir/rules.json"
bash "$script" report test-issue round "$test_dir/result.md"
[[ $(list_count) == 3 && -z $(slept) && $(posted_ready_count) == 0 && $(posted_decide_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(decide_calls) == 'decide test-issue round' && $(<"$test_dir/decide-posted-at") == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
assert_jq -s 'length == 2 and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: round\n" and .[1].body == "/note\n返事の待ち: 次の依頼を決めます\n"' "$test_dir/posted.jsonl"
assert_jq -s 'all(.[]; .args | index("--parent") as $i | .[$i+1] == "round")' "$test_dir/posted.jsonl"
assert_jq -s 'all(.[]; .[0:3] != ["issue", "wakeup", "delete"])' "$test_dir/calls.jsonl"
mv "$test_dir/rules.backup.json" "$test_dir/rules.json"
echo 'PASS report: 結果、同じロールの決める記録、決めるスクリプトの順に進み、知らせは書かない'

(
	cd "$test_dir"
	mkdir -p tmp/attachments
	attachment=tmp/attachments/qa-report.txt
	printf '検査に成功しました。\n' >"$attachment"
	printf '%s%s\n' 'github_pat_' 'fixture-value' >tmp/attachments/qa-secret.txt

	reset_calls
	build_comments $both >"$test_dir/comments.json"
	status=0
	bash "$script" report test-issue round "$test_dir/result.md" --attachment tmp/attachments/qa-secret.txt >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 2 && ! -s $test_dir/posted.jsonl && $(list_count) == 0 ]]
	grep -qF '添付に秘密に見える文字列' "$test_dir/error"

	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	bash "$script" report test-issue round "$test_dir/result.md" --attachment "$attachment"
	assert_jq -s 'length == 2
		and (.[0].body | endswith("返事の回: round\n"))
		and (.[0].args | (index("--parent") + 1) as $i | .[$i] == "round")
		and (.[0].args | (index("--attachment") + 1) as $i | .[$i] | endswith("/qa-report.txt"))
		and (.[1].args | index("--attachment") == null)' "$test_dir/posted.jsonl"
	uploaded=$(jq -ers '.[0].args | (index("--attachment") + 1) as $i | .[$i]' "$test_dir/posted.jsonl")
	[[ ! -e $uploaded ]]
)
echo 'PASS report: 検査に通った添付だけを同じ親と回の結果に付け、次の依頼には添えない'

reset_calls
printf '確認したコミット: abc\n✅ demo-qa-test: 結果です\n返事の回: other\n設計への指摘: なし' >"$test_dir/plain-result.md"
build_comments $both ready:orch:k1:7 >"$test_dir/comments.json"
bash "$script" report test-issue round "$test_dir/plain-result.md"
assert_jq -s '.[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: 結果です\n設計への指摘: なし\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
echo 'PASS report: 返事の回の行は、スクリプトが 1 行だけ付ける'

for scope_line in '' '確認の範囲: 差分と全体の見直し（abc1234..def5678）' '確認の範囲: 形の違う行'; do
	reset_calls
	{
		printf '確認したコミット: abc\n✅ demo-qa-test: 結果です\n設計への指摘: なし\n'
		if [[ -n "$scope_line" ]]; then printf '%s\n' "$scope_line"; fi
	} >"$test_dir/scope-result.md"
	build_comments $both ready:orch:k1:7 >"$test_dir/comments.json"
	bash "$script" report test-issue round "$test_dir/scope-result.md"
	assert_jq -s --arg line "$scope_line" '.[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: 結果です\n設計への指摘: なし\n" + (if $line == "" then "" else $line + "\n" end) + "\n返事の回: round\n"' "$test_dir/posted.jsonl"
done
echo 'PASS report: 確認の範囲: の行がある結果もない結果も投稿する'

reset_calls
build_comments result:a:r1:5 >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments $both >"$test_dir/comments.3.json"
build_comments $both $own_record >"$test_dir/comments.json"
bash "$script" report test-issue round "$test_dir/result.md"
[[ $(slept) == 20 && $(list_count) == 4 && $(posted_decide_count) == 1 && $(decide_calls) == 'decide test-issue round' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 待ってからの読み直しで相手が見えれば、決める記録を書いて決める'

reset_calls
build_comments result:a:r1:5 >"$test_dir/comments.json"
bash "$script" report test-issue round "$test_dir/result.md"
[[ $(slept) == 20 && $(list_count) == 3 && $(jq -s length "$test_dir/posted.jsonl") == 1 && -z $(decide_calls) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
REVIEW_WAIT_RECHECK_SECONDS=7 bash "$script" report test-issue round "$test_dir/result.md"
[[ $(slept) == 20,7 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 待っても返していないロールがいれば何も書かず決めない。待つ秒数は REVIEW_WAIT_RECHECK_SECONDS に従う'

for existing in ready:orch:k1:7 next:orch:n1:7 claim:orch:c1:7 decide:b:d1:7; do
	reset_calls
	build_comments $both "$existing" >"$test_dir/comments.json"
	bash "$script" report test-issue round "$test_dir/result.md"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 && -z $(decide_calls) && -z $(slept) && $(list_count) == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS report: 知らせ・次の依頼・次へ回す記録・ほかの決める記録があれば、記録を書かず決めない'

for race in decide:b:other:80:0 decide:b:other:95:1 decide:b:a0:90:0 decide:b:zz:90:1; do
	IFS=: read -r kind who id sec expect <<<"$race"
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record "$kind:$who:$id:$sec" >"$test_dir/comments.json"
	bash "$script" report test-issue round "$test_dir/result.md"
	[[ $(posted_decide_count) == 1 && $(jq -s length "$test_dir/posted.jsonl") == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	if [[ $expect == 1 ]]; then [[ $(decide_calls) == 'decide test-issue round' ]]; else [[ -z $(decide_calls) ]]; fi
done
echo 'PASS report: 決める記録が重なったら、最も早い記録の実行だけが決める（同じ時刻は ID の順）'

for later in next:orch:n1:95 claim:orch:c1:95; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record "$later" >"$test_dir/comments.json"
	bash "$script" report test-issue round "$test_dir/result.md"
	[[ -z $(decide_calls) && $(jq -s length "$test_dir/posted.jsonl") == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS report: 記録のあとに次の依頼や次へ回す記録が見えたら決めない'


for reason in '設計の見直しの回はリーダーが扱う' '設計への指摘: あり（設計のずれ）' '最上位のロールの結果がタスクにない'; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	printf '次の依頼を決められません: %s\n' "$reason" >"$test_dir/decide-out"
	echo 3 >"$test_dir/decide-status"
	bash "$script" report test-issue round "$test_dir/result.md"
	[[ $(posted_ready_count) == 1 && $(jq -s length "$test_dir/posted.jsonl") == 3 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	jq -s -e --arg reason "$reason" '.[2].body == "[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: " + $reason + "\n\n成果物: 添付 orchestrator-review-stop.txt\n"
		and (.[2].body | contains("mention://agent/") | not)
		and (.[2].args | index("--parent") as $i | .[$i+1] == "round")' "$test_dir/posted.jsonl" >/dev/null
done
grep -qxF -- '- demo-code-reviewer-test' "$test_dir/posted-attachment-3.txt"
grep -qxF -- '- demo-qa-test' "$test_dir/posted-attachment-3.txt"
echo 'PASS report: 理由でリーダーを起動し、返したロールを添付する'

for fold_failure in 0 1; do
	reset_calls
	rm -f "$test_dir/fold-calls" "$test_dir/fold-posted-at"
	[[ $fold_failure == 0 ]] || touch "$test_dir/fail-fold"
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	output=$(bash "$script" report test-issue round "$test_dir/result.md")
	[[ $(<"$test_dir/fold-calls") == "fold test-issue --before $round_time" && $(<"$test_dir/fold-posted-at") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	[[ $(posted_decide_count) == 1 && $(jq -s length "$test_dir/posted.jsonl") == 2 && $(decide_calls) == 'decide test-issue round' ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	if [[ $fold_failure == 0 ]]; then
		[[ $output == *'畳んだ古い結果: 1 件'* && $output != *'古い結果を畳めない'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	else
		[[ $output == *'古い結果を畳めない: squad-pr-watch fold が失敗した'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	fi
done
rm "$test_dir/fail-fold"
echo 'PASS report: 結果を保存した直後に依頼より前の結果を畳み、畳めなくても結果と終了コードは変わらない'

reset_calls
rm -f "$test_dir/fold-calls"
printf '[]' >"$test_dir/comments.json"
if bash "$script" report test-issue round "$test_dir/result.md" 2>"$test_dir/error"; then exit 1; fi
[[ ! -e $test_dir/fold-calls ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 結果を保存できないときは畳まない'

reset_calls
build_comments $both >"$test_dir/comments.json"
set_reply_run other-trigger
status=0
bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == '返信先: 合わない 親: round きっかけ: other-trigger まとめて届いた: なし' && ! -s $test_dir/posted.jsonl && $(list_count) == 0 && -z $(decide_calls) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ -z $(find "$test_dir/tmp" -name 'review-wait-report.*' -print) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 親が今の実行のきっかけと合わなければ、何も読まず書かず終了 5 で合わない行を出す'

for spec in 'round|' 'other-trigger|["round"]'; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	set_reply_run "${spec%%|*}" "${spec#*|}"
	bash "$script" report test-issue round "$test_dir/result.md"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 2 && $(posted_decide_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS report: 親がきっかけかまとめて届いたコメントなら、今までどおり結果と記録を書く'

reset_calls
build_comments $both >"$test_dir/comments.json"
clear_reply_run
reject_reply
status=0
bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 5 && $(<"$test_dir/output") == "返信先: 拒否 親: round 示された親: $reply_uuid" && ! -s $test_dir/posted.jsonl && $(jq -s length "$test_dir/rejected.jsonl") == 1 && -z $(decide_calls) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm -f "$test_dir/reject-add"
echo 'PASS report: 結果の投稿を拒否されたら、終了 5 で拒否の行を出し、決めない'

reset_calls
build_comments $both >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments $both $own_record >"$test_dir/comments.json"
reject_reply
echo 2 >"$test_dir/reject-add-at"
status=0
bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status != 5 && $(jq -s length "$test_dir/posted.jsonl") == 1 && $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(<"$test_dir/output") != *'返信先:'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
rm -f "$test_dir/reject-add" "$test_dir/reject-add-at"
echo 'PASS report: 結果を書いたあとの拒否は、終了 5 にしない'
