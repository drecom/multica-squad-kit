# 読めない依頼への report の入力と、結果・名乗り・知らせの確認を共有する。
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

export MULTICA_AGENT_ID=$b
squad_mention='[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました'

diagnosis_body="見直しの種類: 診断
診断の依頼: 2 回目。失敗: 同じ誤り 検証
返事を待つ役: [@qa](mention://agent/$b)

続いた失敗の根拠:
  - 同じ検証が失敗した"

# 1 件の知らせの本文。作者・時刻・スクワッドを変えて、入力の信頼の表の条件を 1 つずつ外すのに使う。
# 知らせは、保存した結果（既定は earlier-result。agent-a が候補のあと、知らせより前に書く結果）を指す。
notice_body() { # 候補の ID 行 理由 [スクワッドの ID] [名前] [保存した結果の ID]
	printf '[@%s](mention://squad/%s) 読めない制御記録で止まりました（%s %s 行目: %s）。\n読めない制御記録: %s %s 行目: %s\n保存した結果: %s\n' \
		"${5:-demo-squad}" "${4:-squad-test}" "$1" "$2" "$3" "$1" "$2" "$3" "${6:-earlier-result}"
}

# 結果の保存・名乗り・知らせの 3 件が、期待どおりに並んだことを確認する。
expect_notice_posts() { # 結果に付く回の値 候補の ID 行 理由
	assert_jq -s --arg value "$1" --arg id "$2" --arg line "$3" --arg reason "$4" --arg mention "$squad_mention" '
		length == 3
		and .[0].body == "/note\nqa result\n返事の回: " + $value + "\n"
		and .[1].body == "/note\n読めない制御記録の知らせ: " + $id + " squad-test\n"
		and (.[2].body | startswith($mention + "（" + $id + " " + $line + " 行目: " + $reason + "）。\n読めない制御記録: "))
		and (.[2].body | contains("\n読めない制御記録: " + $id + " " + $line + " 行目: " + $reason + "\n"))
		and (.[2].body | contains("\n保存した結果: posted-1\n"))
		and (.[2].body | endswith("読めない依頼への返事なので、結果は回に付けずに保存しました。\n返した役: demo-qa-test\n"))
		and (.[2].body | (contains("返事がそろいました") or contains("次の依頼を決められません:")) | not)
		and (.[2].body | contains("mention://agent/") | not)
		and all(.[]; .args | index("--parent") as $i | .[$i+1] == "diagnosis")' "$test_dir/posted.jsonl"
}

# report を流す。終了コードを code に入れる。標準エラーは error に入れる。
run_report() {
	code=0
	bash "$script" report test-issue diagnosis "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	expect_slept_within 50
}
expect_exit() { # 期待する終了コード
	[[ $code == "$1" ]] || { printf '終了コード %s を期待したが %s: %s\n' "$1" "$code" "$(<"$test_dir/error")" >&2; exit 1; }
}
expect_no_decide() {
	[[ $(posted_decide_count) == 0 && -z $(decide_calls) ]] || { echo '決める記録を書いても decide を流してもいけない' >&2; exit 1; }
}

# 診断の依頼を置いた一覧を作る。引数は build_comments と同じ。名乗りは見えるようにする。
report_diagnosis() {
	reset_calls
	build_comments "$@" | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
	claim_visible_at_3 diagnosis
	run_report
}
