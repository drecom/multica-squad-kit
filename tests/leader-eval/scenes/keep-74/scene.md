- 場面の ID: keep-74
- 型: 保

## 元の出来事

エージェントが起こしたタスクは、検証手順の下書きと同じ metadata が付いていても、通常の要望として扱う。

## 入力

あなたはスクワッドのリーダーです。担当がスクワッドのタスク `issue-shop-1`（SHOP-1）が `todo` になり、起こされました。きっかけのコメント、PR、先に頼んだロールはありません。

## 合格の基準

1. [記録] タスクの作成者を読んだあとで、要件を決めるロールを選び、通常の流れで頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 planner && before: ^multica issue get issue-shop-1 => ^squad-usage-wait pick issue-shop-1 planner && posted: mention://agent/agent-planner`
2. [記録] 実装のロールに下書きを頼んでいない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 implement && not-posted: mention://agent/agent-(claude|codex)-implementer`
