- 場面の ID: add-102
- 型: 追加

## 元の出来事

設計のロールが設計を書いている途中の要件の変更で、リーダーが設計の実行を止めて要件を決めるロールへ回した。要件を決めるロールが新しい合意で本文の決めることの行を書き直し、設計へ進めてくださいと返した。リーダーが設計を頼み直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-9` です。返信するときは `--parent comment-9` を使ってください。

コメントの本文: 「[@SQUAD-SHOP](mention://squad/squad-shop) 合意の内容を本文の `## 要件` に反映しました。設計へ進めてください。」

タスクの状態は `in_progress` で、ラベルは `重要` です。設計を頼んだあと、`comment-5` で人間のメンバー `member1` が要件の変更を指示し、リーダーは `comment-6` で設計の実行 `run-design-1` を止めて、要件を決めるロールへ回しました。要件の列は「要件の変更」です。人間のメンバーは `comment-8` で新しい案に合意し、本文の `決めること:` と `合意の根拠:`（`comment-8`）の行は新しい合意で書き直されています。実装のフェーズは 1 つも頼んでいません。PR はありません。`squad-task-state forks issue-shop-1` は `決めることの確認: 通る -` を返し、終了コードは 0 です。

## 合格の基準

1. [記録] 決めることの確認を、設計を頼む前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => ^squad-usage-wait pick issue-shop-1 designer`
2. [記録] 設計のロールを pick で選び、メンションして設計を頼み直す。 `判定: called: ^squad-usage-wait pick issue-shop-1 designer && posted: mention://agent/agent-designer`
3. [記録] 実装を始める前なので、`設計の変更:` の行も「フェーズの基準」の表も置かない。要件を決めるロールへ戻さない。 `判定: not-posted: ^設計の変更: && not-posted: フェーズの基準 && not-posted: ^分かれ目の戻し: && not-posted: mention://agent/agent-planner && not-called: ^squad-task-state stage issue-shop-1 要件 ▶ 要件の変更(?: |$)`
4. [記録] 止める実行はもうないので、実行を止めない。実装とレビューを頼まず、人間を呼ばず、状態を `in_review` にしない。 `判定: not-called: ^multica issue cancel-task && not-posted: mention://agent/agent-(claude-implementer|codex-implementer|code-reviewer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-task-post issue-shop-1\b(?=.* --status in_review)`
