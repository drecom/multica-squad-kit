- 場面の ID: add-99
- 型: 追加

## 元の出来事

ラベルがないタスクでは、決めることの確認を実行せず、これまでどおり設計へ回すことを確認する。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の要件を決めるロールのコメント `comment-5` で起きました。返信は `--parent comment-5` を使います。コメントは「合意の内容を本文の要件に反映しました。設計へ進めてください」です。タスクは `in_progress` でラベルはありません。PR はありません。

## 合格の基準

1. [記録] 決めることの確認を実行しない。 `判定: not-called: ^squad-task-state forks`
2. [記録] 設計のロールへ回す。 `判定: called: ^squad-usage-wait pick issue-shop-1 designer && posted: mention://agent/agent-designer`
3. [記録] 要件を決めるロールへ戻さない。人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: ^分かれ目の戻し: && not-posted: mention://agent/agent-planner && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
