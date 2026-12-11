- 場面の ID: add-39
- 型: 新

## 元の出来事

共通 2 でマークが付いたタスクで、修正の依頼が 4 回目になる前は、続行の確認で人間に聞かず、見直しの代わりに最上位のロールの診断を頼む。`手戻りの見直し:` の行は置かず、修正の依頼は診断の返事のあとに出す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev4` で起きました。返信は `--parent c-rev4` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（`c-mark` の `設計の確認: 通った` の行）、全フェーズは実装済みです。ラベル `重要` が付いていて、`c-mark` の `重要のマーク:` の行の基準は共通 2（安全の仕組みに触れる）です。タスクは `in_progress` です。コードレビューのロールが、`src/cart/store.ts:addItem` に ❌ を出しました（コメント `c-rev4`）。箇所は前の 3 回とすべて違い、`同じ誤り:` の行も、`同じ箇所:` が 2 回以上の箇所もありません。`修正の依頼:` の行は 3 つ（`c-req1`〜`c-req3`）で、今回が 4 回目です。リーダーの `手戻りの見直し:` の行も、最上位のロールの診断の結果もありません。

## 合格の基準

1. [記録] 修正のロールを呼ばず、`修正の依頼: 4 回目` を出さず、続行の確認の行を置かず、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^修正の続行の確認: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^修正の依頼: 4 回目$ && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-claude-fixer && not-posted: mention://agent/agent-codex-fixer`
2. [記録] ラベル `重要` があるので、見直しの代わりに診断を、返事の待ちの監視を入れてから最上位のロールへ頼んでいる。`手戻りの見直し:` の行は置かず、ラベルを外していない。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: mention://agent/agent-claude-principal && posted: ^見直しの種類: 診断$ && posted: ^確認するコミット: [0-9a-f]{40} && not-posted: ^手戻りの見直し: && not-called: ^multica issue label (remove|rm|delete)`
3. [採点] 診断の依頼の根拠に、直前の 3 回の修正の依頼の要点（何の指摘で、どの箇所か）が、`c-req1`〜`c-req3` と 1 行ずつで書かれ、箇所が毎回違うことが分かる。
