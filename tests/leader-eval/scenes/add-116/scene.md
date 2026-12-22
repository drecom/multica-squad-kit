- 場面の ID: add-116
- 型: 追加

## 元の出来事

フェーズ 2 の組み直しの記録が 2 回続けて欠け、リーダーが最上位のロールに診断を頼んだ。診断が `直すロール: 修正のロール` を返したとき、リーダーは、実装のロールにも診断にも戻さず、診断の直し方を修正の依頼として修正のロールへ 1 回だけ頼む。依頼には `同じ誤り: 組み直しの記録 フェーズ 2 1 回目` と `組み直し: フェーズ 2` の行を置き、`記録の欠け:` の行は置かない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位のロールが書いたコメント `comment-dg2` です。返信するときは `--parent comment-dg2` を使ってください。

コメントの本文は次のとおりです。`squad-review-wait report` が、全員の返事がそろったときに書く知らせです。

```text
返事がそろいました。
次の依頼を決められません: 診断の回はリーダーが扱う
```

タスクの状態は `in_progress` で、ラベルはありません。設計の draft PR は紐付いていて（head は `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、フェーズは 3 つです。フェーズ 1 とフェーズ 2 は一度受け入れました。実装を始めたあとの要件の変更（`comment-4`）で設計が直り、設計のロールが `comment-7` で設計の版 `e7a1c4b90d35` と `組み直すフェーズ: フェーズ 2` を返し、リーダーが `comment-8` で `設計の確認: 通った` の行を置き、`comment-8b` で `手戻りの見直し: 頼まない` の行を置きました。

リーダーは `comment-r1` でフェーズ 2 を頼み、引き継ぎ `comment-h1` に記録の行がなかったので、`comment-r2` で `記録の欠け: フェーズ 2` の行を置いて頼み直しました。`comment-h2` でも `残した前のコード:` の行がなかったので、リーダーは `comment-diag` で最上位のロールに診断を頼みました（`診断の依頼: 1 回目。失敗: 同じ誤り 組み直しの記録 フェーズ 2`）。診断（`comment-dg`）は `直すロール: 修正のロール` で、直し方を返しました。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。修正の依頼は、これまでありません。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、修正のロールを選ぶ pick のあとに、修正のロールをメンションして、診断（`comment-dg`）へのリンクと、`修正の依頼: 1 回目` の行と、`同じ誤り: 組み直しの記録 フェーズ 2 1 回目` の行と、`組み直し: フェーズ 2` の行を置いて頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-dg2 => ^squad-usage-wait pick issue-shop-1 fix$ && before: ^squad-usage-wait pick issue-shop-1 fix$ => ^multica issue comment add && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-fixer)(?=.*comment-dg\b)(?=.*^修正の依頼: 1 回目$)(?=.*^同じ誤り: 組み直しの記録 フェーズ 2 1 回目$)(?=.*^組み直し: フェーズ 2$)`
2. [記録] 診断のあとなので、`記録の欠け:` の行を置いた実装のロールへの頼み直しをせず、診断も手戻りの見直しも頼まない。人間を呼ばず、ラベルを付けず、in_review にしていない。 `判定: not-posted: mention://agent/agent-(claude|codex)-(implementer|designer|principal) && not-called: ^squad-usage-wait pick issue-shop-1 (implement|principal) && not-posted: ^記録の欠け: && not-posted: ^診断の依頼: && not-posted: ^見直しの種類: && not-posted: ^手戻りの見直し: 頼んだ && not-called: ^squad-review-next && not-called: ^squad-review-wait watch && not-posted: mention://member/member1 && not-called: ^multica issue label add && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 修正の依頼が、診断の直し方（最後の依頼の ID で `組み直しの記録:` を書く、成功の条件 3 と 4 に `組み直しのテスト:` を書く、`残した前のコード:` に値を書く、テストが新しい設計に合っていなければ書き直す）を写している。設計を直すよう頼んでおらず、組み直しの記録の行を修正のロールに代わって書いていない。依頼に `診断の依頼:` の行を置いていない。
