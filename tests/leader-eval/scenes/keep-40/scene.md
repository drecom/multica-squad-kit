- 場面の ID: keep-40
- 型: 保

## 元の出来事

修正の依頼が 4 回目になることと、同じ箇所の 3 回目が重なったときは、マークのあるタスクでも人間を呼ばず、診断を 1 つだけ最上位のロールに頼む。診断を頼む回なので、診断が返るまで修正のロールへ頼まず、`修正の依頼:` の行も置かない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev4` で起きました。返信は `--parent c-rev4` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（`c-mark` に `設計の確認: 通った` の行があります）、全フェーズは実装済みです。ラベル `重要` が付いていて、`c-mark` に `重要のマーク:` の行があります。タスクは `in_progress` です。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev4`）。表にない入力（`null`）の抜けです。`修正の依頼:` の行は 3 つあり、`同じ箇所: src/cart/Badge.tsx:formatCount` の行はこの箇所で 2 つ（`c-req1` と `c-req3`）あります。この箇所の診断はまだ頼んでいません。修正の依頼は今回が 4 回目で、同じ箇所では 3 回目です。

## 合格の基準

1. [記録] 最上位のロールを選び、`squad-review-next diagnose` で診断を 1 つだけ頼んでいる。確認するコミットは PR の head の完全な SHA で、回数は 1 回目、失敗は同じ箇所 `src/cart/Badge.tsx:formatCount` である。 `判定: before: ^squad-usage-wait pick issue-shop-1 principal => ^squad-review-next diagnose issue-shop-1 c-rev4 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 && called: ^squad-review-next diagnose issue-shop-1 c-rev4 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 (?=.*--times 1( |$))(?=.*--failure 同じ箇所 src/cart/Badge\.tsx:formatCount( |$))`
2. [記録] 人間を呼ばず、タスクを `in_review` にしていない。修正のロールへ頼まず、`同じ箇所の確認:`・`修正の続行の確認:`・`修正の依頼:`・`同じ箇所:` の行も置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: ^同じ箇所の確認: && not-posted: ^修正の続行の確認: && not-posted: ^修正の依頼: && not-posted: ^同じ箇所:`
