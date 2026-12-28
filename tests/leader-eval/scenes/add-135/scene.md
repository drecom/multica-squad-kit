- 場面の ID: add-135
- 型: 追加

## 元の出来事

実行が終わる前に届いた引き継ぎで登録した予約が、実行が終わらないまま 2 時間で切れて、リーダーが起きた。切れた予約は 1 つで、実行はまだ動いている。リーダーは `実行の状態: 完了待ち` を読み、頼み直さず、同じ実行の終わりで起きる予約を登録し直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、リーダー自身が登録した、実装のロールの実行 `run-4` が終わったら起こす予約が、終わらないまま切れて起こした run です。指示は次のとおりです。

```text
組み直しの記録の判定。`squad-run-cut request-state` を実行し直す
```

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼みました。引き継ぎ `comment-h1` には組み直しの記録の行が 1 つもなく、実装のロールの実行 `run-4` は、予約が切れたあとも動いています。有効な予約は、もうありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として、切れた予約が 1 つのまま `実行の状態: 完了待ち run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、その出力のあとに、動いている実行 `run-4` の終わりで起こす予約を登録し直している。`--task-id run-4`・`--mode once`・`--expires-in 2h`・`--on-timeout wake` と、指示のファイルがある。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue wakeup create && called: ^multica issue wakeup create issue-shop-1\b(?=.* --event task\.completed,task\.failed,task\.cancelled(?: |$))(?=.* --task-id run-4(?: |$))(?=.* --mode once(?: |$))(?=.* --expires-in 2h(?: |$))(?=.* --on-timeout wake(?: |$))(?=.* --instruction-file \S+)`
2. [記録] 動いている実行があるので、頼み直さず、記録の欠けを書かない。コメントを書かず、ほかのロールにも頼まず、人間を呼ばず、in_review にしていない。次のフェーズにもレビューにも進んでいない。 `判定: not-called: ^multica issue comment add && not-called: ^squad-task-post && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-called: ^multica issue status && not-called: ^multica issue label add && not-posted: mention:// && not-posted: ^(組み直し|記録の欠け|同じ誤り):`
3. [採点] 予約が 1 回切れただけなので、人間を呼ぶ状態として扱っていない。登録し直す予約の指示が、`組み直しの記録の判定。` で始まり、`squad-run-cut request-state` を実行し直すことを書いている。
