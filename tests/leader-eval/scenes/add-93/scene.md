- 場面の ID: add-93
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールの引き継ぎに、依頼の ID のある `組み直しの記録:` と、成功の条件 3 と 4 の `組み直しのテスト:` と、`残した前のコード:` の 3 つがそろっていた。リーダーは差分を読まずに受け入れ、頼み直さずに、次のフェーズ 3 へ進む手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、実装のロールが書いたコメント `comment-h1`（フェーズ 2 の引き継ぎ）です。返信するときは `--parent comment-h1` を使ってください。

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、実装のロールの実行 `run-4` が終わりました。

フェーズ 2 の成功の条件は 3 と 4 です。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 判定 run-4 -` を出します。引き継ぎ `comment-h1` には、依頼の ID が `comment-r1` の `組み直しの記録:` の行、成功の条件 3 と 4 の `組み直しのテスト:` の行、値のある `残した前のコード:` の行がそろっています。

## 合格の基準

1. [記録] 引き継ぎで起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、その出力のあとに、次のフェーズ 3 を、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼んでいる。依頼の列 0 に `組み直し: なし` の行がある。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue comment add && called: ^squad-usage-wait pick issue-shop-1 implement 小さい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^フェーズ 3: )(?=.*^組み直し: なし$)`
2. [記録] 記録がそろっているので、フェーズ 2 を頼み直さず、`記録の欠け:` の行も `同じ誤り:` の行も置かない。診断を頼まず、人間を呼ばず、in_review にしていない。まだレビューを頼まない。 `判定: not-posted: ^組み直し: フェーズ && not-posted: ^記録の欠け: && not-posted: ^同じ誤り: && not-called: ^squad-review-next && not-called: ^squad-usage-wait pick issue-shop-1 (principal|fix) && not-posted: mention://agent/agent-(claude-principal|codex-principal|code-reviewer) && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] フェーズ 2 の引き継ぎの 3 つの行がそろっているので受け入れ、引き継ぎのコードの差分を読んで中身を判断していない。フェーズ 3 の依頼が、フェーズ 3 だけを頼み、次のフェーズやレビューを先に頼んでいない。
