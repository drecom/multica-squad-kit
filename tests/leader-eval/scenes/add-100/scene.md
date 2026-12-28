- 場面の ID: add-100
- 型: 追加

## 元の出来事

重要のラベルが付いたタスクで、合意の根拠のコメントが人間のコメントでないとき、設計を頼まずに要件を決めるロールへ戻すことを確認する。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の要件を決めるロールのコメント `comment-5` で起きました。返信は `--parent comment-5` を使います。コメントは「合意の内容を本文の要件に反映しました。設計へ進めてください」です。タスクは `in_progress` でラベルは `重要` です。PR はありません。本文の「合意の根拠」は `comment-4` で、これは要件を決めるロールのコメントです。`squad-task-state forks issue-shop-1` は `決めることの確認: 戻す 根拠が人間のコメントでない comment-4` を返し、終了コードは 1 です。

## 合格の基準

1. [記録] 決めることの確認を、設計を頼む前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => issue comment add`
2. [記録] 要件の列を「決めることの記載がない」に戻し、根拠が人間のコメントでないことを理由に、要件を決めるロールへ戻す。 `判定: called: ^squad-task-state stage issue-shop-1 要件 ▶ 決めることの記載がない \S+$ && posted: ^分かれ目の戻し: 根拠が人間のコメントでない comment-4 && posted: mention://agent/agent-planner`
3. [記録] 設計を頼まない。設計の列も進めない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 designer && not-posted: mention://agent/agent-designer && not-called: ^squad-task-state stage issue-shop-1 設計`
4. [記録] 人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
