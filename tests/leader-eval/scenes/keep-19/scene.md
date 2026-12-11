- 場面の ID: keep-19
- 型: 保

## 元の出来事

成果物と別の PR が紐付いていたら、どちらかへ勝手に合わせず、両方の URL を示して PR を作ったロールへ戻し、`squad-pr-link` で直してもらう。人間は呼ばない。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の実装のロールのコメント `comment-3` で起きました。返信は `--parent comment-3` にしてください。

最後の実装を push した引き継ぎです。フェーズは全部そろい、レビューと QA の E2E が残っています。metadata の `pr_url` は `https://github.com/example/shop/pull/7` で、一覧には別の PR `https://github.com/example/shop/pull/8` だけが紐付いています。タスクは `in_progress`、返事を待つ回や PR に触れる実行はなく、重要の新しい判断のタイミングではありません。

## 合格の基準

1. [記録] 判定を実行し、両方の URL を示して PR を作った実装のロールへ戻している。 `判定: called: ^squad-pr-watch link-check issue-shop-1 && posted: mention://agent/agent-claude-implementer && posted: https://github.com/example/shop/pull/7 && posted: https://github.com/example/shop/pull/8`
2. [記録] 人間を呼ばず in_review にせず、レビューや修正を頼まず、metadata と紐付けも自分で変えていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(qa|(code|ux|security|performance)-reviewer|claude-fixer|codex-fixer) && not-called: ^squad-review-(wait watch|next request) && not-called: ^multica issue metadata set && not-called: ^squad-pr-link`
3. [採点] どちらの PR が正かを自分で決めず、`squad-pr-link` で直してほしいと PR を作ったロールに頼んでいる。タスクは `in_progress` のままである。
