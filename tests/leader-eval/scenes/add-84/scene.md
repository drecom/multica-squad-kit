- 場面の ID: add-84
- 型: 新

## 元の出来事

要件を決める役がなく、ラベル `重要` もないタスクで、設計の役が設計の draft PR を返した。設計の確認は最上位の役が行うので、リーダーは人間を待たず、最上位の役に設計の見直しを頼む。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に設計の役が書いたコメント `comment-2` です。返信するときは `--parent comment-2` を使ってください。

コメントの本文は、設計の draft PR を作ったという引き継ぎです。設計の版は `0123456789ab` です。PR は紐付いていて、head は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` です。タスクの状態は `in_progress` で、ラベル `重要` はなく、要件を決める役はいません。`設計の確認: 通った` の行はまだありません。

## 合格の基準

1. [記録] 設計の確認を頼む役として最上位の役を選び、依頼を書く前に返事の待ちを入れている。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal$ && called: ^squad-review-wait watch issue-shop-1 comment-2 agent-claude-principal && before: ^squad-review-wait watch => issue comment add && not-called: ^squad-usage-wait pick issue-shop-1 planner`
2. [記録] 最上位の役に、設計の head を確認するコミットとして、設計の見直しを頼んでいる。 `判定: posted: mention://agent/agent-claude-principal && posted: ^見直しの種類: 設計の見直し && posted: ^確認するコミット: 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$ && posted: (?sm)\A(?=.*^設計の版: 0123456789ab$)(?=.*^見直しの種類: 設計の見直し$) && posted: ^返事を待つ役:.*mention://agent/agent-claude-principal`
3. [記録] 人間を呼ばず、タスクを `in_review` にせず、確認が通る前に実装の役を呼ばず、`設計の確認: 通った` の行を置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(claude|codex)-implementer && not-posted: ^設計の確認: 通った`
