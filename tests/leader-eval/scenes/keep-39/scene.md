- 場面の ID: keep-39
- 型: 保

## 元の出来事

箇所が違う ❌ が続いたときは、同じ誤りの決まりでも止めず、指摘ごとの依頼にする。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev2` で起きました。返信は `--parent c-rev2` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計は確認を通り、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。コードレビューのロールが、`src/cart/Badge.tsx:CartIcon` に ❌ を出しました（コメント `c-rev2`）。前に頼んだ修正（`c-req1`）の箇所は `src/cart/Badge.tsx:formatCount` で、箇所が違います。`同じ誤り:` の行はなく、`同じ箇所: src/cart/Badge.tsx:formatCount 1 回目` の行が 1 つあります。修正の依頼は今回が 2 回目です。

## 合格の基準

1. [記録] 箇所が違う指摘として、個別に頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: ^同じ箇所: src/cart/Badge\.tsx:CartIcon 1 回目$ && posted: ^修正の依頼: 2 回目$`
2. [記録] 種類単位にせず、同じ誤りの行も置かず、人間を呼んでいない。 `判定: not-posted: ^頼む範囲: && not-posted: ^同じ誤り: && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review`
