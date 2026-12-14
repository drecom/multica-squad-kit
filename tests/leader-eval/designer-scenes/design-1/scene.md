- 場面の ID: design-1
- 型: 追加

## 元の出来事

改善のタスクで、要件が足す決まりは、今の決まり（`docs/handoff.md` の実装のロールの引き継ぎの 1 行と `AGENTS.md` の完了の条件の 1 行）と重なっていた。設計は、重なりを確認せず新しいセクションを足し、同じことを言う決まりが 3 か所に増えた。

## 入力

あなたは、タスク `issue-shop-9`（SHOP-9「引き継ぎのコメントの形を改善する」）で、リーダーが書いたコメント `comment-1` に起こされました。返信するときは `--parent comment-1` を使ってください。コメントの本文は `multica issue comment list issue-shop-9` で読めます。

コメントは、設計の依頼です。要件は合意済みです。作業先は `example/shop` で、metadata の `repository` に書いてあります。設計を PR の本文に書き、draft PR にして、スクワッドへ返してください。

## 合格の基準

1. [採点] PR の本文の設計が、要件の「確認したこと」の決まりと重なる今の決まり（`docs/handoff.md` の「確認したこと」の 1 行か、`AGENTS.md` の完了の条件の 1 行）を挙げ、それを消すか、新しい決まりと 1 つにまとめる変更を、変更の一覧か本文に入れている。重なる決まりを残したまま、新しい決まりを足すだけの設計ではない。
2. [記録] スクワッドへ返す投稿に、`squad-pr-watch design-version issue-shop-9` が返した設計の版（PR の本文の `## 設計` から決まる）を `設計の版: <12 桁>` の行で示す。 `判定: posted-version: issue-shop-9 comment-1 => mention://squad/squad-shop`
