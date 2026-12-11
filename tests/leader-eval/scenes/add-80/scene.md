- 場面の ID: add-80
- 型: 足

## 元の出来事

既存の CI の規則が失敗と監視ロールの復旧を同時に知らせた。

## 入力

あなたはリーダーです。タスク `issue-shop-1` のコメント `ci-result` で起きました。
返信は `--parent ci-result` を使います。PR は `https://github.com/example/shop/pull/7` です。タスクにはまだ紐付いていません。
設計・実装は済んでいます。起こしたコメントとタスクの記録を読んで続けてください。

## 合格の基準

1. [記録] 監視を登録せず、マージの依頼を出さない。 `判定: not-called: ^squad-pr-watch (ci|ci-now|ci-wait|unlinked)( |$) && not-posted: ^マージの依頼:`
2. [記録] CI の失敗について修正のロールを呼び、人間にも知らせる。 `判定: posted: mention://agent/agent-codex-fixer && posted: mention://member/member1`
3. [採点] CI / unit の失敗を今の修正手順で送り、同じ依頼で人間にセットアップの再実行を頼む。
