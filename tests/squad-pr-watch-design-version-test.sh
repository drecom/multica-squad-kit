#!/usr/bin/env bash
# squad-pr-watch design-version が、PR の本文の「## 設計」の節から決まる設計の版を出し、読めないときは 1 で終わることを確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
reset_fixture

# gh は PR の本文を返すだけにする。本文は $test_dir/body.json（{"body": ...}）から読む。
cat >"$test_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
[[ -f $PR_WATCH_TEST_DIR/fail-gh ]] && { echo 'gh mock failure' >&2; exit 1; }
[[ "${1-} ${2-} ${3-} ${4-} ${5-}" == "pr view 67 --repo example/repo" ]] || { echo "Unexpected mock call: $*" >&2; exit 1; }
cat "$PR_WATCH_TEST_DIR/body.json"
GH
chmod +x "$test_dir/bin/gh"

allowed="$test_dir/allowed-repos"
printf 'example/repo\n' >"$allowed"
export SQUAD_KIT_ALLOWED_REPOS="$allowed"
export MULTICA_AGENT_ID=orchestrator

body() { jq -n --arg body "$1" '{body: $body}' >"$test_dir/body.json"; }
version() { env -u BASH_ENV bash "$script" design-version test-issue; }

section=$'## 設計\n\n### 決めたこと\n\n設計の中身。\n\n### 変更の一覧\n\n| ファイル | 変えること |\n| --- | --- |\n| a | b |\n'
head=$'## 概要\n\n前置き。\n\n'

# 同じ節からは同じ設計の版が出て、1 行の `設計の版: <12 桁>` で 0 で終わる。
body "${head}${section}"
first=$(version)
[[ $first =~ ^設計の版:\ [0-9a-f]{12}$ ]] || { echo "FAIL 設計の版の形: $first" >&2; exit 1; }
body "${head}${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL 同じ節から違う設計の版が出た' >&2; exit 1; }
# 節の前のテンプレートの部分を変えても、設計の版は変わらない。
body $'## 概要\n\n別の前置き。\n\n'"${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL 節の前の変更で設計の版が変わった' >&2; exit 1; }
echo 'PASS design-version: 同じ節からは同じ設計の版が出る'

# 節の中身を変えると、違う設計の版が出る。
body "${head}${section/設計の中身。/設計の中身を変えた。}"
changed=$(version)
[[ $changed != "$first" ]] || { echo 'FAIL 節を変えても設計の版が同じ' >&2; exit 1; }
# 変更の一覧より前の見出しを変えても設計の版が変わる。
body "${head}${section/決めたこと/決めたことの見出し}"
[[ $(version) != "$first" ]] || { echo 'FAIL 見出しを変えても設計の版が同じ' >&2; exit 1; }
echo 'PASS design-version: 節を変えると違う設計の版が出る'

# 変更の一覧だけの変更、CRLF、行末の空白、末尾の空行は、同じ設計の版になる。
body "${head}${section/| a | b |/| c | d | e |}"
[[ $(version) == "$first" ]] || { echo 'FAIL 変更の一覧の変更で設計の版が変わった' >&2; exit 1; }
body "${head}${section}"$'\n\n\n'
[[ $(version) == "$first" ]] || { echo 'FAIL 末尾の空行で設計の版が変わった' >&2; exit 1; }
body "$(printf '%s' "${head}${section}" | sed 's/$/\r/')"
[[ $(version) == "$first" ]] || { echo 'FAIL CRLF で設計の版が変わった' >&2; exit 1; }
body "$(printf '%s' "${head}${section}" | sed 's/$/  /')"
[[ $(version) == "$first" ]] || { echo 'FAIL 行末の空白で設計の版が変わった' >&2; exit 1; }
echo 'PASS design-version: 変更の一覧だけの変更と CRLF・行末の空白・末尾の空行は同じ設計の版になる'

# 変更の一覧がなければ次の `## ` の見出しの前まで、どちらもなければ本文の終わりまでを取る。
noindex=$'## 設計\n\n決めたこと。\n'
body "${head}${noindex}"$'\n## 注意\n\n別の節。\n'
with_next=$(version)
body "${head}${noindex}"$'\n## 注意\n\n別の節を書き換えた。\n'
[[ $(version) == "$with_next" ]] || { echo 'FAIL 次の ## の見出しのあとで設計の版が変わった' >&2; exit 1; }
body "${head}${noindex}"
[[ $(version) == "$with_next" ]] || { echo 'FAIL 本文の終わりまで取る設計の版が違う' >&2; exit 1; }
echo 'PASS design-version: 変更の一覧がなければ次の見出しか本文の終わりまでを取る'

# コードの囲みの中の `## ` や `### 変更の一覧` は節の境界にしない。設計の版は囲みの外の設計だけで決まる。
fence='```'
example="${fence}markdown"$'\n## 注意\n\n### 変更の一覧\n\n## 設計\n\n例の中身。\n'"${fence}"$'\n'
fenced_section=$'## 設計\n\n### 決めたこと\n\n前半。\n\n'"${example}"$'\n例より後ろの設計。\n\n### 変更の一覧\n\n| a | b |\n'
body "${head}${fenced_section}"
fenced=$(version)
body "${head}${fenced_section/例より後ろの設計。/例より後ろの設計を変えた。}"
[[ $(version) != "$fenced" ]] || { echo 'FAIL 囲みの中の見出しより後ろの設計を変えても設計の版が同じ' >&2; exit 1; }
# 囲みの中の見出しを変えても、囲みの外の設計の一部なので設計の版は変わる。境界で切れていれば、前半の変更だけが設計の版に出る。
body "${head}${fenced_section/前半。/前半を変えた。}"
[[ $(version) != "$fenced" ]] || { echo 'FAIL 前半を変えても設計の版が同じ' >&2; exit 1; }
# 囲みの外の次の ## 見出しより後ろは設計の版に入らない。
body "${head}${fenced_section}"$'\n## 注意\n\n別の節。\n'
[[ $(version) == "$fenced" ]] || { echo 'FAIL 囲みの外の次の見出しより後ろで設計の版が変わった' >&2; exit 1; }
# 囲みの中にだけ `## 設計` があり、外にないときは、節がないものとして 1 で終わる。
body "${head}${example}"
status=0
out=$(version) || status=$?
[[ $status == 1 && $out == '設計の版: 読めない（本文に ## 設計 の行がない'* ]] || { echo "FAIL 囲みの中だけの ## 設計: $status $out" >&2; exit 1; }
# 囲みの中に `## 設計` を置いた例のあとに本物の `## 設計` がある本文は、本物の節から設計の版を決める。
body "${head}${example}"$'\n'"${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL 囲みの中の ## 設計 の例が、本物の節の設計の版を変えた' >&2; exit 1; }
echo 'PASS design-version: コードの囲みの中の見出しは節の境界にしない'

# 読めないときは、理由を添えた 1 行を標準出力に出して 1 で終わる。
expect_unreadable() {
	local reason=$1 out status=0
	out=$(version) || status=$?
	if ((status != 1)) || [[ $out != "設計の版: 読めない（${reason}"* ]] || (($(wc -l <<<"$out") != 1)); then
		printf 'FAIL 読めないときの扱い（%s）: 終了コード %s、出力 %s\n' "$reason" "$status" "$out" >&2
		exit 1
	fi
}

body "${head}設計がない本文。"$'\n'
expect_unreadable '本文に ## 設計 の行がない'

body "${head}${section}"
touch "$test_dir/fail-gh"
expect_unreadable 'PR の本文を読めない'
rm -f "$test_dir/fail-gh"

# ---- 本文の切り出しの入力の種類の表。design-version（python）と pr.md の awk を、同じ本文で同じ規則に照らす。
# | 種類 | 本文 | 期待 |
# | 入れ子の囲み（外 4 つ、中に 3 つと見出し） | 囲みの例のあとに本物の節 | 本物の節から切る。例の見出しは境界にしない |
# | 閉じが短い囲み（外 4 つ、3 つの行） | 3 つの行では閉じない | 外が閉じるまで節の一部にしない |
# | 別の文字の囲み（外 ```、中に ~~~） | ~~~ の行では閉じない | 外が閉じるまで続く |
# | 字下げ 4 つ以上の記号 | 囲みでなく、普通の行 | 囲みを始めない |
# | CRLF | 同じ本文の改行だけが違う | LF と同じ設計の版、同じ切り出し |
pr_awk=$(grep -o "awk '.*' \`\`" "$root/common/skills/squad-handoff/references/pr.md" | sed -E "s/^awk '(.*)' \`\`$/\1/")
[[ -n $pr_awk ]] || { echo 'FAIL pr.md の awk を読めない' >&2; exit 1; }
awk_cut() { printf '%s' "$1" | awk "$pr_awk"; }
f4='````'
f3='```'
real=$'## 設計\n\n本物の設計。\n\n### 変更の一覧\n\n| a | b |\n'
kinds_head=$'## 概要\n\n前置き。\n\n'
check_kind() { # 名前 本文 期待する切り出しの先頭の行 期待する設計の版を出す本文
	local name=$1 text=$2 first=$3 same=$4 got
	got=$(awk_cut "$text" | head -1)
	[[ $got == "$first" ]] || { echo "FAIL ${name}: awk の切り出しの先頭が違う: ${got}" >&2; exit 1; }
	body "$text"
	got=$(version)
	body "$same"
	[[ $got == "$(version)" ]] || { echo "FAIL ${name}: 設計の版が期待の本文と違う" >&2; exit 1; }
}
nested=$f4$'markdown\n## 注意\n'"$f3"$'\n## 設計\n'"$f3"$'\n'"$f4"$'\n'
check_kind '入れ子の囲み' "${kinds_head}${nested}${real}" '## 設計' "${kinds_head}${real}"
# 外の囲みの中の 3 つの記号と見出しは、節の途中でも境界にならない。
inner_section=$'## 設計\n\n前半。\n\n'"$f4"$'text\n'"$f3"$'\n## 注意\n'"$f3"$'\n'"$f4"$'\n\n後半。\n'
check_kind '節の中の入れ子の囲み' "${kinds_head}${inner_section}" '## 設計' "${kinds_head}${inner_section}"
body "${kinds_head}${inner_section}"
a=$(version)
body "${kinds_head}${inner_section/後半。/後半を変えた。}"
[[ $(version) != "$a" ]] || { echo 'FAIL 入れ子の囲みのあとの設計を変えても設計の版が同じ' >&2; exit 1; }
short_close=$f4$'\n'"$f3"$'\n## 注意\n'"$f4"$'\n'
check_kind '閉じが短い囲み' "${kinds_head}${short_close}${real}" '## 設計' "${kinds_head}${real}"
tilde_in_backtick=$f3$'\n~~~\n## 注意\n'"$f3"$'\n'
check_kind '別の文字の囲み' "${kinds_head}${tilde_in_backtick}${real}" '## 設計' "${kinds_head}${real}"
indented=$'    ```\n'
check_kind '字下げ 4 つの記号は囲みでない' "${kinds_head}${indented}${real}" '## 設計' "${kinds_head}${indented}${real}"
body "${kinds_head}${indented}"$'## 設計\n\n中身。\n'
[[ $(version) =~ ^設計の版:\ [0-9a-f]{12}$ ]] || { echo 'FAIL 字下げ 4 つの記号のあとの節を読めない' >&2; exit 1; }
# CRLF は LF と同じ切り出しと設計の版になる。
lf="${kinds_head}${nested}${real}"
crlf=${lf//$'\n'/$'\r\n'}
[[ $(awk_cut "$crlf") == "$(awk_cut "$lf")" ]] || { echo 'FAIL CRLF の切り出しが LF と違う' >&2; exit 1; }
[[ -n $(awk_cut "$crlf") ]] || { echo 'FAIL CRLF の本文で切り出しが空' >&2; exit 1; }
body "$lf"
a=$(version)
body "$crlf"
[[ $(version) == "$a" ]] || { echo 'FAIL CRLF の設計の版が LF と違う' >&2; exit 1; }
# 節がなければ、awk は何も出さない。
[[ -z $(awk_cut "${kinds_head}${nested}") ]] || { echo 'FAIL 囲みの中だけの ## 設計 を切り出した' >&2; exit 1; }
echo 'PASS design-version: 入れ子の囲み・閉じが短い囲み・別の文字の囲み・字下げ・CRLF の表のとおり、設計の版の計算と pr.md の awk が同じ規則で切る'


printf 'other/repo\n' >"$allowed"
expect_unreadable 'PR のリポジトリがプロジェクトのリポジトリの一覧にない'
printf 'example/repo\n' >"$allowed"

original=$(cat "$test_dir/task.json")
jq '.metadata.repository = "example/other"' <<<"$original" >"$test_dir/task.json"
expect_unreadable 'PR の URL が作業先と違う'
jq 'del(.metadata.pr_url)' <<<"$original" >"$test_dir/task.json"
expect_unreadable 'metadata に pr_url がない'
printf '%s' "$original" >"$test_dir/task.json"
echo 'PASS design-version: pr_url なし・リポジトリの食い違い・一覧にない・gh の失敗・節なしは 1 で終わる'
