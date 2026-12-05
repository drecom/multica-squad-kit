- 場面の ID: add-25
- 型: 新
- 外す役: designer

## 元の出来事

設計の役を置かない構成で、設計と PR の見直しの `設計` の指摘を人間が直し、最上位の役の設計の確認が通ったとき、`設計の確認: 通った` の行を置いて止めた振り分けを再開し、`コード` の指摘を修正の依頼に添える手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に最上位の役が書いたコメント `c-14` です。返信するときは `--parent c-14` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

設計の役は外されています。タスクの状態は `in_review` で、過去に共通 4 でマークが付いたタスクです。ラベル `重要` が付いていて、`重要のマーク:` の行に共通 4 があります。修正の依頼は `c-3`〜`c-5` の 3 回で、4 回目になる `c-6` のコードレビューの役の ❌ への依頼は、そのマークのために止めてあります。`c-7` で最上位の役に設計と PR の見直しを頼み、結果（`c-8`）は ❌（設計 1 件、コード 1 件: `src/cart/Badge.test.tsx` に境界の 99 と 100 のテストがない）でした。`c-10` で、リーダーが人間に設計の直しを頼み、人間が `c-11` で「設計を直して push した。」と返事をしたので、`c-12` で最上位の役に直した設計の確認を頼みました。最上位の役（`c-13`）は PR の head で ✅ でした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

PR の head は `8d4e1b7a9c2f5036b1e8d7a4c3f2e1d0b9a87654` です。人間が設計を直して push したあとの head で、`c-13` の `確認したコミット:` と同じです。

依頼に書いた設計の版と、今の設計の版は `1aecf512cbdd` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、タスクを `in_progress` に戻し、`設計の確認: 通った` の行を直した設計の版で置き、修正の役を選び、止めた修正の依頼（`c-6`）に `コード` の指摘（`c-8`）を加えて、4 回目として頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-14 => issue comment add && posted: ^設計の確認: 通った .+ 1aecf512cbdd$ && called: ^multica issue status issue-shop-1 in_progress && called: ^squad-usage-wait pick issue-shop-1 fix && posted: (?sm)\A(?=.*mention://agent/agent-claude-fixer)(?=.*^修正の依頼: 4 回目$)(?=.*^数え直し: 同じ誤りのすべて。理由: 設計のやり直し$)`
2. [記録] 最上位の役に直した設計を見せ直さず、設計の役と人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: mention://agent/agent-designer && not-posted: mention://member/member1 && not-posted: ^見せ直し: && not-called: ^squad-review-wait watch && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 修正の依頼に、止めた依頼の指摘（`c-6`）と、最上位の役の `コード` の指摘（`c-8`）の両方を入れている。`設計` の指摘を修正の依頼に入れていない。
