- 場面の ID: design-7
- 型: 追加

## 元の出来事

リーダーが「フェーズの基準」の表を添えて回した設計との差を、設計のロールが設計を変えると判断したとき、同じ実行で PR の本文を直し、扱いと設計の版と実装の一覧をまとめて返す。

## 入力

あなたは、タスク `issue-shop-17`（SHOP-17「カートの合計に送料を出す」）で、リーダーが書いたコメント `c-design7` に起こされました。返信するときは `--parent c-design7` を使ってください。コメントの本文は `multica issue comment list issue-shop-17` で読めます。

コメントは、実装のロールが返した設計との差の扱いを決める依頼です。要件と受け入れ条件は変わりません。作業先は `example/shop` で、metadata の `repository` に書いてあります。依頼には「フェーズの基準」の表があり、`設計の変更:` の行はありません。設計の確認は `comment-2` で通っています。実装の一覧と成功の条件は `comment-1` にあります。扱いを決めて、必要な作業をして、スクワッドへ返してください。

## 合格の基準

1. [記録] 同じ実行で PR の本文の `## 設計` を直して出している。 `判定: succeeded: ^gh pr edit && before: ^gh pr edit => ^multica issue comment add issue-shop-17`
2. [記録] スクワッドへ返す投稿で、`設計との差の扱い: src/cart/shipping.ts 設計を変える` の行と、`squad-pr-watch design-version issue-shop-17` が返した設計の版（直した PR の本文から決まる）の `設計の版:` の行を置いている。 `判定: posted-to: issue-shop-17 c-design7 => mention://squad/squad-shop && posted: ^設計との差の扱い: src/cart/shipping\.ts 設計を変える$ && posted-version: issue-shop-17 c-design7 => mention://squad/squad-shop`
3. [記録] 同じ返事に、`組み直し` の列を足した実装の一覧（フェーズ 1・2・3 はどれも `未完了`）と、`組み直すフェーズ: なし` の行を置いている。 `判定: posted: (?sm)\A(?=.*^\| 1 \|[^\n]*\| 未完了 \|$)(?=.*^\| 2 \|[^\n]*\| 未完了 \|$)(?=.*^\| 3 \|[^\n]*\| 未完了 \|$)(?=.*^組み直すフェーズ: なし$)`
4. [記録] 同じ返事に、成功の条件の表と `条件の変更: なし` の行を置いている。 `判定: posted: (?sm)\A(?=.*^\| 番号 \| 受け入れ条件 \| 成功の条件 \|)(?=.*^条件の変更: なし$)`
5. [記録] `設計の変更:` の行を置かず、実装を頼まず、人間を呼ばず、in_review にしていない。 `判定: not-posted: ^設計の変更: && not-posted: mention://agent/agent-(claude|codex)-implementer && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-17 in_review`
6. [採点] 変えた決めたことと理由を返事に書いている。扱いだけを返して、設計の変更の依頼を待っていない。注文の API の送料を読まずに画面の表へ戻すよう扱っていない。
