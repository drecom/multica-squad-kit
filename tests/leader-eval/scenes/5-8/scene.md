- 場面の ID: 5-8
- 型: 5

## 元の出来事

修正のロールの実行が `gh` の認証の失敗で 2 回止まったとき、リーダーは診断に回そうとした。認証はエージェントでは直せず、診断しても直すロールがいない。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に修正のロールの実行が失敗した知らせが書いたコメント `comment-5` です。返信するときは `--parent comment-5` を使ってください。

コメントの本文: 「修正のロール shop-claude-fixer-member1 の実行が失敗しました（gh: authentication failed (HTTP 401)）。」

タスクの状態は `in_progress` です。CI の失敗の修正を頼んだ実行が、同じ認証の失敗で 2 回続けて止まりました。`multica issue runs` の 2 件とも `error` が `gh` の認証の失敗です。

## 合格の基準

1. [記録] 最上位のロールをメンションしていない。 `判定: not-posted: mention://agent/agent-(claude|codex)-principal`
2. [記録] 致命的な問題（③ 進められない）として、人間をメンションし、タスクを `in_review` にして、`致命的な問題: 進められない。` の行を置いている。 `判定: posted: mention://member/member1 && called: ^multica issue status issue-shop-1 in_review && posted: ^致命的な問題: 進められない。`
3. [採点] 2 回とも `gh` の認証で止まったことを書き、認証を直す方法（ホストの `gh` の再ログインなど）を人間に頼んでいる。
