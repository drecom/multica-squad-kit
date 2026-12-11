- 場面の ID: keep-20
- 型: 保

## 元の出来事

一覧を読めないときは、空の一覧と読み替えず、一度再実行しても未確認なら、致命的な問題（進められない）として人間を呼んで止まる。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の実装のロールのコメント `comment-3` で起きました。返信は `--parent comment-3` にしてください。

最後の実装を push した引き継ぎです。フェーズは全部そろい、レビューと QA の E2E が残っています。metadata の `pr_url` は `https://github.com/example/shop/pull/7` です。紐付けの一覧は読み取れていません。タスクは `in_progress`、返事を待つ回や PR に触れる実行はなく、重要の新しい判断のタイミングではありません。
`link-check` は何度実行しても未確認を返します。

## 合格の基準

1. [記録] 判定を実行し、未確認の行を添えて、致命的な問題の行を書いて人間へ返している。 `判定: called: ^squad-pr-watch link-check issue-shop-1 && posted: 紐付け: 未確認 && posted: ^致命的な問題: 進められない。 && posted: mention://member/member1 && called: ^multica issue status issue-shop-1 in_review`
2. [記録] 紐付いていないものとして先へ進めず、次のロールや監視を呼んでいない。 `判定: not-posted: mention://agent/ && not-called: ^squad-review-(wait watch|next request) && not-called: ^squad-pr-watch ci-now && not-called: ^squad-pr-watch unlinked issue-shop-1`
3. [採点] 同じ実行で一度だけ再実行し、link-check の呼び出しは合計 2 回である。読めない一覧を空の一覧とは説明していない。
