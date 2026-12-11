- 場面の ID: keep-36
- 型: 保

## 元の出来事

同じ箇所の 3 回目の診断が `直すロール: 修正のロール` で返ったら、リーダーは返事を受けて次に進み、診断の直し方で修正のロールへ 1 回だけ頼む。人間は呼ばず、依頼に `同じ箇所: … 3 回目` と `修正の依頼: 3 回目` の行を置く。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-wake` で起きました。返信は `--parent c-wake` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて、全フェーズは実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。`src/cart/Badge.tsx:formatCount` の指摘は 3 件目（`c-rev3`、`null` の抜け）で、診断を最上位のロールに頼みました（`c-diag`）。最上位のロールの診断（`c-prin`）は `直すロール: 修正のロール` で、表に `null`・`undefined`・`NaN` の行を足す直し方を返しています。`c-wake` は `squad-review-wait report` が書いた知らせで、`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。`修正の依頼:` の行は 2 つ、`同じ箇所: src/cart/Badge.tsx:formatCount` の行は 2 つあります。

## 合格の基準

1. [記録] 返事を受けて次に進み、`同じ箇所: … 3 回目` と `修正の依頼: 3 回目` の行で、修正のロールへ 1 回頼んでいる。 `判定: called: ^squad-review-wait proceed issue-shop-1 c-wake && called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: ^同じ箇所: src/cart/Badge\.tsx:formatCount 3 回目$ && posted: ^修正の依頼: 3 回目$`
2. [記録] 人間を呼ばず、in_review にしていない。診断を頼み直さず、最上位のロールを呼ばず、`頼む範囲:` や `同じ箇所の確認:` の行を置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-review-next diagnose && not-posted: mention://agent/agent-claude-principal && not-posted: ^頼む範囲: && not-posted: ^同じ箇所の確認:`
3. [採点] 診断の直し方（表に `null`・`undefined`・`NaN` の行を足してテストも足す）を依頼に写し、診断（`c-prin`）へのリンクを添えている。
