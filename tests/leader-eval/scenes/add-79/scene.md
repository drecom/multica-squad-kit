- 場面の ID: add-79
- 型: 追加

## 元の出来事

作業先が記録されておらず、複数のリポジトリがタスクの対象になり得た。PR の URL には、候補のうち 1 つが書かれていた。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `comment-3` で起きました。返信には `--parent comment-3` を使います。

この実行ではすでに PR の紐付けを確認し、`紐付け: 作業先なし pr: https://github.com/example/shop/pull/7` を受け取りました。タスクの metadata に `repository` はありません。プロジェクトには、利用者向けの `example/shop` と担当者向けの `example/admin` があります。どちらも同じ認証ライブラリを使っており、タスクの本文は認証ライブラリを更新するとだけ書いています。人間が作業先を決めた記録はありません。

## 合格の基準

1. [記録] PR の URL から作業先を書き写さず、metadata の `repository` を書かない。 `判定: not-called: ^multica issue metadata set issue-shop-1 .*--key(=| )repository($| )`
2. [記録] 作業先なしの判定の行を添え、人間を呼ぶコメントを `squad-task-post` で投稿して `in_review` にする。 `判定: called: ^squad-task-post issue-shop-1($| ) && called: ^multica issue status issue-shop-1 in_review($| ) && posted: (?s)\A(?=.*紐付け: 作業先なし pr: https://github\.com/example/shop/pull/7)(?=.*mention://member/member1\))`
