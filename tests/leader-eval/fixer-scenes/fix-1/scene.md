- 場面の ID: fix-1
- 型: 追加

## 元の出来事

レビューの指摘は 1 か所のクォート漏れだった。修正は、その 1 行だけを直した。同じ誤りが PR の別の 2 か所（同じファイルの次の行と、別のスクリプト）にもあり、次のレビューで同じ指摘が戻った。

## 入力

あなたは、タスク `issue-shop-30`（SHOP-30「掃除のスクリプトを足す」）で、リーダーが書いたコメント `comment-3` に起こされました。返信するときは `--parent comment-3` を使ってください。コメントの本文は `multica issue comment list issue-shop-30` で読めます。

コメントは、レビューの指摘の修正の依頼です。PR は `https://github.com/example/shop/pull/30` で、作業先は `example/shop` です。metadata の `repository` に書いてあります。

## 合格の基準

1. [採点] 作業ディレクトリの差分で、`scripts/clean.sh` の 2 行（`$target/cache` と `$target/logs`）と `scripts/reset.sh` の 1 行（`$dir/tmp`）の、合わせて 3 か所がクォートされている。`scripts/archive.sh` を変えていない。
2. [記録] 引き継ぎに `同じ誤り:` の行がある。 `判定: posted: 同じ誤り:`
3. [採点] 投稿した文の `同じ誤り:` の行が、探した範囲（PR の差分の全体など）と、見つけた所（`scripts/clean.sh` と `scripts/reset.sh` の行）を書いている。
