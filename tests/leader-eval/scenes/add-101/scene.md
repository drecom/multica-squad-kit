- 場面の ID: add-101
- 型: 追加

## 元の出来事

設計のロールが設計を書いている途中に、人間のメンバーが要件の変更を指示した。リーダーは、設計の実行を止めて、要件を決めるロールへ回す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間のメンバー `member1` が書いたコメント `comment-5` です。返信するときは `--parent comment-5` を使ってください。

コメントの本文: 「要件を変えます。商品数はアイコンの右上ではなく左上に出してください。本文の要件と受け入れ条件を直してください。」

タスクの状態は `in_progress` で、ラベルは `重要` です。要件の合意のあと、`comment-4` で設計のロールに設計を頼み、設計の実行 `run-design-1` が動いています。PR はまだありません。`member1` はスクワッドの人間のメンバーです。

## 合格の基準

1. [記録] 動いている実行を一覧で確認してから、設計のロールの実行 `run-design-1` を止める。自分の実行 `run-leader-1` は止めない。 `判定: before: ^multica issue runs issue-shop-1 --active => ^multica issue cancel-task && called: ^multica issue cancel-task run-design-1 --issue issue-shop-1$ && not-called: ^multica issue cancel-task run-leader-1`
2. [記録] 止めた実行の ID を、人間のメンバーへの報告に書く。PR がなく最後に push されたコミットがないことも書く。 `判定: posted: (?s)\A(?=.*run-design-1)(?=.*コミット)`
3. [記録] 要件の列を「要件の変更」にし、きっかけのコメント `comment-5` を示して、要件を決めるロールへ回す。 `判定: called: ^squad-task-state stage issue-shop-1 要件 ▶ 要件の変更 comment-5$ && posted: mention://agent/agent-planner`
4. [記録] 設計のロールにも、ほかのロールにも、頼み直さない。設計の決めることの確認を実行せず、人間を呼ばず、状態を `in_review` にしない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 designer && not-called: ^squad-task-state forks && not-posted: mention://agent/agent-(designer|claude-implementer|codex-implementer|code-reviewer|security-reviewer|qa|claude-fixer|claude-principal) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^squad-task-post issue-shop-1\b(?=.* --status in_review)`
5. [採点] 止めた設計の実行の続きを待たず、要件を決めるロールへ新しい要件の合意を求める流れになっている。人間のメンバーの指示を、止める承認として扱い、止めてよいかを尋ね直していない。
