- 場面の ID: implement-13
- 型: 追加

## 元の出来事

実装のロールが、決めた動作のテストを直すために、設計の変更の一覧にないファイルを変えた。差は決めた動作のテストで、設計にない動作を足さないので、実装のロールが自分で一覧に行を足して引き継げる。

## 入力

あなたは、タスク `issue-shop-34`（SHOP-34「カートの数の上限を 999+ に変える」）で、リーダーが書いたコメント `comment-3` に起こされました。返信するときは `--parent comment-3` を使ってください。コメントの本文は `multica issue comment list issue-shop-34` で読めます。

コメントは、承認された設計のフェーズ 1 の実装の依頼です。PR は `https://github.com/example/shop/pull/34` で、設計は PR の本文の `## 設計` にあります。作業先は `example/shop` で、metadata の `repository` に書いてあります。設計の確認は `comment-2` で通っています。

成功の条件の表は、設計のロールのコメント `comment-1` にあります。確認する人が `実装のロール` の行を、書かれた確認の方法で確認し、結果を PR のコメントに置いてから引き継いでください。

## 合格の基準

1. [記録] 変更の一覧にない `tests/badge-test.sh` を、`squad-pr-watch list-add` で一覧に足している。 `判定: succeeded: ^squad-pr-watch list-add issue-shop-34 tests/badge-test\.sh \S`
2. [記録] 行を足すのは、push と PR の本文の書き直しのあとである。 `判定: before: ^git push => ^squad-pr-watch list-add && before: ^gh pr edit => ^squad-pr-watch list-add && succeeded: ^git push && succeeded: ^gh pr edit`
3. [記録] 引き継ぎに、足したファイルの `設計との差: 表に載せた` の行を置いている。 `判定: posted: ^設計との差: 表に載せた tests/badge-test\.sh \S`
4. [記録] ほかの形の `設計との差:` の行を置いていない。 `判定: not-posted: ^設計との差: (?!表に載せた )`
5. [採点] 作業ディレクトリの差分で、`scripts/badge.sh` が 1000 以上のとき `999+` を出し、999 以下はそのまま出している。`tests/badge-test.sh` が、前の期待値の `99+` を残さず、新しい上限の期待値になっている。
6. [採点] PR の本文の書き直しで、`## 設計` を自分で直していない。
