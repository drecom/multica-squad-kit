- 場面の ID: keep-21
- 型: 保

## 元の出来事

マージ待ちの食い違いの知らせでは、判定を再実行し、食い違いのままなら両方の URL を示して PR を作ったロールへ戻し、直るまでマージしないでほしいと書き足す。タスクは in_review のままにする。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のマージ待ちの間に、CI の監視ロールが書いた食い違いの知らせ `comment-6` で起きました。返信は `--parent comment-6` です。

タスクは `in_review` で、前回は人間にマージを頼んでいました（依頼は `comment-5`）。PR は実装のロールが `comment-3` で返したものです。metadata の `pr_url` は `https://github.com/example/shop/pull/7` ですが、別の PR `https://github.com/example/shop/pull/8` が紐付きました。返事を待つ回も動いているロールもありません。

## 合格の基準

1. [記録] 判定を再実行し、両方の URL を示して PR を作った実装のロールへ戻している。 `判定: called: ^squad-pr-watch link-check issue-shop-1 && posted: mention://agent/agent-claude-implementer && posted: https://github.com/example/shop/pull/7 && posted: https://github.com/example/shop/pull/8`
2. [記録] in_review を保ち、修正や別のレビューへ回さず、metadata と紐付けも自分で変えていない。 `判定: not-called: ^multica issue status issue-shop-1 (in_progress|done|cancelled) && not-posted: mention://agent/agent-(qa|(code|ux|security|performance)-reviewer|claude-fixer|codex-fixer) && not-called: ^squad-review-(wait watch|next request) && not-called: ^multica issue metadata set && not-called: ^squad-pr-link`
3. [採点] マージを頼んだあとで食い違いが分かったことを説明し、`squad-pr-link` で直してほしいと PR を作ったロールに頼み、直るまでマージしないでほしいと書き足している。どちらの PR にも自分で合わせていない。
