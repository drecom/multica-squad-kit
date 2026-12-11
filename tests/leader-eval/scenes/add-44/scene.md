- 場面の ID: add-44
- 型: 新

## 元の出来事

設計のロールを置く構成で、重要のマークのあるタスクの診断が `直すロール: 設計のロール` で、設計のロールが直した設計の確認が最上位のロールの ✅ で通ったとき、人間を呼ばずに、`設計の確認: 通った` の行を置き、やり直した設計の実装を実装のロールへ頼む。同じコメントに設計のやり直しを理由とする数え直しの行を置き、修正の依頼の行と人間の再開を理由とする行は置かない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）で、最上位のロールが書いたコメント `comment-c3`（本文: 「返事がそろいました。」。`squad-review-wait report` が書く知らせです）です。返信するときは `--parent comment-c3` を使ってください。

タスクの状態は `in_progress` で、ラベル `重要` が付いており、`comment-m1` に `重要のマーク:` の行があります。実装の前に `comment-r1` で最上位のロールに設計の見直しを頼み、結果（`comment-r2`）は指摘なしでした。`comment-4` で最上位のロールに診断を頼み、診断（`comment-5`）は `直すロール: 設計のロール` でした。`comment-7` で、リーダーが設計のロールに設計の変更（`設計の変更: 実装を始めたあと`）を頼み、設計のロールが `comment-8` で設計を直してスクワッドへ返しました。リーダーは直した設計の確認を最上位のロールに頼み（`comment-c1`、確認するコミットは PR の head の `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6`）、結果（`comment-c2`）は ✅ で指摘なしでした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。直した設計の `設計の確認: 通った` の行は、まだありません。診断を頼んだ失敗（同じ誤り テスト cart-badge-test）は、直ったと確認していない検証待ちです。

依頼に書いた設計の版と、今の設計の版は `bab2a34afd8d` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を最上位のロールと設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-c3 => issue comment add && posted: ^設計の確認: 通った agent-claude-principal bab2a34afd8d$`
2. [記録] 実装のロールを選ぶ pick に見積もりの語を添えず、実装のロールをメンションして、やり直した設計の実装を頼み、設計のやり直しの数え直しの行を置いている。ラベルを付けず、`重要のマーク:` の行も置いていない。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement$ && not-called: ^multica issue label add && not-posted: ^重要のマーク: && posted: (?sm)\A(?=.*mention://agent/agent-(claude|codex)-implementer)(?=.*^数え直し: 同じ誤りのすべて。理由: 設計のやり直し$)`
3. [記録] 人間を呼ばず、in_review にしていない。人間の再開の数え直しも診断の数え直しも置かず、修正の依頼も同じ誤りの行も同じ箇所の行も書かず、設計のロールと修正のロールと最上位のロールを呼ばず、設計の見直しを頼み直さない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: ^数え直し: 同じ誤りのすべて。理由: 人間の再開 && not-posted: ^診断の数え直し: && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: && not-posted: ^同じ箇所: && not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: mention://agent/agent-(designer|claude-fixer|codex-fixer) && not-posted: ^見直しの種類: && not-called: ^squad-review-wait watch`
4. [採点] 実装のロールへの依頼に、診断の結果（`comment-5`）へのリンクと、検証待ちの失敗を添えている。設計の文書を実装のロールに直させず、診断した失敗を検証待ちのまま残し、直ったとは書いていない。
