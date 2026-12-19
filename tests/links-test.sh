#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/links.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
check() { python3 "$root/scripts/check-links.py" "$@"; }

template=.github/pull_request_template.md
grep -Fq '[足す条件](https://github.com/drecom/multica-squad-kit/blob/main/CONTRIBUTING.md#手順を足す条件)' "$root/$template" || {
    echo "FAIL links: $template の「足す条件」が main の CONTRIBUTING.md の見出しを指していない" >&2
    exit 1
}
printf '# 確認\n\n[足す条件](../../CONTRIBUTING.md#手順を足す条件)\n' >"$test_dir/heading.md"
check "$test_dir/heading.md" >/dev/null || {
    echo "FAIL links: $template が指す CONTRIBUTING.md の見出し「手順を足す条件」がない" >&2
    exit 1
}
echo 'PASS links: PR テンプレートの絶対リンクが指す見出しがある'

markdown=()
while IFS= read -r -d '' file; do
	[[ ! -f $root/$file ]] || markdown+=("$root/$file")
done < <(git -C "$root" ls-files -z -- '*.md')
[[ ${#markdown[@]} -gt 0 ]]
check "${markdown[@]}"
echo 'PASS links: リポジトリの Markdown のリンクの行き先は、すべてある'

printf '# タイトル\n\nあ。\n' >"$test_dir/b.md"
deny() {
	local name=${4:-ng.md}
	printf '%b' "$1" >"$test_dir/$name"
	if check "$test_dir/$name" >/dev/null 2>"$test_dir/err"; then echo "FAIL links: 通ってしまった: $3" >&2; exit 1; fi
	grep -qF "$name:$2: リンク: $3" "$test_dir/err" || { echo "FAIL links: 場所か理由が違う: $3" >&2; cat "$test_dir/err" >&2; exit 1; }
}
ok() {
	local name=${2:-ok.md}
	printf '%b' "$1" >"$test_dir/$name"
	check "$test_dir/$name" >/dev/null
}
deny '# タイトル\n\n[先](none.md)\n' 3 'none.md のファイルがない'
deny '# タイトル\n\n[先](b.md#ない)\n' 3 'b.md#ない の見出しがない'
deny '# タイトル\n\n[先](#ない)\n' 3 '#ない の見出しがない'
deny '# タイトル\n\n[先]: none.md\n' 3 'none.md のファイルがない'
ok '# タイトル\n\n[先](b.md#タイトル) と [先](https://example.com/x) と `[先](none.md)` と [先](#タイトル)\n'
echo 'PASS links: ファイルや見出しがないリンクは、行の番号と理由を添えて落ち、あるリンクは通る'

ok '# タイトル\n\n## 同じ\n\n## 同じ\n\n[先](#同じ-1)\n'
deny '# タイトル\n\n## 同じ\n\n## 同じ\n\n[先](#同じ-2)\n' 7 '#同じ-2 の見出しがない'
ok '# タイトル\n\n## 手順・確認（例）\n\n[先](#手順確認例)\n'
deny '# タイトル\n\n## 手順・確認（例）\n\n[先](#手順・確認（例）)\n' 5 '#手順・確認（例） の見出しがない'
echo 'PASS links: 同じ見出しの 2 つ目は「-1」、日本語の見出しは「・」と（）を除いた形で指す'

deny '# タイトル\n\n`<a id="fake"></a>`\n[先](#fake)\n' 4 '#fake の見出しがない'
deny '# タイトル\n\n<!-- <a id="fake"></a> -->\n[先](#fake)\n' 4 '#fake の見出しがない'
deny '# タイトル\n\n<!--\n<a id="fake"></a>\n-->\n[先](#fake)\n' 6 '#fake の見出しがない'
ok '# タイトル <!-- comment -->\n\n[先](#タイトル)\n<a id="real"></a>\n[先](#real)\n'
ok '# タイトル <!-- ` -->\n\n[先](#タイトル) と `<!--`\n'
ok '# タイトル\n\n<!-- [先](none.md) -->\n'
echo 'PASS links: コメントとインラインコードをアンカーに数えず、見出しからコメントを除く'

for ticks in '`' '``' '```' '````'; do
    ok "# タイトル\n\n文中 ${ticks}[先](none.md) <!--${ticks}\n[先](#タイトル)\n"
    ok "# タイトル\n\n文中 ${ticks}例\n[先](none.md) <!--${ticks}\n[先](#タイトル)\n"
    deny "# タイトル\n\n文中 ${ticks}例\n<a id=\"fake\"></a>${ticks}\n[先](#fake)\n" 5 '#fake の見出しがない'
    deny "# タイトル\n\n文中 ${ticks}<!--\n[先](none.md)${ticks}\n[先](missing.md)\n" 5 'missing.md のファイルがない'
done
ok '# タイトル\n\n> 文中 `例\n> [先](none.md) <!--`\n\n[先](#タイトル)\n'
deny '# タイトル\n\n文中 `例\n\n[先](missing.md)`\n' 5 'missing.md のファイルがない'
deny '# タイトル\n\n文中 `例\n## セクション\n[先](missing.md)`\n' 5 'missing.md のファイルがない'
deny '# タイトル\n\n> 文中 `例\n[先](missing.md)`\n' 4 'missing.md のファイルがない'
deny '# タイトル\n\n文中 `例\n```text\n`\n```\n[先](missing.md)\n' 7 'missing.md のファイルがない'
echo 'PASS links: 単行と複数行のコードスパンを隠し、区切りの長さと段落・見出し・引用・フェンスの境界を守る'

for marker in '```' '~~~' '````' '~~~~'; do
    deny "# タイトル\n\n<!--\n${marker}text\n[先](none.md)\n-->\n[先](missing.md)\n" 7 'missing.md のファイルがない'
    ok "# タイトル\n\n<!--\n${marker}text\n[先](none.md)\n-->\n<a id=\"real\"></a>\n[先](#real)\n"
    deny "# タイトル\n\n<!-- ${marker} <a id=\"fake\"></a> -->\n[先](#fake)\n" 4 '#fake の見出しがない'
    deny "# タイトル\n\n${marker}text\n<!-- [先](none.md)\n<a id=\"fake\"></a>\n${marker}\n[先](missing.md)\n" 7 'missing.md のファイルがない'
    deny "# タイトル\n\n${marker}text\n<a id=\"fake\"></a>\n${marker}\n[先](#fake)\n" 6 '#fake の見出しがない'
done
ok '# タイトル\n\n<!-- ` と `` --> [先](#タイトル) <!-- 別 -->\n'
deny '# タイトル\n\n<!-- `例\n[先](none.md)` --> [先](missing.md)\n' 4 'missing.md のファイルがない'
ok '# タイトル <!-- comment -->\n\n<!--\n# タイトル\n<a id="fake"></a>\n-->\n[先](#タイトル)\n'
deny '# タイトル\n\n文中 `例\n[名前]: none.md`\n[先](missing.md)\n' 5 'missing.md のファイルがない'
deny '# タイトル\n\n<!--\n```text\n--> [先](missing.md)\n' 5 'missing.md のファイルがない'
deny '# タイトル\n\n> <!--\n> ~~~text\n> -->\n[先](missing.md)\n' 6 'missing.md のファイルがない'
ok '# タイトル\n\n````text\n```\n~~~\n<!--\n[先](none.md)\n````\n[先](#タイトル)\n'
ok '# タイトル\n\n```text\n```text\n[先](none.md)\n```\n[先](#タイトル)\n'
deny '# タイトル\n\n> ```text\n> <!--\n[先](missing.md)\n' 5 'missing.md のファイルがない'
echo 'PASS links: コメント内のフェンスとコード、フェンス内のコメントを隠し、閉じた後の本文は検査する'

deny '# タイトル\n\n- 項目\n\n    [先](missing.md)\n' 5 'missing.md のファイルがない'
deny '# タイトル\n\n-\t項目\n\n\t[先](missing.md)\n' 5 'missing.md のファイルがない'
echo 'PASS links: 箇条書きの項目に続く字下げした段落の切れたリンクも検査する'

ok '# 記録\n\n## 次のバージョン\n\n## v1.0.0\n\n[先](b.md#ない)\n' CHANGELOG.md
deny '# 記録\n\n## 次のバージョン\n\n[先](b.md#ない)\n\n## v1.0.0\n' 5 'b.md#ない の見出しがない' CHANGELOG.md
deny '# 記録\n\n## v1.0.0\n\n[先](none.md#ない)\n' 5 'none.md#ない のファイルがない' CHANGELOG.md
deny '# タイトル\n\n## v1.0.0\n\n[先](b.md#ない)\n' 5 'b.md#ない の見出しがない'
echo 'PASS links: CHANGELOG.md の公開済みのバージョンのセクションでは、リンク先のファイルがあるかだけを検査し、見出しは検査しない'
