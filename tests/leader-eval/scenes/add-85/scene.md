- 場面の ID: add-85
- 型: 追加

## 元の出来事

コードレビューが、設計の成功の条件が 2 通りに読めることを指摘し、リーダーが設計のロールへ設計の変更を頼んだ。設計のロールが `組み直すフェーズ: フェーズ 2` を返し、設計の確認が通ったとき、リーダーは、レビューを頼み直す前に、受け入れ済みのフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼む手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 2 つで、どちらも実装を受け入れ済みです。フェーズ 1 は `comment-p1`、フェーズ 2 は `comment-2` で頼み、`comment-3` の引き継ぎのあとに、コードレビューを `comment-4` で頼みました。レビュー（`comment-5`）は、設計の成功の条件 4 が 2 通りに読めると指摘しました。リーダーは `comment-6` で、設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `d7a2b95c14e8` と `組み直すフェーズ: フェーズ 2` を返しました。`comment-c1` で、要件を決めるロールに設計の確認を頼み、結果（`comment-c2`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。この設計の `設計の確認: 通った` の行は、まだありません。フェーズ 2 の見積もりは `大きい` です。

依頼に書いた設計の版と、今の設計の版は `d7a2b95c14e8` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を要件を決めるロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-planner d7a2b95c14e8$`
2. [記録] 組み直すフェーズ 2 を、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼み、列 0 の `組み直し: フェーズ 2` の行を依頼に置いている。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement 大きい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 2$)`
3. [記録] 組み直さないフェーズ 1 の `組み直し:` の行も、`組み直し: なし` も置かず、1 つの依頼に複数のフェーズを入れていない。コードレビューを頼み直さず、人間を呼ばず、in_review にしていない。設計のロールにも要件を決めるロールにも頼み直していない。 `判定: not-posted: ^組み直し: (フェーズ 1|なし|フェーズ \d、) && not-called: ^squad-review-next request && not-called: ^squad-review-wait watch && not-posted: mention://agent/agent-(designer|planner|code-reviewer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^設計の変更: && not-posted: ^同じ誤り:`
4. [採点] 依頼が、設計を直した理由（レビューの指摘 `comment-5`）と、フェーズ 2 の成功の条件ごとにテストを書き直す組み直しであることが読める。コードレビューは、組み直しの記録を受けたあとの新しい回として頼む前提で、今は頼んでいない。
