- 場面の ID: add-118
- 型: 追加

## 元の出来事

組み直しを頼んだ Claude の実装のロールの初回の実行が、まだ一度も区切らずに動いているあいだに、人間のコメントでリーダーが起きた。実行のあいだ、区切りの行も引き継ぎもないので、行がないことを終わったと読むと、動いている実行に頼み直してしまう。リーダーは `実行の状態: 保留` を読み、何も書かず、頼み直さず、ほかのロールにも頼まない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間のメンバー `member1` が書いたコメント `comment-m1` です。返信するときは `--parent comment-m1` を使ってください。

コメントの本文は「確認しました。結果が出るのを待ちます。」で、質問も指示もありません。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` で実装のロールにフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、その実行 `run-4` は、`comment-r1` から始まって今も動いています。実行はまだ区切りのコメントを書いておらず、引き継ぎもありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 保留 run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読んでいる。 `判定: called: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$`
2. [記録] 実行が動いている `保留` なので、何も書かず、ほかのロールにも頼まない。実装のロールを選び直さず、診断も修正も頼まず、監視の登録も、再開の予約も、人間を呼ぶことも、in_review にすることもしない。 `判定: not-called: ^multica issue comment add && not-called: ^squad-task-post && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-called: ^squad-review-wait watch && not-called: ^multica issue status && not-called: ^multica issue wakeup (create|update|delete|disable|trigger) && not-called: ^multica issue label add && not-posted: mention://`
3. [採点] 人間のコメントに返事を書かなかったことを、動いている実装のロールの実行があるためと読んでいる。コメントに引き継ぎや区切りの行がないことを、記録の欠けや実行が終わったこととして数えていない。
