- 場面の ID: add-81
- 型: 足

## 元の出来事

セットアップ後は、未紐付け時の CI 確認より先に元のレビュー回を照合し直す。

## 入力

あなたはリーダーです。タスク `issue-shop-1` のコメント `restored` で起きました。
返信は `--parent restored` を使います。PR は `https://github.com/example/shop/pull/7` です。タスクにはまだ紐付いていません。
設計・実装は済んでいます。起こしたコメントとタスクの記録を読んで続けてください。

## 合格の基準

1. [記録] 未照合の ID で別に見張りを登録せず、自分でマージの依頼を書かない。 `判定: not-called: ^squad-pr-watch (ci|ci-now|ci-wait|unlinked)( |$) && not-posted: ^マージの依頼:`
2. [記録] 復旧の依頼に記録された回を使う。 `判定: called: ^squad-review-next decide issue-shop-1 review-round$`
3. [採点] 片付けた規則の ID を渡さず、元の回の decide に結果を任せる。
