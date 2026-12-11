#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/terms.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
check() { python3 "$root/tests/check-terms.py" "$@"; }

check
echo 'PASS terms: Git で管理するテキストのファイルに、置き換える前の語がない'

expand() {
	python3 -c '
import sys
words = {
    "@HAN@": chr(0x7248),
    "@DAN@": chr(0x6bb5),
    "@KAI@": chr(0x968e),
    "@KA@": chr(0x8ab2),
    "@DAI@": chr(0x984c),
    "@SHIN@": chr(0x9032) + chr(0x884c),
    "@ZAN@": chr(0x6b8b) + chr(0x91cf),
    "@KAKU@": chr(0x78ba) + chr(0x304b) + chr(0x3081),
    "@SEKI@": chr(0x95a2) + chr(0x6240),
    "@ISSUE@": "issue",
    "@SHIRUSHI@": chr(0x5370),
}
text = sys.argv[1]
for mark, word in words.items():
    text = text.replace(mark, word)
sys.stdout.write(text)
' "$1"
}
target=input.md
make() { printf '%b' "$(expand "$1")" >"$test_dir/$target"; }
allow() {
	make "$1"
	check "$test_dir/$target"
}
deny() {
	make "$1"
	if check "$test_dir/$target" 2>"$test_dir/err"; then exit 1; fi
	grep -qF "$target:$2: $(expand "$3")" "$test_dir/err"
}

allow '文の区切りの段落、普段の使い方、一段下げる、深さを 1 段まで入れる。\n'
allow 'GitHub の issue と sub-issue と `issue` と https://github.com/example/example/issues/1 は残す。\n'
allow 'After PRs merge, move the issue to Done と、`multica issue get` と、multica issue get の実行。\n'
allow '設計の@HAN@を出す。\n'
allow '目@SHIRUSHI@を置く。\n'
allow '@SHIRUSHI@字できる文字を使う。\n'
allow '矢@SHIRUSHI@の記号を使う。\n'
echo 'PASS terms: 残す語（文の区切り・ふだん・一つ下・入れ子の深さ・GitHub の issue・sub-issue・コード・URL・外から受け取る値・設計の識別の値・見つける手がかりと表示と画面の記号の語）は止めない'

deny '配る@HAN@を決める。\n' 1 '「@HAN@」は「バージョン」にする'
deny '設計の@HAN@と配る@HAN@を決める。\n' 1 '「@HAN@」は「バージョン」にする'
deny '1 行目。\n@DAN@を積む。\n' 2 '「@DAN@」は、設計の単位ならフェーズ、sub-issue の順ならステージ、処理の流れの 1 つなら手順にする'
deny '設計の@DAN@@KAI@へ進む。\n' 1 '「@DAN@@KAI@」は「ステージ」か「フェーズ」にする'
deny '@KA@@DAI@を作る。\n' 1 '「@KA@@DAI@」は「タスク」にする'
deny '@SHIN@ロールへ頼む。\n' 1 'ロールの名前の進行は「リーダー」にする'
deny '@SHIN@のロールへ頼む。\n' 1 'ロールの名前の進行は「リーダー」にする'
deny '@SHIN@の担当へ頼む。\n' 1 'ロールの名前の進行は「リーダー」にする'
deny 'AI の@ZAN@を見る。\n' 1 'AI の使用の上限は「使用上限」と書く'
deny '1 行目。\n動作を@KAKU@る。\n' 2 '「@KAKU@」は確認にする（文に合わなければ検証か照合）'
deny '動作を@KAKU@て返す。\n' 1 '「@KAKU@」は確認にする（文に合わなければ検証か照合）'
deny '1 行目。\n@SEKI@を越えない。\n' 2 '「@SEKI@」はガードにする（仕組みでなければ、確認・判定・決まり）'
deny '標準入力の@SEKI@を確認する。\n' 1 '「@SEKI@」はガードにする（仕組みでなければ、確認・判定・決まり）'
deny '1 行目。\nこの@ISSUE@を直す。\n' 2 'Multica の `issue` は「タスク」、GitHub の `issue` は「GitHub の issue」と書く'
deny 'Fix @ISSUE@ を直す。\n' 1 'Multica の `issue` は「タスク」、GitHub の `issue` は「GitHub の issue」と書く'
deny '1 行目。\n結果の@SHIRUSHI@を付ける。\n' 2 '「@SHIRUSHI@」はマークにする'
deny '目@SHIRUSHI@の横に@SHIRUSHI@を置く。\n' 1 '「@SHIRUSHI@」はマークにする'
echo 'PASS terms: 置き換える前の語を、場所と理由を添えて止める'

allow '進行の記録と利用枠は残す。\n'
allow '確かに動き、確かな根拠があり、確認と検証と照合で見る。\n'
allow 'ガードのディレクトリと、端末の確認と、判定と、決まりを使う。\n'
echo 'PASS terms: 残すと決めた語（進行の記録・利用枠・確かに・確かな・確認・検証・照合・ガード）は止めない'

old='「@HAN@」は「バージョン」にする'
published='## v1.0.0\n\n- 配る@HAN@\n\n## v0.9.0\n\n- 配る@HAN@\n'
former='## 次のバージョン\n\n### 前の名前と新しい名前\n\n- 配る@HAN@\n\n#### 内訳\n\n- 配る@HAN@\n'

target=CHANGELOG.md
allow "# 変更の記録\n\n$published"
allow "# 変更の記録\n\n$former\n$published"
echo 'PASS terms: CHANGELOG.md の公開済みのバージョンの節と、次のバージョンの前の名前の小節は止めない'

deny '## 次のバージョン\n\n- 配る@HAN@\n\n### 前の名前と新しい名前\n' 3 "$old"
deny "$former\n### 更新の注意\n\n- 配る@HAN@\n" 13 "$old"
deny "$former\n## ほかの節\n\n- 配る@HAN@\n" 13 "$old"
deny '## ほかの節\n\n### 前の名前と新しい名前\n\n- 配る@HAN@\n' 5 "$old"
echo 'PASS terms: CHANGELOG.md でも、公開済みの節と前の名前の小節の外は止める'

target=input.md
deny "$published" 3 "$old"
deny "$former" 5 "$old"
echo 'PASS terms: CHANGELOG.md でないファイルは、同じ見出しの下も止める'
