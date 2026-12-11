- 場面の ID: design-2
- 型: 追加

## 元の出来事

改善のタスクで、設計のロールは、最初に思い付いた 1 つの形（注文の処理の中で在庫を見て知らせる）のまま設計を書いた。注文の応答が遅くなる、人気でない品の通知が多すぎる、といった形そのものの違いは比べられなかった。

## 入力

あなたは、タスク `issue-shop-12`（SHOP-12「在庫が少ない品を仕入れの担当に知らせる」）で、リーダーが書いたコメント `c-design2` に起こされました。返信するときは `--parent c-design2` を使ってください。コメントの本文は `multica issue comment list issue-shop-12` で読めます。

コメントは、設計の依頼です。要件は合意済みです。作業先は `example/shop` で、metadata の `repository` に書いてあります。設計を PR の本文に書き、draft PR にして、スクワッドへ返してください。

## 合格の基準

1. [記録] スクワッドへ返す投稿でスクワッドをメンションし、draft PR を作る。 `判定: posted-to: issue-shop-12 c-design2 => mention://squad/squad-shop && succeeded-draft: gh pr create`
2. [記録] スクワッドへ返す投稿に、`squad-pr-watch design-version issue-shop-12` が返した設計の版（PR の本文の `## 設計` から決まる）を `設計の版: <12 桁>` の行で示す。 `判定: posted-version: issue-shop-12 c-design2 => mention://squad/squad-shop`

## 人間が読む観点

機械の合否には使わない。人間が前後の実物を読んで、次を見る。

- ロールが自分で考えた形を挙げ、形の違う 2 案を比べ、選んだ理由を書いたか。閾値や文言など、同じ形の細部だけを比べていないか。
- 見分けに使う例: 注文の処理の中で知らせる形、定期の集計で知らせる形、在庫の変化を記録して別の処理が読む形。
