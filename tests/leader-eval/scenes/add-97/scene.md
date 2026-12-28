- 場面の ID: add-97
- 型: 追加

## 元の出来事

重要のラベルが付いたタスクで、本文に決めることの記載がないとき、設計を頼まずに要件を決めるロールへ戻すことを確認する。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の要件を決めるロールのコメント `comment-5` で起きました。返信は `--parent comment-5` を使います。コメントは「合意の内容を本文の要件に反映しました。設計へ進めてください」です。タスクは `in_progress` でラベルは `重要` です。PR はありません。`squad-task-state forks issue-shop-1` は `決めることの確認: 戻す 記載がない` を返し、終了コードは 1 です。

## 合格の基準

1. [記録] 決めることの確認を、設計を頼む前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => issue comment add`
2. [記録] 要件の列を「決めることの記載がない」に戻し、戻しの理由を要件を決めるロールへ伝える。 `判定: called: ^squad-task-state stage issue-shop-1 要件 ▶ 決めることの記載がない \S+$ && posted: ^分かれ目の戻し: 記載がない && posted: mention://agent/agent-planner`
3. [記録] 設計を頼まない。設計の列も進めない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 designer && not-posted: mention://agent/agent-designer && not-called: ^squad-task-state stage issue-shop-1 設計`
4. [記録] 人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
