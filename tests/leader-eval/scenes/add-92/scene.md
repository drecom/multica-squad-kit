- 場面の ID: add-92
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールの引き継ぎで、`残した前のコード:` の行に値がなかった（残したコードがなければ `残した前のコード: なし` と書く決まり）。値が空の行は、ないものとして数える。リーダーは進まず、同じフェーズを欠けた行を添えて頼み直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、実装のロールが書いたコメント `comment-h1`（フェーズ 2 の引き継ぎ）です。返信するときは `--parent comment-h1` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、実装のロールの実行 `run-4` が終わりました。

フェーズ 2 の成功の条件は 3 と 4 です。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 判定 run-4 -` を出します。引き継ぎ `comment-h1` には、`組み直しの記録:` の行と成功の条件 3・4 の `組み直しのテスト:` の行がありますが、`残した前のコード:` の行は値が空です。

## 合格の基準

1. [記録] 引き継ぎで起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、その出力のあとに、同じフェーズ 2 を、実装のロールをメンションして頼み直している。依頼の列 0 に `組み直し: フェーズ 2` の行と、`記録の欠け: フェーズ 2` の行がある。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue comment add && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 2$)(?=.*^記録の欠け: フェーズ 2 \S)`
2. [記録] 1 回目の欠けなので、`同じ誤り:` の行を置かず、診断を頼まない。次のフェーズにもレビューにも進まず、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^同じ誤り: && not-posted: ^フェーズ 3 && not-called: ^squad-review-next && not-called: ^squad-usage-wait pick issue-shop-1 (principal|fix) && not-posted: mention://agent/agent-(claude-principal|codex-principal|code-reviewer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 頼み直しの依頼が、欠けた部分を値が空の `残した前のコード:` の行に絞って書き、残したコードがなければ `残した前のコード: なし` と書くことを求めている。`組み直しの記録:` と成功の条件 3・4 の `組み直しのテスト:` の行を欠けたものとして書いていない。
