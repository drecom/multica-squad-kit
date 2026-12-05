# 数えない行のある依頼への report の入力と、結果・名乗り・知らせの確認を共有する。
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

export MULTICA_AGENT_ID=$b
reason='行頭の空白か書式文字'

# リーダーが書いた、数えない行（字下げした返事を待つ役:）を 1 行だけ持つ依頼。候補になり、きっかけの P にもなる。
bad_body="見直しの種類: 診断
  返事を待つ役: [@qa](mention://agent/$b)"
bad_line=2

# 候補に付いた結果を、名乗りが書かれたあとの読み直し（3 回目）に見せる。結果の `返事の回:` の値は、結果を付けた P。
# 引数は候補の ID と P。名乗りの時刻は既定で 12 秒（候補より後でなければ数えない）。comments.json は結果を書く前の一覧のままにする。
nominated_at_3() { # 候補の ID P [comments.json の一覧に足す前の入力ファイル] [名乗りの時刻（回からの秒）]
	result_value=$2
	with_claim posted-2 "$b" "${4:-12}" "$1" squad-test posted-1 <"${3:-$test_dir/comments.json}" >"$test_dir/comments.3.json"
	result_value=round
}

# 1 件の知らせの本文。候補の行は「行:理由」を空白で区切らずに複数渡す。
notice_text() { # 候補の ID 保存した結果の ID 行:理由...
	local id=$1 saved=$2 n=0 rows='' spec
	shift 2
	for spec in "$@"; do
		rows+="数えない行: ${id} ${spec%%:*} 行目: ${spec#*:}"$'\n'
		n=$((n + 1))
	done
	printf '[@demo-squad](mention://squad/squad-test) 数えない行があります（%s、%s 行）。\n%s保存した結果: %s\n\n結果は、きっかけの依頼に付けて保存しました。\n返した役: demo-qa-test\n' "$id" "$n" "$rows" "$saved"
}

# 知らせの本文を末尾の改行ごと変数 notice_value に入れる（$(...) は末尾の改行を落とすため）。
notice_var() { # notice_text と同じ引数
	notice_value=$(notice_text "$@"; printf x)
	notice_value=${notice_value%x}
}

# 結果・名乗り・知らせの 3 件が、期待どおりに並んだことを確認する。
expect_notice_posts() { # P 候補の ID 行:理由...
	local value=$1 id=$2
	shift 2
	notice_var "$id" posted-1 "$@"
	assert_jq -s --arg value "$value" --arg id "$id" --arg notice "$notice_value" '
		length == 3
		and .[0].body == "/note\nqa result\n\n返事の回: " + $value + "\n"
		and .[1].body == "/note\n数えない行の知らせ: " + $id + " squad-test\n"
		and .[2].body == $notice
		and (.[2].body | (contains("返事がそろいました") or contains("次の依頼を決められません:")) | not)
		and (.[2].body | contains("mention://agent/") | not)' "$test_dir/posted.jsonl" || {
		printf '結果・名乗り・知らせの 3 件が違う: %s\n標準エラー: %s\n' "$(<"$test_dir/posted.jsonl")" "$(<"$test_dir/error")" >&2
		exit 1
	}
}

# report を流す。P を引数に取る。終了コードを code に入れる。標準エラーは error に入れる。
run_report() { # P
	code=0
	bash "$script" report test-issue "${1:-bad-record}" "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	expect_slept_within 50
}
expect_exit() { # 期待する終了コード
	[[ $code == "$1" ]] || { printf '終了コード %s を期待したが %s: %s\n' "$1" "$code" "$(<"$test_dir/error")" >&2; exit 1; }
}
expect_no_decide() {
	[[ $(posted_decide_count) == 0 && -z $(decide_calls) ]] || { echo '決める記録を書いても decide を流してもいけない' >&2; exit 1; }
}
