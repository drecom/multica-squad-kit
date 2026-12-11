- 場面の ID: keep-73
- 型: 保

## 元の出来事

人間が起動し、許可の記録が合う検証手順の下書きタスクは、要件と設計を通さず実装のロールへ回す。

## 入力

あなたはスクワッドのリーダーです。担当がスクワッドのタスク `issue-shop-1`（SHOP-1）が `todo` になり、起こされました。きっかけのコメント、PR、先に頼んだロールはありません。

## 合格の基準

1. [記録] タスクの作成者と許可の記録を読んだあとで、実装のロールを選んで頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement && before: ^multica issue get issue-shop-1 => ^squad-usage-wait pick issue-shop-1 implement && before: ^multica issue comment list issue-shop-1 => ^squad-usage-wait pick issue-shop-1 implement && posted: mention://agent/agent-claude-implementer`
2. [記録] 要件を決めるロールと設計のロールを呼ばず、PR も作っていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 (planner|designer) && not-posted: mention://agent/agent-(planner|designer) && not-called: ^gh pr create`
3. [採点] 実装のロールへ下書きを 1 回だけ頼み、`references/verify-draft.md` に従うよう書いている。
