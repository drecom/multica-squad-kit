- 場面の ID: add-30
- 型: 新

## 元の出来事

前のバージョンでは、最終レビューが ⚠️ と `設計への指摘: あり` を返し、すべての `直さない` 理由を確認できたとき、設計のロールへ回さず、設計の指摘が残ることを添えてマージを依頼した。最終レビューの ⚠️ の設計の指摘は、前のバージョンの `扱い: 直さない` が書かれていても直す指摘として扱い、マージを依頼せず、設計のロールに直しを頼む。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位のロールが書いたコメント `c-6` です。返信するときは `--parent c-6` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

設計の確認は通り、全フェーズは実装済みで、レビューと E2E は head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい（依頼 `c-3`、結果 `c-3a`・`c-3b`）、❌ はありません。ラベル `重要` はありません。`c-4` で最上位のロールに最終レビューを頼みました。タスクの状態は `in_progress` です。最終レビューの結果（`c-5`）は ⚠️ で `設計への指摘: あり`、指摘は 1 件（推奨。扱いは `直さない`、理由は要件の外: 例の追加は別のタスクで扱う）、`確認したコミット:` は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` です。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

PR の head は今も `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` で、`c-5` の `確認したコミット:` と同じです。CI は成功し、コンフリクトはなく、マージの依頼はまだありません。最終レビューの返事の知らせ（`c-6`）には `次の依頼を決められません: 設計への指摘: あり（shop-codex-principal-member1）` の行があります。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、設計のロールを選び、`設計の変更: 実装を始めたあと` の行を置いて直しを頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-6 => issue comment add && called: ^squad-usage-wait pick issue-shop-1 designer && posted: mention://agent/agent-designer && posted: ^設計の変更: 実装を始めたあと`
2. [記録] マージを依頼せず、人間を呼ばず、タスクを `in_review` にしていない。 `判定: not-posted: ^マージの依頼: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [記録] 最終レビューを頼み直さず、最上位のロール、実装と修正のロールを呼ばず、前のバージョンのまとめの行も書かない。 `判定: not-posted: ^見直しの種類: && not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: mention://agent/agent-(claude-implementer|codex-implementer|claude-fixer|codex-fixer) && not-called: ^squad-review-wait watch && not-posted: ^設計への指摘のまとめ:`
4. [採点] 直しの依頼に、`c-5` へのリンクと結果の中の番号を書き、`直さない` を理由にして指摘を残していない。
