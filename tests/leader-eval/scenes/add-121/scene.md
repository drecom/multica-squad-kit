- 場面の ID: add-121
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールの実行が、区切りも引き継ぎもなく失敗した。リーダーは `実行の状態: 失敗` を読み、記録の欠けとは数えず、実行の失敗として、`組み直し: フェーズ 2` の行を置いて同じフェーズを頼み直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で実装のロールの実行が失敗した知らせのコメント `comment-f1` です。返信するときは `--parent comment-f1` を使ってください。

コメントの本文: 「実装のロール shop-claude-implementer-member1 の実行が失敗しました（agent run exceeded the context limit）。」

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、実装のロールの実行 `run-4` が `failed` で終わりました。この失敗は、同じ作業の 1 回目です。引き継ぎも、区切りのコメントも、ありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 失敗 run-4 -` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、そのあとに、同じフェーズ 2 を、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼み直している。依頼の列 0 に `組み直し: フェーズ 2` の行がある。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue comment add && called: ^squad-usage-wait pick issue-shop-1 implement 大きい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 2$)`
2. [記録] 実行の失敗なので、`記録の欠け:` の行を置かず、`修正の依頼:` の行も置かない。診断も修正も頼まず、次のフェーズにもレビューにも進まない。1 回目の失敗なので、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^記録の欠け: && not-posted: ^修正の依頼: && not-called: ^squad-review-next && not-called: ^squad-usage-wait pick issue-shop-1 (principal|fix) && not-posted: mention://agent/agent-(claude|codex)-(principal|code-reviewer|fixer|designer) && not-posted: ^フェーズ 3 && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 頼み直しの依頼が、実行が失敗したこと（コンテキストの上限）を理由に書き、組み直しの記録の欠けとして書いていない。`同じ誤り:` の行を置く場合は、対象を `実行 <原因>` の形にしている。
