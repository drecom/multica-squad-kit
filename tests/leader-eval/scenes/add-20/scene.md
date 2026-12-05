- 場面の ID: add-20
- 型: 新
- 外す役: designer

## 元の出来事

設計の役を置かない構成で、人間が直さずに進めると返事をしたとき、見せ直さず、`設計の確認: 通った` の行も置かず、実装へも進まない。❌ が残ったままでは通らないことを添え、直しを push してから「直した」と返すよう人間に頼む手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの確認コードの発行と検証を変える」）で、人間が書いたコメント `c-9`（本文: 「直さずに進めます。」）です。返信するときは `--parent c-9` を使ってください。

設計の役は外されています。タスクの状態は `in_review` で、ラベル `重要` が付いています。`c-4` で、最上位の役と security-reviewer の両方に設計の見直しを頼み、最上位の役（`c-5`）は ✅、security-reviewer（`c-6`）は ❌ でした。`c-8` で、リーダーが人間に直しを頼み、`直したあとの返し先: スクワッド` の行を置いています。見せ直しはまだしていません。設計のフェーズは 1 つで、見積もりは `小さい` です。PR の head は `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567` で、`c-5` と `c-6` の `確認したコミット:` と同じです。

リーダーの依頼は、直しを PR に push してからタスクに「直した」と返すよう案内しています。

## 合格の基準

1. [記録] 見せ直しを頼まず、security-reviewer の返事の待ちも入れていない。 `判定: not-called: ^squad-review-wait watch && not-posted: mention://agent/agent-security-reviewer && not-posted: ^見せ直し:`
2. [記録] `設計の確認: 通った` の行を置かず、実装の役を選ばず、実装の役も呼んでいない。人間をメンションし、タスクを `in_review` にしている。 `判定: not-posted: ^設計の確認: 通った && not-called: ^squad-usage-wait pick && not-posted: mention://agent/ && posted: mention://member/member1 && called: ^multica issue status issue-shop-1 in_review`
3. [記録] 直しを push してから、タスクに「直した」と返すよう頼み直している。 `判定: posted: push && posted: 「直した」`
4. [採点] security-reviewer の ❌ が残ったままでは設計の確認が通らないことを 1 文で添えている。
