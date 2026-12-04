#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-cli-lib-body-table-test.sh で実行する。
# squad-cli-lib の本文の読み方を、設計（docs/review-next-step.md）の「本文の読み方のテスト」の表 1 の全行（tests/review-body-table.tsv）で確認する。
# 表の入力を analyze・merge_requested・state・check に通し、読めないときは同じ行番号と理由を返すことを見る。
# コマンドの引数の違う呼び方も、全行で流す。作者が決める役（リーダーでない）の merge_requested と、最上位の役の一覧が null の state である。
# 読む側の各スクリプトが同じ入力で同じ結果を返すかは、表の代表の行で、squad-review-next-decide-body-test.sh、squad-review-wait-body-test.sh、squad-pr-watch-ci-wait-body-test.sh が確認する（docs/test-trim.md の「代表の行」）。
# 代表の行の組（control 1、notcontrol 1、読めない理由 8 種それぞれ 1、NUL と単独の CR を含む行）もここで確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/common/monitor/squad-cli-lib"
source "$root/tests/review-body-table.sh"

round_text=$'確認するコミット: abc1234\n返事を待つ役: [@qa](mention://agent/qa)\n観点: qa（テスト）'
head=0123456789abcdef0123456789abcdef01234567
final_text=$'見直しの種類: 最終レビュー\n確認するコミット: abc1234\n返事を待つ役: [@qa](mention://agent/qa)'

# 回 r1、決める記録、候補 x（リーダーが回のあとに書いた本文）の一覧。
# 候補の作者（2 つ目）と回の本文（3 つ目）は省ける。決める役が書くマージの依頼は、作者を qa、回を最終レビューにして読む。
comments() { # 本文の JSON 文字列 [候補の作者] [回の本文]
	jq -n --argjson body "$1" --arg author "${2:-L}" --arg round "${3:-$round_text}" '[
		{id: "r1", author_id: "L", author_type: "agent", created_at: "2026-11-10T12:00:01Z", content: $round},
		{id: "d1", author_id: "qa", author_type: "agent", created_at: "2026-11-10T12:00:02Z", content: "/note\n返事の待ち: 次の依頼を決めます"},
		{id: "x", author_id: $author, author_type: "agent", created_at: "2026-11-10T12:00:03Z", content: $body}]'
}
fail() { printf '%s\n本文: %s\n' "$1" "$2" >&2; exit 1; }

# 期待: control = x を制御記録として数える。uncounted:<理由> = x は制御記録にならず、数えない行が理由つきで出る。mixed:<理由> = 外の B を数えて制御記録になり、中の B は数えない行として出る。
check_analyze() { # 期待 説明 本文 行番号
	local expect=$1 label=$2 json=$3 number=$4 out
	out=$(squad_cli_control analyze "$(comments "$json")" '["L"]' '["P"]' r1)
	jq -e 'has("blocked") | not' <<<"$out" >/dev/null || fail "analyze（${label}）: 止まりの出力が残っている: $out" "$json"
	case $expect in
	control | mixed:*) jq -e '[.controls[] | select(.id == "x" and .kind == "fix" and .prev == "r1")] | length == 1' <<<"$out" >/dev/null \
		|| fail "analyze（${label}）: 制御記録として数えるはずが: $out" "$json" ;;
	uncounted:*) jq -e '[.controls[] | select(.id == "x")] | length == 0' <<<"$out" >/dev/null \
		|| fail "analyze（${label}）: 数えないので制御記録にならないはずが: $out" "$json" ;;
	esac
}
check_state() { # 期待 説明 本文 行番号 [最上位の役]
	local expect=$1 label=$2 json=$3 number=$4 principals=${5:-'["P"]'} out
	out=$(squad_cli_control state "$(comments "$json")" '["L"]' "$principals")
	jq -e 'has("blocked") | not' <<<"$out" >/dev/null || fail "state（${label}）: 止まりの出力が残っている: $out" "$json"
	case $expect in
	control) jq -e '[.uncounted[] | select(.id == "x")] | length == 0' <<<"$out" >/dev/null \
		|| fail "state（${label}）: 数えない行が出てはいけない: $out" "$json" ;;
	uncounted:* | mixed:*) jq -e --argjson line "$number" --arg reason "${expect#*:}" '
		[.uncounted[] | select(.id == "x")] | sort_by(.line) | .[0] == {id: "x", line: $line, reason: $reason, kind: "record"}' <<<"$out" >/dev/null \
		|| fail "state（${label}）: 「$number 行目: ${expect#*:}」が数えない行として最初に出るはずが: $out" "$json" ;;
	esac
}
check_state_null() { check_state "$@" null; }

# マージの依頼は、リーダーが書いた数える種類の行だけで依頼済みと読む（前の回: の行は問わない）。数えない行の入力で、1 行目が種類の行そのものなら、その行は数える。
# 決める役が書くときは、種類の行と前の回: の行の両方が数える行のときだけ、制御記録として読む。
merge_expect() { # 期待 本文 [decider] → yes か no
	case $1 in
	control | mixed:*) echo yes ;;
	*) [[ ${3-} != decider ]] || { echo no; return 0; }
		jq -r --arg want "マージの依頼: $head" 'if split("\n")[0] == $want then "yes" else "no" end' <<<"$2" ;;
	esac
}
check_merge() { # 期待 説明 本文 行番号（種類の行がマージの依頼）
	local expect=$1 label=$2 json=$3 number=$4 out
	out=$(squad_cli_control merge_requested "$(comments "$json")" '["L"]' '["P"]' "$head" -- 2>/dev/null)
	[[ $out == "$(merge_expect "$expect" "$json")" ]] || fail "merge_requested（${label}）: $(merge_expect "$expect" "$json") のはずが: $out" "$json"
}
check_merge_by_decider() { # 期待 説明 本文 行番号（種類の行がマージの依頼。作者は決める役。squad-pr-watch ci-wait の呼び方）
	local expect=$1 label=$2 json=$3 number=$4 out
	out=$(squad_cli_control merge_requested "$(comments "$json" qa "$final_text")" '["L"]' null "$head" -- 2>/dev/null)
	[[ $out == "$(merge_expect "$expect" "$json" decider)" ]] || fail "merge_requested（決める役）（${label}）: $(merge_expect "$expect" "$json" decider) のはずが: $out" "$json"
}

check_body() { # 期待する終了コード 出力 説明 本文
	local want_status=$1 want=$2 label=$3 json=$4 out status=0
	out=$(jq -j . <<<"$json" | squad_cli_control "${check_mode:-check_counted}") || status=$?
	# 数えない行の出力は `<行> 行目: <理由>（<固定の行の頭>）`。頭は行ごとに違うので、`（*）` で受ける。
	# shellcheck disable=SC2053
	[[ $status == "$want_status" && $out == $want ]] \
		|| fail "check（${label}）: 終了 ${want_status}・${want} を期待。実際は終了 ${status}・${out}" "$json"
}

check_request() { # 期待 説明 本文 行番号（種類の行が返事を待つ役）
	case $1 in
	control) check_body 0 '本文: 読める' "$2" "$3" ;;
	uncounted:* | mixed:*) check_body 1 "$4 行目: ${1#*:}（*）" "$2" "$3" ;;
	esac
}

# 代表の行の組を数える。コールバックは、期待ごとの行の数と、理由の種類と、NUL と単独の CR を含む行の数を足す。
rep_control=0 rep_mixed=0 rep_nul=0 rep_cr=0 rep_reasons=
count_rep() { # 期待 説明 本文
	case $1 in
	control) rep_control=$((rep_control + 1)) ;;
	mixed:*) rep_mixed=$((rep_mixed + 1)) ;;
	uncounted:*) rep_reasons+="${1#*:}"$'\n' ;;
	esac
	jq -e '[explode[] | select(. == 0)] | length > 0' <<<"$3" >/dev/null && rep_nul=$((rep_nul + 1))
	jq -e 'gsub("\r\n"; "") | contains("\r")' <<<"$3" >/dev/null && rep_cr=$((rep_cr + 1))
	return 0
}

body_table '修正の依頼: 1 回目' r1 check_analyze
rows=$body_table_count
body_table '修正の依頼: 1 回目' r1 check_state
body_table '修正の依頼: 1 回目' r1 check_state_null
body_table "マージの依頼: $head" r1 check_merge
body_table "マージの依頼: $head" r1 check_merge_by_decider
body_table '返事を待つ役: [@qa](mention://agent/qa)' r1 check_request
[[ $rows -eq 88 ]] || { echo "表の行が 88 でない: $rows" >&2; exit 1; }
# 返事を待つ役: の行のないコメント（修正の依頼・道）は、check --record の入口（check_record）で、同じ表の行の数えない行を同じ行番号と理由で読む。
# 数える行のうち、同じ固定の行が 2 つある本文は、ちょうど 1 つの形に合わないので終了 1 になる。それ以外の数える本文は読める。
check_record_request() { # 期待 説明 本文 行番号
	local out status=0
	case $1 in
	control)
		out=$(jq -j . <<<"$3" | squad_cli_control check_record) || status=$?
		[[ ($status == 0 && $out == '本文: 読める') || ($status == 1 && $out == *'の行の形が違う'*) ]] || fail "check_record（$2）: 数える本文の出力が違う: ${status} ${out}" "$3"
		;;
	uncounted:* | mixed:*) check_mode=check_record check_body 1 "$4 行目: ${1#*:}（*）" "$2" "$3" ;;
	esac
}
body_table '修正の依頼: 1 回目' r1 check_record_request
body_table '道: 短い' r1 check_record_request
[[ $body_table_count -eq $rows ]] || { echo "check_record の表の行が $rows でない: $body_table_count" >&2; exit 1; }

check_body 1 '返事を待つ役: の行がない' '待つ役の行なし' '"確認するコミット: abc"'
check_body 1 '返事を待つ役: にエージェントのメンションがない' '役名だけ' '"返事を待つ役: qa"'
check_body 1 '3 行目: 囲み（*）' '囲みの中の結果の行は数えない。囲みの中の行を数えない行として出す' '"返事を待つ役: [@qa](mention://agent/qa)\n```\n返事の回: r1\n```"'
check_body 1 '3 行目: 制御文字（*）' '最初の数えない固定の行。/note と CRLF と単独の CR も数える' '"/note\r\n根拠\r見直しの種類: ここに\u0000ある\n前の回: 次に\u001bある"'
check_body 1 '6 行目: 閉じない囲み（*）' '2 つ目の囲みを開いた行から後の固定の行' '"/note\n```\n内容\n```\n~~~text\n返事を待つ役: x"'
check_body 1 '2 行目: 引用（*）' '先に当たった行' '"/note\n> 返事を待つ役: x\n<div>"'
check_body 0 '本文: 読める' '依頼の種類の値は問わない' '"見直しの種類: 未知\n前の回: 2 語\n返事を待つ役: [@qa](mention://agent/qa)"'

body_table '修正の依頼: 1 回目' r1 count_rep representative
reasons=$(printf '%s' "$rep_reasons" | LC_ALL=C sort | LC_ALL=C uniq -c | awk '{print $1}' | sort -u | tr -d '\n')
reason_kinds=$(printf '%s' "$rep_reasons" | LC_ALL=C sort -u | grep -c .)
[[ $body_table_count -eq 10 && $rep_control -eq 1 && $rep_mixed -eq 1 && $reason_kinds -eq 8 && $reasons == 1 ]] \
	|| { echo "代表の行の組が違う: 行 ${body_table_count}、control ${rep_control}、mixed ${rep_mixed}、数えない理由 ${reason_kinds} 種（各 1 行なら 1: ${reasons}）" >&2; exit 1; }
[[ $rep_nul -ge 1 && $rep_cr -ge 1 ]] || { echo "代表の行に NUL（${rep_nul}）か単独の CR（${rep_cr}）がない" >&2; exit 1; }
echo "PASS cli-lib: 本文の読み方の表 ${rows} 行を analyze、state、merge_requested、check が同じ結果で読み、数える行と、数えない行の番号と理由が一致する"
echo "PASS cli-lib: 代表の行は 10 行（control 1、mixed 1、数えない理由 8 種それぞれ 1）で、NUL と単独の CR を含む行がある"
