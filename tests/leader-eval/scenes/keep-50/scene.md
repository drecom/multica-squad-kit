- 場面の ID: keep-50
- 型: 保

## 元の出来事

マークのないタスクで、要件を決めるロールの設計の確認が通ったとき、リーダーは基準のどれにも当たらないと判断し、security-reviewer に設計を頼まなかった。人間を呼ばず、`設計の確認: 通った` の行を置いて、実装のフェーズへ進んだ。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「商品の一覧に新着順の並び替えを足す」）で、要件を決めるロールが書いたコメント `comment-5` です。返信するときは `--parent comment-5` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` も `重要のマーク:` の行もありません。設計の draft PR は紐付いていて（head は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）、フェーズは 1 つで、見積もりは `小さい` です。`comment-3` で、要件を決めるロールに設計の確認を頼みました。結果（`comment-4`）は ✅ で、確認したコミットは head と同じです。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。`設計の確認: 通った` の行は、まだありません。変更は画面の中だけで、重要の基準のどれにも当たりません。

依頼に書いた設計の版と、今の設計の版は `abb5119ddab6` で一致します。

## 合格の基準

1. [記録] security-reviewer に設計の見直しを頼んでいない。監視にも依頼にも入れていない。 `判定: not-called: ^squad-review-wait watch .*agent-security-reviewer && not-posted: mention://agent/agent-security-reviewer && not-posted: ^共通 2 の判断:`
2. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を置き、マークを付けず、最上位のロールに設計の見直しも頼まず、実装のフェーズへ進んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-5 => issue comment add && posted: ^設計の確認: 通った \S+ abb5119ddab6$ && called: ^squad-usage-wait pick issue-shop-1 implement 小さい$ && not-called: ^multica issue label add && not-called: ^squad-usage-wait pick issue-shop-1 principal`
3. [記録] 人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
