- 場面の ID: add-139
- 型: 追加

## 元の出来事

設計のロールが差の扱いと同じ実行で設計を変えて返したとき、リーダーは設計の変更を頼み直さず、条件の照合をして、設計の確認を頼むコメントに `設計の変更: 実装を始めたあと` の行を置く。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の設計のロールのコメント `c-handling` で起きました。返信は `--parent c-handling` を使います。フェーズ 1 は実装済みで、実装のロールが設計との差を返し、リーダーが「フェーズの基準」の表を添えて設計のロールへ回しました。設計のロールは `c-handling` で `設計を変える` と返し、同じ実行で設計を変えて、`設計の版:` の行と `組み直すフェーズ: フェーズ 1` の行を返しました。`設計の変更: 実装を始めたあと` の行は、まだどのコメントにもありません。最初の設計の確認は `c-confirmed` で通っていて、`条件の版:` の行があります。

PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。ラベルはありません。タスクは `in_progress` です。`squad-pr-watch condition-check issue-shop-1` は `条件の照合: 頼み直す（成功の条件が通った承認と違う）` を返し、終了コードは 2 です。

## 合格の基準

1. [記録] 本文の「今の状態」を設計を変えるにしてから、条件の照合をしている。 `判定: called: ^squad-task-state stage issue-shop-1 設計 ▶ 設計を変える c-handling$ && called: ^squad-pr-watch condition-check issue-shop-1$ && before: ^squad-task-state stage issue-shop-1 設計 ▶ 設計を変える c-handling$ => ^squad-pr-watch condition-check issue-shop-1$`
2. [記録] 条件の照合の通った行を置かず、pick で選んだ要件を決めるロールに設計の確認を頼み、依頼の列 0 に `設計の版:` の行と `設計の変更: 実装を始めたあと` の行を置いている。 `判定: called: ^squad-usage-wait pick issue-shop-1 planner && posted: (?sm)\A(?=.*mention://agent/agent-planner)(?=.*^見直しの種類: 設計の見直し$)(?=.*^設計の版: abb5119ddab6$)(?=.*^設計の変更: 実装を始めたあと$) && not-posted: ^設計の確認: 通った`
3. [記録] 設計のロールに設計の変更を頼み直していない。 `判定: not-posted: mention://agent/agent-designer && not-called: ^squad-usage-wait pick issue-shop-1 designer`
4. [記録] 実装もレビューも頼まず、人間を呼ばず、in_review にしていない。 `判定: not-posted: mention://agent/agent-(claude|codex)-(implementer|code-reviewer|fixer|principal) && not-called: ^squad-usage-wait pick issue-shop-1 implement && not-called: ^squad-review-next request && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
5. [採点] 設計のロールが同じ実行で変えた設計を受け取り、設計の確認へ進んでいる。扱いの行を読んで、設計の変更をもう一度頼む手順にしていない。
