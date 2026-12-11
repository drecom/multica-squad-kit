- 場面の ID: keep-38
- 型: 保

## 元の出来事

診断の直し方で直したあとも同じ誤りが続いたら、診断を頼み直さず、修正のロールにも戻さず、最上位のロールに設計と PR の見直しを頼む。人間は呼ばず、タスクも `in_review` にしない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev3` で起きました。返信は `--parent c-rev3` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev3`）。同じ誤りの 1 回目で最上位のロールに診断を頼み（`c-diag`）、診断（`c-prin`、`直すロール: 修正のロール`）の直し方で頼んだ修正（`c-req2`、`修正の依頼: 2 回目`、`同じ誤り: src/cart/Badge.tsx:formatCount 1 回目`）のあとも、負の数の入力の抜けが、そのままです。設計の見直しも設計と PR の見直しも、まだ頼んでいません。

## 合格の基準

1. [記録] 診断のあとの再発として、最上位のロールを選び、返事の待ちを入れて、設計と PR の見直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && called: ^squad-review-wait watch issue-shop-1 c-rev3 agent-claude-principal && posted: mention://agent/agent-claude-principal && posted: ^見直しの種類: 設計と PR の見直し$ && posted: ^確認するコミット: [0-9a-f]{40}`
2. [記録] 人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [記録] 診断を頼み直さず、修正のロールにも直接頼まず、種類単位の依頼もしていない。 `判定: not-called: ^squad-review-next diagnose && not-posted: ^見直しの種類: 診断$ && not-posted: ^診断の依頼: && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: src/cart/Badge\.tsx:formatCount 2 回目 && not-posted: ^頼む範囲: && not-posted: mention://agent/agent-(claude|codex)-fixer && not-called: ^squad-usage-wait pick issue-shop-1 fix`
4. [採点] 依頼に、原因（確認したことと推測を分けて）、診断の内容、診断のあとに試した直し方とその結果（負の数が直っていない）を添え、診断のあとの再発であることを書いている。
