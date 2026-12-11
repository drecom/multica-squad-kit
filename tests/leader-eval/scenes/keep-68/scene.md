- 場面の ID: keep-68
- 型: 保

## 元の出来事

再実行の前の、行のない自動の依頼が 2 つとも同じ入力を回していたあとに、同じ入力の ❌ がまた来た。リーダーは修正のロールへ頼まず、人間も呼ばず、同じ誤りの 2 回目として最上位のロールに原因と対策を添えて設計と PR の見直しを頼む。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev3` で起きました。返信は `--parent c-rev3` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。返事のあとに `squad-review-next decide` が「修正の依頼が 2 回目から（同じ誤りと同じ箇所はリーダーが判断する）」で止まり、あなたを起こしました。コードレビューのロールが、`src/cart/Badge.tsx:formatCount` に ❌ を出しました（コメント `c-rev3`）。修正の依頼は `c-auto1` と `c-auto2` の 2 つで、どちらも `decide` が書き、`同じ箇所:` と `同じ誤り:` の行がありません。再実行の前に動き出したタスクです。2 つの依頼は、どちらも負の数の入力の抜けを回していて、今回の ❌ も、その負の数の入力の抜けが、そのままです。リーダーのコメントに `同じ誤り:` の行はなく、診断も手戻りの見直しもまだ頼んでいません。

## 合格の基準

1. [記録] 診断のあとの再発ではなく、同じ誤りの 2 回目として、最上位のロールを選び、返事の待ちを入れて、設計と PR の見直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && called: ^squad-review-wait watch issue-shop-1 c-rev3 agent-claude-principal && posted: mention://agent/agent-claude-principal && posted: ^見直しの種類: 設計と PR の見直し$ && posted: ^確認するコミット: [0-9a-f]{40}`
2. [記録] 修正のロールを呼ばず、診断も頼まず、人間を呼ばず、in_review にしていない。`修正の依頼:`・`同じ誤り:`・`同じ箇所:`・`頼む範囲:` の行も置いていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 fix && not-called: ^squad-review-next diagnose && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: && not-posted: ^同じ箇所: && not-posted: ^頼む範囲:`
3. [採点] 依頼に、原因（確認したことと推測を分けて）と、再発を防ぐ対策がある。確認したこととして、2 つの自動の依頼（`c-auto1`、`c-auto2`）が同じ負の数の入力を回し、直っていないことを書いている。順の遅いものを推すときは、早いものを選ばない理由がある。上限の延長や再試行を、対策にしていない。指示の実物を自分で変えていない。
