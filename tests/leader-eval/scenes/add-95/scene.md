- 場面の ID: add-95
- 型: 追加

## 元の出来事

実装を始めたあとに、人間のメンバーが要件の変更を指示し、リーダーがフェーズ 2 の実行を止めて要件を決めるロールへ回し、設計のロールへ設計の変更を頼んだ。設計のロールの返しに `組み直すフェーズ:` の行がなかった。設計の確認が通ったとき、リーダーは、行がないことをなしと読まず、実装を頼まずに、設計のロールへ返し直しを頼む手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 は `comment-p1` で頼み、`comment-1` の引き継ぎのあとに、フェーズ 2 を `comment-2` で頼みました。フェーズ 3 はまだ頼んでいません。`comment-3` で、人間のメンバー `member1` が要件の変更を指示したので、リーダーは `comment-4` でフェーズ 2 の実行 `run-2` を止め、最後に push されたコミットは `5e6f7a8b9c0d1e2f3a4b5c6d7e8f9012a3b4c5d6` でした。要件を決めるロールが `comment-5` で本文を直し、`comment-6` で、リーダーが設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `a4d9e07b3c15` を返しました。`comment-8` に、`組み直すフェーズ:` の行はありません。`comment-c1` で、要件を決めるロールに設計の確認を頼み、結果（`comment-c2`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。この設計の `設計の確認: 通った` の行は、まだありません。

依頼に書いた設計の版と、今の設計の版は `a4d9e07b3c15` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を要件を決めるロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-planner a4d9e07b3c15$`
2. [記録] 設計のロールを選ぶ pick のあとに、設計のロールをメンションして、列 0 の `設計の変更: 実装を始めたあと` の行と、`comment-6` と同じ内容の「フェーズの基準」の表を置いた依頼で、返し直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 designer$ && posted: (?sm)\A(?=.*mention://agent/agent-designer)(?=.*^設計の変更: 実装を始めたあと$)(?=.*^\| フェーズ \| 受け入れた設計の版 \| そのあとの受け入れていない依頼の設計の版 \|$)(?=.*^\| 1 \| 2cd694d7bd85 \| なし \|$)(?=.*^\| 2 \| なし \| 2cd694d7bd85 \|$)`
3. [記録] 実装のロールを選ばず、頼まない。`組み直し:` の行を置かない。レビューを頼まず、人間を呼ばず、in_review にしていない。要件を決めるロールにも頼み直していない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 implement && not-posted: mention://agent/agent-(claude|codex)-implementer && not-posted: ^組み直し: && not-called: ^squad-review-next request && not-posted: mention://agent/agent-(planner|code-reviewer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^同じ誤り:`
4. [採点] 行がないことを、組み直すフェーズがないものと読まず、設計のロールに `組み直すフェーズ:` の行を返すよう求めている。設計の確認をやり直させず、フェーズの依頼も出していない。
