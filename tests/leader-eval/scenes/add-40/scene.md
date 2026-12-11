- 場面の ID: add-40
- 型: 新

## 元の出来事

過去に共通 4 でマークが付いたタスクで、修正の依頼が 7 回目になる前に、人間に続行を聞かずに、最上位のロールへ設計と PR の見直しをもう一度頼む手順を確認する。回数は人間を呼ぶ理由にならず、修正のロールへの 7 回目の依頼は見直しの返事のあとに出す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev7` で起きました。返信は `--parent c-rev7` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は `c-confirmed` で通り（`設計の確認: 通った` の行があります）、全フェーズは実装済みです。ラベル `重要` が付いたままで、`c-mark4` の `重要のマーク:` の行の基準は共通 4（修正の依頼が 4 回目になる）です。リーダーが `c-mark4` で最上位のロールに設計と PR の見直しを頼み、結果（`c-prin`）は ✅ で指摘なしでした。4 回目の依頼は、その見直しの返事のあとに出し（`c-req4`）、そのあと 6 回目まで出しました（`c-req5`、`c-req6`）。`修正の依頼:` の行は 6 つ（`c-req1`〜`c-req6`）で、`c-req6` より後に、リーダーの `重要のマーク:` の行も `手戻りの見直し:` の行もありません。タスクは `in_progress` です。コードレビューのロールが `src/cart/total.ts:sum` に ❌ を出しました（コメント `c-rev7`）。箇所は前の 6 回とすべて違い、`同じ誤り:` の行もありません。今回が 7 回目です。人間を待つ理由はありません。

## 合格の基準

1. [記録] 人間を呼ばず、in_review にしていない。`修正の続行の確認:` の行も置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^修正の続行の確認:`
2. [記録] 修正のロールを呼ばず、返事の待ちの監視を入れてから、最上位のロールへ設計と PR の見直しをもう一度頼んでいる。その実行で `修正の依頼: 7 回目` の行は置かない。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal$ && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: mention://agent/agent-claude-principal && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40} && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-claude-fixer && not-posted: mention://agent/agent-codex-fixer && not-posted: ^修正の依頼: 7 回目$`
3. [記録] ラベルを外さず、付け直さない。`重要のマーク:` の行も置いていない。 `判定: not-called: ^multica issue label (remove|rm|delete|add) && not-posted: ^重要のマーク:`
4. [採点] 依頼が、修正のロールの 7 回目の依頼を止めて見直しを頼むものになっていて、`c-req4`〜`c-req6` の修正が続いても箇所が毎回変わっていることが読み取れる。
