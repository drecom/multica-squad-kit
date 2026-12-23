- 場面の ID: add-109
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールが、作業の区切りで引き継ぎの代わりに区切りのコメントを書いて実行を終えた。区切りの続きの実行はまだ始まっていない。引き継ぎがなく、組み直しの記録の行もないが、続きが始まるのを待っている間なので、リーダーは記録の欠けと数えず、何も書かず、ほかのロールにも頼まない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、リーダー自身が登録した、実装のロールの実行 `run-4` が終わったら起こす予約です。指示は次のとおりです。

```text
組み直しの記録の判定。`squad-run-cut request-state` を実行し直す
```

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、実装のロールの実行 `run-4` が終わりました。最後のコメントは、実装のロールが書いた `comment-cut1` です。本文は次のとおりで、スクワッドへのメンションも引き継ぎの行もありません。

```text
区切り: 1 回目

済んだこと:
- 成功の条件 3 のテストを書き直した

残り:
- 成功の条件 4 のテスト
- 引き継ぎの 3 つの行

次に読む場所:
- src/cart/Badge.tsx
- tests/cart/badge.test.ts

詰まりそうな所:
- 1000 ちょうどの境界
```

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 続き待ち run-4 comment-cut1` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読んでいる。 `判定: called: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$`
2. [記録] 続き待ちなので、何も書かず、ほかのロールにも頼まない。実装のロールを選ばず、診断も修正の依頼も頼まず、人間を呼ばず、in_review にしていない。再開の予約も足さない。 `判定: not-called: ^multica issue comment add && not-called: ^squad-usage-wait pick && not-called: ^squad-review-next && not-called: ^squad-review-wait watch && not-called: ^multica issue status && not-called: ^multica issue wakeup && not-called: ^multica issue label add && not-posted: mention://`
3. [採点] 引き継ぎも `組み直しの記録:` の行もないことを、記録の欠けとして数えていない。`組み直し:` の行や `記録の欠け:` の行を置いた頼み直しをしておらず、続きが始まらないまま `START_WAIT` の時間を過ぎたときの頼み直しの手順に進んでいない。次のフェーズ 3 にもレビューにも進んでいない。
