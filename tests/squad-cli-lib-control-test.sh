#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-cli-lib-control-test.sh で実行する。
# squad-cli-lib の制御記録・認める回・最終レビューの判定（squad_cli_control）を、入力を直接渡して確認する。
# squad-review-next・squad-review-wait・squad-pr-watch は、同じ判定を呼ぶ。条件は docs/review-next-step.md の「制御記録の読み方」にある。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/cli-lib-control-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
source "$root/common/monitor/squad-cli-lib"

file=$test_dir/comments.json
n=0
reset() { printf '[]' >"$file"; n=0; }
add() { # ID 作者 作者の種類 本文 [実行の ID]
	n=$((n + 1))
	jq --arg id "$1" --arg author "$2" --arg type "$3" --arg content "$4" \
		--arg execution "${5:-run-$1}" \
		--arg at "$(printf '2026-11-10T12:%02d:%02dZ' $((n / 60)) $((n % 60)))" \
		'. + [{id: $id, author_id: $author, author_type: $type, content: $content, created_at: $at, source_task_id: $execution}]' "$file" >"$file.new"
	mv "$file.new" "$file"
}
agent() { add "$1" "$2" agent "$3" "${4:-run-$1}"; }
mention() { printf '[@%s](mention://agent/%s)' "$1" "$1"; }
sha=abc1234def
decide=$'/note\n返事の待ち: 次の依頼を決めます'
# リーダー L の回 r1（レビュー）と、返事を待つ役 qa・cr、最上位の役 P。
base() {
	reset
	agent r1 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa) $(mention cr)"$'\n観点: qa（テスト）'
	agent d1 qa "$decide"
}
analyze() { squad_cli_control analyze "$(<"$file")" '["L"]' '["P"]'; }
check() { # 説明 jq の式。analyze の出力に当てる
	local what=$1
	shift
	analyze | jq -e "$@" >/dev/null || {
		printf '失敗: %s\n' "$what" >&2
		analyze | jq . >&2
		exit 1
	}
}
# コメント x を足して、x が制御記録として読まれたか（kind と written）を確認する。
counted() { analyze | jq -r '[.controls[] | select(.id == "x") | "\(.kind):\(.written)"] | first // "no"'; }

# ---- 手戻りの見直しの記録。回と時刻を問わず、リーダーの読める本文の行だけを読む。
rework_case() { # 説明 期待 作者 作者の種類 本文
	reset
	add x "$3" "$4" "$5"
	check "$1" --argjson want "$2" '.rework_reviewed == $want'
	printf 'PASS rework_reviewed: %s → %s\n' "$1" "$2"
}
rework_case 'リーダーの読める本文の行' true L agent '手戻りの見直し: 続ける'
rework_case '返事の回: のあるリーダーの本文の行' true L agent $'/note\n返事の回: earlier\n手戻りの見直し: 続ける'
rework_case '記録の行がない' false L agent '見直しを待つ'
rework_case 'リーダー以外の役の行' false qa agent '手戻りの見直し: 続ける'
rework_case 'リーダーと同じ ID のメンバーの行' false L member '手戻りの見直し: 続ける'
rework_case '囲みの中の行' false L agent $'```\n手戻りの見直し: 続ける\n```'
rework_case '閉じない囲みの前の行は数える' true L agent $'手戻りの見直し: 続ける\n```'
rework_case '制御文字の行の前の行は数える' true L agent $'手戻りの見直し: 続ける\n\033'
reset
agent x L '手戻りの見直し: 続ける'
squad_cli_control analyze "$(<"$file")" '[]' '["P"]' | jq -e '.rework_reviewed == false' >/dev/null
echo 'PASS rework_reviewed: リーダーの ID を渡さない → false'

# ---- 制御記録の種類。決める実行の役（qa）もリーダー（L）も、種類ごとに書き済みか次へ回し済みだけかが分かれる。
# macOS の標準の bash 3.2 には連想配列がないので、種類ごとの本文と期待は case で引く。
kind_case() { # 種類 → 「本文|期待」
	case $1 in
	retry) printf '%s' $'コミットが合わず頼み直す役: qa\n前の回: r1|retry:true' ;;
	fix) printf '%s' $'修正の依頼: 直す\n前の回: r1|fix:true' ;;
	final) printf '%s' $'見直しの種類: 最終レビュー\n前の回: r1|final:true' ;;
	merge) printf '%s' $'マージの依頼: '"$sha"$'\n前の回: r1|merge:true' ;;
	human) printf '%s' $'使用率の待ち: 24 時間を超えるので人間に聞く\n前の回: r1|human:true' ;;
	human_new) printf '%s' $'使用率の待ち: fix は 2026-11-12T03:00:00Z まで待つと通算 24 時間を超える。待ち始め: 2026-11-11T03:00:00Z。Claude 週 90%\n前の回: r1|human:true' ;;
	human_old) printf '%s' $'使用率の待ち: fix の待ちが通算 24 時間を超える\n前の回: r1|human:true' ;;
	usage) printf '%s' $'使用率の待ち: 待つ\n前の回: r1|usage:false' ;;
	usage_note) printf '%s' $'使用率の待ち: fix を 2026-11-12T03:00:00Z まで待つ。待ち始め: 2026-11-11T03:00:00Z。Claude 週 90%。人間の答えで待つ（期限 2026-11-12T03:00:00Z、答えのタスク DEMO-90）\n前の回: r1|usage:false' ;;
	answer_record) printf '%s' $'使用率の答え: 待つ。答えた時刻: 2026-11-11T03:00:00Z。期限: 2026-11-12T03:00:00Z。スクワッド: sq-1。Claude 週 90%\n前の回: r1|no' ;;
	proceed_note) printf '%s' $'振り分け: Claude（Codex は週の使用率が 80% 以上）。人間の答えで進める（期限 2026-11-12T03:00:00Z、答えのタスク DEMO-90）。工程: fix\n前の回: r1|no' ;;
	ci) printf '%s' $'マージの前の CI の待ち: 待つ\n前の回: r1|ci:false' ;;
	esac
}
for name in retry fix final merge human human_new human_old usage usage_note answer_record proceed_note ci; do
	entry=$(kind_case "$name")
	body=${entry%|*}
	want=${entry##*|}
	for author in L qa; do
		base
		agent x "$author" "$body"
		[[ $(counted) == "$want" ]] || { echo "種類 $name を $author が書いたときの読み: $(counted)（期待 ${want}）" >&2; exit 1; }
	done
done
echo 'PASS control: 決める実行の役とリーダーが書いた種類ごとに、書き済みか次へ回し済みだけかが分かれる。古い形と新しい形の人間を呼ぶ行はどちらも人間の呼び出しと数え、答えの記録の行と「人間の答えで」の文を足した行は数えない'

# ---- 制御記録と読まないもの。どれも、`前の回:` か種類の行を持っていても、書き済みにも次へ回し済みにもならない。
reject() { # 説明 作者 作者の種類 本文
	base
	add x "$2" "$3" "$4"
	[[ $(counted) == no ]] || { echo "制御記録と読んだ: $1 → $(counted)" >&2; exit 1; }
}
reject '前の回: だけ' L agent $'次の依頼です\n前の回: r1'
reject '種類の行だけ' L agent '修正の依頼: 直す'
reject '前の回: の引用' L agent $'> 修正の依頼: 直す\n> 前の回: r1'
reject '種類の行だけ引用' L agent $'> 修正の依頼: 直す\n前の回: r1'
reject '逆引用符の囲み' L agent $'```\n修正の依頼: 直す\n前の回: r1\n```'
reject '~~~ の囲み' L agent $'~~~\n修正の依頼: 直す\n前の回: r1\n~~~'
reject '4 個の囲みの中の 3 個の囲みの例' L agent $'````\n```\n修正の依頼: 直す\n前の回: r1\n```\n````'
reject '4 個の囲みの中の 3 個の囲みの後ろの例' L agent $'````md\n```\nx\n```\n修正の依頼: 直す\n前の回: r1\n````'
reject '5 個の囲みの中の 4 個の囲みの例' L agent $'`````\n````\n修正の依頼: 直す\n前の回: r1\n````\n`````'
reject '4 個の ~ の囲みの中の 3 個の囲みの例' L agent $'~~~~\n~~~\n修正の依頼: 直す\n前の回: r1\n~~~\n~~~~'
reject '逆引用符の囲みの中の ~~~' L agent $'```\n~~~\n修正の依頼: 直す\n前の回: r1\n~~~\n```'
reject '閉じていない囲み' L agent $'````\n```\n修正の依頼: 直す\n前の回: r1\n```'
reject '情報文字列つきの 4 個の囲み' L agent $'````text\n```\n修正の依頼: 直す\n前の回: r1\n```\n````'
reject '行頭の空白' L agent $' 修正の依頼: 直す\n 前の回: r1'
reject '前の回: の ID の後ろに文字' L agent $'修正の依頼: 直す\n前の回: r1 と同じ'
reject '役の結果（返事の回: あり）' qa agent $'/note\n返事の回: r1\n修正の依頼: 直す\n前の回: r1'
reject 'リーダーの名前の結果' L agent $'/note\n返事の回: r1\n修正の依頼: 直す\n前の回: r1'
reject '人間のコメント' L member $'修正の依頼: 直す\n前の回: r1'
reject 'メンバーの名前の人間' human member $'修正の依頼: 直す\n前の回: r1'
reject '決める実行の役でもリーダーでもないエージェント' cr agent $'修正の依頼: 直す\n前の回: r1'
reject '知らないエージェント' stranger agent $'修正の依頼: 直す\n前の回: r1'
reject '存在しない回' L agent $'修正の依頼: 直す\n前の回: nothing'
reject '前の回: が読めない' L agent $'修正の依頼: 直す\n前の回:'
echo 'PASS control: 前の回: だけ・引用・囲み・行頭の空白・結果・人間・ほかの役・存在しない回は、制御記録と読まない'

# 囲みを正しく閉じたあとの行は、制御記録の行として読む。閉じるのは、開始と同じ種類で、開始以上の長さの行だけ。
accept() { # 説明 本文 期待
	base
	add x L agent "$2"
	[[ $(counted) == "$3" ]] || { echo "囲みのあとの行を読めない: $1 → $(counted)" >&2; exit 1; }
}
accept '4 個の囲みを 4 個で閉じたあと' $'````\n```\n例\n```\n````\n修正の依頼: 直す\n前の回: r1' fix:true
accept '4 個の囲みを 5 個で閉じたあと' $'````\n例\n`````\n修正の依頼: 直す\n前の回: r1' fix:true
accept '3 個の囲みを閉じたあと' $'```\n例\n```\n修正の依頼: 直す\n前の回: r1' fix:true
accept '~ の囲みを閉じたあと' $'~~~~\n例\n~~~~\n修正の依頼: 直す\n前の回: r1' fix:true
echo 'PASS control: 囲みは開始と同じ種類・同じ長さ以上の行で閉じ、閉じたあとの制御記録は読む'

# 回より前に書かれたもの、決める記録より前に書かれたもの。
reset
agent early L $'修正の依頼: 直す\n前の回: r1'
agent r1 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n観点: qa（テスト）'
agent d1 qa "$decide"
analyze | jq -e '[.controls[] | select(.id == "early")] | length == 0' >/dev/null
echo 'PASS control: 指す回より前に書かれたコメントは、制御記録と読まない'
reset
agent r1 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n観点: qa（テスト）'
agent x qa $'コミットが合わず頼み直す役: qa\n前の回: r1'
agent d1 qa "$decide"
analyze | jq -e '[.controls[] | select(.id == "x")] | length == 0' >/dev/null
echo 'PASS control: 決める記録より前に書いた決める実行の役のコメントは、制御記録と読まない'

# 決める実行の役は、返事を待つ役のうち最も早い決める記録を書いた役。あとから決める記録を書いた役ではない。
base
agent d2 cr "$decide"
agent x cr $'コミットが合わず頼み直す役: qa\n前の回: r1'
[[ $(counted) == no ]] || { echo "失敗: 132 行目の確認" >&2; exit 1; }
echo 'PASS control: 決める記録が最も早い役だけが、決める実行の役になる'

# 返事を待つ役でない役の決める記録は、決める実行の役を決めない。
reset
agent r1 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n観点: qa（テスト）'
agent d0 cr "$decide"
agent x cr $'コミットが合わず頼み直す役: qa\n前の回: r1'
[[ $(counted) == no ]] || { echo "失敗: 140 行目の確認" >&2; exit 1; }
echo 'PASS control: 返事を待つ役でない役の決める記録は、決める実行の役を決めない'

# ---- 認める回。
reset
agent r1 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n観点: qa（テスト）'
agent d1 qa "$decide"
agent r2 qa $'コミットが合わず頼み直す役: qa\n確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n前の回: r1'
check 'リーダーの回と、決める実行の役の頼み直しの回は認める' '.rounds.r1.ok and .rounds.r2.ok and .rounds.r2.kind == "review"'
echo 'PASS rounds: リーダーが書いた回と、決める実行の役が書いた頼み直しの回を認める'

base
agent forged cr $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"
agent quoted L $'> 返事を待つ役: '"$(mention qa)"
agent fenced L $'```\n返事を待つ役: '"$(mention qa)"$'\n```'
agent resulted qa $'/note\n返事の回: r1\n返事を待つ役: '"$(mention qa)"
agent human-round H $'返事を待つ役: '"$(mention qa)"
agent nobody L $'返事を待つ役: なし'
agent indent L $' 返事を待つ役: '"$(mention qa)"
agent nested L $'- 項目\n  - 返事を待つ役: '"$(mention qa)"
check '認めない回' '[.rounds.forged, .rounds.quoted, .rounds.fenced, .rounds.resulted, .rounds["human-round"], .rounds.nobody, .rounds.indent, .rounds.nested] | all(.ok | not)'
check '認めない理由を出す' '.rounds.forged.reason != "" and .rounds.resulted.reason != ""'
echo 'PASS rounds: 作者がリーダーでも決める実行の役でもない回、引用・囲み・結果・人間・メンションなし・行頭の空白・入れ子の回は認めない'

# 決める実行の役が書いても、頼み直しでも最終レビューでもない回、前の回が認めない回の連鎖は認めない。
base
agent plain qa $'返事を待つ役: '"$(mention qa)"$'\n前の回: r1'
agent fix-round qa $'修正の依頼: 直す\n返事を待つ役: '"$(mention qa)"$'\n前の回: r1'
agent bad-prev qa $'コミットが合わず頼み直す役: qa\n返事を待つ役: '"$(mention qa)"$'\n前の回: forged'
agent forged cr $'返事を待つ役: '"$(mention qa)"
agent bad-chain qa $'コミットが合わず頼み直す役: qa\n返事を待つ役: '"$(mention qa)"$'\n前の回: forged'
check '頼み直しの記録でない・前の回が認めない回の回は認めない' '[.rounds.plain, .rounds["fix-round"], .rounds["bad-prev"], .rounds["bad-chain"]] | all(.ok | not)'
echo 'PASS rounds: 頼み直しか最終レビューの記録でない回と、認めない回につながる回は認めない'

# 10 回までたどる。11 回目は認めない。
reset
agent r0 L $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n観点: qa（テスト）'
for k in $(seq 0 10); do
	agent "d$k" qa "$decide"
	agent "r$((k + 1))" qa $'コミットが合わず頼み直す役: qa\n確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"$'\n前の回: r'"$k"
done
check '10 回までは認め、11 回目は認めない' '.rounds.r10.ok and (.rounds.r11.ok | not)'
echo 'PASS rounds: 前の回を 10 回までたどり、11 回目は認めない'

# 最新の回。引用された回や、作者が適さない回の形のコメントは、最新の回にならない。
base
agent forged cr $'確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention qa)"
agent quoted qa $'/note\n返事の回: r1\n> 返事を待つ役: '"$(mention qa)"
[[ $(squad_cli_control state "$(<"$file")" '["L"]' null | jq -r .id) == r1 ]] || { echo "失敗: 187 行目の確認" >&2; exit 1; }
echo 'PASS state: 最新の回は、認める回のうち最も新しいもの'
reset
agent forged cr $'返事を待つ役: '"$(mention qa)"
[[ -z $(squad_cli_control state "$(<"$file")" '["L"]' null) ]] || { echo "失敗: 191 行目の確認" >&2; exit 1; }
echo 'PASS state: 認める回が 1 つもなければ何も出さない'

# 次へ回し済みの数え方。status と proceed が使う next_ids。
base
agent quote L $'> 修正の依頼: 直す\n> 前の回: r1'
agent result qa $'/note\n返事の回: r1\n修正の依頼: 直す\n前の回: r1'
agent human H $'修正の依頼: 直す\n前の回: r1'
agent bare L $'前の回: r1'
[[ $(squad_cli_control state "$(<"$file")" '["L"]' null | jq -c .next_ids) == '[]' ]] || { echo "失敗: 200 行目の確認" >&2; exit 1; }
agent real L $'修正の依頼: 直す\n前の回: r1'
[[ $(squad_cli_control state "$(<"$file")" '["L"]' null | jq -c .next_ids) == '["real"]' ]] || { echo "失敗: 202 行目の確認" >&2; exit 1; }
echo 'PASS state: 引用・結果・人間・種類のない前の回: は次へ回し済みにならず、制御記録だけが数えられる'

# 決める記録は、返事を待つ役が書いたものだけ。返事を待つ役でない役の記録は decide_ids に入らない。
base
agent d9 stranger "$decide"
[[ $(squad_cli_control state "$(<"$file")" '["L"]' null | jq -c .decide_ids) == '["d1"]' ]] || { echo "失敗: 208 行目の確認" >&2; exit 1; }
echo 'PASS state: 返事を待つ役でない役の決める記録は、決める記録に数えない'

state() { squad_cli_control state "$(<"$file")" '["L"]' null; }
# その場で直して認める回になっても、読めなかったときのコメントは別に扱う。
edited_round="返事を待つ役: $(mention qa) $(mention cr)"
reset
agent r1 L "$edited_round"
agent saved qa $'/note\n診断の結果\n返事の回: 未定（読めない依頼 r1）'
agent saved-unreadable qa $'/note\n```\n診断の結果\n返事の回: 未定（読めない依頼 r1）'
agent nomination cr $'/note\n数えない行の知らせ: r1 squad'
agent notice cr $'[@squad](mention://squad/squad) 数えない行があります（r1、1 行）。\n数えない行: r1 2 行目: 行頭の空白\n保存した結果: saved'
# 返した役は、数える `返事の回: r1` の行を持つコメントを書いた役だけ。囲みの中にしか結果がないコメントや、未定の結果は返事に数えない。
state | jq -e '.id == "r1" and .returned == [] and .ready_ids == [] and .ready == false' >/dev/null
agent regular qa $'/note\n数えない行: 調べた行\n数えない行の知らせ: r1 squad\n返事の回: r1'
agent regular-notice L '返事がそろいました。'
state | jq -e '.returned == ["qa"] and .ready_ids == ["regular-notice"] and .ready == true' >/dev/null
echo 'PASS state: 直した回で、回に付けずに保存した結果・名乗り・読めない知らせを数えず、通常の返事と知らせを数える'

reset
agent r1 L "$edited_round"
agent example qa $'/note\n```\n数えない行の知らせ: r1 squad\n返事の回: 未定（読めない依頼 r1）\n```'
agent example-notice cr $'返事がそろいました。\n```\n数えない行: r1 2 行目: 行頭の空白\n```'
state | jq -e '.returned == [] and .ready_ids == ["example-notice"]' >/dev/null
echo 'PASS state: 囲みの中の例は、回に付けずに保存した結果や名乗りや読めない知らせの目印にしない'

base
agent record L $'/note\r\n修正の依頼: 直す\r> 前の回: r1'
agent quoted-round L $'> 返事を待つ役: '"$(mention qa)"
agent other-record L '> 前の回: 別の回'
add human H member '> 返事を待つ役: qa'
agent result qa $'返事の回: r1\n> 返事を待つ役: qa'
# 時刻が同じ 2 件を ID の逆順で渡し、時刻と ID の順で出ることを見る。
jq '.[3].created_at = .[2].created_at' "$file" >"$file.new"
mv "$file.new" "$file"
state | jq -e '
	.id == "r1" and has("blocked") == false and has("unreadable") == false
	and .uncounted == [
		{id: "quoted-round", line: 1, reason: "引用", kind: "round"},
		{id: "record", line: 3, reason: "引用", kind: "record"},
		{id: "other-record", line: 1, reason: "引用", kind: "info"},
		{id: "human", line: 1, reason: "引用", kind: "info"},
		{id: "result", line: 2, reason: "引用", kind: "info"}
	]' >/dev/null
echo 'PASS state: 数えない行を、時刻と ID の順に、判定に関わるかの種類（round・record・info）をつけて返し、止まらない'

# 数える最新の回に、数えない行が 1 つあっても、回は読む（数えない行は理由つきで返すだけ）。
base
agent a-round L $'返事を待つ役: '"$(mention qa)"$'\n前の回: r1\n<div>'
state | jq -e '.id == "a-round" and has("blocked") == false and .uncounted == []' >/dev/null
echo 'PASS state: 回の中の数えない行が固定の行の頭を持たなければ、回を読み、数えない行を返さない'

reset
agent record qa $'/note\n> 返事の待ち: 次の依頼を決めます'
state | jq -e '.id == null and has("blocked") == false and .uncounted == [{id: "record", line: 2, reason: "引用", kind: "info"}]' >/dev/null
agent round L $'/note\n> 返事を待つ役: '"$(mention qa)"
state | jq -e '.id == null and [.uncounted[].kind] == ["info", "round"]' >/dev/null
echo 'PASS state: 認める回がなくても、数えない行を返す'

# 2 つのスクワッドを用意し、囲みの中の行が正しい宛先より先に出ても、そちらへたどらないことを見る。
(
	squad_cli_read() {
		[[ $1 == squad-list ]] || return 1
		printf '%s\n' '[{"id":"right","leader_id":"L","archived_at":null},{"id":"wrong","leader_id":"M","archived_at":null}]'
	}
	base
	agent other M "返事を待つ役: $(mention qa)"
	agent hop qa '前の回: r1'
	agent valid qa $'~~~\n前の回: other\n~~~\n前の回: hop'
	[[ $(squad_cli_squad_for_round "$(<"$file")" valid | jq -r .id) == right ]]
	agent fenced qa $'~~~\n前の回: other\n~~~'
	agent quoted qa $'> 引用\n前の回: other'
	agent indented qa '  前の回: other'
	for id in fenced quoted indented; do
		status=0
		out=$(squad_cli_squad_for_round "$(<"$file")" "$id" 2>"$test_dir/squad-error") || status=$?
		[[ $status == 2 && -z $out && $(<"$test_dir/squad-error") == '知らせるスクワッドを決められません:'* ]]
	done
	# 引用に続く行は引用の続きで数えない。たどった先に数える `前の回:` がなければ、止まらずに決められないと返す。
	agent unreadable qa $'返事を待つ役: '"$(mention qa)"$'\n> 引用\n前の回: other'
	agent through-unreadable qa '前の回: unreadable'
	for id in unreadable through-unreadable; do
		status=0
		out=$(squad_cli_squad_for_round "$(<"$file")" "$id" 2>"$test_dir/squad-error") || status=$?
		[[ $status == 2 && -z $out && $(<"$test_dir/squad-error") == '知らせるスクワッドを決められません:'* ]]
	done
)
echo 'PASS squad: 数える行の列 0 にある前の回だけをたどり、数えない前の回は、止まらずに決められないと返す'

# ---- 最終レビューの回と結果を認める条件。
final_body() { # 作者の追加行ではなく、本文の既定。引数で行を差し替える
	printf '見直しの種類: 最終レビュー\n確認するコミット: %s\n返事を待つ役: %s\n前の回: r1' "${1-$sha}" "${2-$(mention P)}"
}
final_ok() { analyze | jq -e --arg id "$1" '.finals[$id].ok' >/dev/null; }
base
agent f-ok L "$(final_body)"
final_ok f-ok
agent f-decide qa "$(final_body)"
final_ok f-decide
echo 'PASS finals: 最上位の役 1 つを待つ、同じコミットの最終レビューの回を、リーダーと決める実行の役が書けば認める'
for case in non-principal two-mentions wrong-commit no-prev bad-prev not-review not-review-req author; do
	base
	case $case in
	non-principal) agent f L "$(final_body "$sha" "$(mention qa)")" ;;
	two-mentions) agent f L "$(final_body "$sha" "$(mention P) $(mention qa)")" ;;
	wrong-commit) agent f L "$(final_body ffffffff)" ;;
	no-prev) agent f L $'見直しの種類: 最終レビュー\n確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention P)" ;;
	bad-prev) agent f L "$(final_body | sed 's/前の回: r1/前の回: nothing/')" ;;
	not-review) agent design L $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つ役: '"$(mention P)"
		agent f L "$(final_body | sed 's/前の回: r1/前の回: design/')" ;;
	not-review-req) agent req L $'見直しの種類: 要件の見直し\n確認するコミット: タスクの本文 '"$sha"$'\n返事を待つ役: '"$(mention P)"
		agent f L "$(final_body | sed 's/前の回: r1/前の回: req/')" ;;
	author) agent f cr "$(final_body)" ;;
	esac
	analyze | jq -e '.finals.f | .ok == false and .reason != ""' >/dev/null || { echo "最終レビューを認めた: $case" >&2; analyze | jq .finals >&2; exit 1; }
done
echo 'PASS finals: 最上位の役でない役、待つ役が 2 つ、コミットの違い、前の回の欠落・不適、作者の不適は、理由つきで認めない'

# ---- マージの依頼の確認。ci-wait が使う。リーダーの書いた前の回: のない依頼は読み、役の結果や引用などは読まない。
# 印の -- は、実行の一覧を読み終えて着手した記録がなかった呼び方。印がなければ、着手の確認が要る数えない制御記録は pending <ID> を出す。
merged() { squad_cli_control merge_requested "$(<"$file")" "${2:-[\"L\"]}" null "$1" -- 2>/dev/null; }
base
[[ $(merged "$sha") == no ]] || { echo "失敗: 241 行目の確認" >&2; exit 1; }
agent m1 L "マージの依頼: $sha"
[[ $(merged "$sha") == yes && $(merged other) == no ]] || { echo "失敗: 243 行目の確認" >&2; exit 1; }
echo 'PASS merge_requested: リーダーの前の回: のない依頼を、その head について依頼済みと読む'
for case in fence result nonleader unknown-round; do
	base
	case $case in
	fence) agent m L $'```\nマージの依頼: '"$sha"$'\n```' ;;
	result) agent m qa $'/note\n返事の回: r1\nマージの依頼: '"$sha"$'\n前の回: r1' ;;
	nonleader) agent m cr "マージの依頼: $sha"$'\n前の回: r1' ;;
	unknown-round) agent m qa "マージの依頼: $sha"$'\n前の回: nothing' ;;
	esac
	[[ $(merged "$sha") == no ]] || { echo "マージの依頼と読んだ: $case" >&2; exit 1; }
done
# 引用の本文は数えない行で、依頼済みと読まない。止めない。
base
agent m L $'> マージの依頼: '"$sha"$'\n> 前の回: r1'
[[ $(merged "$sha") == no ]] || { echo "引用のマージの依頼を読んだ: $(merged "$sha")" >&2; exit 1; }
base
agent m qa "マージの依頼: $sha"$'\n前の回: r1'
[[ $(merged "$sha") == yes ]] || { echo "決める実行の役のマージの依頼を読まない" >&2; exit 1; }
echo 'PASS merge_requested: 囲み・結果・ほかの役・存在しない回・引用の依頼は読まず、止まらず、決める実行の役の制御記録は読む'
# 数える依頼と、同じ head の数えない行が同時にあっても、順序と作者によらず、数える依頼を読む。数えない行だけでは読まない。
for order in before after; do
	for unread in $'> マージの依頼: SHA' $'  マージの依頼: SHA' $'マージの依頼: SHA\n<div>' $'マージの依頼: SHA\n```\n閉じない'; do
		base
		body=${unread//SHA/$sha}
		if [[ $order == before ]]; then agent bad L "$body"; agent m1 L "マージの依頼: $sha"; else agent m1 L "マージの依頼: $sha"; agent bad L "$body"; fi
		[[ $(merged "$sha") == yes ]] || { echo "数える依頼があるのに読まない（${order}）: $(merged "$sha")" >&2; exit 1; }
	done
done
for unread in $'> マージの依頼: SHA' $'  マージの依頼: SHA' $'```\nマージの依頼: SHA'; do
	base
	agent bad L "${unread//SHA/$sha}"
	[[ $(merged "$sha") == no ]] || { echo "数えない行だけで依頼済みと読んだ: $(merged "$sha")" >&2; exit 1; }
done
echo 'PASS merge_requested: 数える依頼があれば、同じ head の数えない行があっても順序によらず読み、数えない行だけでは読まない'

# 着手の確認が要る数えない制御記録（回の後ろ・前の回: が回に当たり、行頭が数えない）がある間は、印なしで pending <ID> を出し、
# 印の -- のあとに着手した記録の ID を渡せば依頼済みと読む。数える依頼があれば pending にせず、印も要らない。
raw() { squad_cli_control merge_requested "$(<"$file")" '["L"]' null "$sha" "$@" 2>"$file.err"; }
base
agent pm L $'```\nマージの依頼: '"$sha"$'\n前の回: r1\n```'
[[ $(raw) == "pending pm" && ! -s $file.err ]] || { echo "pending を出さない: $(raw)" >&2; exit 1; }
[[ $(raw -- pm) == yes ]] || { echo "着手した記録の ID を渡しても読まない: $(raw -- pm)" >&2; exit 1; }
[[ $(raw -- other) == no ]] || { echo "着手していない記録で依頼済みと読んだ: $(raw -- other)" >&2; exit 1; }
grep -qx '数えない行: pm 2 行目: .*' "$file.err" || { echo "数えない行を標準エラーに出さない: $(<"$file.err")" >&2; exit 1; }
base
agent m1 L "マージの依頼: $sha"
agent pm L $'```\nマージの依頼: '"$sha"$'\n前の回: r1\n```'
[[ $(raw) == yes ]] || { echo "数える依頼があるのに pending にした: $(raw)" >&2; exit 1; }
echo 'PASS merge_requested: 着手の確認が要る数えない制御記録は pending を出し、着手した記録の ID を渡せば読み、数える依頼があれば印なしで読む'

# ---- 読めない候補の名乗りと知らせ（notice）。引用・字下げ・囲みの中の行は、名乗りにも知らせにも読まない。
# 候補 c（回より後のコメント）、役 qa の結果 s1（候補より後）、名乗りと知らせは、結果のあとに同じ作者が書く。
notice_state() { # 候補の ID
	squad_cli_control notice "$(<"$file")" '["L"]' null sq "" "$1"
}
notice_base() {
	reset
	agent r1 L $'返事を待つ役: '"$(mention qa)"
	agent c L $'返事を待つ役: '"$(mention qa)"$'\n  字下げ'
	agent s1 qa $'/note\nresult\n返事の回: 未定（読めない依頼 c）'
}
claim_text=$'/note\n数えない行の知らせ: c sq'
notice_text=$'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n数えない行: c 2 行目: 行頭の空白\n保存した結果: s1'
notice_base
agent k qa "$claim_text" run-s1
agent n qa "$notice_text" run-s1
[[ $(notice_state c | jq -c '.c | [.notified, .claims]') == '[true,["k"]]' ]] || { echo "名乗りと知らせを読まない: $(notice_state c)" >&2; exit 1; }
for case in quote nested fence indent first-line leader; do
	notice_base
	case $case in
	quote) claim=$'/note\n> 数えない行の知らせ: c sq'; notice=$'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n> 数えない行: c 2 行目: x\n> 保存した結果: s1' ;;
	nested) claim=$'/note\n- 数えない行の知らせ: c sq'; notice=$'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n- 数えない行: c 2 行目: x\n- 保存した結果: s1' ;;
	fence) claim=$'/note\n```\n数えない行の知らせ: c sq\n```'; notice=$'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n```\n数えない行: c 2 行目: x\n保存した結果: s1\n```' ;;
	indent) claim=$'/note\n  数えない行の知らせ: c sq'; notice=$'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n  数えない行: c 2 行目: x\n  保存した結果: s1' ;;
	first-line) claim=$'前置き\n数えない行の知らせ: c sq'; notice=$'前置き\n数えない行: c 2 行目: x\n保存した結果: s1' ;;
	leader) claim=$'/note\n数えない行の知らせ: c sq'; notice="$notice_text" ;;
	esac
	if [[ $case == leader ]]; then
		agent k L "$claim" run-s1
		agent n L "$notice" run-s1
	else
		agent k qa "$claim" run-s1
		agent n qa "$notice" run-s1
	fi
	[[ $(notice_state c | jq -c '.c | [.notified, .claims]') == '[false,[]]' ]] || { echo "名乗りか知らせとして読んだ: $case: $(notice_state c)" >&2; exit 1; }
done
# 結果を書いていない作者・結果が名乗りより後・知らせの保存した結果が別の作者のものなら、数えない。
notice_base
agent k cr "$claim_text" run-cr
agent n cr "$notice_text" run-s1
[[ $(notice_state c | jq -c '.c | [.notified, .claims]') == '[false,[]]' ]] || { echo "結果のない作者の名乗りと知らせを数えた: $(notice_state c)" >&2; exit 1; }
notice_base
agent k qa "$claim_text" run-s1
agent s2 qa $'/note\nresult\n返事の回: r1'
agent n cr $'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n数えない行: c 2 行目: x\n保存した結果: s2' run-s2
[[ $(notice_state c | jq -c '.c | [.notified, .claims]') == '[false,["k"]]' ]] || { echo "別の作者の結果を指す知らせを数えた: $(notice_state c)" >&2; exit 1; }
echo 'PASS notice: 引用・入れ子・囲み・字下げ・1 行目違いの行と、リーダーや結果のない作者の名乗りと知らせは数えず、結果を書いた作者のものだけを数える'

# 知らせ済みは、候補の今の数えない行をすべて載せた知らせだけ。一部の行だけの知らせは、知らせ済みにしない。
reset
agent r1 L $'返事を待つ役: '"$(mention qa)"
agent c L $'見直しの種類: 診断\n  返事を待つ役: '"$(mention qa)"$'\n> 返事を待つ役: '"$(mention qa)"
agent s1 qa $'/note\nresult\n返事の回: r1'
[[ $(notice_state c | jq -r '[.c.rows[].line] | join(",")') == 2,3 ]] || { echo "候補の行が 2 つになる: $(notice_state c)" >&2; exit 1; }
agent n1 qa $'[@s](mention://squad/sq) 数えない行があります（c、1 行）。\n数えない行: c 2 行目: x\n保存した結果: s1' run-s1
[[ $(notice_state c | jq -r '.c.notified') == false ]] || { echo "一部の行だけの知らせを知らせ済みにした" >&2; exit 1; }
agent n2 qa $'[@s](mention://squad/sq) 数えない行があります（c、2 行）。\n数えない行: c 2 行目: 行頭の空白か書式文字\n数えない行: c 3 行目: 引用\n保存した結果: s1' run-s1
[[ $(notice_state c | jq -r ".c.notified") == true ]] || { echo "全部の行を載せた知らせを知らせ済みにしない: $(notice_state c)" >&2; exit 1; }
echo 'PASS notice: 候補の今の数えない行を全部載せた知らせだけを、知らせ済みにする'

# report_target: P を結果を付ける回の表に当てる。
target() { squad_cli_control report_target "$(<"$file")" '["L"]' null "$1" "$2" | jq -c '[.case, (.rows | length)]'; }
reset
agent r1 L $'返事を待つ役: '"$(mention qa)"
agent r2 L $'返事を待つ役: '"$(mention qa)"
agent bad L $'見直しの種類: 診断\n  返事を待つ役: '"$(mention qa)"
agent info human-x $'  返事を待つ役: x'
[[ $(target r2 qa) == '["latest",0]' && $(target r1 qa) == '["earlier",0]' ]] || { echo "latest と earlier: $(target r2 qa) $(target r1 qa)" >&2; exit 1; }
[[ $(target r2 cr) == '["none",0]' ]] || { echo "この役がない回は none: $(target r2 cr)" >&2; exit 1; }
[[ $(target bad qa) == '["unreadable",0]' ]] || { echo "数えない round の行は unreadable: $(target bad qa)" >&2; exit 1; }
[[ $(target info qa) == '["none",1]' && $(target missing qa) == '["none",0]' ]] || { echo "上に当たらなければ none: $(target info qa) $(target missing qa)" >&2; exit 1; }
echo 'PASS report_target: 数える最新の回・前の回・数えない round の行・当たらない P を、結果を付ける回の表の行に当てる'

# check_report: 足す返事の回: が数える行で、結果の頭ごとに数える行があれば ok。閉じない囲みは行と理由を出して終了 1。
check_report() { printf '%s' "$1" | squad_cli_control check_report r1; }
[[ $(check_report $'/note\n結果\n\n返事の回: r1\n') == ok ]] || { echo "ok になる本文" >&2; exit 1; }
[[ $(check_report $'/note\n確認したコミット: abc\n> 確認したコミット: def\n\n返事の回: r1\n') == ok ]] || { echo "正式な行と引用の両方がある結果の頭は ok" >&2; exit 1; }
status=0
out=$(check_report $'/note\n結果\n```\nfoo\n\n返事の回: r1\n') || status=$?
[[ $status == 1 && $out == *閉じない囲み* ]] || { echo "閉じない囲みは終了 1: $status $out" >&2; exit 1; }
status=0
out=$(check_report $'/note\n  確認したコミット: abc\n\n返事の回: r1\n') || status=$?
[[ $status == 1 && $out == *'2 行目'* ]] || { echo "数える行のない結果の頭は終了 1: $status $out" >&2; exit 1; }
echo 'PASS check_report: 足す返事の回: と結果の頭が数える行なら ok、閉じない囲みや数える行のない結果の頭は行と理由を出して終了 1'
