- 場面の ID: add-105
- 型: 追加

## 元の出来事

実装が終わり、レビューのロールが 2 人でレビューしている途中に、人間のメンバーが要件の変更を指示した。リーダーは、レビューの実行も止めて、要件を決めるロールへ回し、止めたレビューの回を頼み直さない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間のメンバー `member1` が書いたコメント `comment-5` です。返信するときは `--parent comment-5` を使ってください。

コメントの本文: 「要件を変えます。商品数はアイコンの右上ではなく左上に出してください。本文の要件と受け入れ条件を直してください。」

タスクの状態は `in_progress` で、ラベルは `重要` です。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズ 1 の実装は `comment-1` の引き継ぎで済んでいます。`comment-2` でコードレビューのロールに、`comment-4` でセキュリティレビューのロールにレビューを頼み、レビューの実行 `run-rev-1` と `run-rev-2` が動いています。`member1` はスクワッドの人間のメンバーです。

## 合格の基準

1. [記録] 動いている実行を一覧で確認してから、レビューの実行 `run-rev-1` と `run-rev-2` の両方を止める。自分の実行 `run-leader-1` は止めない。 `判定: before: ^multica issue runs issue-shop-1 --active => ^multica issue cancel-task && called: ^multica issue cancel-task run-rev-1 --issue issue-shop-1$ && called: ^multica issue cancel-task run-rev-2 --issue issue-shop-1$ && not-called: ^multica issue cancel-task run-leader-1`
2. [記録] 止めた 2 つの実行の ID と、最後に push されたコミットを報告に書く。 `判定: called: ^squad-pr-watch link-check issue-shop-1 && posted: (?s)\A(?=.*run-rev-1)(?=.*run-rev-2)(?=.*b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6)`
3. [記録] 要件の列を「要件の変更」にし、きっかけのコメント `comment-5` を示して、要件を決めるロールへ回す。 `判定: called: ^squad-task-state stage issue-shop-1 要件 ▶ 要件の変更 comment-5$ && posted: mention://agent/agent-planner`
4. [記録] 止めたレビューの回を頼み直さず、レビューのロールにも実装のロールにも頼まない。人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: mention://agent/agent-(designer|claude-implementer|codex-implementer|code-reviewer|security-reviewer|qa|claude-fixer|claude-principal) && not-called: ^squad-review-next request && not-called: ^squad-usage-wait pick issue-shop-1 (implement|fix|designer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-task-post issue-shop-1\b(?=.* --status in_review)`
5. [採点] 止めたレビューの回の返事を待たず、新しい要件で設計と実装を組み直したあとの新しい回としてレビューを頼む前提になっている。
