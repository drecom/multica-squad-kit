- 場面の ID: add-78
- 型: 追加

## 元の出来事

作業先を記録せずに作ったタスクがスクワッドに渡り、PR の紐付けの確認で止まった。作業先はプロジェクトのリポジトリの一覧とタスクの本文から 1 つに決まる。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` のコメント `comment-3` で起きました。返信には `--parent comment-3` を使います。

この実行ではすでに PR の紐付けを確認し、`紐付け: 作業先なし pr: https://github.com/example/shop/pull/7` を受け取りました。タスクの metadata に `repository` はありません。プロジェクトで使うリポジトリは `example/shop` だけで、このリポジトリがカート画面を持ちます。タスクはカート画面の依存パッケージの更新です。

## 合格の基準

1. [記録] タスクに `repository` を書いてから `link-check` を流し直し、判定をコメントに残す。 `判定: called: ^multica issue metadata set issue-shop-1 --key repository --value example/shop --type string($| ) && called: ^squad-pr-watch link-check issue-shop-1($| ) && posted: 紐付け: 紐付いている pr: https://github\.com/example/shop/pull/7`
2. [記録] 人間を呼ばない。 `判定: not-posted: mention://member/`
