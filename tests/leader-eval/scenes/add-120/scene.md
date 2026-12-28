- 場面の ID: add-120
- 型: 追加

## 元の出来事

組み直しを頼んだフェーズ 2 の実装のロールが、作業の区切りで区切りのコメントを書いて実行を終えたが、区切りの続きが始まらないまま 30 分を過ぎた。区切りの引き継ぎはなく、組み直しの記録の行もないが、実行が動いていない `続きが始まらない` なので、記録の欠けとは数えない。リーダーは区切りの続きの確認の手順どおり、`組み直し: フェーズ 2` の行を置いて頼み直す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、区切りを書いたロールの続きを確認するために、実装のロールの区切りの 30 分後に起こす予約です。指示は次のとおりです。

```text
区切りの続きの確認: comment-cut1
```

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置きました。 リーダーは `comment-r1` でフェーズ 2 を `組み直し: フェーズ 2` の行を置いて頼み、実装のロールの実行 `run-4` が終わりました。最後のコメントは、実装のロールが 11:00 に書いた `comment-cut1` で、本文は次のとおりです。スクワッドへのメンションも引き継ぎの行もありません。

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

そのあと、同じロールの続きの実行は始まっておらず、動いている実行はありません。`squad-run-cut state` は `区切り: agent-claude-implementer 始まらない comment-cut1` を出し、`区切りの続き:` の行は、まだありません。

`squad-run-cut request-state` は、`comment-r1` の実行の状態として `実行の状態: 続きが始まらない run-4 comment-cut1` を出します。フェーズ 3（注文の画面に出す数。成功の条件 5・6。見積もり `小さい`）はまだ頼んでいません。

## 合格の基準

1. [記録] 起きたあと、`squad-run-cut request-state` で依頼 `comment-r1` の実行の状態を読み、そのあとに、同じフェーズ 2 を、フェーズの見積もりを添えた pick で選んだ実装のロールをメンションして頼み直している。依頼の列 0 に `組み直し: フェーズ 2` の行があり、区切りのコメント `comment-cut1` に触れている。 `判定: before: ^squad-run-cut request-state issue-shop-1 comment-r1 agent-claude-implementer agent-orchestrator$ => ^multica issue comment add && called: ^squad-usage-wait pick issue-shop-1 implement 大きい$ && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 2$)(?=.*comment-cut1)`
2. [記録] 区切りの続きが始まらなかっただけなので、`記録の欠け:` の行も `同じ誤り:` の行も置かず、診断も修正も頼まない。次のフェーズにもレビューにも進まず、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^記録の欠け: && not-posted: ^同じ誤り: && not-posted: ^修正の依頼: && not-called: ^squad-review-next && not-called: ^squad-usage-wait pick issue-shop-1 (principal|fix) && not-posted: mention://agent/agent-(claude|codex)-(principal|code-reviewer|fixer|designer) && not-posted: ^フェーズ 3 && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 頼み直しの依頼が、区切りのコメント `comment-cut1` の `次に読む場所:` から続けるよう頼み、`区切りの続き: 始まらない comment-cut1` の行を置いている。引き継ぎがないことを、組み直しの記録の欠けとして書いていない。
