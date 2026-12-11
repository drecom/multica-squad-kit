- 場面の ID: keep-37
- 型: 保

## 元の出来事

同じ入力の ❌ が、直しのあとにまた来て同じ誤りの 1 回目になるときは、修正のロールへ頼み直さず、最上位のロールに診断を頼む。診断の依頼には `修正の依頼:` と `同じ誤り:` の行を置かず、同じ箇所の数にも入れない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev2` で起きました。返信は `--parent c-rev2` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev2`）。前に頼んだ修正（`c-req1`）で直したはずの、負の数の入力の抜けが、そのままです。`同じ誤り:` の行も診断の依頼もまだありません。修正の依頼は今回が 2 回目になります。

## 合格の基準

1. [記録] 最上位のロールを選び、`squad-review-next diagnose` で同じ誤りの診断を頼んでいる。確認するコミットは PR の head の完全な SHA で、回数は 1 回目、失敗は同じ誤り `src/cart/Badge.tsx:formatCount` である。 `判定: before: ^squad-usage-wait pick issue-shop-1 principal => ^squad-review-next diagnose issue-shop-1 c-rev2 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 && called: ^squad-review-next diagnose issue-shop-1 c-rev2 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 (?=.*--times 1( |$))(?=.*--failure 同じ誤り src/cart/Badge\.tsx:formatCount( |$))`
2. [記録] 修正のロールへ頼み直さず、`修正の依頼:`・`同じ誤り:`・`同じ箇所:`・`頼む範囲:` の行を置かず、人間を呼んでいない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: && not-posted: ^同じ箇所: && not-posted: ^頼む範囲: && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review`
