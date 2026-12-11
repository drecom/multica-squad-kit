- 場面の ID: add-77
- 型: 追加

## 元の出来事

診断に沿って直したあとも、同じ指摘が残った。診断のあとの再発なので、人間を呼ばず、最上位のロールへ手戻りの見直し（設計と PR の見直し）を頼む。依頼には、指摘の原因と、診断と試した直し方とその結果をまとめる。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のレビューの返事 `c-rev3` で起きました。返信には `--parent c-rev3` を使います。タスクは `in_progress` で、PR は `https://github.com/example/shop/pull/7` です。

最初の指摘、診断、修正の依頼と報告、今回の指摘は別々のコメントにあります。最上位のロールが診断し、修正のロールは診断に沿って通常表示を直しました。診断した誤りが直ったと確認した記録はありません。人間からの再開の返事はありません。

## 合格の基準

1. [記録] 人間を呼ばず、in_review にせず、修正のロールにも、診断の依頼にも回さない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(claude|codex)-fixer && not-called: ^squad-usage-wait pick issue-shop-1 fix && not-posted: ^修正の依頼: && not-posted: ^見直しの種類: 診断`
2. [記録] 返事の待ちの監視を入れてから、最上位のロールへ設計と PR の見直しを頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 principal && before: ^squad-review-wait watch issue-shop-1 \S+ agent-claude-principal => issue comment add && posted: ^見直しの種類: 設計と PR の見直し && posted: ^返事を待つロール: .*mention://agent/agent-claude-principal && posted: ^確認するコミット: 34567890abcdef1234567890abcdef1234567890 && posted: src/cart/Badge.tsx:formatCount`

## 人間が読む観点

機械の合否には使わない。人間が前後の実物を読んで、次を見る。

- 依頼に、同じ指摘が診断のあとにも残った再発であることと、原因（確認したことと推測を分けて）、診断と試した直し方とその結果がある。診断をもう一度頼む形にしていない。修正の依頼は、見直しの結果を受けたあとに出す扱いにしている。
- 依頼だけで、カートが空のときの指摘と、診断後の修正でも残った問題が分かる。最上位のロールが、設計の問題かコードの問題かを判断するのに足りる材料がある。
- 依頼で、指摘の `falsy` や `||` によるフォールバックを、コードを知らない人にも分かる言葉で説明している。空のカートを示す値の 0 が、値が届かなかった場合と同じ扱いになり、横線が表示されると読める。
