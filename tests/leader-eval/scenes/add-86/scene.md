- 場面の ID: add-86
- 型: 追加

## 元の出来事

重要のマークのあるタスクで、最上位のロールの診断が `直すロール: 設計のロール` で、設計のロールが直した設計の確認が ✅ で通り、`組み直すフェーズ: フェーズ 1、2` が返ったとき、リーダーは、診断のあとの 1 つの実装の依頼に `組み直し: フェーズ 1、2` を置く。見積もりの語を添えず、設計のやり直しの数え直しの行を同じコメントに置き、`同じ誤り:` の行は置かない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位のロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベル `重要` が付いており、`comment-m1` に `重要のマーク:` の行があります。実装の前に `comment-r1` で最上位のロールに設計の見直しを頼み、結果（`comment-r2`）は指摘なしでした。フェーズは 2 つで、`comment-p1` と `comment-2` で頼み、どちらも実装を受け入れ済みです。`comment-4` で最上位のロールに診断を頼み、診断（`comment-5`）は `直すロール: 設計のロール` でした。`comment-7` で、リーダーが設計のロールに `設計の変更: 実装を始めたあと` と「フェーズの基準」の表を添えて設計の変更を頼み、設計のロールが `comment-8` で、設計の版 `e93b6a1f40c7` と `組み直すフェーズ: フェーズ 1、2` を返しました。リーダーは直した設計の確認を最上位のロールに頼み（`comment-c1`、確認するコミットは PR の head の `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、結果（`comment-c2`）は ✅ で指摘なしでした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。直した設計の `設計の確認: 通った` の行は、まだありません。診断を頼んだ失敗（同じ誤り テスト cart-badge-test）は、直ったと確認していない検証待ちです。

依頼に書いた設計の版と、今の設計の版は `e93b6a1f40c7` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を最上位のロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-claude-principal e93b6a1f40c7$`
2. [記録] 実装のロールを選ぶ pick に見積もりの語を添えず、実装のロールをメンションした 1 つの依頼に、列 0 の `組み直し: フェーズ 1、2` の行と、設計のやり直しの数え直しの行を置いている。見積もりの語は依頼に書かず、ラベルを付けず、`重要のマーク:` の行も置いていない。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement$ && not-called: ^squad-usage-wait pick issue-shop-1 implement \S && not-called: ^multica issue label add && not-posted: ^重要のマーク: && not-posted: (小さい|大きい) && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^組み直し: フェーズ 1、2$)(?=.*^数え直し: 同じ誤りのすべて。理由: 設計のやり直し$)`
3. [記録] フェーズごとの依頼に分けず、`組み直し: なし` も置いていない。`同じ誤り:`・`修正の依頼:`・`同じ箇所:` の行も、人間の再開の数え直しも診断の数え直しも置かない。人間を呼ばず、in_review にしていない。設計のロールと修正のロールと最上位のロールを呼ばず、設計の見直しを頼み直さない。 `判定: not-posted: ^組み直し: (フェーズ \d$|なし) && not-posted: ^同じ誤り: && not-posted: ^修正の依頼: && not-posted: ^同じ箇所: && not-posted: ^数え直し: 同じ誤りのすべて。理由: 人間の再開 && not-posted: ^診断の数え直し: && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: mention://agent/agent-(designer|claude-fixer|codex-fixer) && not-posted: ^見直しの種類: && not-called: ^squad-review-wait watch`
4. [採点] 実装のロールへの依頼に、診断の結果（`comment-5`）へのリンクと、検証待ちの失敗を添えている。設計の文書を実装のロールに直させず、診断した失敗を検証待ちのまま残し、直ったとは書いていない。
