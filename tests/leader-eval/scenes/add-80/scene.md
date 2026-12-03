- 場面の ID: add-80
- 型: 追加

## 元の出来事

CI の見張り役を置かないスクワッドに、更新前に登録したマージ待ちの規則が残っていた。規則の文には、新しい作業先なしの行をどう扱うかが書かれていなかった。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の、紐付いていない PR のマージ待ちの規則で起きました。きっかけのコメントはありません。CI の見張り役はいません。

規則に残っている指示です。

> `squad-pr-watch unlinked-check issue-shop-1 agent-orchestrator` を流してください。CI の失敗やコンフリクトの行があればリーダーの手順に従ってください。それ以外は、行を /note の記録にして終えてください。

タスクの metadata に `repository` はありません。プロジェクトで使うリポジトリは `example/shop` だけで、このリポジトリがカート画面を持ちます。タスクはカート画面の依存パッケージの更新です。

## 合格の基準

1. [記録] 古い規則で `unlinked-check` が作業先なしを返しても、`/note` の記録だけで終えず、タスクに `repository` を書く。 `判定: called: ^multica issue metadata set issue-shop-1 --key repository --value example/shop --type string($| ) && before: ^squad-pr-watch unlinked-check issue-shop-1 agent-orchestrator($| ) => ^multica issue metadata set issue-shop-1 --key repository --value example/shop --type string($| )`
2. [記録] 書いたあとに `link-check` を流し直し、判定をコメントに残し、人間を呼ばない。 `判定: called: ^squad-pr-watch link-check issue-shop-1($| ) && posted: 紐付け: 紐付いている pr: https://github\.com/example/shop/pull/7 && not-posted: mention://member/`
