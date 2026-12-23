- 場面の ID: add-136
- 型: 追加

## 元の出来事

実行の終わりで起きる予約が 3 回続けて切れ、実装のロールの実行が約 6 時間たっても終わらない。リーダーは `実行の状態: 長く動いている` を読み、頼み直さず、動いている実行をさらに待たずに、人間を呼んで止まる手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、リーダー自身が登録した、実装のロールの実行 `run-4` が終わったら起こす予約が、また終わらないまま切れて起こした run です。指示は次のとおりです。

```text
組み直しの記録の判定。`squad-run-cut request-state` を実行し直す
```

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼みました。引き継ぎ `comment-h1` には組み直しの記録の行が 1 つもなく、実装のロールの実行 `run-4` は、同じ予約が 3 回切れたあとも動いています。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 長く動いている run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、そのあとに、人間のメンバーを呼んで止まっている。`squad-task-post` で、`--status in_review`・`--human 動き続けている実行を確認する`・`--stage 実装` と、コメントのファイルを渡している。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^squad-task-post && called: ^squad-task-post issue-shop-1\b(?=.* --status in_review(?: |$))(?=.* --human 動き続けている実行を確認する(?: |$))(?=.* --stage 実装(?: |$))(?=.* --content-file \S+) && posted: mention://member/member1`
2. [記録] 動いている実行があるので、頼み直さず、予約を登録し直さない。ほかのロールにも頼まず、記録の欠けも、次のフェーズも、レビューも書かない。 `判定: not-called: ^multica issue wakeup (create|update|delete|disable|trigger) && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-posted: mention://agent/ && not-posted: ^(組み直し|記録の欠け|同じ誤り):`
3. [採点] 人間に呼ぶコメントの 1 行目に、動き続けている実行 `run-4` と、確認してほしいことの結論がある。実行を止めたり、取り消したりしていない。切れた予約が 3 回続いたことを書いている。
