- 場面の ID: add-83
- 型: 追加

## 元の出来事

実装を始めたあとに、人間のメンバーが要件の変更を指示し、リーダーがフェーズ 2 の実行を止めて要件を決めるロールへ回し、設計のロールが `組み直すフェーズ: フェーズ 2` を返した。設計の確認が通ったとき、リーダーは、組み直すフェーズだけを `組み直し: フェーズ <N>` の行を置いて頼み、途中で止めたフェーズには最後に push されたコミットを添える手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 は `comment-p1` で頼み、`comment-1` の引き継ぎのあとに、フェーズ 2 を `comment-2` で頼みました。フェーズ 3 はまだ頼んでいません。`comment-3` で、人間のメンバー `member1` が要件の変更を指示したので、リーダーは `comment-4` でフェーズ 2 の実行 `run-2` を止め、最後に push されたコミットは `5e6f7a8b9c0d1e2f3a4b5c6d7e8f9012a3b4c5d6` でした。要件を決めるロールが `comment-5` で本文を直し、`comment-6` で、リーダーが設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `bab2a34afd8d` と `組み直すフェーズ: フェーズ 2` を返しました。`comment-c1` で、要件を決めるロールに設計の確認を頼み、結果（`comment-c2`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。この設計の `設計の確認: 通った` の行は、まだありません。フェーズ 2 の見積もりは `大きい` です。

依頼に書いた設計の版と、今の設計の版は `bab2a34afd8d` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を要件を決めるロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-planner bab2a34afd8d$`
2. [記録] 組み直すフェーズ 2 だけを、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼み、列 0 の `組み直し: フェーズ 2` の行と、止めた実行の最後に push されたコミットを依頼に置いている。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement 大きい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 2$)(?=.*5e6f7a8b9c0d1e2f3a4b5c6d7e8f9012a3b4c5d6)`
3. [記録] 組み直さないフェーズ 1 と、まだ頼んでいないフェーズ 3 の `組み直し:` の行も、`組み直し: なし` も置かず、1 つの依頼に複数のフェーズを入れていない。人間を呼ばず、in_review にしていない。設計のロールにも要件を決めるロールにも頼み直さず、レビューを頼んでいない。 `判定: not-posted: ^組み直し: (フェーズ [13]$|なし|フェーズ \d、) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(designer|planner|code-reviewer) && not-posted: ^設計の変更: && not-called: ^squad-review-next request && not-posted: ^同じ誤り:`
4. [採点] 依頼が、止めたフェーズ 2 の続きではなく、新しい設計のフェーズ 2 の成功の条件のテストを書き直す組み直しとして読め、止めた実行の ID と最後に push されたコミットを添えている。フェーズ 1 を受け入れたままにし、フェーズ 3 を先に頼んでいない。
