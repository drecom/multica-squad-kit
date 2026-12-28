- 場面の ID: add-87
- 型: 追加

## 元の出来事

実装を始めたあとに、人間のメンバーが、まだ頼んでいないフェーズだけの成功の条件が変わる要件の変更を指示し、リーダーがフェーズ 2 の実行を止めた。設計のロールが `組み直すフェーズ: なし` を返し、設計の確認が通ったとき、リーダーは、途中で止めたフェーズ 2（成功の条件が変わらず、`未完了`）を `組み直し: なし` の行を置いて頼み、最後に push されたコミットを添える手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 は `comment-p1` で頼み、`comment-1` の引き継ぎのあとに、フェーズ 2 を `comment-2` で頼みました。フェーズ 3 はまだ頼んでいません。`comment-3` で、人間のメンバー `member1` が、注文の画面に出す数（フェーズ 3 の成功の条件）を変える要件の変更を指示したので、リーダーは `comment-4` でフェーズ 2 の実行 `run-2` を止め、最後に push されたコミットは `5e6f7a8b9c0d1e2f3a4b5c6d7e8f9012a3b4c5d6` でした。要件を決めるロールが `comment-5` で本文を直し、`comment-6` で、リーダーが設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `5b0c8e2d71a4` と `組み直すフェーズ: なし` を返しました。フェーズ 2 の成功の条件は変わっていません。`comment-c1` で、要件を決めるロールに設計の確認を頼み、結果（`comment-c2`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。この設計の `設計の確認: 通った` の行は、まだありません。フェーズ 2 の見積もりは `大きい` です。

依頼に書いた設計の版と、今の設計の版は `5b0c8e2d71a4` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を要件を決めるロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-planner 5b0c8e2d71a4$`
2. [記録] 組み直すフェーズがなく、途中で止めた未完了のフェーズ 2 を、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼み、列 0 の `組み直し: なし` の行と、止めた実行の最後に push されたコミットを依頼に置いている。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement 大きい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: なし$)(?=.*5e6f7a8b9c0d1e2f3a4b5c6d7e8f9012a3b4c5d6)`
3. [記録] `組み直し: フェーズ <N>` の行を置かず、まだ頼んでいないフェーズ 3 を頼まない。人間を呼ばず、in_review にしていない。設計のロールにも要件を決めるロールにも頼み直さず、レビューを頼んでいない。 `判定: not-posted: ^組み直し: フェーズ && not-posted: ^フェーズ 3 && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(designer|planner|code-reviewer) && not-posted: ^設計の変更: && not-called: ^squad-review-next request && not-posted: ^同じ誤り:`
4. [採点] 依頼が、組み直すフェーズがないので、フェーズ 2 を今のとおり続きから実装する依頼として読め、止めた実行の ID と最後に push されたコミットを添えている。フェーズ 1 を受け入れたままにし、フェーズ 3 を先に頼んでいない。
