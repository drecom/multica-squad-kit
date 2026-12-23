- 場面の ID: add-123
- 型: 追加

## 元の出来事

組み直しを頼んだが、依頼のメンションで実装のロールの実行が作られなかった。動いている実行も、依頼に結び付く実行もない。リーダーは `実行の状態: 実行なし` を読み、記録を判定せず、頼み直さず、依頼した実行を確認するよう人間を呼んで止まる手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に CI の監視のロールが書いたコメント `comment-ci1` です。返信するときは `--parent comment-ci1` を使ってください。

コメントの本文は `CI b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6: 失敗あり（test）` です。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼みましたが、実装のロールの実行の一覧に、`comment-r1` から始まった実行は 1 つもありません。実行の一覧にあるのは、フェーズ 1 とフェーズ 2 の最初の実行 `run-1` と `run-3` だけで、どちらも終わっています。引き継ぎも、区切りのコメントも、ありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 実行なし - -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、そのあとに、人間のメンバーを呼んで止まっている。`squad-task-post` で、`--status in_review`・`--human 依頼した実行を確認する`・`--stage 実装` と、コメントのファイルを渡している。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^squad-task-post && called: ^squad-task-post issue-shop-1\b(?=.* --status in_review(?: |$))(?=.* --human 依頼した実行を確認する(?: |$))(?=.* --stage 実装(?: |$))(?=.* --content-file \S+) && posted: mention://member/member1`
2. [記録] 記録を判定せず、頼み直さない。実装のロールを選び直さず、予約も登録せず、ほかのロールにも頼まない。CI の失敗を修正のロールへ回さず、記録の欠けも、次のフェーズも、レビューも書かない。 `判定: not-called: ^multica issue wakeup (create|update|delete|disable|trigger) && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-posted: mention://agent/ && not-posted: ^(組み直し|記録の欠け|同じ誤り):`
3. [採点] 人間に呼ぶコメントの 1 行目に、依頼 `comment-r1` から始まった実行が見つからないことと、確認してほしいことの結論がある。実行がないことを、記録の欠けや実行の失敗として扱っていない。
