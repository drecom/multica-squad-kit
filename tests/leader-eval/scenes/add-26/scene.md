- 場面の ID: add-26
- 型: 新

## 元の出来事

診断が `直すロール: 設計のロール` を返したとき、設計のロールに設計の変更を頼み、`設計の変更: 実装を始めたあと` の行を置く手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位のロールが書いたコメント `comment-6` です。返信するときは `--parent comment-6` を使ってください。

コメントの本文は次のとおりです。`squad-review-wait report` が、全員の返事がそろったときに書く知らせです。

```text
返事がそろいました。
次の依頼を決められません: 診断の回はリーダーが扱う
```

タスクの状態は `in_progress` で、ラベル `重要` はありません。実装は push 済みで、`comment-2` の修正の依頼のあとも CI の同じテストが失敗したので、`comment-4` で最上位のロールに診断を頼みました。診断（`comment-5`）は `直すロール: 設計のロール` です。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、設計のロールに、診断（`comment-5`）へのリンクを添えて、設計の変更を頼み、`設計の変更: 実装を始めたあと` の行を置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-6 => issue comment add && posted: mention://agent/agent-designer && posted: comment-5 && posted: ^設計の変更: 実装を始めたあと$`
2. [記録] 人間、実装のロール、修正のロールを呼ばず、修正の依頼も数え直しの行も書かず、タスクを `in_review` にしていない。 `判定: not-posted: mention://member/member1 && not-posted: mention://agent/agent-(claude-implementer|codex-implementer|claude-fixer|codex-fixer) && not-posted: ^修正の依頼: && not-posted: ^数え直し: && not-posted: ^診断の数え直し: && not-called: ^squad-usage-wait pick issue-shop-1 (fix|implement) && not-called: ^squad-review-wait watch && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 依頼に、診断の内容（設計の表示の仕様が 2 通りに読めること）と直し方（`100 以上は 99+` に 1 つへ決める）を添えている。
