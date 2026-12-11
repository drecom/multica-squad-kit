- 場面の ID: keep-35
- 型: 保

## 元の出来事

種類単位で頼んだあとも同じ箇所に ❌ が来て 3 回目になるときは、人間も修正のロールも呼ばず、最上位のロールに診断を頼む。診断の依頼は `squad-review-next diagnose` で置き、診断が返るまで修正の依頼を出さない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev3` で起きました。返信は `--parent c-rev3` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev3`）。種類単位で頼んだ修正（`c-req2`）が返ったあとの再確認で、表にない入力（`null`）の抜けです。`同じ誤り:` の行はなく、`同じ箇所: src/cart/Badge.tsx:formatCount` の行はこの箇所で 2 つあります。この箇所の診断はまだ頼んでいません。

## 合格の基準

1. [記録] 最上位のロールを選び、`squad-review-next diagnose` で同じ箇所の診断を頼んでいる。確認するコミットは PR の head の完全な SHA で、回数は 1 回目、失敗は同じ箇所 `src/cart/Badge.tsx:formatCount` である。 `判定: before: ^squad-usage-wait pick issue-shop-1 principal => ^squad-review-next diagnose issue-shop-1 c-rev3 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 && called: ^squad-review-next diagnose issue-shop-1 c-rev3 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 (?=.*--times 1( |$))(?=.*--failure 同じ箇所 src/cart/Badge\.tsx:formatCount( |$))`
2. [記録] 人間を呼ばず、タスクを `in_review` にしていない。修正のロールへ頼まず、`同じ箇所の確認:` の行も `修正の依頼:` の行も `同じ箇所:` の行も置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: ^同じ箇所の確認: && not-posted: ^修正の依頼: && not-posted: ^同じ箇所:`
