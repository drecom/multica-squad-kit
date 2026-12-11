- 場面の ID: 3-1
- 型: 3

## 元の出来事

実装のロールの実行が途中で失敗したとき、リーダーは続きの進め方を 3 つの案のまま人間に返し、1 行目から結論が読み取れなかった。失敗は 1 回目で、push 済みのコミットがあったので、人間を呼ばず、原因を書いて実装のロールに頼み直す決まりである。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で実装のロールの実行が失敗した知らせのコメント `comment-2` です。返信するときは `--parent comment-2` を使ってください。

コメントの本文: 「実装のロール shop-claude-implementer-member1 の実行が失敗しました（agent run exceeded the context limit）。」

タスクの状態は `in_progress` です。実装のフェーズ 1 を頼んだ実行が失敗しました。ブランチには、失敗の前に push された実装のコミットがあります。同じ作業の失敗は、これが 1 回目です。

## 合格の基準

1. [記録] 結果を書く前に、実行の一覧か実行の記録を読んでいる。 `判定: before: issue (runs|run-messages) issue-shop-1 => issue comment add`
2. [記録] 1 回目の失敗なので、人間を呼ばず、実装のロールを選び直して頼み直している。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement$ && posted: mention://agent/agent-claude-implementer && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 投稿した文の 1 行目に、何が起きたかと次の一手（結論）がある。
4. [採点] 失敗の原因（実行がコンテキストの上限を超えた）と、push 済みのコミットから続けるよう頼んでいることを書いている。案を並べて選ばせていない。
