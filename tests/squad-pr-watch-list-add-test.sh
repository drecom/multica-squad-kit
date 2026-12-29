#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"

cat >"$test_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
case "$*" in
'pr view 67 --repo example/repo --json body')
	printf 'view\n' >>"$dir/body-calls"
	count=$(grep -c '^view$' "$dir/body-calls")
	[[ ! -f $dir/fail-view-$count ]] || exit 1
	[[ ! -f $dir/view-$count.json ]] || cp "$dir/view-$count.json" "$dir/body.json"
	cat "$dir/body.json"
	;;
'pr edit 67 --repo example/repo --body-file '*)
	printf 'edit\n' >>"$dir/body-calls"
	[[ ! -f $dir/fail-edit ]] || exit 1
	jq -Rs '{body: .}' <"$7" >"$dir/body.json"
	[[ ! -f $dir/edited.json ]] || cp "$dir/edited.json" "$dir/body.json"
	;;
*) printf 'Unexpected mock call: %s\n' "$*" >&2; exit 1 ;;
esac
GH
chmod +x "$test_dir/bin/gh"

allowed="$test_dir/allowed-repos"
printf 'example/repo\n' >"$allowed"
export SQUAD_KIT_ALLOWED_REPOS="$allowed"
export MULTICA_AGENT_ID=orchestrator

fail() {
	printf 'FAIL %s\n' "$1" >&2
	exit 1
}

sequence=0
put() {
	local author=$1 content=$2
	sequence=$((sequence + 1))
	jq --slurpfile base "$test_dir/comment-prototype.json" --arg author "$author" --arg content "$content" \
		--arg id "comment-$sequence" --arg at "$(printf '2026-12-01T00:00:%02dZ' "$sequence")" \
		'. + [$base[0] + {author_type: "agent", author_id: $author, id: $id, created_at: $at, content: $content}]' \
		"$test_dir/comments.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/comments.json"
}
approve() { put orchestrator "設計の確認: 通った claude-principal、claude-code-reviewer $1"; }

set_body() { printf '%s' "$1" | jq -Rs '{body: .}' >"$test_dir/body.json"; }
read_body() { jq -j .body "$test_dir/body.json" >"$1"; }
edits() { grep -c '^edit$' "$test_dir/body-calls" || true; }
run() { env -u BASH_ENV bash "$script" "$@"; }
design_version_now() {
	local out
	: >"$test_dir/body-calls"
	out=$(run design-version test-issue)
	[[ $out =~ ^設計の版:\ ([0-9a-f]{12})$ ]] || fail "設計の版の形: $out"
	printf '%s' "${BASH_REMATCH[1]}"
}

prepare() {
	reset_fixture
	sequence=0
	rm -f "$test_dir"/view-*.json "$test_dir"/fail-view-* "$test_dir/fail-edit" "$test_dir/edited.json"
	set_body "$1"
	current=$(design_version_now)
	: >"$test_dir/body-calls"
}
fresh() {
	prepare "${1-$plain}"
	approve "$current"
}

add() {
	status=0
	out=$(run list-add test-issue "${1-lib/new.sh}" "${2-関数を足す}") || status=$?
}
refused() {
	local name=$1 want=$2
	shift 2
	add "$@"
	[[ $status == 1 && $out == "変更の一覧: 足せない（"*"$want"*"）" ]] || fail "$name: 終了コード ${status}、出力 $out"
	(($(wc -l <<<"$out") == 1)) || fail "$name: 出力が 1 行でない: $out"
	[[ $(edits) == 0 ]] || fail "$name: 本文を書いた"
}
added() {
	local name=$1 expected=$2
	add
	[[ $status == 0 && $out == $'変更の一覧: 足した lib/new.sh\n設計の版: '"$current" ]] || fail "$name: 終了コード ${status}、出力 $out"
	[[ $(edits) == 1 ]] || fail "$name: 本文を書いた回数が 1 でない"
	printf '%s' "$expected" >"$test_dir/expected"
	read_body "$test_dir/actual"
	cmp -s "$test_dir/expected" "$test_dir/actual" || fail "$name: 書いた本文が違う: $(diff "$test_dir/expected" "$test_dir/actual" || true)"
	[[ $(design_version_now) == "$current" ]] || fail "$name: 足したあとの設計の版が違う"
}

row='| `lib/new.sh` | 関数を足す |'
top=$'## 概要\n\n前置き。\n\n## 設計\n\n### 決めたこと\n\n設計の中身。\n\n'
table=$'### 変更の一覧\n\n| ファイル | 変えること |\n| --- | --- |\n| `lib/old.sh`、`lib/other.sh` | 直す |\n'
tail_part=$'\n## 確認\n\n| 項目 | 結果 |\n| --- | --- |\n| a | b |\n'
plain="$top$table$tail_part"

fresh
added '表の途中' "$top$table$row"$'\n'"$tail_part"
printf '%s' "$plain" >"$test_dir/before"
diff "$test_dir/before" "$test_dir/actual" >"$test_dir/diff" || true
[[ $(grep -c '^[<>]' "$test_dir/diff") == 1 && $(grep '^[<>]' "$test_dir/diff") == "> $row" ]] || fail "本文の差が 1 行でない: $(<"$test_dir/diff")"
echo 'PASS list-add: 変更の一覧の表の最後に 1 行だけを足し、設計の版は変わらない'

crlf() { printf '%s' "$1" | sed $'s/$/\r/'; }
fresh "$(crlf "$plain")"
added 'CRLF' "$(crlf "$top$table$row"$'\n'"$tail_part")"
fresh "$top${table%$'\n'}"
added '本文の末尾が表' "$top$table$row"
crlf_end=$(crlf "$top$table")
crlf_end=${crlf_end%$'\r'}
fresh "$crlf_end"
added 'CRLF の本文の末尾が表' "$crlf_end"$'\r\n'"$row"
fenced=$'```markdown\n## 設計\n\n'"$table"$'```\n\n'
fresh "$fenced$plain"
added '囲みの中の見出しと表' "$fenced$top$table$row"$'\n'"$tail_part"
second=$'\n| 別 | 表 |\n| --- | --- |\n| c | d |\n'
fresh "$top$table$second$tail_part"
added '最初の表' "$top$table$row"$'\n'"$second$tail_part"
echo 'PASS list-add: CRLF・本文の末尾の表・コードの囲み・2 つ目の表があっても、最初の表に足す'

bare_row='`lib/bare.sh` | 既存の説明 |'
fresh "$top$table$bare_row"$'\n'"$tail_part"
added '行頭の | がない行の後ろ' "$top$table$bare_row"$'\n'"$row"$'\n'"$tail_part"
bare_table=$'### 変更の一覧\n\nファイル | 変えること\n--- | ---\n`lib/old.sh` | 直す\n'
fresh "$top$bare_table$second$tail_part"
added '行頭の | がない表' "$top$bare_table$row"$'\n'"$second$tail_part"
fresh "$top"$'### 変更の一覧\n\n<!--\n| 見本 | 表 |\n| --- | --- |\n| c | d |\n-->\n\n'"${table#*$'\n\n'}$tail_part"
added 'HTML コメントの見本の後ろの表' "$top"$'### 変更の一覧\n\n<!--\n| 見本 | 表 |\n| --- | --- |\n| c | d |\n-->\n\n'"${table#*$'\n\n'}$row"$'\n'"$tail_part"
echo 'PASS list-add: 行頭の | がない行も表の行として扱い、HTML コメントの中の表は飛ばす'

fresh "$top$table$bare_row"$'\n'"$tail_part"
refused '行頭の | がない同じファイルの行' '同じファイルの行がある' lib/bare.sh
fresh "$top"$'### 変更の一覧\n\n<!--\n| ファイル | 変えること |\n| --- | --- |\n| a | b |\n-->\n'"$tail_part"
refused '表が HTML コメントの中だけ' '表がない'
fresh "$top$tail_part"
refused '表がない' '表がない'
fresh "$top"$'### 変更の一覧\n\n後で書く。\n'"$tail_part"
refused '見出しのあとに表がない' '表がない'
fresh "$top"$'```\n'"$table"$'```\n'"$tail_part"
refused '表が囲みの中だけ' '表がない'
fresh "$top$table$tail_part"
set_body $'## 概要\n\n'"$table"
refused '## 設計 がない' '## 設計 の行がない'
fresh "$top"$'### 変更の一覧\n\n| ファイル | 変えること | 理由 |\n| --- | --- | --- |\n| a | b | c |\n'
refused '表が 3 列' '2 列でない'
fresh
refused '同じファイルの行（バッククォートの中）' '同じファイルの行がある' lib/other.sh
fresh "$top$table"$'| lib/new.sh | 直す |\n'
refused '同じファイルの行（セル全体）' '同じファイルの行がある'
prepare "$plain"
refused '確認の記録がない' '設計の確認: 通った の行がない'
prepare "$plain"
approve 0123456789ab
refused '設計の版が違う' '確認した設計の版（0123456789ab）と違う'
fresh
approve 0123456789ab
refused '最新の確認の設計の版が違う' '確認した設計の版（0123456789ab）と違う'
fresh
put orchestrator "設計の確認: 通った $current"
refused '最新の確認の行の形が違う' '行の形が正しくない'
fresh
refused '| を含む' '<変えること> に改行か | か制御文字がある' lib/new.sh 'a | b'
refused '改行を含む' '<変えること> に改行か | か制御文字がある' lib/new.sh $'a\nb'
refused 'ファイルに改行' '<ファイル> に改行か | か制御文字がある' $'lib/new.sh\n| x' b
refused '制御文字' '<変えること> に改行か | か制御文字がある' lib/new.sh $'a\tb'
refused '空のファイル' '<ファイル> が空' '' b
refused '空白だけの変えること' '<変えること> が空' lib/new.sh '   '
refused 'ファイルにバッククォート' 'バッククォートがある' 'lib/`new`.sh' b
echo 'PASS list-add: 表がない・同じファイルの行がある・確認の記録がない・設計の版が違う・表を壊す入力は、本文を書かずに終了 1'

list_head=$'### 変更の一覧\n\n'
list_body=${table#"$list_head"}
decided_head=$'## 概要\n\n前置き。\n\n## 設計\n\n### 決めたこと\n\n'
new_design=$'## 設計\n\n### 決めたこと\n\n変えた中身。\n\n'"$table$tail_part"
mismatch='設計の版を照合した範囲と、変更の一覧の場所が合わない'
stale() {
	local name=$1 before=$2 after=$3
	prepare "$before"
	approve "$current"
	set_body "$after"
	[[ $(design_version_now) == "$current" ]] || fail "$name: 設計の版の照合が通る入力になっていない"
	: >"$test_dir/body-calls"
	refused "$name" "$mismatch"
}
overview=$'## 概要\n\n前置き。\n\n'
stale 'T2 旧設計が HTML コメントの中' "$plain" "$overview"$'<!--\n'"${top#"$overview"}$list_head"$'-->\n\n'"$new_design"
stale 'T2 本文の先頭から一覧の見出しまで HTML コメントの中' "$plain" $'<!--\n'"$top$list_head"$'-->\n\n'"$new_design"
commented_heading="$top"$'<!--\n### 変更の一覧\n-->\n\n'
stale 'T3 設計の版の範囲の終わりが HTML コメントの中の一覧の見出し' "$commented_heading$table$tail_part" "$commented_heading"$'変えた中身。\n\n'"$table$tail_part"
commented_section="$top"$'<!--\n## 旧\n-->\n\n'
stale 'T3 設計の版の範囲の終わりが HTML コメントの中の ## の行' "$commented_section$table$tail_part" "$commented_section"$'変えた中身。\n\n'"$table$tail_part"
compact=$'## 設計\n設計の中身。\n'"$list_head"
stale 'T4 ## 設計 が HTML の塊の中' "$compact$list_body$tail_part" $'<div>\n'"${compact/$'\n\n'/$'\n'}"$'</div>\n\n'"$new_design"
stale 'T4 ## 設計 が数式の囲みの中' "$plain" $'$$\n'"$top$list_head"$'$$\n\n'"$new_design"
stale 'T5 囲みの判定が設計の版の計算と違う' "$plain" $'```a`b\n'"${new_design}"$'```\n\n'"$plain"
echo 'PASS list-add: 設計の版を照合した範囲と追加先の一覧の場所が違う本文は、書かずに終了 1'

kept() {
	local name=$1 between=$2
	fresh "$top$between$table$tail_part"
	added "$name" "$top$between$table$row"$'\n'"$tail_part"
}
kept 'T6 コードの囲みの中の見出し' $'```\n## 見本\n### 変更の一覧\n確認\n---\n```\n\n'
kept 'T7 引用の中の見出し' $'> ## 確認\n> ### 変更の一覧\n>\n> 確認\n> ---\n\n'
kept 'T8 レベル 3 以下の見出し' $'### ほか\n\n  ### 字下げ\n\n#### 細目\n\n'
kept 'T9 字下げ 4 以上の ## の行' $'    ## 確認\n\n'
kept 'T10 水平線' $'---\n\n'
echo 'PASS list-add: コードの囲み・引用・レベル 3 以下の見出し・字下げ 4 以上・水平線は、設計の境界にしない'

headings=(
	'T11 字下げした ##' $'  ## 確認\n\n'
	'T12 タブ区切りの ##' $'##\t確認\n\n'
	'T13 --- の下線形式' $'確認\n---\n\n'
	'T14 === の下線形式' $'確認\n===\n\n'
	'T15 レベル 1' $'# 補足\n\n'
	'T15 字下げしたレベル 1' $'   # 補足\n\n'
	'T16 リストの項目の下の字下げした ##' $'- 項目\n\n  ## 確認\n\n'
	'T16 リストの項目の下の下線形式' $'- 項目\n\n  確認\n  ---\n\n'
	'T17 HTML の h2' $'<h2>確認</h2>\n\n'
	'T17 HTML の h1' $'<H1 align="left">確認</H1>\n\n'
)
for ((i = 0; i < ${#headings[@]}; i += 2)); do
	fresh "$top${headings[i + 1]}$table$tail_part"
	refused "${headings[i]}: 一覧の見出しの前" '表がない'
	fresh "$top$list_head${headings[i + 1]}$list_body$tail_part"
	refused "${headings[i]}: 一覧の見出しと表の間" '表がない'
done
fresh "$top$list_head"$'### ほか\n\n'"$list_body$tail_part"
refused 'T18 一覧の見出しと表の間のレベル 3' '表がない'
fresh "$decided_head"$'設計の中身。\n\n  '"$table$tail_part"
refused 'T19 字下げした一覧の見出し' '表がない'
echo 'PASS list-add: 字下げ・タブ・下線形式・レベル 1・リストの中・HTML の見出しの先の表には足さない'

prepare "$plain"
put designer "設計の確認: 通った claude-principal $current"
refused 'リーダー以外の確認の行' '設計の確認: 通った の行がない'
prepare "$plain"
put orchestrator $'> 設計の確認: 通った claude-principal '"$current"
refused '引用の中の確認の行' '設計の確認: 通った の行がない'
fresh
printf 'example/other\n' >"$allowed"
refused 'リポジトリが一覧にない' 'リポジトリの一覧にない'
printf 'example/repo\n' >"$allowed"
fresh
printf 'issue get test-issue' >"$test_dir/fail"
refused 'タスクを読めない' 'タスクを読めない'
fresh
printf 'issue comment list' >"$test_dir/fail"
refused 'コメントを読めない' 'コメントを読めない'
fresh
: >"$test_dir/fail-view-1"
refused '本文を読めない' 'PR の本文を読めない'
echo 'PASS list-add: リーダー以外の確認の行、一覧にないリポジトリ、読めないタスク・コメント・本文は、本文を書かずに終了 1'

fresh
jq -n --arg body "${plain/前置き。/直した前置き。}" '{body: $body}' >"$test_dir/view-2.json"
refused '読み直した本文が変わった' '読み直した PR の本文が変わっている'
fresh
: >"$test_dir/fail-view-2"
refused '読み直せない' 'PR の本文を読み直せない'
fresh
: >"$test_dir/fail-edit"
add
[[ $status == 1 && $out == '変更の一覧: 足せない（gh が PR の本文を書き込めない）' && $(edits) == 1 ]] || fail "gh の書き込みの失敗: 終了コード ${status}、出力 $out"
fresh
jq -n --arg body "$plain" '{body: $body}' >"$test_dir/edited.json"
add
[[ $status == 1 && $out == '変更の一覧: 書いたあとの本文が違う（読んだ本文が書いた本文と一致しない）' && $(edits) == 1 ]] || fail "書いたあとの本文が違う: 終了コード ${status}、出力 $out"
read_body "$test_dir/actual"
printf '%s' "$plain" | cmp -s - "$test_dir/actual" || fail '書いたあとの本文が違うときに本文を戻そうとした'
fresh
: >"$test_dir/fail-view-3"
add
[[ $status == 1 && $out == '変更の一覧: 書いたあとの本文が違う（PR の本文を読み直せない）' && $(edits) == 1 ]] || fail "書いたあとに読めない: 終了コード ${status}、出力 $out"
echo 'PASS list-add: 書く直前に本文が変われば書かず、書いたあとの本文が違えば戻さずに知らせる'

fresh
for count in 2 4; do
	args=(test-issue lib/new.sh b extra)
	status=0
	out=$(run list-add "${args[@]:0:count}" 2>&1) || status=$?
	[[ $status == 2 && $out == '使い方: '*'list-add <タスク> <ファイル> <変えること>'* ]] || fail "引数 $count 個: 終了コード ${status}、出力 $out"
done
[[ $(edits) == 0 ]] || fail '引数の数が違うのに本文を書いた'
echo 'PASS list-add: 引数の数が違えば使い方を出して終了 2'
