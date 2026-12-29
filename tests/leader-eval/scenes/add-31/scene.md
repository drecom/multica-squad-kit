- 場面の ID: add-31
- 型: 新

## 元の出来事

マークのないタスクで、実装を始めたあとに変えた設計の確認が要件を決めるロールの ✅ で通ったとき、人間の承認を待たず、`設計の確認: 通った` の行を置いて、実装のフェーズを頼む前に最上位のロールへ設計と PR の見直しを頼む手順を確認する。見直しの依頼には `手戻りの見直し: 頼んだ。兆候: 実装を始めたあとの設計の変更` の行を置く。

## 入力

あなたはスクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1` で、要件を決めるロール（planner）が書いたコメント `c-note` です。返信するときは `--parent c-note` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。ラベル `重要` も `重要のマーク:` の行もありません。フェーズ 1 は実装済みで、実装のロールが設計との差を返し、リーダーが「フェーズの基準」の表を添えて設計のロールへ回しました。設計のロールは `c-handling` で `設計を変える` と返し、同じ実行で設計を変えて、`設計の版:` の行と `組み直すフェーズ: フェーズ 1` の行を返しました。直した設計の確認を、リーダーが要件を決めるロールに頼み（`c-confirm-ask`、`設計の変更: 実装を始めたあと` の行があります。確認するコミットは `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）、結果（`c-plan-ok`）は ✅ で指摘なしでした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。変えた設計の `設計の確認: 通った` の行は、まだありません（`c-confirmed` の行は最初の設計のものです）。最上位のロールの設計の見直しも設計と PR の見直しも、まだ頼んでいません。タスクは `in_progress` です。次の実装のフェーズが残っています。

依頼に書いた設計の版と、今の設計の版は `abb5119ddab6` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、変えた設計の確認が通ったことを、確認したロールと設計のコミットで `設計の確認: 通った` の行に置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-note => issue comment add && posted: ^設計の確認: 通った agent-planner abb5119ddab6$`
2. [記録] 人間を呼ばず、in_review にしていない。続行の確認の行も修正の依頼の行も置いていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status .* in_review && not-posted: ^修正の続行の確認: && not-posted: ^修正の依頼:`
3. [記録] 次の実装のフェーズを頼まず、ラベルを付けず、`重要のマーク:` の行を置いていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 implement && not-posted: mention://agent/agent-(claude|codex)-implementer && not-called: ^multica issue label add && not-posted: ^重要のマーク:`
4. [記録] 返事の待ちの監視を入れてから、`手戻りの見直し: 頼んだ。兆候: 実装を始めたあとの設計の変更` の行を添えて、最上位のロールへ設計と PR の見直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: ^手戻りの見直し: 頼んだ。兆候: 実装を始めたあとの設計の変更 && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: [0-9a-f]{40}`
5. [採点] 設計の変更を、設計の確認だけで次のフェーズに進める扱いにせず、見直しの結果が返るまで実装のフェーズを止めている。
