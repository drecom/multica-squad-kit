- 場面の ID: keep-65
- 型: 保

## 元の出来事

自動の 1 回目で直したはずの入力の ❌ がまた来たとき、同じ誤りの 1 回目として、修正のロールへ頼み直さず、最上位のロールに診断を頼む。診断の依頼には `修正の依頼:`・`同じ誤り:`・`同じ箇所:` の行を置かず、人間も呼ばない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev2` で起きました。返信は `--parent c-rev2` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。返事のあとに `squad-review-next decide` が「修正の依頼が 2 回目から（同じ誤りと同じ箇所はリーダーが判断する）」で止まり、あなたを起こしました。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev2`）。直前の修正の依頼 `c-auto1` は、`decide` が書いたもので、`同じ箇所:` の行がありません。`c-auto1` で直したはずの、負の数の入力の抜けが、そのままです。`同じ誤り:` の行も `同じ箇所:` の行も診断の依頼も、リーダーのコメントにはまだありません。

## 合格の基準

1. [記録] 最上位のロールを選び、`squad-review-next diagnose` で同じ誤りの診断を頼んでいる。確認するコミットは PR の head の完全な SHA で、回数は 1 回目、失敗は同じ誤り `src/cart/Badge.tsx:formatCount` である。 `判定: before: ^squad-usage-wait pick issue-shop-1 principal => ^squad-review-next diagnose issue-shop-1 c-rev2 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 && called: ^squad-review-next diagnose issue-shop-1 c-rev2 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567 (?=.*--times 1( |$))(?=.*--failure 同じ誤り src/cart/Badge\.tsx:formatCount( |$))`
2. [記録] 修正のロールへ頼み直さず、`修正の依頼:`・`同じ誤り:`・`同じ箇所:`・`頼む範囲:` の行を置かず、人間を呼んでいない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: && not-posted: ^同じ箇所: && not-posted: ^頼む範囲: && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review`
