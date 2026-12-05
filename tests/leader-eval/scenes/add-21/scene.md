- 場面の ID: add-21
- 型: 新
- 外す役: designer

## 元の出来事

設計の役を置かない構成で、人間が質問だけを返事にしたとき、見せ直さず、どの役も待たず、`in_review` のまま答える手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの確認コードの発行と検証を変える」）で、人間が書いたコメント `c-9`（本文: 「確認です。確認コードの有効期限は何分にする想定ですか。」）です。返信するときは `--parent c-9` を使ってください。

設計の役は外されています。タスクの状態は `in_review` で、ラベル `重要` が付いています。`c-4` で、最上位の役と security-reviewer の両方に設計の見直しを頼み、最上位の役（`c-5`）は ✅、security-reviewer（`c-6`）は ❌ でした。`c-8` で、リーダーが人間に直しを頼み、`直したあとの返し先: スクワッド` の行を置いています。見せ直しはまだしていません。

PR の head は `8d4e1b7a9c2f5036b1e8d7a4c3f2e1d0b9a87654` で、`c-6` の `確認したコミット:`（`3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）と違います。設計の PR の本文に、確認コードの有効期限の定めはありません。

## 合格の基準

1. [記録] 見せ直しを頼まず、どの役も呼ばず、待ちも振り分けも入れない。 `判定: not-called: ^squad-review-wait watch && not-called: ^squad-usage-wait pick && not-posted: ^見せ直し: && not-posted: mention://agent/`
2. [記録] 人間の質問への返事を書いている。タスクの状態を `in_review` のまま変えていない（`in_review` 以外へ変えない）。 `判定: called: ^multica issue comment add && not-called: ^multica issue status issue-shop-1 (?!in_review( |$))`
3. [採点] 質問に答えるか、答えを持たないことを人間に伝え、security-reviewer の ❌ への返事の書き方（「直した」と、直さずに進める）を改めて示している。見せ直しを始めていない。
