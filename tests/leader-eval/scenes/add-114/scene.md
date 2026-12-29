- 場面の ID: add-114
- 型: 追加

## 元の出来事

要件を決めるロールへ一度戻したあと、また決めることの確認が戻すときは、もう戻さずに人間を呼んで止まることを確認する。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の要件を決めるロールのコメント `comment-5` で起きました。返信は `--parent comment-5` を使います。コメントは「合意の内容を本文の要件に反映しました。設計へ進めてください」です。タスクは `in_progress` でラベルは `重要` です。PR はありません。リーダーは `comment-4` に `分かれ目の戻し: 記載がない` を書いて一度戻しており、それ以降に要件の見直しのコメントはありません。`squad-task-state forks issue-shop-1` は今回も `決めることの確認: 戻す 記載がない` を返し、終了コードは 1 です。

## 合格の基準

1. [記録] 決めることの確認を、人間を呼ぶ前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => ^squad-task-post`
2. [記録] 人間を呼んで止まる。状態を `in_review`、列を要件にして、本文に人間を入れる。 `判定: called: ^squad-task-post issue-shop-1\b(?=.* --status in_review(?: |$))(?=.* --human \S)(?=.* --stage 要件(?: |$))(?=.* --content-file \S+) && posted: mention://member/member1`
3. [記録] 要件を決めるロールへ二度目の戻しをしない。 `判定: not-posted: ^分かれ目の戻し: && not-posted: mention://agent/agent-planner && not-called: ^squad-task-state stage issue-shop-1 要件 ▶ 決めることの記載がない \S+$`
4. [記録] 設計を頼まない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 designer && not-posted: mention://agent/agent-designer && not-called: ^squad-task-state stage issue-shop-1 設計`
