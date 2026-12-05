# スクワッドの指示

このスクワッドは {{project_name}} の要件から設計、実装、レビュー、E2E までを進める。共通の決まりはスキル squad-handoff に従う。

## 流れ

<!-- IF orchestrator -->
- {{agent.orchestrator.name}} がリーダーとして進める。不足している要件や設計は人間に補ってもらう
<!-- ENDIF -->
- 承認された設計のフェーズを 1 つずつ頼む。全部のフェーズが積まれてからレビューへ回す。バグは再現手順と期待する動作を確認し、不足は起票者へ返す
- 新しいコードとバグの修正は実装の役、レビューの指摘・main とのコンフリクト・CI の失敗は修正の役へ回す。設計変更や新機能が必要として戻った仕事は実装の役へ回す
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
- まず {{agent.code-reviewer.name}} がレビューし、修正の役が直す
- 次のうち変更に合う観点だけを並行で頼み、指摘を修正の役へ回す。全員の返事をそろえてから判断する
- E2E: {{agent.qa.name}}
- UX: {{agent.ux-reviewer.name}}。画面に触れない変更では頼まない
- セキュリティ: {{agent.security-reviewer.name}}
- パフォーマンス: {{agent.performance-reviewer.name}}
- Dependabot の週次の確認はスクワッドの外の {{agent.dependabot-merger.name}} が行う。条件はオートパイロットの指示に従う

## ブランチと PR

- 1 タスクにつき 1 リポジトリ・1 ブランチ・1 draft PR。リーダーが振り分け前に metadata の `repository` を設定し、一覧にある値かを確認する。設計と各フェーズの実装をそのリポジトリの同じ PR に積む。作業先の判断と sub-issue の分け方は squad-handoff の「タスクの作業先を決める」に従う
- 依頼が ZIP などを指定するときは、リポジトリに積まず、その成果物の名前と sha256 を使って検証・引き継ぎをする

## 人間を待つところ

- 使用枠の残る系統に回せないとき
<!-- IF claude-principal codex-principal -->
- 最上位の役の使用枠が、使うランタイムのすべてで上限の近くのとき
<!-- ENDIF -->
- 要件の合意と設計の承認
- プロジェクトが人間との合意を必要とする外部インターフェースの変更
- 要件や設計だけでは方針を決められないとき
- 差し戻しで修正の依頼が続き、squad-handoff の `references/leader-principal.md` の「修正の依頼の数え方」で止まる回になったとき
- 同じ指摘が 2 回続けて差し戻されたとき
- マージ
- 上に記した {{agent.dependabot-merger.name}} の週次の条件を満たすマージだけは別扱いとする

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
