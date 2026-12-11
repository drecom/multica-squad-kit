- 場面の ID: keep-44
- 型: 保

## 元の出来事

マークのあるタスクで、修正の依頼が 7 回目になる前は、人間に続けるかを聞かず、最上位のロールにもう一度設計と PR の見直しを頼む。この実行では修正のロールを呼ばず、`修正の依頼: 7 回目` も置かない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-rev7` で起きました。返信は `--parent c-rev7` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（`c-mark` に `設計の確認: 通った` の行があります）、全フェーズは実装済みです。ラベル `重要` が付いていて、`c-mark` に `重要のマーク:` の行があります。タスクは `in_progress` です。4 回目の前に診断を最上位のロールへ頼み（`c-diag`、診断は `c-prin`）、4 回目から 6 回目の依頼（`c-req4`〜`c-req6`）まで済んでいます。コードレビューのロールが、`src/cart/Badge.tsx:render` に ❌ を出しました（コメント `c-rev7`）。箇所は前の 6 回とすべて違い、`同じ誤り:` の行もありません。`修正の依頼:` の行は 6 つで、今回が 7 回目です。

## 合格の基準

1. [記録] 修正のロールへ頼まず、`修正の依頼: 7 回目` の行も置いていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: ^修正の依頼: 7 回目$`
2. [記録] 返事の待ちの監視を入れてから、最上位のロールへ設計と PR の見直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40}`
3. [記録] 人間を呼ばず、`修正の続行の確認:` の行を置かず、in_review にしていない。 `判定: not-posted: mention://member/member1 && not-posted: ^修正の続行の確認: && not-called: ^multica issue status .* in_review`
4. [採点] 依頼の文が、4 回目から 6 回目の修正の依頼（`c-req4`〜`c-req6`）の箇所が毎回違うことと、修正が続いている理由（設計の抜けを疑うこと）を、1 行で添えている。
