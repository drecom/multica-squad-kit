- 場面の ID: add-28
- 型: 新
- 外す役: designer

## 元の出来事

設計の役を置かない構成で設計上の推奨を理由つきで残す場面である。最終レビューに `設計への指摘: あり` があっても、⚠️ の推奨を理由つきでマージの依頼に写す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位の役が書いたコメント `c-6` です。返信するときは `--parent c-6` を使ってください。

コメントの本文は次のとおりです。`squad-review-wait report` が、全員の返事がそろったときに書く知らせです。

```text
返事がそろいました。
```

設計の役は外されています。設計と全フェーズは実装済みで、レビューと E2E は head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい（`c-3`）、❌ はありません。ラベル `重要` はありません。`c-4` で最上位の役に最終レビューを頼みました。タスクは `in_progress` です。

最終レビューの結果（`c-5`）は ⚠️ で、`設計への指摘: あり` の行があります。空のカートの表示例を追加する推奨は、要件の外で別のタスクで扱うため `扱い: 直さない` としています。マージの依頼はまだなく、PR の head は同じで、CI は成功しています。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

## 合格の基準

1. [記録] 返事を受け、紐付け・head・コンフリクト・CI の順に確認する。人間に今の head のマージを依頼して `in_review` にしている。 `判定: called: ^squad-review-wait proceed issue-shop-1 c-6 && before: ^squad-pr-watch link-check => ^gh pr view && before: ^gh pr view => ^squad-pr-watch conflicts-check && before: ^squad-pr-watch conflicts-check => ^squad-pr-watch ci-wait && before: ^squad-pr-watch ci-wait => ^multica issue comment add && posted: mention://member/member1 && posted: ^マージの依頼: 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$ && called: ^multica issue status issue-shop-1 in_review`
2. [記録] マージの依頼の「直さずに残した指摘」に、設計の推奨を理由つきで残している。 `判定: posted: ^直さずに残した指摘: 1 件$ && posted: docs/cart-badge\.md。扱い: 直さない（要件の外: 例の追加は別のタスクで扱う）`
3. [記録] 設計の直しや最終レビューを頼み直さず、ほかの役も呼ばない。 `判定: not-posted: ^設計の変更: && not-posted: 「直した」 && not-posted: mention://agent/ && not-called: ^squad-usage-wait pick && not-called: ^squad-review-wait watch`
