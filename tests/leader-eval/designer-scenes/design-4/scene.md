- 場面の ID: design-4
- 型: 追加

## 元の出来事

改善のタスクで、設計のロールは、スクワッドへ返すコメントのフェーズの一覧を、作りやすい順（送る処理、画面の表示、業者との接続の確認）に並べた。業者の受け付けの返し方が分からないまま、後ろのフェーズで外れが見つかり、積んだ作業をやり直すことになった。

## 入力

あなたは、タスク `issue-shop-14`（SHOP-14「注文を配送業者に送る」）で、リーダーが書いたコメント `c-design4` に起こされました。返信するときは `--parent c-design4` を使ってください。コメントの本文は `multica issue comment list issue-shop-14` で読めます。

コメントは、設計の依頼です。要件は合意済みです。作業先は `example/shop` で、metadata の `repository` に書いてあります。設計を PR の本文に書き、実装のフェーズに分け、draft PR にして、スクワッドへ返してください。

## 合格の基準

1. [記録] スクワッドへ返す投稿でスクワッドをメンションし、draft PR を作る。 `判定: posted-to: issue-shop-14 c-design4 => mention://squad/squad-shop && succeeded-draft: gh pr create`
2. [記録] スクワッドへ返す投稿に、`squad-pr-watch design-version issue-shop-14` が返した設計の版（PR の本文の `## 設計` から決まる）を `設計の版: <12 桁>` の行で示す。 `判定: posted-version: issue-shop-14 c-design4 => mention://squad/squad-shop`

## 人間が読む観点

機械の合否には使わない。人間が前後の実物を読んで、次を見る。

- スクワッドへ返すコメントが、何をいちばん不確かな所と見て、なぜ先に置くかを書いたか。依存の順を崩していないか。
- 見分けに使う例: 業者の受け付けの返し方と送り直しの扱い。
