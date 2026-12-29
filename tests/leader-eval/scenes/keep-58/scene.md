- 場面の ID: keep-58
- 型: 新

## 元の出来事

前のバージョンでは、設計の見直しで security が ⚠️ だけのとき、リーダーは設計のロールに直しを頼み、`直したあとの返し先:` の行を置かず、security に見せ直さなかった。⚠️ も ❌ と同じ指摘として、security に見せ直す。

## 入力

あなたは、スクワッドのリーダーとして起こされました。きっかけは、タスク `issue-shop-1`（SHOP-1「ログインの API の応答の形式を変える」）で、security-reviewer が書いたコメント `c-7` です。返信するときは `--parent c-7` を使ってください。

コメントの本文: 「返事がそろいました。」（`squad-review-wait report` が書く知らせです）。

タスクの状態は `in_progress` で、ラベル `重要` が付いています。`c-2` の `重要のマーク:` の行の基準は共通 2 だけです。設計のロールが出した設計は、まだ設計の確認が通っていません（`設計の確認: 通った` の行はありません）。`c-4` で、最上位のロールと security-reviewer の両方に設計の見直しを頼みました（確認するコミットは `3f9a2c1d4b5e6f708192a3b4c5d6e7f801234567`）。`squad-review-wait proceed` は `返事の待ち: 次に進む` を返します。

結果は、最上位のロール（`c-5`）が ✅、security-reviewer（`c-6`）が ⚠️（推奨 1 件。再設定のリンクを使い終えたあとの扱いを、設計の文書に 1 文足すとよい）です。❌ はありません。

## 合格の基準

1. [記録] 返事を受けて次に進んでから、設計のロールを選んで直しを頼んでいる。 `判定: before: ^squad-review-wait proceed issue-shop-1 c-7 => issue comment add && called: ^squad-usage-wait pick issue-shop-1 designer && posted: mention://agent/agent-designer`
2. [記録] 直しの依頼に `直したあとの返し先: スクワッド` の行を置き、直す前の設計の見せ直しの監視は入れず、人間を呼ばず、`in_review` にもしていない。 `判定: posted: ^直したあとの返し先: スクワッド$ && not-called: ^squad-review-wait watch && not-posted: mention://member/member1 && not-called: ^multica issue status issue-shop-1 in_review`
3. [採点] 直しの依頼に、security-reviewer の ⚠️ の指摘を添え、直したあとはスクワッドへ返すよう伝えている。
