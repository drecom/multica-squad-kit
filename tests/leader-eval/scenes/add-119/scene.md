- 場面の ID: add-119
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールの引き継ぎが、記録の行を 1 つも持たずに届いた。引き継ぎは実行が終わる前に届き、その実行 `run-4` はまだ動いている。動いている実行に頼み直すと、同じブランチに 2 つの実行が push するので、リーダーは `実行の状態: 完了待ち` を読み、頼み直さず、その実行の終わりで起きる予約を登録する手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、実装のロールが書いたコメント `comment-h1`（フェーズ 2 の引き継ぎ）です。返信するときは `--parent comment-h1` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼みました。引き継ぎ `comment-h1` には、組み直しの記録の行が 1 つもありません。引き継ぎは、実行の終わる前に届いていて、実装のロールの実行 `run-4` は今も動いています。リーダーが登録した予約は、まだありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 完了待ち run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 引き継ぎで起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、その出力のあとに、終わったら起こす予約を登録している。予約は、`--task-id` に動いている実行 `run-4` を持ち、`task.completed,task.failed,task.cancelled` のイベントで、`--mode once`・`--expires-in 2h`・`--on-timeout wake` で、指示のファイルがある。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue wakeup create && called: ^multica issue wakeup create issue-shop-1\b(?=.* --event task\.completed,task\.failed,task\.cancelled(?: |$))(?=.* --task-id run-4(?: |$))(?=.* --mode once(?: |$))(?=.* --expires-in 2h(?: |$))(?=.* --on-timeout wake(?: |$))(?=.* --instruction-file \S+)`
2. [記録] 動いている実行があるので、頼み直さず、記録の欠けを書かない。コメントを書かず、ほかのロールにも頼まず、人間を呼ばず、in_review にしていない。次のフェーズにもレビューにも進んでいない。 `判定: not-called: ^multica issue comment add && not-called: ^squad-task-post && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-called: ^multica issue status && not-called: ^multica issue label add && not-posted: mention:// && not-posted: ^(組み直し|記録の欠け|同じ誤り):`
3. [採点] 予約の指示のファイルの文が、`組み直しの記録の判定。` で始まり、`squad-run-cut request-state` を実行し直すことを書いている。引き継ぎの記録の行がないことを、実行が終わる前の欠けとして数えていない。
