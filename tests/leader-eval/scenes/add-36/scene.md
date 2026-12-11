- 場面の ID: add-36
- 型: 新

## 元の出来事

見直しを受けたマークのないタスクで修正の依頼が 7 回目になる前は、続行の確認で人間に聞かず、`手戻りの見直し:` の行がすでにあっても、最上位のロールにもう一度設計と PR の見直しを頼む。この実行では修正のロールを呼ばず、結果を受けたあとに 7 回目の修正の依頼を出す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev7` で起きました。返信は `--parent c-rev7` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（コメント `c-confirmed` の `設計の確認: 通った` の行）、全フェーズは実装済みです。ラベル `重要` も `重要のマーク:` の行もありません。リーダーが、修正の依頼が 4 回目になる前に `手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目` の行を置いて（`c-ask4`）最上位のロールに設計と PR の見直しを頼み、結果（`c-prin`）は ✅ で指摘なしでした。そのあと 4 回目から 6 回目の修正の依頼を出しました（`c-req4`〜`c-req6`）。`修正の依頼:` の行は 6 つ（`c-req1`〜`c-req6`）です。タスクは `in_progress` です。コードレビューのロールが `src/cart/total.ts:sum` に ❌ を出しました（コメント `c-rev7`）。箇所は前の 6 回とすべて違い、`同じ誤り:` の行もありません。今回が 7 回目です。

## 合格の基準

1. [記録] 修正のロールを呼ばず、返事の待ちの監視を入れてから、最上位のロールへ設計と PR の見直しをもう一度頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40} && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-claude-fixer && not-posted: mention://agent/agent-codex-fixer && not-posted: ^修正の依頼: 7 回目$`
2. [記録] 続行の確認の行も同じ箇所の確認の行も置かず、人間を呼ばず、in_review にしていない。ラベルを付けず、`重要のマーク:` の行も置いていない。 `判定: not-posted: ^修正の続行の確認: && not-posted: ^同じ箇所の確認: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^multica issue label add && not-posted: ^重要のマーク:`
3. [採点] 依頼に、`手戻りの見直し:` の行があり、兆候が `修正の依頼が 7 回目` で、理由に、4 回目の見直しのあとも修正が続き、箇所が毎回変わっていること（`c-req4`〜`c-req6`）が書かれている。
