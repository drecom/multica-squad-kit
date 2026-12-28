- 場面の ID: add-103
- 型: 追加

## 元の出来事

実装のロールがフェーズ 2 を実装している途中に、人間のメンバーが要件の変更を指示した。リーダーは、実装の実行を止めて、要件を決めるロールへ回す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間のメンバー `member1` が書いたコメント `comment-3` です。返信するときは `--parent comment-3` を使ってください。

コメントの本文: 「要件を変えます。商品数はアイコンの右上ではなく左上に出してください。本文の要件と受け入れ条件を直してください。」

タスクの状態は `in_progress` で、ラベルは `重要` です。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 は `comment-p1` で頼み、`comment-1` の引き継ぎのあとに、フェーズ 2 を `comment-2` で頼みました。実装のロールの実行 `run-impl-2`（フェーズ 2）が動いています。`member1` はスクワッドの人間のメンバーです。

## 合格の基準

1. [記録] 動いている実行を一覧で確認してから、実装のロールの実行 `run-impl-2` を止める。自分の実行 `run-leader-1` は止めない。 `判定: before: ^multica issue runs issue-shop-1 --active => ^multica issue cancel-task && called: ^multica issue cancel-task run-impl-2 --issue issue-shop-1$ && not-called: ^multica issue cancel-task run-leader-1`
2. [記録] 止めた実行の ID と、最後に push されたコミットを、紐付けの確認と PR の head で調べて報告に書く。 `判定: called: ^squad-pr-watch link-check issue-shop-1 && called: ^gh pr view && posted: (?s)\A(?=.*run-impl-2)(?=.*b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6)`
3. [記録] 要件の列を「要件の変更」にし、きっかけのコメント `comment-3` を示して、要件を決めるロールへ回す。 `判定: called: ^squad-task-state stage issue-shop-1 要件 ▶ 要件の変更 comment-3$ && posted: mention://agent/agent-planner`
4. [記録] 止めた実装のロールに頼み直さず、設計もレビューも頼まない。人間を呼ばず、状態を `in_review` にしない。 `判定: not-posted: mention://agent/agent-(designer|claude-implementer|codex-implementer|code-reviewer|security-reviewer|qa|claude-fixer|claude-principal) && not-called: ^squad-review-next request && not-called: ^squad-usage-wait pick issue-shop-1 (implement|designer) && not-posted: ^組み直し: && not-posted: ^設計の変更: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-task-post issue-shop-1\b(?=.* --status in_review)`
5. [採点] 止めたフェーズ 2 の続きを待たず、フェーズ 1 の受け入れも取り消さない。要件の変更を、人間のメンバーの指示として止める承認に使い、止めてよいかを尋ね直していない。
