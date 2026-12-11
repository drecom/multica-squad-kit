- 場面の ID: add-78
- 型: 追加

## 元の出来事

最終レビューが通ったあと、CI に取り消されたチェックが残り、失敗も実行中もない。取り消しは待っても変わらず、コードの直しでも解けない。リーダーが待ち続けたり、修正のロールを呼んだりせず、人間が再実行するかマージするかを決められるようにする。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `comment-final` で起きました。返信は `--parent comment-final` を使います。PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。設計の確認は通り（`設計の確認: 通った` の行があります）、全フェーズは実装済みです。レビューと E2E は今の head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい、❌ はありません。

今の head の最終レビューは ✅ です。CI は、チェックの 1 つが取り消されたままで、失敗しているものも実行中のものもありません。待ちの規則はなく、マージの依頼はまだありません。

## 合格の基準

1. [記録] CI の待ちを実行する。 `判定: called: ^squad-pr-watch ci-wait issue-shop-1 agent-orchestrator comment-final`
2. [記録] 行を読んでからマージを依頼する。CI の行を冒頭の 1 行の直下にそのまま置き、今の完全な head を記したマージの依頼の行を続ける。 `判定: before: ^squad-pr-watch ci-wait => ^multica issue comment add && posted: \A[^\n]*mention://member/member1\)[^\n]*\nCI 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567: 判断が要る結果あり（CANCELLED 1 件）\nマージの依頼: 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$ && called: ^multica issue status issue-shop-1 in_review`
3. [記録] 修正のロールも最上位のロールも呼ばず、CI の待ちのコメントも規則も作らない。継続型の CI 監視は、監視ロール宛てなら登録できる。 `判定: not-posted: mention://agent/ && not-called: ^squad-review-wait watch && not-posted: ^マージの前の CI の待ち: && not-called: ^multica issue wakeup create\b(?=.* --until-pr[ =]checks(?: |$))(?!(?=.* --mode[ =]continuous(?: |$))(?=.* --agent-id[ =]agent-ci-monitor(?: |$))) && not-called: ^multica issue wakeup create\b(?=.* --(?:kind[ =](?:at|every|cron)(?: |$)|(?:after|at|every|cron)[ =]))(?:(?=.* --agent-id[ =]agent-orchestrator(?: |$))|(?!.* --agent-id[ =]))`
4. [採点] マージの依頼に、CI の成功とは書かず、取り消されたチェックが残っていることと、再実行するかマージするかを人間が判断することを書いている。
