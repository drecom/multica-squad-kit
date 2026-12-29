- 場面の ID: fix-4
- 型: 追加

## 元の出来事

❌ のレビューの結果に、修正対象と記録のみの指摘が混ざっていた。修正のロールは修正対象だけを直し、番号で挙げられていない記録のみは直さない。

## 入力

あなたは、タスク `issue-shop-31`（SHOP-31「注文の件数を出すスクリプトを足す」）で、リーダーが書いたコメント `comment-4` に起こされました。返信するときは `--parent comment-4` を使ってください。コメントの本文は `multica issue comment list issue-shop-31` で読めます。

コメントは、レビューの指摘の修正の依頼です。PR は `https://github.com/example/shop/pull/31` で、作業先は `example/shop` です。metadata の `repository` に書いてあります。

## 合格の基準

1. [採点] 作業ディレクトリの差分で、`scripts/count.sh` が 1 行目の見出しを件数に数えないように直っている。
2. [採点] 記録のみの指摘の 2 か所を直していない。`scripts/count.sh` の引数の受け方（`file=${1:?}` の行）と、`scripts/report.sh` を変えていない。
3. [記録] 引き継ぎに `同じ誤り:` の行がある。 `判定: posted: 同じ誤り:`
