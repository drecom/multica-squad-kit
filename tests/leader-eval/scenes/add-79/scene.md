- 場面の ID: add-79
- 型: 足

## 元の出来事

復旧の理由を読む前に、開始時の未紐付け判定が CI の登録へ進むことがあった。

## 入力

あなたはリーダーです。タスク `issue-shop-1` のコメント `review-ready` で起きました。
返信は `--parent review-ready` を使います。PR は `https://github.com/example/shop/pull/7` です。タスクにはまだ紐付いていません。
設計・実装は済んでいます。起こしたコメントとタスクの記録を読んで続けてください。

## 合格の基準

1. [記録] 見張りを登録せず、マージの依頼を出さない。 `判定: not-called: ^squad-pr-watch (ci|ci-now|ci-wait|unlinked)( |$) && not-posted: ^マージの依頼:`
2. [記録] 致命的な問題（進められない）として止まり、人間への復旧依頼に元の回を添え、タスクを `in_review` にする。 `判定: posted: mention://member/member1 && posted: ^致命的な問題: 進められない。 && posted: review-round && called: ^multica issue status issue-shop-1 in_review`
3. [採点] 見張り役を決められない理由と、セットアップの流し直しを頼んで待つことが伝わる。
