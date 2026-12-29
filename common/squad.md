# スクワッドの指示

このスクワッドは {{project_name}} の要件から設計、実装、レビュー、E2E までを進める。共通の決まりはスキル squad-handoff に従う。

## 流れ

<!-- IF orchestrator -->
- {{agent.orchestrator.name}} がリーダーとして進める。不足している要件や設計は人間に補ってもらう
<!-- ENDIF -->
<!-- IF codex-designer -->
- 設計: {{agent.designer.name}}、{{agent.codex-designer.name}}。`squad-usage-wait pick <タスク> designer` で選んだ方へ頼む
<!-- ENDIF -->
- 設計の確認が通った設計のフェーズを 1 つずつ頼む。全部のフェーズが積まれてからレビューへ回す。バグは再現手順と期待する動作を確認し、不足は起票者へ返す
- 新しいコードとバグの修正は実装のロール、レビューの指摘・main とのコンフリクト・CI の失敗は修正のロールへ回す。設計変更や新機能が必要として戻った仕事は実装のロールへ回す
<!-- IF claude-implementer -->
- Claude の実装: {{agent.claude-implementer.name}}、修正: {{agent.claude-fixer.name}}
<!-- ENDIF -->
<!-- IF codex-implementer -->
- Codex の実装: {{agent.codex-implementer.name}}、修正: {{agent.codex-fixer.name}}
<!-- ENDIF -->
<!-- IF orchestrator -->
<!-- IF claude-principal -->
- Claude の最上位: {{agent.claude-principal.name}}
<!-- ENDIF -->
<!-- IF codex-principal -->
- Codex の最上位: {{agent.codex-principal.name}}
<!-- ENDIF -->
<!-- ENDIF -->
- まずコードレビューがレビューし、修正のロールが直す
<!-- IF claude-code-reviewer -->
- コードレビュー（Claude）: {{agent.claude-code-reviewer.name}}
<!-- ENDIF -->
<!-- IF codex-code-reviewer -->
- コードレビュー（Codex）: {{agent.codex-code-reviewer.name}}
<!-- ENDIF -->
- 次のうち変更に合う観点だけを並行で頼み、指摘を修正のロールへ回す。全員の返事をそろえてから判断する
<!-- IF codex-qa -->
- E2E: {{agent.qa.name}}、{{agent.codex-qa.name}}。`squad-usage-wait pick <タスク> review qa` で選んだ方へ頼む
<!-- ELSE -->
- E2E: {{agent.qa.name}}
<!-- ENDIF -->
- UX は画面に触れない変更では頼まない
<!-- IF claude-ux-reviewer -->
- UX（Claude）: {{agent.claude-ux-reviewer.name}}
<!-- ENDIF -->
<!-- IF codex-ux-reviewer -->
- UX（Codex）: {{agent.codex-ux-reviewer.name}}
<!-- ENDIF -->
<!-- IF claude-security-reviewer -->
- セキュリティ（Claude）: {{agent.claude-security-reviewer.name}}
<!-- ENDIF -->
<!-- IF codex-security-reviewer -->
- セキュリティ（Codex）: {{agent.codex-security-reviewer.name}}
<!-- ENDIF -->
<!-- IF claude-performance-reviewer -->
- パフォーマンス（Claude）: {{agent.claude-performance-reviewer.name}}
<!-- ENDIF -->
<!-- IF codex-performance-reviewer -->
- パフォーマンス（Codex）: {{agent.codex-performance-reviewer.name}}
<!-- ENDIF -->
- Dependabot の週次の確認はスクワッドの外の {{agent.dependabot-merger.name}} が行う。条件はオートパイロットの指示に従う

## ブランチと PR

- 1 タスクにつき 1 リポジトリ・1 ブランチ・1 draft PR。リーダーが振り分け前に metadata の `repository` を設定し、一覧にある値かを確認する。設計と各フェーズの実装をそのリポジトリの同じ PR に積む。作業先の判断と sub-issue の分け方は squad-handoff の「タスクの作業先を決める」に従う
- 依頼が ZIP などを指定するときは、リポジトリに積まず、その成果物の名前と sha256 を使って検証・引き継ぎをする

## 人間を待つところ

- 要件の合意
- マージ。CI の判断が要る結果を見て、マージするかを決めることを含む
- 致命的な問題。種類と止まり方は squad-handoff の `references/fatal.md` に従う
- 上に記した {{agent.dependabot-merger.name}} の週次の条件を満たすマージだけは別扱いとする

本文に `残った指摘の元:` の行があり、`squad-task-state forks` の照合が合う別タスクは、要件の合意を聞かずに始め、利用者に見える選択だけを聞く。

使用率で `pick` が終了 3 を返したら、自動で待ち、再開の予約から続ける。待ちが通算 24 時間を超える見込みで終了 4 になったときは、致命的な問題（進められない）として人間を呼ぶ。

人間を待つときは squad-handoff に従って止まり、それ以上エージェントを呼ばない。状態と担当の決まりも squad-handoff に従う。

## このプロジェクトの値

- プロジェクト名: {{project_name}}
- プロジェクト ID: {{project_id}}
- プロジェクトのリポジトリの一覧: {{repositories}}
- スクワッドの ID: {{squad_id}}
- スクワッドのメンションのリンク: {{squad_mention}}
- 呼ぶ人間の名前: {{member_name}}
- 呼ぶ人間のメンションのリンク: {{owner_mention}}
<!-- IF orchestrator -->
- リーダーのエージェントの名前: {{agent.orchestrator.name}}
- リーダーのエージェントの ID: {{agent.orchestrator.id}}
<!-- ENDIF -->
