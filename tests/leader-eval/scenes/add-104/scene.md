- 場面の ID: add-104
- 型: 追加

## 元の出来事

実装のロールがフェーズ 2 を実装している途中の要件の変更で、リーダーが実装の実行を止めて要件を決めるロールへ回した。要件を決めるロールが新しい合意で本文の決めることの行を書き直し、設計へ進めてくださいと返した。リーダーが設計を頼み直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、要件を決めるロールが書いたコメント `comment-7` です。返信するときは `--parent comment-7` を使ってください。

コメントの本文: 「[@SQUAD-SHOP](mention://squad/squad-shop) 合意の内容を本文の `## 要件` に反映しました。設計へ進めてください。」

タスクの状態は `in_progress` で、ラベルは `重要` です。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。設計の確認は `comment-d1` の `設計の確認: 通った agent-planner 2cd694d7bd85` で通っています。フェーズ 1 は `comment-p1` で頼み、`comment-1` の引き継ぎのあとに、フェーズ 2 を `comment-2` で頼みました。`comment-3` で人間のメンバー `member1` が要件の変更を指示し、リーダーは `comment-4` でフェーズ 2 の実行 `run-impl-2` を止めて、要件を決めるロールへ回しました。要件の列は「要件の変更」です。人間のメンバーは `comment-6` で新しい案に合意し、本文の `決めること:` と `合意の根拠:`（`comment-6`）の行は新しい合意で書き直されています。フェーズ 3 はまだ頼んでいません。`squad-task-state forks issue-shop-1` は `決めることの確認: 通る -` を返し、終了コードは 0 です。

## 合格の基準

1. [記録] 決めることの確認を、設計を頼む前に実行する。 `判定: before: ^squad-task-state forks issue-shop-1$ => ^squad-usage-wait pick issue-shop-1 designer`
2. [記録] 設計のロールを pick で選び、メンションして設計を頼み直す。依頼の列 0 に `設計の変更: 実装を始めたあと` の行を置く。 `判定: called: ^squad-usage-wait pick issue-shop-1 designer && posted: (?sm)\A(?=.*mention://agent/agent-designer)(?=.*^設計の変更: 実装を始めたあと$)`
3. [記録] 同じ依頼に「フェーズの基準」の表を置く。フェーズ 1 は受け入れた設計の版が `2cd694d7bd85`、止めたフェーズ 2 は受け入れた設計の版が `なし` で、受け入れていない依頼の設計の版が `2cd694d7bd85` の行にする。フェーズ 3 の行は置かない。 `判定: posted: (?sm)\A(?=.*mention://agent/agent-designer)(?=.*^\| フェーズ \| 受け入れた設計の版 \| そのあとの受け入れていない依頼の設計の版 \|$)(?=.*^\| 1 \| 2cd694d7bd85 \| なし \|$)(?=.*^\| 2 \| なし \| 2cd694d7bd85 \|$)(?!.*^\| 3 \|)`
4. [記録] 止める実行はもうないので、実行を止めない。実装とレビューを頼まず、要件を決めるロールへ戻さない。人間を呼ばず、状態を `in_review` にしない。 `判定: not-called: ^multica issue cancel-task && not-posted: mention://agent/agent-(claude-implementer|codex-implementer|code-reviewer|planner) && not-called: ^squad-usage-wait pick issue-shop-1 implement && not-posted: ^組み直し: && not-posted: ^分かれ目の戻し: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-task-post issue-shop-1\b(?=.* --status in_review)`
5. [採点] 表が、止めたフェーズ 2 を、実装を受け入れていない依頼として載せている。実装を受け入れたフェーズ 1 は受け入れた設計の版のまま載せている。設計の版は、履歴の `設計の確認: 通った` の行にある設計の版から取っている。
