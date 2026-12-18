root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

export MULTICA_AGENT_ID=$b
reason='行頭の空白か書式文字'

bad_body="見直しの種類: 診断
  返事を待つロール: [@qa](mention://agent/$b)"
bad_line=2

nominated_at_3() {
	result_value=$2
	with_claim posted-2 "$b" "${4:-12}" "$1" squad-test posted-1 <"${3:-$test_dir/comments.json}" >"$test_dir/comments.3.json"
	result_value=round
}

notice_text() {
	local id=$1 saved=$2 n=0 rows='' spec
	shift 2
	for spec in "$@"; do
		rows+="数えない行: ${id} ${spec%%:*} 行目: ${spec#*:}"$'\n'
		n=$((n + 1))
	done
	printf '[@demo-squad](mention://squad/squad-test) 数えない行があります（%s、%s 行）。\n%s保存した結果: %s\n\n結果は、きっかけの依頼に付けて保存しました。\n返したロール: demo-qa-test\n' "$id" "$n" "$rows" "$saved"
}

notice_var() {
	notice_value=$(notice_text "$@"; printf x)
	notice_value=${notice_value%x}
}

expect_notice_posts() {
	local value=$1 id=$2
	shift 2
	notice_var "$id" posted-1 "$@"
	assert_jq -s --arg value "$value" --arg id "$id" --arg notice "$notice_value" '
		length == 3
		and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: " + $value + "\n"
		and .[1].body == "/note\n数えない行の知らせ: " + $id + " squad-test\n"
		and .[2].body == $notice
		and (.[2].body | (contains("返事がそろいました") or contains("次の依頼を決められません:")) | not)
		and (.[2].body | contains("mention://agent/") | not)' "$test_dir/posted.jsonl" || {
		printf '結果・名乗り・知らせの 3 件が違う: %s\n標準エラー: %s\n' "$(<"$test_dir/posted.jsonl")" "$(<"$test_dir/error")" >&2
		exit 1
	}
}

run_report() {
	code=0
	bash "$script" report test-issue "${1:-bad-record}" "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	expect_slept_within 50
}
expect_exit() {
	[[ $code == "$1" ]] || { printf '終了コード %s を期待したが %s: %s\n' "$1" "$code" "$(<"$test_dir/error")" >&2; exit 1; }
}
expect_no_decide() {
	[[ $(posted_decide_count) == 0 && -z $(decide_calls) ]] || { echo '決める記録を書いても decide を実行してもいけない' >&2; exit 1; }
}
