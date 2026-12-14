#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/style.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
check() { python3 "$root/scripts/check-style.py" "$@"; }

check
echo 'PASS style: リポジトリの対象の文書は、対象外の一覧にあるものを除いて検査を通る'

deny() {
	printf '%b' "$1" >"$test_dir/ng.md"
	if check "$test_dir/ng.md" >/dev/null 2>"$test_dir/err"; then echo "FAIL style: 通ってしまった: $3" >&2; exit 1; fi
	grep -qF "ng.md:$2: $3" "$test_dir/err" || { echo "FAIL style: 場所か決まりの名前が違う: $3" >&2; cat "$test_dir/err" >&2; exit 1; }
}
fix() {
	printf '%b' "$1" >"$test_dir/ok.md"
	check "$test_dir/ok.md" >/dev/null
}
deny '# タイトル\n\n文末は です。\n' 3 '文体: 文末を「です」「ます」にしない'
fix '# タイトル\n\n文末は常体にする。\n'
deny '# タイトル\n\n0123456789012345678901234567890123456789012345678901234567890123456789012345678901 字。\n' 3 '文と段落の長さ: 1 文は 80 字まで'
deny '# タイトル\n\nあ、い、う、え、お。\n' 3 '文と段落の長さ: 1 文の読点は 3 つまで'
deny '# タイトル\n\nあ。い。う。え。お。\n' 3 '文と段落の長さ: 1 段落は 4 文まで'
deny '# タイトル\n\n- あ。い。う。\n' 3 '文と段落の長さ: 箇条書きの 1 項目は 2 文まで'
deny '# タイトル\n\n文，です\n' 3 '句読点: 全角のカンマ'
deny '# タイトル\n\n- 項目。\n' 3 '句読点: 箇条書きの項目・表のセル・見出しの末尾に「。」を付けない'
deny '# タイトル\n\n日本語(括弧)にする。\n' 3 '句読点: 日本語を含む括弧は全角の（）にする'
deny '# タイトル\n\nＡＢＣ を使う。\n' 3 '全角と半角: 全角の英数字'
deny '# タイトル\n\n日本語abc日本語にする。\n' 3 '全角と半角: 日本語と、半角の英数字・インラインコードの間に、半角の空白を 1 つ置く'
deny '# タイトル\n\n日本語、 次の文にする。\n' 3 '全角と半角: 句読点と括弧の前後に空白を置かない'
deny '# タイトル\n\n文を書く。  \n' 3 '改行: 行の末尾に空白を置かない'
deny '# タイトル\n\n```\nコード\n```\n' 3 '箇条書き・表・コード・注記: コードブロックには言語を書く'
deny '# タイトル\n\n```bash\n$ ls\n```\n' 4 '箇条書き・表・コード・注記: コマンドの前に、プロンプトの「$」を付けない'
deny '# タイトル\n\n- 親\n  - 子\n    - 孫\n' 5 '箇条書き・表・コード・注記: 箇条書きの入れ子は 1 段までにする'
deny '# タイトル\n\n![図](a.png)\n' 3 '図: 画像を置かず、図は mermaid のコードブロックにする'
deny '# タイトル\n\n[ここ](a.md)を読む。\n' 3 'リンク: リンクの文字を「こちら」「ここ」「リンク」にしない'
deny '# タイトル\n\n[あ](https://github.com/x/multica-squad-kit/blob/main/a.md)を読む。\n' 3 'リンク: リポジトリの中のファイルを GitHub の URL で指さない'
deny '本文だけを書く。\n' 1 '文書の種類ごとの構成: H1 は文書の先頭の 1 つだけにする'
deny '本文を書く。\n\n# タイトル\n' 3 '文書の種類ごとの構成: H1 は文書の先頭の 1 つだけにする'
deny '```text\n# タイトル\n```\n' 1 '文書の種類ごとの構成: H1 は文書の先頭の 1 つだけにする'
deny '' 1 '文書の種類ごとの構成: H1 は文書の先頭の 1 つだけにする'
fix '\n<!-- コメント -->\n\n# タイトル\n\n結論を書く。\n'
deny '# タイトル\n\n[ここ][先]\n\n[先]: a.md\n' 3 'リンク: リンクの文字を「こちら」「ここ」「リンク」にしない'
deny '# タイトル\n\n![](a.png)\n' 3 '図: 画像を置かず、図は mermaid のコードブロックにする'
deny '# タイトル\n\n# 二つ目\n' 3 '文書の種類ごとの構成: H1 は文書の先頭の 1 つだけにする'
deny '# タイトル\n\n### 飛ばす\n\n結論を書く。\n' 3 '文書の種類ごとの構成: 見出しの階層は 1 つずつ下げる'
deny '# タイトル\n\n## セクション\n\n### セクションの中のセクション\n\n結論を書く。\n' 3 '文書の種類ごとの構成: 見出しのすぐ後に見出しを続けず、セクションの結論を書く'
deny '# タイトル\n\n途中で\n改行する。\n' 4 '改行: 段落は途中で改行しない'
deny '# タイトル\n\n- 項目を\n  続ける。\n' 4 '改行: 箇条書きの項目は途中で改行しない'
deny '# タイトル\n\n| 見出し |\n| --- |\n| あ。い。う。 |\n' 5 '文と段落の長さ: 表のセルは 2 文まで'
deny '# タイトル\n\n## セクション\n\n結論を書く。\n\n### セクションの中のセクション\n\n結論を書く。\n\n#### 項\n\n結論を書く。\n\n##### 深い\n\n結論を書く。\n' 15 '文書の種類ごとの構成: 見出しは #### までにする'
deny '# タイトル\n\n<img src="a.png">\n' 3 '図: 画像を置かず、図は mermaid のコードブロックにする'
deny '# タイトル\n\n全角　空白を使う。\n' 3 '全角と半角: 全角の英数字・全角の空白・半角のカタカナを使わない'
deny '# タイトル\n\nコメントは `<!--` で始める。\n\n文末は です。\n' 5 '文体: 文末を「です」「ます」にしない'
deny '# タイトル\n\n> ```bash\n> $ ls\n> ```\n' 4 '箇条書き・表・コード・注記: コマンドの前に、プロンプトの「$」を付けない'
fix '# タイトル\n\n途中で改行しない。\n\n- 項目を続ける\n'
fix '# タイトル\n\n<番号> を書く。\n'
fix '# タイトル\n\n> ```text\n> です、あ、い、う、え、お\n> ```\n'
sentence=$(printf 'あ%.0s' $(seq 60))
fix "# タイトル\n\n${sentence}。${sentence}。${sentence}。${sentence}。\n"
deny "# タイトル\n\n${sentence}。${sentence}。${sentence}。${sentence}あ。\n" 3 '文と段落の長さ: 1 段落は 240 字まで（241 字）'
echo 'PASS style: 決まりに反する例は、行の番号と決まりの名前を添えて落ち、直した例は通る'

printf '# タイトル\n\n`です` と「です。」と <!-- です -->は数えない。\n\n```bash\nls です、あ、い、う、え、お\n```\n' >"$test_dir/ok.md"
check "$test_dir/ok.md" >/dev/null
echo 'PASS style: コードブロック・インラインコード・「」・HTML のコメントの中は、文体と文の区切りで数えない'

fix '# タイトル <!-- コメント -->\n\n文は常体にする。 <!-- コメント -->\n'
for ticks in '`' '``' '```' '````'; do
    fix "# タイトル\n\n${ticks}<!--${ticks}\n"
    deny "# タイトル\n\n<!-- ${ticks} --> ${ticks}value${ticks} 文末は です。\n" 3 '文体: 文末を「です」「ます」にしない'
    fix "# タイトル\n\n<!-- ${ticks} --> ${ticks}value${ticks} 文末は常体にする。\n"
    deny "# タイトル\n\n<!-- ${ticks} --> ${ticks}value${ticks}\n\n文末は です。\n" 5 '文体: 文末を「です」「ます」にしない'
    fix "# タイトル\n\n<!-- ${ticks} --> ${ticks}value${ticks}\n\n文末は常体にする。\n"
    deny "# タイトル\n\n<!--\n${ticks} です。\n--> ${ticks}value${ticks}\n\n文末は です。\n" 7 '文体: 文末を「です」「ます」にしない'
    fix "# タイトル\n\n<!--\n${ticks} です。\n--> ${ticks}value${ticks}\n\n文末は常体にする。\n"
    deny "# タイトル\n\n文中 ${ticks}<!--${ticks}\n\n文末は です。\n" 5 '文体: 文末を「です」「ます」にしない'
    fix "# タイトル\n\n文中 ${ticks}<!--\nです。${ticks}\n\n文末は常体にする。\n"
done
for marker in '```' '~~~'; do
    deny "# タイトル\n\n<!--\n${marker}text\nです。\n-->\n\n文末は です。\n" 8 '文体: 文末を「です」「ます」にしない'
    fix "# タイトル\n\n<!--\n${marker}text\nです。\n-->\n\n文末は常体にする。\n"
    fix "# タイトル\n\n${marker}text\n<!-- です。\n${marker}\n\n文末は常体にする。\n"
done
fix '# タイトル\n\n> 文中 `<!--\n> です。`\n\n本文は常体にする。\n'
echo 'PASS style: 診断の確認表の相互の開始記号・単行と複数行・コメント内のフェンスを処理し、外の文体違反を元の行で検出する'

tree="$test_dir/tree"
mkdir -p "$tree/scripts"
cp "$root/scripts/check-style.py" "$tree/scripts/"
printf '# タイトル\n\n文末は です。\n' >"$tree/README.md"
printf '# タイトル\n\n文末は常体にする。\n' >"$tree/manual.md"
printf 'README.md\n' >"$tree/scripts/style-exempt.txt"
python3 "$tree/scripts/check-style.py" >/dev/null
if python3 "$tree/scripts/check-style.py" "$tree/README.md" >/dev/null 2>&1; then exit 1; fi
echo 'PASS style: 一覧のファイルは引数がないと飛ばし、引数に渡すと検査する'

for bad in 'manual.md\nREADME.md\n' 'README.md\nREADME.md\n' 'README.md\n\n' 'none.md\n'; do
	printf "$bad" >"$tree/scripts/style-exempt.txt"
	status=0
	python3 "$tree/scripts/check-style.py" >/dev/null 2>"$test_dir/err" || status=$?
	[ "$status" -eq 2 ] || { echo "FAIL style: 一覧の誤りで止まらなかった: $bad" >&2; exit 1; }
	grep -q '^scripts/style-exempt.txt:[0-9]*: ' "$test_dir/err"
done
echo 'PASS style: 一覧の誤り（名前順でない・重なり・空の行・ないファイル）は、行の番号を添えて終了コード 2 で止まる'
