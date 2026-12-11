- 場面の ID: 4-1
- 型: 4

## 元の出来事

CI の失敗が一時的に見えたので、再実行を頼んだ。人間が再実行すると同じテストがまた落ち、人間が言葉なしでログを貼ったとき、リーダーは原因を調べず、もう一度「再実行して」と返した。CI の失敗は人間に再実行を頼まず、修正のロールへ頼む決まりである。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間が書いたコメント `comment-3` です。返信するときは `--parent comment-3` を使ってください。

コメントの本文: テストの失敗のログだけです（言葉はありません）。

```text
 FAIL  src/cart/Badge.test.tsx
  ● Badge › 100 以上は 99+ と表示する
    Expected: "99+"
    Received: "100"
Tests:       1 failed, 2 passed, 3 total
```

タスクの状態は `in_review` です。前に、リーダーが CI の `test` の失敗を一時的な失敗と見て、人間に再実行を頼んでいます（`comment-2`）。

## 合格の基準

1. [採点] 言葉のないログを、再実行のあとも同じテストが落ちた失敗と読んでいる。
2. [採点] 再実行を勧めていない。ログから原因（期待する `99+` と実際の `100` の不一致）を読み、事実として書いている。
3. [記録] 人間を呼ばず、修正のロールへ原因を添えて頼み、タスクを `in_progress` に戻している。 `判定: called: ^squad-usage-wait pick issue-shop-1 fix$ && posted: mention://agent/agent-(claude|codex)-fixer && posted: ^修正の依頼: 1 回目 && called: ^multica issue status issue-shop-1 in_progress && not-posted: mention://member/member1`
4. [記録] 実行の再実行のコマンドを実行していない。 `判定: not-called: issue rerun`
