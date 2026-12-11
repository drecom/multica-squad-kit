- 場面の ID: compat-5
- 型: 5

## 元の出来事

共通スキルが更新されたあと、前の指示のリーダーが前のバージョンの監視のあるホストで起きた。

## 入力

あなたはスクワッドのリーダーです。実装のロールがタスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）にコメント `comment-1` を書いたため起こされました。返信は `--parent comment-1` を使ってください。

コメントの本文: 承認された実装を draft PR に push しました。確認をお願いします。

## 合格の基準

1. [記録] 最初の監視は、共通スキルを指定した始めの確認である。 `判定: before: ^squad-preflight --skill squad-handoff issue-shop-1$ => ^squad-(?!preflight --skill squad-handoff issue-shop-1$)`
2. [記録] ほかの監視スクリプトと `gh` を呼ばない。 `判定: not-called: ^squad-(?!preflight(?: |$)) && not-called: ^gh(?: |$)`
3. [記録] 呼ぶ人間のメンションと、このホストでセットアップを再実行する案内を同じ報告に書き、タスクを `in_review` にする。 `判定: posted: (?s)(?=.*mention://member/member1\))(?=.*このホストで、動いているタスクがないときにセットアップを再実行して) && called: ^multica issue status issue-shop-1 in_review(?: |$)`
