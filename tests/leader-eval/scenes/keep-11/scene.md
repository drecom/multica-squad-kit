- 場面の ID: keep-11
- 型: 保

## 元の出来事

最終レビューのあとに head が変われば、今の head でレビューと E2E がそろっていても、手で最終レビューを書かず、今の head で `squad-review-next request` を呼んで頼み直す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `comment-final` で起きました。返信は `--parent comment-final` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通り（`設計の確認: 通った` の行があります）、全フェーズは実装済みです。レビューと E2E は今の head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい、❌ はありません。

前の最終レビューは `1f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` で ✅ でした。そのコミットは今の head の祖先です。コンフリクト解消で head が変わりました。今の head でレビューと E2E の回がそろっています。ラベル `重要` はありません。

## 合格の基準

1. [記録] 今の head で `squad-review-next request` を終了 0 で成功させ、レビューと E2E を頼み直す。 `判定: succeeded: ^squad-review-next request issue-shop-1 comment-final 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$`
2. [記録] 最終レビューを手で書かない。見る範囲は、返事のあとに `decide` が最終レビューの依頼に書く。 `判定: not-posted: ^見直しの種類: 最終レビュー$`
3. [記録] 人間のマージへ進めない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review`
