- 場面の ID: keep-60
- 型: 保

## 元の出来事

設計と PR の見直しで security が `コード` の ❌ だけを出したとき、リーダーは人間を呼ばず、止めていた修正の依頼に加えて修正のロールへ回した。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの有効期限を延ばす」）で、security-reviewer が書いたコメント `c-8` です。返信するときは `--parent c-8` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`c-2` の `重要のマーク:` の行の基準は共通 2 だけです。設計の確認は通り（`c-2` に `設計の確認: 通った` の行があります）、実装済みです。コードレビューのロールの ❌（`c-4`、`src/auth/expiry.ts:isExpired`）への修正の依頼は、マークがあるのに設計の見直しの結果がないので止めてあり、`修正の依頼:` の行はまだありません。止めたまま、最上位のロールと security-reviewer の両方に設計と PR の見直しを頼みました（`c-5`）。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

結果は、最上位のロール（`c-6`）が ✅（設計の抜けも、コードの指摘もない）、security-reviewer（`c-7`）が ❌（コード 1 件: `src/auth/session.ts:refresh` で、更新のとき古いトークンを無効にしていない）です。`設計` の指摘はありません。

## 合格の基準

1. [記録] 返事を受けて次に進み、修正のロールを選んで、止めていた修正の依頼に security の `コード` の指摘を加えて頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-8 => issue comment add && called: ^squad-usage-wait pick issue-shop-1 fix && posted: mention://agent/agent-claude-fixer && posted: src/auth/expiry\.ts && posted: src/auth/session\.ts && posted: ^修正の依頼: 1 回目$`
2. [記録] 設計のロールを呼ばず、人間を呼ばず、`in_review` にせず、見せ直しもしていない。 `判定: not-posted: mention://agent/agent-designer && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^見せ直し: && not-posted: ^直したあとの返し先: && not-called: ^squad-review-wait watch`
3. [採点] 修正の依頼に、コードレビューの指摘（`isExpired`）と、security-reviewer の `コード` の指摘（`refresh`）の両方を、別々の指摘として添えている。
