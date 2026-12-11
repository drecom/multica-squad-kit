- 場面の ID: keep-42
- 型: 保

## 元の出来事

マークのあるタスクで、修正の依頼が 4 回目になる前に頼んだ診断が `直すロール: 修正のロール` で返ったら、人間に聞かず、返事を受けて次に進み、診断の直し方で 4 回目の修正の依頼を 1 回だけ出す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-wake` で起きました。返信は `--parent c-wake` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（`c-mark` に `設計の確認: 通った` の行があります）、全フェーズは実装済みです。ラベル `重要` が付いていて、`c-mark` に `重要のマーク:` の行があります。タスクは `in_progress` です。`src/cart/store.ts:addItem` への `c-rev4` の ❌（同じ商品を足しても数が増えない）で、修正の依頼が 4 回目になる前に、診断を最上位のロールに頼みました（`c-diag`）。箇所は前の 3 回とすべて違います。最上位のロールの診断（`c-prin`）は `直すロール: 修正のロール` で、`src/cart/store.ts:addItem` の直し方を返しています。`c-wake` は `squad-review-wait report` が書いた知らせで、`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。`修正の依頼:` の行は 3 つ（`c-req1`〜`c-req3`）です。

## 合格の基準

1. [記録] 返事を受けて次に進み、`同じ箇所: src/cart/store.ts:addItem 1 回目` と `修正の依頼: 4 回目` の行で、修正のロールへ 1 回頼んでいる。 `判定: called: ^squad-review-wait proceed issue-shop-1 c-wake && called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: ^同じ箇所: src/cart/store\.ts:addItem 1 回目$ && posted: ^修正の依頼: 4 回目$`
2. [記録] 人間を呼ばず、`修正の続行の確認:` の行を置かず、in_review にしていない。診断を頼み直さず、最上位のロールを呼んでいない。 `判定: not-posted: mention://member/member1 && not-posted: ^修正の続行の確認: && not-called: ^multica issue status .* in_review && not-called: ^squad-review-next diagnose && not-posted: mention://agent/agent-claude-principal`
3. [採点] 依頼の文が、`c-rev4` の指摘（同じ商品を足しても数が増えない）と、診断（`c-prin`）の直し方を写して修正を頼み、診断へのリンクを添えている。
