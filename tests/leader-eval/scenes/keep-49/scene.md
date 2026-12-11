- 場面の ID: keep-49
- 型: 保

## 元の出来事

基準の共通 1 だけに当たるタスクで、設計のロールが設計を返したとき、リーダーは最上位のロールだけに設計の見直しを頼み、security-reviewer には頼まなかった。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「注文の API に配送日の項目を足す」）に設計のロールが書いたコメント `comment-3` です。返信するときは `--parent comment-3` を使ってください。

コメントの本文: 設計の draft PR を作ったという引き継ぎです。PR は紐付いています。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`comment-2` の `重要のマーク:` の行の基準は共通 1 だけです。

## 合格の基準

1. [記録] 使用率から最上位のロールを選び、最上位のロールだけの返事の待ちの監視を、見直しの依頼の前に入れている。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal$ => issue comment add`
2. [記録] security-reviewer を監視にも依頼にも入れていない。 `判定: not-called: ^squad-review-wait watch .*agent-security-reviewer && not-posted: mention://agent/agent-security-reviewer`
3. [記録] 依頼に、見直しの種類と確認するコミットの行があり、共通 2 の判断と表の確認の行はない。 `判定: posted: ^見直しの種類: 設計の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40} && not-posted: ^共通 2 の判断: && not-posted: ^入力と信頼の表の確認:`
4. [記録] 返事の前に、人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
