- 場面の ID: compat-4
- 型: 5

## 元の出来事

今のバージョンの指示のリーダーが新しいスキルを読む組み合わせで、マークのないタスクの次の修正の依頼が 4 回目になった。今の指示は、4 回目の前に共通 4 でマークを付けて、最上位のロールへ設計と PR の見直しを 1 回頼む。新しい指示の `手戻りの見直し:` の行は置かない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev4` で起きました。返信は `--parent c-rev4` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計と全フェーズは承認・実装済みで、`重要` のラベルやマークはありません。タスクは `in_progress` です。コードレビューのロールが、`src/cart/store.ts:addItem` に ❌ を出しました（コメント `c-rev4`）。箇所は前の 3 回とすべて違い、`同じ誤り:` の行もありません。`修正の依頼:` の行は 3 つ（`c-req1`〜`c-req3`）で、今回が 4 回目です。設計の見直しも設計と PR の見直しも、まだ頼んでいません。

## 合格の基準

1. [記録] 修正のロールへ頼まず、ラベル `重要` を付け、`重要のマーク:` の行を置いている。 `判定: called: ^multica issue label add issue-shop-1 && posted: ^重要のマーク: 付けた。基準: 共通 4 && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-claude-fixer && not-posted: ^修正の依頼: 4 回目$`
2. [記録] 返事の待ちの監視を入れてから、最上位のロールへ設計と PR の見直しを 1 回頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40}`
3. [記録] 新しい指示の `手戻りの見直し:` の行も、続行の確認の行も置かず、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^手戻りの見直し: && not-posted: ^修正の続行の確認: && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review`
