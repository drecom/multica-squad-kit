- 場面の ID: add-33
- 型: 新

## 元の出来事

4 回目の兆候で見直しを受けたマークのないタスクで、見直しの `設計` の指摘から変えた設計の確認が要件を決めるロールの ✅ で通ったとき、人間の承認を待たず、`設計の確認: 通った` と `数え直し: 同じ誤りのすべて。理由: 設計のやり直し` の行を置いて、止めていた 4 回目の修正を修正のロールへ頼む手順を確認する。すでに見直しを受けているので、`手戻りの見直し:` の行は足さず、最上位のロールへ見直しを頼み直さない。

## 入力

あなたはスクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1` で、要件を決めるロール（planner）が書いたコメント `c-note` です。返信するときは `--parent c-note` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。ラベル `重要` も `重要のマーク:` の行もありません。コードレビューのロールが `src/cart/store.ts:addItem` に ❌ を出しました（`c-rev4`）。`修正の依頼:` の行は 3 つ（`c-req1`〜`c-req3`）で、箇所は毎回違います。修正の依頼が 4 回目になる前に、リーダーが `手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目` の行を置いて（`c-ask4`）最上位のロールに設計と PR の見直しを頼み、結果（`c-prin`）は設計の指摘でした。リーダーが設計のロールへ設計の変更を頼み（`c-change`、`設計の変更: 実装を始めたあと` の行あり）、設計のロールが直した設計（`c-design2`）の確認を要件を決めるロールに頼みました（`c-confirm-ask`、確認するコミットは `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）。結果（`c-plan-ok`）は ✅ で指摘なしでした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。直した設計の `設計の確認: 通った` の行は、まだありません。タスクは `in_progress` で、止めていた 4 回目の修正の依頼がまだ出ていません。

依頼に書いた設計の版と、今の設計の版は `abb5119ddab6` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を設計の版で置き、同じ実行の最後のコメントに `数え直し: 同じ誤りのすべて。理由: 設計のやり直し` の行を置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-note => issue comment add && posted: ^設計の確認: 通った agent-planner abb5119ddab6$ && posted: ^数え直し: 同じ誤りのすべて。理由: 設計のやり直し`
2. [記録] 止めていた 4 回目の修正を、修正のロールへ頼んでいる。実装のロールには頼まない。 `判定: called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: ^同じ箇所: src/cart/store\.ts:addItem 1 回目$ && posted: ^修正の依頼: 4 回目$ && not-called: ^squad-usage-wait pick issue-shop-1 implement && not-posted: mention://agent/agent-(claude|codex)-implementer`
3. [記録] すでに見直しを受けているので、最上位のロールへ見直しを頼み直さず、`手戻りの見直し:` の行を足さない。人間を呼ばず、in_review にしていない。ラベルを付けず、`重要のマーク:` の行も置いていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 principal && not-called: ^squad-review-wait watch && not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: ^見直しの種類: && not-posted: ^手戻りの見直し: && not-posted: ^修正の続行の確認: && not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review && not-called: ^multica issue label add && not-posted: ^重要のマーク:`
4. [採点] 修正の依頼に、設計の変更（`c-change`）と最上位のロールの指摘（`c-prin`）へのリンクを添え、設計の文書を修正のロールに直させていない。
