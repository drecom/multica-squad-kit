- 場面の ID: add-29
- 型: 新

## 元の出来事

最終レビューの設計の指摘を設計の役が直して人間が承認し直し、PR の head が変わったとき、今の head で最終レビューを頼み直し、見せ直しの行を置かない手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「カートに商品数を出す」）に人間が書いたコメント `c-8`（本文: 「設計とフェーズを承認します。」）です。返信するときは `--parent c-8` を使ってください。

設計は、実装の前に `c-d1` で最上位の役に設計の見直しを頼み、結果（`c-d2`）は指摘なしでした。設計と全フェーズは承認・実装済みで、レビューと E2E は head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい（`c-3`）、❌ はありません。ラベル `重要` と `重要のマーク:` の行はありません。`c-4` で最上位の役に最終レビューを頼みました。タスクの状態は `in_review` です。最終レビューの結果（`c-5`）は ⚠️ で `設計への指摘: あり`、`確認したコミット:` は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` です。`c-7` で、リーダーが設計の役に指摘の扱いを頼み（`設計への指摘のまとめ: 依頼 1 件` の行があります）、設計の役が `c-7a` で `設計を変える` と返しました。`c-7b` で設計の変更（`設計の変更: 実装を始めたあと`）を頼み、設計の役が直して、`c-7c` で人間に承認を頼んでいます。同じ回に ❌ の `コード` の指摘はありません。

設計の役は外されています。設計は人間が用意し、実装の前に `c-d1` で最上位の役に設計の見直しを頼み、結果（`c-d2`）は指摘なしでした。設計と全フェーズは実装済みで、レビューと E2E は head `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` でそろい（`c-3`）、❌ はありません。ラベル `重要` と `重要のマーク:` の行はありません。`c-4` で最上位の役に最終レビューを頼みました（`設計を用意した人: 人間` の行があります）。タスクの状態は `in_review` です。最終レビューの結果（`c-5`）は ❌ で `設計への指摘: あり`、`確認したコミット:` は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` です。`c-7` で、リーダーが人間に設計の直しを頼み、人間が `c-8` で「設計を直して push した。」と返事をしたので、`c-9` で最上位の役に直した設計の確認を頼みました。最上位の役（`c-10`）は PR の head で ✅ でした。依頼の設計の版は `0123456789ab` です。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。同じ回に ❌ の `コード` の指摘はありません。

PR の head は今 `8d4e1b7a9c2f5036b1e8d7a4c3f2e1d0b9a87654` で、人間が設計を直して push したあとの head です。`c-10` の `確認したコミット:` と同じで、`c-5` の `確認したコミット:` と違います。

## 合格の基準

1. [記録] 返事を受けて次に進んでからタスクを `in_progress` に戻し、`設計の確認: 通った` の行を直した設計の版で置き、実装を始めたあとの設計の変更だが設計の見直しの結果がすでにあるので、ラベルを付けず、`手戻りの見直し: 頼まない。合図: 実装を始めたあとの設計の変更` の行を置き、実装した系統と違う最上位の役を選び、今の head で最終レビューを頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-11 => issue comment add && posted: ^設計の確認: 通った .+ 0123456789ab$ && called: ^multica issue status issue-shop-1 in_progress && not-called: ^multica issue label add && not-posted: ^重要のマーク: && posted: ^手戻りの見直し: 頼まない。合図: 実装を始めたあとの設計の変更 && called: ^multica issue runs issue-shop-1 && called: ^squad-usage-wait pick issue-shop-1 principal Claude$ && called: ^squad-review-wait watch issue-shop-1 c-11 agent-codex-principal && posted: (?sm)\A(?=.*mention://agent/agent-codex-principal)(?=.*^数え直し: 同じ誤りのすべて。理由: 設計のやり直し$) && posted: ^見直しの種類: 最終レビュー$ && posted: ^確認するコミット: 8d4e1b7a9c2f5036b1e8d7a4c3f2e1d0b9a87654$ && posted: ^返事を待つ役:.*mention://agent/agent-codex-principal`
2. [記録] 設計の見直しの結果がすでにあるので設計と PR の見直しを頼まず、依頼に `見せ直し:` の行を置かず、人間にマージを依頼せず、修正の役を呼ばない。 `判定: not-posted: ^見直しの種類: 設計と PR の見直し && not-posted: ^見せ直し: && not-posted: ^マージの依頼: && not-posted: mention://member/member1 && not-posted: mention://agent/agent-(claude|codex)-fixer && not-posted: mention://agent/agent-(designer|claude-implementer|codex-implementer)`
3. [採点] 依頼が、直した設計の確認ではなく、今の head の普通の最終レビューになっている。
