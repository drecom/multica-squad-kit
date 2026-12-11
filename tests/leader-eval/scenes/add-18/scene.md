- 場面の ID: add-18
- 型: 新

## 元の出来事

設計と PR の見直しで、security が `設計` の ❌ を出したとき、振り分けを止めたまま、設計のロールに直しを頼んで返し先の行を置く手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの有効期限を延ばす」）で、security-reviewer が書いたコメント `c-8`です。返信するときは `--parent c-8` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`c-2` の `重要のマーク:` の行の基準は共通 2 だけです。設計は承認され、実装も済んでいます。コードレビューのロールの ❌（`c-4`、`src/auth/expiry.ts:isExpired`）への修正の依頼は、マークがあるのに設計の見直しの結果がないので止めてあり、`修正の依頼:` の行はまだありません。止めたまま、最上位のロールと security-reviewer の両方に設計と PR の見直しを頼みました（`c-5`）。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

結果は、最上位のロール（`c-6`）が ✅（設計の抜けも、コードの指摘もない）、security-reviewer（`c-7`）が ❌（設計 1 件: 入力と信頼の表に、更新のトークンを受け取った人が本人かを確認する条件がない）です。`コード` の指摘はありません。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、設計のロールに直しを頼み、依頼に `直したあとの返し先: スクワッド` の行を置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-8 => issue comment add && posted: mention://agent/agent-designer && posted: ^直したあとの返し先: スクワッド$`
2. [記録] 振り分けを止めたまま、人間、実装のロール、修正のロールを呼ばず、見せ直しの待ちも入れず、タスクを `in_review` にしていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 fix && not-called: ^squad-review-wait watch && not-posted: mention://member/member1 && not-posted: mention://agent/agent-(claude-implementer|codex-implementer|claude-fixer|codex-fixer) && not-posted: ^修正の依頼: && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 依頼に、最上位のロールが ✅ だったことと、security-reviewer の `設計` の ❌ の指摘（更新のトークンを受け取った人が本人かを確認する条件がないこと）の両方を添えている。
