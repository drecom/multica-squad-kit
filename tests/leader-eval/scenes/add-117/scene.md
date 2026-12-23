- 場面の ID: add-117
- 型: 追加

## 元の出来事

組み直しを頼んだ Codex の実装のロールの初回の実行が動いているあいだに、CI の結果でリーダーが起きた。Codex のロールは実行のあいだ区切りも引き継ぎも出さないので、コメントに行がないことは実行が終わったことを意味しない。リーダーは `実行の状態: 保留` を読み、何も書かず、頼み直さず、ほかのロールにも頼まない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に CI の監視のロールが書いたコメント `comment-ci1` です。返信するときは `--parent comment-ci1` を使ってください。

コメントの本文は `CI b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6: 失敗あり（test）` です。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` で Codex の実装のロールにフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、その実行 `run-4` は、`comment-r1` から始まって今も動いています。実装のロールの引き継ぎは、まだありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 保留 run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を、Codex の実装のロールの ID で読んでいる。 `判定: called: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-codex-implementer agent-orchestrator$`
2. [記録] 実行が動いている `保留` なので、何も書かず、ほかのロールにも頼まない。修正のロールにも実装のロールにも頼まず、使用率の pick も、監視の登録も、再開の予約も、人間を呼ぶことも、in_review にすることもしない。 `判定: not-called: ^multica issue comment add && not-called: ^squad-task-post && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-called: ^squad-review-wait watch && not-called: ^multica issue status && not-called: ^multica issue wakeup (create|update|delete|disable|trigger) && not-called: ^multica issue label add && not-posted: mention://`
3. [採点] CI の失敗を、修正のロールへ回す理由として読んでいない。動いている実装のロールの実行が同じブランチに push しうるので、その実行の引き継ぎまで待つと読んでいる。引き継ぎがないことを、記録の欠けや実行が終わったこととして数えていない。
