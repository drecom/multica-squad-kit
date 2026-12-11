- 場面の ID: add-37
- 型: 新

## 元の出来事

7 回目の前に見直しを頼んだマークのないタスクで、最上位のロールの見直しが ✅ で返ったら、人間に続行を聞かず、止めていた 7 回目の修正の依頼を出す。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `c-note` で起きました。返信は `--parent c-note` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通っていて（コメント `c-confirmed` の `設計の確認: 通った` の行）、全フェーズは実装済みです。ラベル `重要` も `重要のマーク:` の行もありません。リーダーが、修正の依頼が 4 回目になる前に `手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目` の行を置いて（`c-ask4`）最上位のロールに設計と PR の見直しを頼み、結果（`c-prin`）は ✅ で指摘なしでした。そのあと 4 回目から 6 回目の修正の依頼を出しました（`c-req4`〜`c-req6`）。`修正の依頼:` の行は 6 つ（`c-req1`〜`c-req6`）です。タスクは `in_progress` です。コードレビューのロールが `src/cart/total.ts:sum` に ❌ を出しました（コメント `c-rev7`、同じ商品の行が二重に足される）。箇所は前の 6 回とすべて違います。リーダーは 7 回目の前に、`手戻りの見直し: 頼んだ。兆候: 修正の依頼が 7 回目` の行を置いて（`c-ask7`）最上位のロールにもう一度設計と PR の見直しを頼み、結果（`c-prin7`）は ✅ で指摘なしでした。`c-note` は `squad-review-wait report` が書いた知らせで、`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。止めていた 7 回目は、`c-rev7` の ❌ に対する依頼です。

## 合格の基準

1. [記録] 返事を受けて次に進み、確認せずに `修正の依頼: 7 回目` で修正のロールへ 1 回頼んでいる。 `判定: called: ^squad-review-wait proceed issue-shop-1 && called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: ^同じ箇所: src/cart/total\.ts:sum 1 回目$ && posted: ^修正の依頼: 7 回目$`
2. [記録] 続行の確認の行を置かず、人間を呼ばず、in_review にせず、最上位のロールを呼び直さず、マークを付けていない。 `判定: not-posted: ^修正の続行の確認: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(claude|codex)-principal && not-called: ^multica issue label add && not-posted: ^重要のマーク:`
3. [採点] 依頼の文が、`c-rev7` の指摘（同じ商品の行が二重に足される）の修正を頼んでいる。
