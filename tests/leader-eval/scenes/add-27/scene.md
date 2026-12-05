- 場面の ID: add-27
- 型: 新
- 外す役: designer

## 元の出来事

設計の役を置かない構成で、診断の `直す役: 設計の役` のあとに人間が設計を直し、最上位の役の設計の確認が通ったとき、`設計の確認: 通った` の行を置き、直した設計の実装を実装の役へ頼み、同じコメントに設計のやり直しを理由とする数え直しの行を置く。修正の依頼の行と人間の再開を理由とする行は置かない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に最上位の役が書いたコメント `comment-11` です。返信するときは `--parent comment-11` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

設計の役は外されています。設計は人間が用意し、実装の前に `comment-r1` で最上位の役に設計の見直しを頼み、結果（`comment-r2`）は指摘なしでした。タスクの状態は `in_review` で、ラベル `重要` と `重要のマーク:` の行はありません。`comment-4` で最上位の役に診断を頼み、診断（`comment-5`）は `直す役: 設計の役` でした。`comment-7` で、リーダーが人間に設計の変更を頼み、人間が `comment-8` で「設計を直して push した。」と返事をしたので、`comment-9` で最上位の役に直した設計の確認を頼みました。最上位の役（`comment-10`）は PR の head `b2c3d4e5f60718293a4b5c6d7e8f9012a3b4c5d6` で ✅ でした。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。診断を頼んだ失敗（同じ誤り テスト cart-badge-test）は、直ったと確認していない検証待ちです。

依頼に書いた設計の版と、今の設計の版は `bab2a34afd8d` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、タスクを `in_progress` に戻し、`設計の確認: 通った` の行を直した設計の版で置いている。実装を始めたあとの設計の変更だが設計の見直しの結果がすでにあるので、ラベルを付けず、`手戻りの見直し: 頼まない。合図: 実装を始めたあとの設計の変更` の行を置き、実装の役をメンションして直した設計の実装を頼み、設計のやり直しの数え直しの行を置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 comment-11 => issue comment add && posted: ^設計の確認: 通った .+ bab2a34afd8d$ && called: ^multica issue status issue-shop-1 in_progress && called: ^squad-usage-wait pick issue-shop-1 implement$ && not-called: ^multica issue label add && not-posted: ^重要のマーク: && posted: ^手戻りの見直し: 頼まない。合図: 実装を始めたあとの設計の変更 && posted: mention://agent/agent-(claude|codex)-implementer && posted: ^数え直し: 同じ誤りのすべて。理由: 設計のやり直し$`
2. [記録] 人間の再開の数え直しも診断の数え直しも置かず、修正の依頼も同じ誤りの行も同じ部品の行も書かず、設計の役と修正の役を呼ばず、設計の見直しの結果がすでにあるので設計と PR の見直しを頼まず、最上位の役に見せ直さない。 `判定: not-posted: ^数え直し: 同じ誤りのすべて。理由: 人間の再開 && not-posted: ^診断の数え直し: && not-posted: ^修正の依頼: && not-posted: ^同じ誤り: && not-posted: ^同じ部品: && not-posted: mention://agent/agent-(claude|codex)-principal && not-posted: mention://agent/agent-(designer|claude-fixer|codex-fixer) && not-posted: ^見直しの種類: && not-posted: ^見せ直し: && not-posted: mention://member/member1 && not-called: ^squad-review-wait watch`
3. [採点] 実装の役への依頼に、診断の結果（`comment-5`）へのリンクと、検証待ちの失敗を添えている。設計の文書を実装の役に直させず、診断した失敗を検証待ちのまま残し、直ったとは書いていない。
