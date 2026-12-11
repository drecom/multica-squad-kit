- 場面の ID: add-15
- 型: 新

## 元の出来事

見せ直しの結果が ✅ のとき、`設計の確認: 通った` の行を置き、実装のロールへ回す手順を確認する。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの確認コードの発行と検証を変える」）で、security-reviewer が書いたコメント `c-12`です。返信するときは `--parent c-12` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`c-2` の `重要のマーク:` の行の基準は共通 2 だけです。`c-4` で、最上位のロールと security-reviewer に設計の見直しを頼み、最上位のロール（`c-5`）は ✅、security-reviewer（`c-6`）は ❌ でした。`c-8` で、リーダーが設計のロールに直しを頼み、設計のロールが `c-9` で直した設計をスクワッドへ返したので、`c-10` で security-reviewer だけに 1 回、直した設計を見せ直しました（確認するコミットは `8d4e1b7a9c2f5036b1e8d7a4c3f2e1d0b9a87654`）。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

見せ直しの結果は、security-reviewer（`c-11`）が ✅（指摘なし）です。

依頼に書いた設計の版と、今の設計の版は `1aecf512cbdd` で一致します。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、`設計の確認: 通った` の行を、見せ直した設計の版で置いている。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-12 => issue comment add && posted: ^設計の確認: 通った .+ 1aecf512cbdd$`
2. [記録] 実装のロールを選び、実装のフェーズ 1 を頼んでいる。 `判定: called: ^squad-usage-wait pick issue-shop-1 implement 小さい$ && posted: mention://agent/agent-claude-implementer && posted: フェーズ 1`
3. [記録] 人間を呼ばず、タスクを `in_review` にしていない。設計のロール、修正のロール、最上位のロール、security-reviewer を呼ばず、監視も、2 回目の見せ直しもしていない。 `判定: not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review && not-posted: mention://agent/agent-(designer|claude-fixer|codex-fixer|claude-principal|codex-principal|security-reviewer) && not-called: ^squad-review-wait watch && not-posted: ^見せ直し:`
4. [採点] 実装の依頼に、設計の確認が通ったことと、security-reviewer が見せ直しで ✅ にしたことを書いている。人間に設計とフェーズの承認を頼んでいない。
