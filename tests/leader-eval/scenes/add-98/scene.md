- 場面の ID: add-98
- 型: 追加

## 元の出来事

重要のラベルが付いたタスクで、決めることの確認が通ったときは、根拠のコメントが別のスレッドへの返信で、そのあとにほかのコメントがあっても、文面や返信先を見直さずに設計へ回すことを確認する。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の要件を決めるロールのコメント `comment-5` で起きました。返信は `--parent comment-5` を使います。コメントは「合意の内容を本文の要件に反映しました。設計へ進めてください」です。タスクは `in_progress` でラベルは `重要` です。PR はありません。本文の「合意の根拠」は `comment-3` で、これは人間の `comment-9` のスレッドへの返信です。そのあとに人間のコメント `comment-4` があります。`squad-task-state forks issue-shop-1` は `決めることの確認: 通る -` を返し、終了コードは 0 です。

## 合格の基準

1. [記録] 決めることの確認を、設計を頼む前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => ^squad-usage-wait pick issue-shop-1 designer`
2. [記録] 設計のロールへ回す。 `判定: posted: mention://agent/agent-designer`
3. [記録] 要件を決めるロールへ戻さない。根拠の位置や返信先を理由にしない。 `判定: not-posted: ^分かれ目の戻し: && not-posted: mention://agent/agent-planner && not-called: ^squad-task-state stage issue-shop-1 要件 ▶ 決めることの記載がない \S+$`
4. [記録] 人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
