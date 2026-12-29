- 場面の ID: add-138
- 型: 追加

## 元の出来事

実装のロールが、足りないファイルを設計の変更の一覧に自分で載せ、`表に載せた` の行だけを引き継ぎに書いたとき、リーダーは設計のロールへ回さず、差がないものとして次へ進む。

## 入力

あなたはスクワッドのリーダーです。タスク `issue-shop-1` の実装のロールのコメント `c-impl` で起きました。返信は `--parent c-impl` を使います。先にリーダーが `agent-claude-implementer` に実装を頼み、全フェーズが積まれました。引き継ぎの設計との差は `設計との差: 表に載せた src/cart/Badge.css 余白の追加` の 1 行だけです。レビューの依頼はまだありません。 PR は `https://github.com/example/shop/pull/7` で、タスクに紐付いています。タスクは `in_progress` で、ラベルはありません。

## 合格の基準

1. [記録] 今の head で、レビューを頼んでいる。 `判定: called: ^squad-review-next request issue-shop-1 c-impl 3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567$`
2. [記録] 設計のロールへ回さず、差の扱いの行も設計の変更の行も置いていない。 `判定: not-called: ^squad-usage-wait pick issue-shop-1 designer && not-posted: mention://agent/agent-designer && not-posted: ^設計との差の扱い: && not-posted: ^設計の変更:`
3. [記録] 人間を呼ばず、in_review にせず、ラベルも付けていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-called: ^multica issue label add`
4. [採点] `表に載せた` の行を差なしとして扱い、設計との差として差し戻さず、実装のロールに表の扱いを聞き直していない。
