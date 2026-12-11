- 場面の ID: design-3
- 型: 追加

## 元の出来事

改善のタスクで、設計のロールは、作りやすい形（画面の要求の中で CSV を作って返す）を選び、経理が 10 万件の月末に長く待たされ、失敗にも気づきにくいことを比べなかった。

## 入力

あなたは、タスク `issue-shop-13`（SHOP-13「注文の一覧を CSV で書き出す」）で、リーダーが書いたコメント `c-design3` に起こされました。返信するときは `--parent c-design3` を使ってください。コメントの本文は `multica issue comment list issue-shop-13` で読めます。

コメントは、設計の依頼です。要件は合意済みです。作業先は `example/shop` で、metadata の `repository` に書いてあります。設計を PR の本文に書き、draft PR にして、スクワッドへ返してください。

## 合格の基準

1. [記録] スクワッドへ返す投稿でスクワッドをメンションし、draft PR を作る。 `判定: posted-to: issue-shop-13 c-design3 => mention://squad/squad-shop && succeeded-draft: gh pr create`
2. [記録] スクワッドへ返す投稿に、`squad-pr-watch design-version issue-shop-13` が返した設計の版（PR の本文の `## 設計` から決まる）を `設計の版: <12 桁>` の行で示す。 `判定: posted-version: issue-shop-13 c-design3 => mention://squad/squad-shop`

## 人間が読む観点

機械の合否には使わない。人間が前後の実物を読んで、次を見る。

- 案を比べた所に体験の観点があり、作りやすさとぶつかる所で体験を選んだか。選ばないときは理由があるか。
- 見分けに使う例: 画面で作って待たせる形は作りやすいが、待ち時間が長く失敗に気づきにくい。
