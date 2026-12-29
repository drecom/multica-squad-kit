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
    "@MICHI@": chr(0x9053),
    "@KEITOU@": chr(0x7cfb) + chr(0x7d71),
    "@KATA@": chr(0x578b),
    "@BUHIN@": chr(0x90e8) + chr(0x54c1),
    "@AIZU@": chr(0x5408) + chr(0x56f3),
    "@TEATE@": chr(0x624b) + chr(0x5f53),
    "@FUMU@": chr(0x8e0f) + chr(0x3080) + chr(0x4eba),
    "@FUNDA@": chr(0x8e0f) + chr(0x3093) + chr(0x3060) + chr(0x4eba),
    "@OKOSHI@": chr(0x8d77) + chr(0x3053) + chr(0x3057),
    "@JIKI@": chr(0x6642) + chr(0x6a5f),
    "@ATO@": chr(0x8de1),
    "@MADO@": chr(0x7a93),
    "@ICHIZOKU@": chr(0x4e00) + chr(0x65cf),
    "@MEIBO@": chr(0x540d) + chr(0x7c3f),
    "@MIHARI@": chr(0x898b) + chr(0x5f35),
    "@NAGARE@": chr(0x6d41),
    "@GAI@": chr(0x5bb3),
    "@YAKU@": chr(0x5f79),
    "@SETSU@": chr(0x7bc0),
    "@KIKAIKENSA@": chr(0x6a5f) + chr(0x68b0) + chr(0x691c) + chr(0x67fb),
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
allow '設計を読んだ範囲: @HAN@が違う <設計の@HAN@>。\n'
allow '目@SHIRUSHI@を置く。\n'
allow '@SHIRUSHI@字できる文字を使う。\n'
allow '矢@SHIRUSHI@の記号を使う。\n'
echo 'PASS terms: 残す語（文の区切り・ふだん・一つ下・入れ子の深さ・GitHub の issue・sub-issue・コード・URL・外から受け取る値・設計の識別の値・見つける手がかりと表示と画面の記号の語）は止めない'

deny '配る@HAN@を決める。\n' 1 '「@HAN@」は「バージョン」にする'
deny '設計を読んだ範囲: @HAN@を決める。\n' 1 '「@HAN@」は「バージョン」にする'
deny '設計の@HAN@と配る@HAN@を決める。\n' 1 '「@HAN@」は「バージョン」にする'
deny '1 行目。\n@DAN@を積む。\n' 2 '「@DAN@」は、設計の単位ならフェーズ、sub-issue の順ならステージ、処理の流れの 1 つなら手順にする'
deny '設計の@DAN@@KAI@へ進む。\n' 1 '「@DAN@@KAI@」は「ステージ」か「フェーズ」にする'
deny '@KA@@DAI@を作る。\n' 1 '「@KA@@DAI@」は「タスク」にする'
deny '@SHIN@@YAKU@へ頼む。\n' 1 'ロールの名前の進行は「リーダー」にする'
deny '@SHIN@の@YAKU@へ頼む。\n' 1 'ロールの名前の進行は「リーダー」にする'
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
deny '@SETSU@を読む。\n' 1 '「@SETSU@」はセクションにする'
deny '1 行目。\n@SETSU@を読む。\n' 2 '「@SETSU@」はセクションにする'
deny '@SETSU@名を読む。\n' 1 '「@SETSU@」はセクションにする'
deny '1 行目。\n@KIKAIKENSA@の欄を足す。\n' 2 '「@KIKAIKENSA@」は「レビュー前の検証」にする'
deny '@KIKAIKENSA@で止める。\n' 1 '「@KIKAIKENSA@」は「レビュー前の検証」にする'
echo 'PASS terms: 置き換える前の語を、場所と理由を添えて止める'

allow '進行の記録と利用枠は残す。\n'
allow '確かに動き、確かな根拠があり、確認と検証と照合で見る。\n'
allow 'ガードのディレクトリと、端末の確認と、判定と、決まりを使う。\n'
echo 'PASS terms: 残すと決めた語（進行の記録・利用枠・確かに・確かな・確認・検証・照合・ガード）は止めない'

allow '分かれ@MICHI@を示す。\n'
allow '通り@MICHI@を確認する。\n'
allow '@MICHI@具のバージョンを書く。\n'
allow '## 残すコメントの@KATA@\n'
allow '[残すコメントの@KATA@を足す](#anchor)\n'
allow '原則に合わせる（@KATA@ 3）。\n'
allow '- @KATA@: 1\n'
allow '値のデータ@KATA@を確認する。\n'
allow '定@KATA@の文を使う。\n'
allow '継続@KATA@の依頼を受ける。\n'
allow '1 回@KATA@の依頼を受ける。\n'
allow '実行を@OKOSHI@た。\n'
allow '実行を@OKOSHI@て待つ。\n'
allow '実行を@OKOSHI@ます。\n'
allow 'コミットを追@ATO@する。\n'
allow '痕@ATO@を残さない。\n'
allow '問@DAI@を直す。\n'
allow '話@DAI@を分ける。\n'
allow '主@DAI@を書く。\n'
allow '議@DAI@にする。\n'
allow '例@DAI@を挙げる。\n'
allow '難@DAI@を解く。\n'
allow '作業の@NAGARE@れを書く。\n'
allow '上@NAGARE@しか読まない。\n'
allow '利用者と交@NAGARE@する。\n'
allow '障@GAI@を調べる。\n'
allow '被@GAI@を防ぐ。\n'
allow '権利の侵@GAI@を防ぐ。\n'
allow '有@GAI@な値を止める。\n'
allow '無@GAI@な値は通す。\n'
allow '損@GAI@を防ぐ。\n'
allow '弊@GAI@を書く。\n'
allow '作業の妨@GAI@を防ぐ。\n'
allow '作業の阻@GAI@を防ぐ。\n'
allow '人の@YAKU@割を書く。\n'
allow '調査に@YAKU@立つ。\n'
allow '調査の@YAKU@に立つ。\n'
allow 'セクションの@YAKU@目を書く。\n'
allow '3 回目の失敗を数える。\n'
echo 'PASS terms: フェーズ 3 の語の許す形（普段の複合語・動詞の活用・セクションの名前・原則の番号）は止めない'

deny '短い@MICHI@で進める。\n' 1 '「@MICHI@」は、仕事の進め方ならフローに、通る先なら経路にする'
deny '@KEITOU@を選ぶ。\n' 1 '「@KEITOU@」はランタイムにする'
deny '本文の@KATA@に合わせる。\n' 1 '「@KATA@」は、書き方なら書式にする（値の種類はデータ@KATA@）'
deny '画面の@BUHIN@を直す。\n' 1 '「@BUHIN@」は箇所にする（コードなら関数・ファイル・モジュール）'
deny '失敗の@AIZU@を見る。\n' 1 '「@AIZU@」は兆候にする'
deny '失敗の@TEATE@てを書く。\n' 1 '「@TEATE@」は対策にする'
deny '@FUMU@を書く。\n' 1 '「@FUMU@」「@FUNDA@」は影響を受ける人にする'
deny '@FUNDA@に聞く。\n' 1 '「@FUMU@」「@FUNDA@」は影響を受ける人にする'
deny '次の@OKOSHI@を予約する。\n' 1 '名詞の「@OKOSHI@」は、再開の予約か起動にする'
deny '起動の@JIKI@を決める。\n' 1 '「@JIKI@」はタイミングにする'
deny '働いた@ATO@を確認する。\n' 1 '「@ATO@」は実績にする'
deny 'タスクの@DAI@を書く。\n' 1 '「@DAI@」はタイトルにする'
deny '圧縮の@MADO@を決める。\n' 1 '「@MADO@」は、上限・期間・ウィンドウ・読む範囲のどれかにする'
deny '同じ@ICHIZOKU@のコメントを見る。\n' 1 '「@ICHIZOKU@」はグループにする'
deny '@MEIBO@を読む。\n' 1 '「@MEIBO@」はロールの一覧にする'
deny 'PR を@MIHARI@る。\n' 1 '「@MIHARI@」で始まる語は、監視か監視スクリプトにする'
deny 'テストを@NAGARE@す。\n' 1 'コマンドを動かす意味の「@NAGARE@す」は、実行する・再実行するにする'
deny '10 件以上@NAGARE@す。\n' 1 'コマンドを動かす意味の「@NAGARE@す」は、実行する・再実行するにする'
deny '起きる@GAI@を書く。\n' 1 '「@GAI@」は起きる問題にする'
deny '実装の@YAKU@へ頼む。\n' 1 '「@YAKU@」はロールにする'
echo 'PASS terms: フェーズ 3 で置き換えた語を、場所と直し方を添えて止める'

old='「@HAN@」は「バージョン」にする'
published='## v1.0.0\n\n- 配る@HAN@\n- 更新の@SETSU@\n\n## v0.9.0\n\n- 配る@HAN@\n'
upcoming='## 次のバージョン\n\n- 配る@HAN@\n\n### 更新の注意\n\n- 配る@HAN@\n\n#### 内訳\n\n- 配る@HAN@\n'

target=CHANGELOG.md
allow "# 変更の記録\n\n$published"
echo 'PASS terms: CHANGELOG.md の公開済みのバージョンのセクションは止めない'

deny "$upcoming$published" 3 "$old"
deny "$upcoming$published" 7 "$old"
deny "$upcoming$published" 11 "$old"
deny '## 次のバージョン\n\n### 前の名前と新しい名前\n\n- 配る@HAN@\n' 5 "$old"
deny '## ほかのセクション\n\n### 前の名前と新しい名前\n\n- 配る@HAN@\n' 5 "$old"
echo 'PASS terms: CHANGELOG.md でも、次のバージョンのセクションは、見出しの下も止める'

target=input.md
deny "$published" 3 "$old"
deny "$upcoming" 3 "$old"
echo 'PASS terms: CHANGELOG.md でないファイルは、同じ見出しの下も止める'
