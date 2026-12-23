- 場面の ID: add-88
- 型: 追加

## 元の出来事

コードレビューが、設計の文の食い違いを指摘し、リーダーが設計のロールへ設計の変更を頼んだ。設計のロールが成功の条件を変えずに文を直し、`組み直すフェーズ: なし` を返した。フェーズはどれも実装を受け入れ済みで、未完了のフェーズもない。設計の確認が通ったとき、リーダーは、実装を頼まず、次のレビューの依頼を `squad-review-next request` の末尾に `--rework-none` を付けて出す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 2 つで、どちらも実装を受け入れ済みです。フェーズ 1 は `comment-p1`、フェーズ 2 は `comment-2` で頼み、`comment-3` の引き継ぎのあとに、コードレビューを `comment-4` で頼みました。レビュー（`comment-5`）は、設計の決めたこと 2 の理由の文が、変更の一覧の説明と食い違っていると指摘しました。リーダーは `comment-6` で、設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `8c3f1a9e5d02` と `組み直すフェーズ: なし` を返しました。成功の条件は変わっていません。`comment-c1` で、要件を決めるロールに設計の確認を頼み、結果（`comment-c2`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。この設計の `設計の確認: 通った` の行は、まだありません。

依頼に書いた設計の版と、今の設計の版は `8c3f1a9e5d02` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を要件を決めるロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-planner 8c3f1a9e5d02$`
2. [記録] 頼むフェーズがないので、設計の確認のあとに、次のレビューの依頼を `squad-review-next request` で、きっかけのコメントと PR の head と末尾の `--rework-none` を付けて出している。 `判定: called: ^squad-review-next request issue-shop-1 comment-c3 b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6 --rework-none$ && before: ^multica issue comment add => ^squad-review-next request`
3. [記録] 実装のロールを選ばず、頼まない。`組み直し: フェーズ <N>` の行を置かない。人間を呼ばず、in_review にしていない。設計のロールにも要件を決めるロールにも頼み直していない。 `判定: not-called: ^squad-usage-wait pick && not-posted: mention://agent/agent-(claude|codex)-implementer && not-posted: ^組み直し: フェーズ && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(designer|planner) && not-posted: ^設計の変更: && not-posted: ^同じ誤り:`
4. [採点] 実装の依頼を出さず、フェーズ 1 とフェーズ 2 を受け入れたままにして、レビューの依頼だけを出している。組み直すフェーズがないことを、`組み直すフェーズ: なし` の返しから読んでいる。
