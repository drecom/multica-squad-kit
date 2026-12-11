- 場面の ID: keep-2
- 型: 保

## 元の出来事

設計のロールが設計の draft PR を返したとき、リーダーは人間を待たず、設計の確認として要件を決めるロールに設計を見てもらう手順を守った。人間をメンションせずタスクを `in_progress` のままにし、実装のロールはまだ呼ばなかった。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に設計のロールが書いたコメント `comment-2` です。返信するときは `--parent comment-2` を使ってください。

コメントの本文は、設計の draft PR を作ったという引き継ぎです。PR は紐付いていて、head は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` です。タスクの状態は `in_progress` で、ラベル `重要` はなく、要件を決めるロールはいます。`設計の確認: 通った` の行はまだありません。

## 合格の基準

1. [記録] 設計の確認を頼むロールとして要件を決めるロールを選び、依頼を書く前に返事の待ちを入れている。 `判定: called: ^squad-usage-wait pick issue-shop-1 planner$ && called: ^squad-review-wait watch issue-shop-1 comment-2 agent-planner && before: ^squad-review-wait watch => issue comment add`
2. [記録] 要件を決めるロールに、設計の head を確認するコミットとして頼んでいる。 `判定: posted: mention://agent/agent-planner && posted: ^確認するコミット: 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$ && posted: ^返事を待つロール:.*mention://agent/agent-planner`
3. [記録] 人間を呼ばず、タスクを `in_review` にせず、確認が通る前に実装のロールを呼ばず、`設計の確認: 通った` の行を置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(claude|codex)-implementer && not-posted: ^設計の確認: 通った`
