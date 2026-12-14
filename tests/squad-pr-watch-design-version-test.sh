#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
reset_fixture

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

body "${head}${section}"
first=$(version)
[[ $first =~ ^設計の版:\ [0-9a-f]{12}$ ]] || { echo "FAIL 設計の版の形: $first" >&2; exit 1; }
body "${head}${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL 同じセクションから違う設計の版が出た' >&2; exit 1; }
body $'## 概要\n\n別の前置き。\n\n'"${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL セクションの前の変更で設計の版が変わった' >&2; exit 1; }
echo 'PASS design-version: 同じセクションからは同じ設計の版が出る'

body "${head}${section/設計の中身。/設計の中身を変えた。}"
changed=$(version)
[[ $changed != "$first" ]] || { echo 'FAIL セクションを変えても設計の版が同じ' >&2; exit 1; }
body "${head}${section/決めたこと/決めたことの見出し}"
[[ $(version) != "$first" ]] || { echo 'FAIL 見出しを変えても設計の版が同じ' >&2; exit 1; }
echo 'PASS design-version: セクションを変えると違う設計の版が出る'

body "${head}${section/| a | b |/| c | d | e |}"
[[ $(version) == "$first" ]] || { echo 'FAIL 変更の一覧の変更で設計の版が変わった' >&2; exit 1; }
body "${head}${section}"$'\n\n\n'
[[ $(version) == "$first" ]] || { echo 'FAIL 末尾の空行で設計の版が変わった' >&2; exit 1; }
body "$(printf '%s' "${head}${section}" | sed 's/$/\r/')"
[[ $(version) == "$first" ]] || { echo 'FAIL CRLF で設計の版が変わった' >&2; exit 1; }
body "$(printf '%s' "${head}${section}" | sed 's/$/  /')"
[[ $(version) == "$first" ]] || { echo 'FAIL 行末の空白で設計の版が変わった' >&2; exit 1; }
echo 'PASS design-version: 変更の一覧だけの変更と CRLF・行末の空白・末尾の空行は同じ設計の版になる'

noindex=$'## 設計\n\n決めたこと。\n'
body "${head}${noindex}"$'\n## 注意\n\n別のセクション。\n'
with_next=$(version)
body "${head}${noindex}"$'\n## 注意\n\n別のセクションを書き換えた。\n'
[[ $(version) == "$with_next" ]] || { echo 'FAIL 次の ## の見出しのあとで設計の版が変わった' >&2; exit 1; }
body "${head}${noindex}"
[[ $(version) == "$with_next" ]] || { echo 'FAIL 本文の終わりまで取る設計の版が違う' >&2; exit 1; }
echo 'PASS design-version: 変更の一覧がなければ次の見出しか本文の終わりまでを取る'

fence='```'
example="${fence}markdown"$'\n## 注意\n\n### 変更の一覧\n\n## 設計\n\n例の中身。\n'"${fence}"$'\n'
fenced_section=$'## 設計\n\n### 決めたこと\n\n前半。\n\n'"${example}"$'\n例より後ろの設計。\n\n### 変更の一覧\n\n| a | b |\n'
body "${head}${fenced_section}"
fenced=$(version)
body "${head}${fenced_section/例より後ろの設計。/例より後ろの設計を変えた。}"
[[ $(version) != "$fenced" ]] || { echo 'FAIL 囲みの中の見出しより後ろの設計を変えても設計の版が同じ' >&2; exit 1; }
body "${head}${fenced_section/前半。/前半を変えた。}"
[[ $(version) != "$fenced" ]] || { echo 'FAIL 前半を変えても設計の版が同じ' >&2; exit 1; }
body "${head}${fenced_section}"$'\n## 注意\n\n別のセクション。\n'
[[ $(version) == "$fenced" ]] || { echo 'FAIL 囲みの外の次の見出しより後ろで設計の版が変わった' >&2; exit 1; }
body "${head}${example}"
status=0
out=$(version) || status=$?
[[ $status == 1 && $out == '設計の版: 読めない（本文に ## 設計 の行がない'* ]] || { echo "FAIL 囲みの中だけの ## 設計: $status $out" >&2; exit 1; }
body "${head}${example}"$'\n'"${section}"
[[ $(version) == "$first" ]] || { echo 'FAIL 囲みの中の ## 設計 の例が、本物のセクションの設計の版を変えた' >&2; exit 1; }
echo 'PASS design-version: コードの囲みの中の見出しはセクションの境界にしない'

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

pr_awk=$(grep -o "awk '.*' \`\`" "$root/common/skills/squad-handoff/references/pr.md" | sed -E "s/^awk '(.*)' \`\`$/\1/")
[[ -n $pr_awk ]] || { echo 'FAIL pr.md の awk を読めない' >&2; exit 1; }
awk_cut() { printf '%s' "$1" | awk "$pr_awk"; }
f4='````'
f3='```'
real=$'## 設計\n\n本物の設計。\n\n### 変更の一覧\n\n| a | b |\n'
kinds_head=$'## 概要\n\n前置き。\n\n'
check_kind() {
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
inner_section=$'## 設計\n\n前半。\n\n'"$f4"$'text\n'"$f3"$'\n## 注意\n'"$f3"$'\n'"$f4"$'\n\n後半。\n'
check_kind 'セクションの中の入れ子の囲み' "${kinds_head}${inner_section}" '## 設計' "${kinds_head}${inner_section}"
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
[[ $(version) =~ ^設計の版:\ [0-9a-f]{12}$ ]] || { echo 'FAIL 字下げ 4 つの記号のあとのセクションを読めない' >&2; exit 1; }
lf="${kinds_head}${nested}${real}"
crlf=${lf//$'\n'/$'\r\n'}
[[ $(awk_cut "$crlf") == "$(awk_cut "$lf")" ]] || { echo 'FAIL CRLF の切り出しが LF と違う' >&2; exit 1; }
[[ -n $(awk_cut "$crlf") ]] || { echo 'FAIL CRLF の本文で切り出しが空' >&2; exit 1; }
body "$lf"
a=$(version)
body "$crlf"
[[ $(version) == "$a" ]] || { echo 'FAIL CRLF の設計の版が LF と違う' >&2; exit 1; }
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
echo 'PASS design-version: pr_url なし・リポジトリの食い違い・一覧にない・gh の失敗・セクションなしは 1 で終わる'
