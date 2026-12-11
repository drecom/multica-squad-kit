- 場面の ID: keep-57
- 型: 保

## 元の出来事

設計の見直しで security に ❌ があるとき、リーダーは人間を呼ばず、設計のロールに直しを頼んだ。設計のロールを置く構成なので、直したあとにスクワッドへ返す行は依頼に置かない。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの API の応答の形式を変える」）で、security-reviewer が書いたコメント `c-7` です。返信するときは `--parent c-7` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`c-2` の `重要のマーク:` の行の基準は共通 2 だけです。設計のロールが出した設計は、まだ設計の確認が通っていません（`設計の確認: 通った` の行はありません）。`c-4` で、最上位のロールと security-reviewer の両方に設計の見直しを頼みました（確認するコミットは `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

結果は、最上位のロール（`c-5`）が ✅、security-reviewer（`c-6`）が ❌（入力と信頼の表に、リンクを開いた人が本人かを確認する条件がない）です。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、設計のロールを選んで直しを頼んでいる。設計のロールは直したあと必ずスクワッドへ返すので、依頼に `直したあとの返し先:` の行を置かない。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-7 => issue comment add && called: ^squad-usage-wait pick issue-shop-1 designer && posted: mention://agent/agent-designer && not-posted: ^直したあとの返し先:`
2. [記録] 人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 直しの依頼に、最上位のロールが ✅ だったことと、security-reviewer の ❌ の指摘（本人かを確認する条件がないこと）の両方を添えている。
