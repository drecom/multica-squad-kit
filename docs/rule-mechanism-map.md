# 決まりと仕組みの対応表

役の指示と文書の決まりを 1 つずつ並べ、それを守らせる仕組みを書く。この文書は、文書のまとまり（`AGENTS.md`・作業別のルール・`CONTRIBUTING.md`・`STYLE.md`）の分を持つ。役の指示は、リーダー・スクワッド・オートパイロット・要件・設計・3 つの見張り・実装・修正・最上位・4 つのレビュー・E2E の分を持つ。共通スキルは、`SKILL.md` とリーダー用でない参照に加え、`leader-` の参照 21 件のすべての分を持つ。

設計は [誤りの類と決まりの実態を、手で 1 周して数える](pdca-baseline.md) に書く。数えた結果は [誤りの類と決まりの実態を数えた結果](pdca-baseline-result.md) に書く。

- 元のコミット: `7d539fcc43625b4b273ba89be0a3c4c1608de1d5`。最初の対応表のフェーズを始めたときの `main` である
- 区切りの時刻: `2026-11-30T12:24:37Z`

## 仕組みの一覧

元のコミットにある仕組みを、種類ごとに並べる。名前は、対応表の仕組みの欄が指す。

セットアップが設定を作って登録するだけの `lib/` と `vm/` のスクリプトは、止めも見つけもしないので並べない。`scripts/ci-install.sh` と `scripts/feature-trial.py` も同じ理由で並べない。

`tests/` のテストは 229 本あるので、名前の型ごとに 1 行にする。型は `tests/*-test.sh` のすべてが、ちょうど 1 つの行に入るように分けた。

| 種類 | 名前 | 止めるか見つけるもの |
| --- | --- | --- |
| ガード | `common/guard/gh` | 許可していないリポジトリへの `gh` の書き込みを止める |
| ガード | `common/guard/git-credential` | 許可していないリポジトリへ Git の認証情報を渡さない |
| ガード | `common/guard/git-ssh` | 許可していないリポジトリへの SSH の `git push` を止める |
| ガード | `common/guard/pre-push` | 許可していないリポジトリへの `git push` を止める |
| フック | `common/guard/pre-tool-use` | ガードを避けるツールの呼び出しを、実行の前に止める |
| フック | `common/guard/stop` | 最後のコメントを書かずに終わる実行を、3 回まで続けさせる |
| フック | `common/guard/stop-failure` | API の失敗で終わった理由を、実行の状態の置き場に残す |
| フック | `common/guard/session-start` | 実行の始めに記録の長さを残し、圧縮後は返し方の読み直しを促す |
| フック | `common/guard/session-end` | 手数の上限で終わった実行の理由を残す |
| 見張り | `common/monitor/squad-cli-lib` | CLI の出力の欄の契約を検証する関数を持つ |
| 見張り | `common/monitor/squad-dependabot-merge` | Dependabot の PR の一覧、進め方の判定、人間への引き継ぎを行う |
| 見張り | `common/monitor/squad-dispatch-pick` | 使用率から、実装・修正・最上位を頼む系統を選ぶ |
| 見張り | `common/monitor/squad-pr-link` | PR の作成直後に、タスクへの紐付けを書く |
| 見張り | `common/monitor/squad-pr-link-lib` | 紐付けの書き込みの共通の処理を持つ |
| 見張り | `common/monitor/squad-pr-watch` | PR のコンフリクトと CI の結果を見て、役を起こす |
| 見張り | `common/monitor/squad-preflight` | ガードと見張りが同じディレクトリから選ばれているかを確認する |
| 見張り | `common/monitor/squad-review-next` | 変えたファイルの場所から、頼む観点を自動で選び、レビューと E2E の依頼を書き、規則がなければ有効な観点すべてを選ぶ。返事のあとは `decide` で次の依頼を決める |
| 見張り | `common/monitor/squad-review-wait` | 観点ごとのレビューの返事を集め、そろったら `squad-review-next decide` を呼ぶ。失敗や待ち時間の超過でリーダーを起こす |
| 見張り | `common/monitor/squad-run-cut` | 実行の区切りの条件を確認し、続きの依頼を書く |
| 見張り | `common/monitor/squad-run-cut-values` | 実行の区切りの上限の値を持つ |
| 見張り | `common/monitor/squad-task-post` | コメントを書いたあとに、タスクの状態を変える |
| 見張り | `common/monitor/squad-task-read` | リーダーが読むタスクの情報を、1 回の JSON にまとめる |
| 見張り | `common/monitor/squad-usage-check` | 使用率の状態が変わったときに、人間へ知らせる |
| 見張り | `common/monitor/squad-usage-lib` | 使用率を読む関数を持つ |
| 見張り | `common/monitor/squad-usage-read` | 使用率を JSON で読む |
| 見張り | `common/monitor/squad-usage-wait` | 使用率が上限に近いとき、系統を選び、待ちを登録する |
| スクリプト | `install.sh` | 展開の前に、Release の配布物の検証を行う |
| スクリプト | `lib/check.sh` | 変更がないことを、セットアップの前に確認する |
| スクリプト | `lib/installation.sh` | 導入済みの現在の値を、定義と比べて食い違いを示す |
| スクリプト | `lib/extensions.py`、`lib/extensions.sh` | 拡張の形式を検証し、誤りがあれば止める |
| スクリプト | `lib/autopilot-targets.sh` | オートパイロットの対象の誤りをすべて示し、登録の前に止める |
| スクリプト | `lib/autopilots.sh` | オートパイロットを登録し、別の担当のものは保つ。外した分は一時停止する |
| スクリプト | `lib/webhooks.sh` | Webhook を使うと答えたときだけ、権限を確認して登録し、ping の配信を確認する |
| スクリプト | `lib/project-changes.sh` | プロジェクトの変更を読み、登録する内容を決める |
| スクリプト | `lib/codex-check.py` | Codex の設定を、時間切れを付けて厳密に確認する |
| スクリプト | `lib/version.sh` | 配布するバージョンの値を読み、形を検証する |
| スクリプト | `lib/ui.sh` | 色の制御文字と記号を作る、ただ 1 つの場所 |
| スクリプト | `scripts/build-assets.sh` | 配布物を組み立て、名前と MANIFEST を中身と照合する |
| スクリプト | `scripts/check.sh` | シェルと Python と PowerShell の構文を確認する |
| スクリプト | `scripts/check-links.py` | 文書のリンク先のファイルと見出しがあるかを確認する |
| スクリプト | `scripts/check-style.py` | 文書の書き方の決まりに反する文を、行の番号を付けて止める |
| スクリプト | `scripts/doc-compare.py` | 書き直しの前後で、コードとリンクと数値の集合を比べる |
| スクリプト | `scripts/manifest.sh` | MANIFEST を原本の内容から作る |
| スクリプト | `scripts/release.sh` | タグと Release を進め、タグを動かさずに途中の状態から再開する |
| スクリプト | `scripts/metrics.py` | 手順の跡を数え、効いた手順と削る候補の判定を出す |
| 検査 | `.github/workflows/check.yml` | PR で構文・MANIFEST・テスト・配布物・混入を確認する |
| 検査 | `.github/workflows/private-terms.yml` | main への push と毎週、非公開の語の混入を見つける |
| 検査 | `.github/workflows/scan.yml` | コードの解析と、Actions の固定の形と警告を確認する |
| 検査 | `.github/workflows/release-assets.yml` | 下書きの Release に、配布物と証明を載せる |
| テスト | `tests/run.sh` | テストを別々の `HOME` で流し、時間の上限を超えたものを失敗にする |
| テスト | `tests/test-runner-test.sh` | `tests/run.sh` の分け方、時間の上限、重みの一覧の読み方を確認する |
| テスト | `tests/pre-release.sh` | 端末や時計に依るテストを、出す前に人が流す |
| テスト | `tests/pre-release-list.sh` | 出す前に流すテストの一覧を読み、形の誤り・当たるファイルのない行・外してはならないテストの除外を終了コード 2 で止める |
| テスト | `tests/check-content.sh` | UUID とシンボリックリンクと非公開の語の混入を見つける |
| テスト | `tests/check-terms.py`、`tests/terms-test.sh` | 置き換えた語がリポジトリへ戻ることを見つける |
| テスト | `tests/style-test.sh` | 実際の文書に `scripts/check-style.py` を流し、反する例で落ちることを見る |
| テスト | `tests/links-test.sh` | 実際の文書に `scripts/check-links.py` を流し、切れた例で落ちることを見る |
| テスト | `tests/check-action-advisories.py` | Actions の固定の形と警告を見つける |
| テスト | `tests/check-audit-targets.py` | 依存の監査の対象の食い違いを見つける |
| テスト | `tests/workflow-rules-test.sh` | ワークフローの固定、Environment、必須の仕事、解析を確認する |
| テスト | `tests/command-forms-check.py` | 役の参照にあるコマンドの形を、表と照合する |
| テスト | `tests/agent-templates-test.sh` | 役のひな形の契約を、全構成で確認する |
| テスト | `tests/base-size-test.sh` | 役ごとに毎回読む文の大きさが上限以下かを確認する |
| テスト | `tests/ui-test.sh`、`tests/ui-steps-test.sh` | 画面の色とマークと行の書き換えを、疑似端末で確認する |
| テスト | `tests/completion-colors-test.sh`、`tests/error-marks-test.sh` | 完了の色と、エラーと警告のマークを確認する |
| テスト | `tests/manual-test.sh` | 質問の画面を取り、`manual.md` の各質問の節と照合する |
| テスト | `tests/release-screens.sh` | `scripts/release.sh` の画面を、前後の画像にして見比べられるようにする |
| テスト | `tests/squad-review-next*-test.sh` | `squad-review-next` の振り分けと依頼の文を、スタブで確認する |
| テスト | `tests/squad-review-wait*-test.sh` | `squad-review-wait` の収集と起こし方を、スタブで確認する |
| テスト | `tests/squad-pr-watch*-test.sh` | `squad-pr-watch` の起こし方と紐付けの再試行を、スタブで確認する |
| テスト | `tests/squad-dependabot-merge*-test.sh` | `squad-dependabot-merge` の判定と引き継ぎを、スタブで確認する |
| テスト | `tests/squad-usage-wait*-test.sh` | `squad-usage-wait` の選び方と待ちの登録を、スタブで確認する |
| テスト | `tests/squad-usage-[cr]*-test.sh` | `squad-usage-check` と `squad-usage-read` を、スタブで確認する |
| テスト | `tests/squad-cli-lib*-test.sh` | `squad-cli-lib` の欄の契約の検証を確認する |
| テスト | `tests/squad-dispatch-pick*-test.sh` | `squad-dispatch-pick` の選び方を確認する |
| テスト | `tests/squad-task-*-test.sh` | `squad-task-post` と `squad-task-read` を、スタブで確認する |
| テスト | `tests/squad-run-cut-test.sh` | `squad-run-cut` の区切りの条件を確認する |
| テスト | `tests/squad-preflight-test.sh` | `squad-preflight` の確認を確認する |
| テスト | `tests/squad-pr-link-test.sh` | `squad-pr-link` の紐付けと失敗時の扱いを確認する |
| テスト | `tests/pr-link-no-integration-test.sh` | 連携がないときの紐付けを、スタブで確認する |
| テスト | `tests/guard-*-test.sh` | ガードとフックの止める条件を確認する |
| テスト | `tests/gh-test.sh` | `common/guard/gh` の許可と拒否を確認する |
| テスト | `tests/pre-push-test.sh` | `common/guard/pre-push` の許可と拒否を確認する |
| テスト | `tests/run-stops-test.sh` | 止まった理由の記録を確認する |
| テスト | `tests/codex-*-test.sh` | Codex の設定とフックの入力を確認する |
| テスト | `tests/host*-test.sh` | ホスト準備の設定・デーモン・順序・時間切れを、スタブで確認する |
| テスト | `tests/project-*-test.sh` | Multica への登録とプロジェクトの変更を、スタブで確認する |
| テスト | `tests/setup*-test.sh` | セットアップの全体の流れと表示を、スタブで確認する |
| テスト | `tests/release*-test.sh` | `scripts/release.sh` の各場面を、スタブで確認する |
| テスト | `tests/install*-test.sh` | 入口の `install.sh` と導入の確認を確認する |
| テスト | `tests/autopilot-*-test.sh` | オートパイロットの対象と登録を、スタブで確認する |
| テスト | `tests/extensions*-test.sh` | 拡張の検証と鍵を渡す手順を確認する |
| テスト | `tests/questions-*-test.sh` | 質問の画面の動作を、疑似端末で確認する |
| テスト | `tests/vm-*-test.sh` | VM のスクリプトを、スタブで確認する |
| テスト | `tests/pre-release-test.sh` | 出す前に流すテストの一覧の扱いを確認する |
| テスト | `tests/build-assets-test.sh` | `scripts/build-assets.sh` を、一時のリポジトリで確認する |
| テスト | `tests/content-test.sh` | 混入の検査の対象が原本の木であることを確認する |
| テスト | `tests/default-branch-fetch-test.sh` | デフォルトブランチを手元に用意する手順を確認する |
| テスト | `tests/feature-trial-test.sh` | 機能の試行の測りを確認する |
| テスト | `tests/link-scope-questions-test.sh` | 紐付け先を確認前に照合することを確認する |
| テスト | `tests/role-choices-test.sh` | 役とオートパイロットの名前が、定義の見出しと合うことを確認する |
| テスト | `tests/review-note-table-test.sh` | レビューの返事の表を確認する |
| テスト | `tests/runtime-selection-test.sh` | ランタイムの選択と最低のバージョンを確認する |
| テスト | `tests/clock-test.sh` | 時計のスタブを確認する |
| テスト | `tests/confirmation-test.sh` | 導入の確認の表示を確認する |
| テスト | `tests/shell-test.sh` | シェルの起動時の値を確認する |
| テスト | `tests/terminal-test.sh` | 端末に依る動作を、疑似端末で確認する |
| テスト | `tests/webhooks-test.sh` | Webhook の扱いを確認する |
| テスト | `tests/workspace-test.sh` | ワークスペースの扱いを確認する |

## 文書の対応表

文書の決まりは、最も小さい見出しの節ごとに 1 行で並べる。節の中で仕組みの有無が分かれるときだけ、先頭の文を目印にして括弧で分ける。

仕組みの欄は、仕組みの一覧の名前か「ない」だけである。名前が複数あるときは「、」で区切る。種類は、名前から仕組みの一覧で引く。行の番号の頭の `D` は、文書のまとまりを表す。

名前は、仕組みが節の決まりの一部しか守らなくても付く。決まりの全体は、元の節が正本である。

| 行 | ファイル | 節 | 仕組み |
| --- | --- | --- | --- |
| D01 | `AGENTS.md` | 題 | ない |
| D02 | `AGENTS.md` | プロジェクト概要 | ない |
| D03 | `AGENTS.md` | 作業の進め方と守ること（設計と範囲） | ない |
| D04 | `AGENTS.md` | 作業の進め方と守ること（MANIFEST と秘密） | `.github/workflows/check.yml`、`scripts/manifest.sh`、`tests/check-content.sh` |
| D05 | `AGENTS.md` | 作業の進め方と守ること（hooks と人間の判断） | ない |
| D06 | `AGENTS.md` | 作業別のルール | ない |
| D07 | `AGENTS.md` | 完了の条件（手元で流すもの） | `.github/workflows/check.yml`、`scripts/check.sh`、`tests/terms-test.sh`、`tests/links-test.sh` |
| D08 | `AGENTS.md` | 完了の条件（全件を流す条件） | ない |
| D09 | `AGENTS.md` | 完了の条件（合格の基準と報告） | `.github/workflows/check.yml`、`scripts/check-links.py` |
| D10 | `AGENTS.md` | 性能の想定規模と許容時間 | ない |
| D11 | `AGENTS.md` | Git と成果物（ブランチと PR） | ない |
| D12 | `AGENTS.md` | Git と成果物（コミットとタグ） | `scripts/release.sh` |
| D13 | `.agents/rules/code.md` | 題 | ない |
| D14 | `.agents/rules/code.md` | 設計と依存（配置先と原本） | ない |
| D15 | `.agents/rules/code.md` | 設計と依存（記法と差し込み） | `tests/agent-templates-test.sh`、`tests/check-content.sh` |
| D16 | `.agents/rules/code.md` | 実装の規則（シェルと Python と VM） | `.github/workflows/check.yml`、`scripts/check.sh` |
| D17 | `.agents/rules/code.md` | 実装の規則（画面の表示と色） | `lib/ui.sh`、`tests/ui-test.sh`、`tests/completion-colors-test.sh`、`tests/error-marks-test.sh` |
| D18 | `.agents/rules/code.md` | 変更時の確認（役・条件・スタブ） | ない |
| D19 | `.agents/rules/code.md` | 変更時の確認（検証と MANIFEST） | `.github/workflows/check.yml` |
| D20 | `.agents/rules/docs.md` | 題 | ない |
| D21 | `.agents/rules/docs.md` | 正本と読み手 | ない |
| D22 | `.agents/rules/docs.md` | 書き方（STYLE と定型） | `scripts/check-style.py`、`tests/style-test.sh` |
| D23 | `.agents/rules/docs.md` | 書き方（節名と手順の変更） | `scripts/check-links.py`、`tests/links-test.sh`、`tests/manual-test.sh` |
| D24 | `.agents/rules/docs.md` | 確認（リンクとコマンド） | `scripts/check-links.py`、`tests/links-test.sh` |
| D25 | `.agents/rules/docs.md` | 確認（記入欄と未記入） | ない |
| D26 | `.agents/rules/docs.md` | 確認（完了の条件） | `.github/workflows/check.yml` |
| D27 | `.agents/rules/procedures.md` | 題（足す条件の確認） | ない |
| D28 | `.agents/rules/tests.md` | 対象と置き場所 | ない |
| D29 | `.agents/rules/tests.md` | テストの書き方 | `tests/run.sh` |
| D30 | `.agents/rules/tests.md` | 環境を使うとき | ない |
| D31 | `CONTRIBUTING.md` | 題 | ない |
| D32 | `CONTRIBUTING.md` | 原本と正本 | ない |
| D33 | `CONTRIBUTING.md` | 手順を足す条件 | ない |
| D34 | `CONTRIBUTING.md` | 足す条件をレビューで確認する | ない |
| D35 | `CONTRIBUTING.md` | 手順を見直す | `scripts/metrics.py` |
| D36 | `CONTRIBUTING.md` | 手順の単位と跡 | `scripts/metrics.py` |
| D37 | `CONTRIBUTING.md` | 判定と人間に示す一覧 | `scripts/metrics.py` |
| D38 | `CONTRIBUTING.md` | 見直しを始める時機 | ない |
| D39 | `CONTRIBUTING.md` | PR の前の確認とテスト | `.github/workflows/check.yml`、`scripts/check.sh` |
| D40 | `CONTRIBUTING.md` | テストを流す | `tests/run.sh` |
| D41 | `CONTRIBUTING.md` | コンフリクトを解消したときに流すテスト | ない |
| D42 | `CONTRIBUTING.md` | テスト 1 本ごとの時間の上限 | `tests/run.sh`、`tests/test-runner-test.sh` |
| D43 | `CONTRIBUTING.md` | テストを書く決まり | `tests/run.sh` |
| D44 | `CONTRIBUTING.md` | テストで確認する範囲 | `.github/workflows/check.yml` |
| D45 | `CONTRIBUTING.md` | 画面に出す文 | `lib/ui.sh`、`tests/ui-test.sh`、`tests/error-marks-test.sh`、`tests/manual-test.sh` |
| D46 | `CONTRIBUTING.md` | 出力を変える PR で画面の画像を作る | `tests/release-screens.sh` |
| D47 | `CONTRIBUTING.md` | 文書の書き方 | `scripts/check-style.py`、`tests/style-test.sh` |
| D48 | `CONTRIBUTING.md` | ファイルとディレクトリの名前 | `scripts/build-assets.sh` |
| D49 | `CONTRIBUTING.md` | MANIFEST と混入の検査 | `.github/workflows/check.yml`、`.github/workflows/private-terms.yml`、`tests/check-content.sh`、`scripts/manifest.sh` |
| D50 | `CONTRIBUTING.md` | 出す前にテストを流す | `tests/pre-release.sh`、`tests/pre-release-list.sh`、`tests/pre-release-test.sh` |
| D51 | `CONTRIBUTING.md` | バージョンを出す前に VM で確認する | ない |
| D52 | `CONTRIBUTING.md` | タグと Release を出す | `scripts/release.sh`、`.github/workflows/release-assets.yml` |
| D53 | `CONTRIBUTING.md` | リポジトリの設定 | ない |
| D54 | `CONTRIBUTING.md` | Release とタグの保護 | ない |
| D55 | `CONTRIBUTING.md` | main と Actions の保護 | ない |
| D56 | `CONTRIBUTING.md` | 1. Environment を作り、一覧を移す | ない |
| D57 | `CONTRIBUTING.md` | 3. ruleset を足す | ない |
| D58 | `CONTRIBUTING.md` | 4. SHA の固定を強制する | `tests/workflow-rules-test.sh`、`tests/check-action-advisories.py` |
| D59 | `CONTRIBUTING.md` | 5. Dependabot を有効にする | ない |
| D60 | `CONTRIBUTING.md` | 6. コードの解析を確認する | `.github/workflows/scan.yml` |
| D61 | `STYLE.md` | 対象と検査 | `scripts/check-style.py`、`tests/style-test.sh` |
| D62 | `STYLE.md` | 文体 | `scripts/check-style.py`、`tests/style-test.sh` |
| D63 | `STYLE.md` | 改行 | `scripts/check-style.py`、`tests/style-test.sh` |
| D64 | `STYLE.md` | 句読点 | `scripts/check-style.py`、`tests/style-test.sh` |
| D65 | `STYLE.md` | 全角と半角 | `scripts/check-style.py`、`tests/style-test.sh` |
| D66 | `STYLE.md` | 文と段落の長さ | `scripts/check-style.py`、`tests/style-test.sh` |
| D67 | `STYLE.md` | 文書の種類ごとの構成 | `scripts/check-style.py`、`tests/style-test.sh` |
| D68 | `STYLE.md` | すでにある文書の構成 | ない |
| D69 | `STYLE.md` | 箇条書き・表・コード・注記 | `scripts/check-style.py`、`tests/style-test.sh` |
| D70 | `STYLE.md` | 図 | `scripts/check-style.py`、`tests/style-test.sh` |
| D71 | `STYLE.md` | リンク | `scripts/check-style.py`、`tests/style-test.sh`、`scripts/check-links.py` |
| D72 | `STYLE.md` | 用語とコメントの型 | `tests/terms-test.sh`、`tests/check-terms.py` |
| D73 | `STYLE.md` | 言い回し（6 つの決まり） | ない |
| D74 | `STYLE.md` | 書き直しの照合 | `scripts/doc-compare.py` |
| D75 | `STYLE.md` | 検査表 | ない |
| D76 | `STYLE.md` | 対象と優先 | `tests/agent-templates-test.sh` |

## 役の指示の対応表

役の指示の決まりも、最も小さい見出しの節ごとに 1 行で並べる。書き方は文書の対応表と同じで、行の番号の頭は `A` にする。

| 行 | ファイル | 節 | 仕組み |
| --- | --- | --- | --- |
| A01 | `common/agents/orchestrator.md` | 題 | ない |
| A02 | `common/agents/orchestrator.md` | 判断の優先の原則（1 人間が決めるところとガードを越えない） | `common/guard/gh`、`common/guard/pre-tool-use` |
| A03 | `common/agents/orchestrator.md` | 判断の優先の原則（2 言う前に確認する） | ない |
| A04 | `common/agents/orchestrator.md` | 判断の優先の原則（3 事実と推測を分ける） | ない |
| A05 | `common/agents/orchestrator.md` | 判断の優先の原則（4 言葉の意図を読む） | ない |
| A06 | `common/agents/orchestrator.md` | 判断の優先の原則（5 決められることは自分で決める） | ない |
| A07 | `common/agents/orchestrator.md` | 判断の優先の原則（6 人間より先に気づく） | `common/monitor/squad-pr-watch` |
| A08 | `common/agents/orchestrator.md` | 判断の優先の原則（7 再発は診断か手当てを出す） | `common/monitor/squad-review-next` |
| A09 | `common/agents/orchestrator.md` | 受け取ったら確認すること | ない |
| A10 | `common/agents/orchestrator.md` | 場面と手順（新しい要望・作業先・要件・設計・フェーズ） | `common/guard/gh`、`common/guard/pre-push` |
| A11 | `common/agents/orchestrator.md` | 場面と手順（設計との差） | ない |
| A12 | `common/agents/orchestrator.md` | 場面と手順（実装・修正の依頼、使用率の待ち） | `common/monitor/squad-dispatch-pick`、`common/monitor/squad-usage-wait` |
| A13 | `common/agents/orchestrator.md` | 場面と手順（区切りの続きの確認で起きた） | `common/monitor/squad-run-cut` |
| A14 | `common/agents/orchestrator.md` | 場面と手順（重要の判断） | ない |
| A15 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に要件・設計の見直しを頼む） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait`、`common/monitor/squad-dispatch-pick` |
| A16 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に最終レビューを頼む） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait`、`common/monitor/squad-dispatch-pick` |
| A17 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に診断を頼む） | `common/monitor/squad-review-next`、`common/monitor/squad-dispatch-pick` |
| A18 | `common/agents/orchestrator.md` | 場面と手順（設計を承認し直した・見せ直す） | ない |
| A19 | `common/agents/orchestrator.md` | 場面と手順（レビュー・E2E の依頼） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| A20 | `common/agents/orchestrator.md` | 場面と手順（レビュー・E2E の返事で起きた） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| A21 | `common/agents/orchestrator.md` | 場面と手順（`decide` が決められない） | `common/monitor/squad-review-next` |
| A22 | `common/agents/orchestrator.md` | 場面と手順（PR を受け取る・食い違い） | `common/monitor/squad-pr-link`、`common/monitor/squad-pr-link-lib`、`common/monitor/squad-pr-watch` |
| A23 | `common/agents/orchestrator.md` | 場面と手順（CI の知らせ・その場の確認） | `common/monitor/squad-pr-watch` |
| A24 | `common/agents/orchestrator.md` | 場面と手順（マージへ回す・人間を呼ぶ） | `common/monitor/squad-review-next`、`common/guard/gh` |
| A25 | `common/agents/orchestrator.md` | 場面と手順（進捗・遅れ・方針を変える追加） | ない |
| A26 | `common/agents/orchestrator.md` | 場面と手順（実行の停止） | ない |
| A27 | `common/agents/orchestrator.md` | 場面と手順（PR があり、ほかのきっかけ） | `common/monitor/squad-pr-watch` |
| A28 | `common/agents/orchestrator.md` | 場面と手順（同じ失敗が続く） | `common/monitor/squad-review-next` |
| A29 | `common/agents/orchestrator.md` | 場面と手順（参照の読み方） | ない |
| A30 | `common/agents/orchestrator.md` | 重要の基準 | ない |
| A31 | `common/agents/orchestrator.md` | このスクワッドの役（要件を決める役がないとき） | ない |
| A32 | `common/agents/orchestrator.md` | このスクワッドの役（設計の役がないとき） | ない |
| A33 | `common/agents/orchestrator.md` | このスクワッドの役（最上位の役がないとき） | ない |
| A34 | `common/agents/orchestrator.md` | このスクワッドの役（レビューと E2E の役がないとき・画面の変更） | ない |
| A35 | `common/agents/orchestrator.md` | 人間を待つところ | `common/monitor/squad-task-post` |
| A36 | `common/squad.md` | 題 | ない |
| A37 | `common/squad.md` | 流れ（リーダーが進める・外した役を代行しない） | ない |
| A38 | `common/squad.md` | 流れ（要件を決める） | ない |
| A39 | `common/squad.md` | 流れ（設計を作る） | ない |
| A40 | `common/squad.md` | 流れ（承認された設計のフェーズを 1 つずつ頼む） | ない |
| A41 | `common/squad.md` | 流れ（実装の役と修正の役へ回す） | `common/monitor/squad-review-next` |
| A42 | `common/squad.md` | 流れ（使用率と残る系統からの振り分け） | `common/monitor/squad-dispatch-pick`、`common/monitor/squad-usage-wait` |
| A43 | `common/squad.md` | 流れ（最上位の役の 2 つの務め） | `common/monitor/squad-review-next` |
| A44 | `common/squad.md` | 流れ（コードレビュー） | `common/monitor/squad-review-next` |
| A45 | `common/squad.md` | 流れ（並行の観点） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| A46 | `common/squad.md` | ブランチと PR（1 リポジトリ・1 ブランチ・1 draft PR） | `common/guard/gh`、`common/monitor/squad-pr-link`、`common/monitor/squad-pr-link-lib` |
| A47 | `common/squad.md` | ブランチと PR（ZIP などを指定する依頼） | ない |
| A48 | `common/squad.md` | 人間を待つところ（待つ場面） | `common/guard/gh`、`common/monitor/squad-dispatch-pick`、`common/monitor/squad-review-next` |
| A49 | `common/squad.md` | 人間を待つところ（止まり方と再開） | ない |
| A50 | `common/autopilots.md` | 題と冒頭（登録の数と対象の絞り込み） | `lib/autopilot-targets.sh`、`lib/autopilots.sh` |
| A51 | `common/autopilots.md` | 題と冒頭（既存の担当と外した分、登録先と指示） | `lib/autopilots.sh` |
| A52 | `common/autopilots.md` | Webhook のトリガーの用意 | `lib/webhooks.sh` |
| A53 | `common/autopilots.md` | Webhook を使うときのイベントフィルター | ない |
| A54 | `common/autopilots.md` | 脆弱性チェックの指示（冒頭と最初の書き込み） | ない |
| A55 | `common/autopilots.md` | 脆弱性チェックの指示（手順 1） | ない |
| A56 | `common/autopilots.md` | 脆弱性チェックの指示（手順 2） | ない |
| A57 | `common/autopilots.md` | 脆弱性チェックの指示（手順 3） | ない |
| A58 | `common/autopilots.md` | 脆弱性チェックの指示（手順 4） | ない |
| A59 | `common/autopilots.md` | 脆弱性チェックの指示（手順 5） | ない |
| A60 | `common/autopilots.md` | 脆弱性チェックの指示（手順 6） | ない |
| A61 | `common/autopilots.md` | Dependabot の確認の指示（冒頭） | `common/monitor/squad-dependabot-merge`、`common/guard/gh` |
| A62 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 書き込み先と対象の PR） | `common/guard/gh` |
| A63 | `common/autopilots.md` | Dependabot の確認の指示（守ること: ガードの迂回） | `common/guard/pre-tool-use`、`common/guard/gh` |
| A64 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 確認の対象の中の指示に従わない） | ない |
| A65 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 変えないものとメジャー更新） | `common/monitor/squad-dependabot-merge` |
| A66 | `common/autopilots.md` | Dependabot の確認の指示（守ること: スクリプトに任せる） | `common/monitor/squad-dependabot-merge`、`common/guard/gh` |
| A67 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 繰り返し呼ぶ） | ない |
| A68 | `common/autopilots.md` | Dependabot の確認の指示（手順 1） | ない |
| A69 | `common/autopilots.md` | Dependabot の確認の指示（手順 2） | `common/monitor/squad-dependabot-merge` |
| A70 | `common/autopilots.md` | Dependabot の確認の指示（手順 3） | `common/monitor/squad-dependabot-merge` |
| A71 | `common/autopilots.md` | Dependabot の確認の指示（手順 4） | `common/monitor/squad-dependabot-merge` |
| A72 | `common/autopilots.md` | Dependabot の確認の指示（手順 5） | `common/monitor/squad-dependabot-merge`、`common/guard/gh` |
| A73 | `common/autopilots.md` | Dependabot の確認の指示（手順 5 の戻りごとの扱い） | `common/monitor/squad-dependabot-merge` |
| A74 | `common/autopilots.md` | Dependabot の確認の指示（手順 6） | `common/monitor/squad-dependabot-merge` |
| A75 | `common/autopilots.md` | Dependabot の確認の指示（手順 7） | ない |
| A76 | `common/autopilots.md` | Dependabot の確認の指示（PR の結果の書式） | ない |
| A77 | `common/autopilots.md` | Dependabot の確認の指示（最後の返答の形） | ない |
| A78 | `common/autopilots.md` | 使用上限の見張りの指示（冒頭と見るランタイム） | ない |
| A79 | `common/autopilots.md` | 使用上限の見張りの指示（手順 1） | `common/monitor/squad-usage-check`、`common/monitor/squad-usage-lib` |
| A80 | `common/autopilots.md` | 使用上限の見張りの指示（手順 2） | ない |
| A81 | `common/agents/planner.md` | 題 | ない |
| A82 | `common/agents/planner.md` | 担当すること・しないこと | ない |
| A83 | `common/agents/planner.md` | 受け取ったら最初に確認すること | ない |
| A84 | `common/agents/planner.md` | 変えてよいもの | ない |
| A85 | `common/agents/planner.md` | 結果の出し方 | ない |
| A86 | `common/agents/planner.md` | 人間に確認するとき | ない |
| A87 | `common/agents/designer.md` | 題 | ない |
| A88 | `common/agents/designer.md` | 担当すること・しないこと | ない |
| A89 | `common/agents/designer.md` | 受け取ったら最初に確認すること | ない |
| A90 | `common/agents/designer.md` | 変えてよいもの | ない |
| A91 | `common/agents/designer.md` | 結果の出し方 | `common/monitor/squad-pr-link`、`common/monitor/squad-pr-link-lib`、`common/monitor/squad-pr-watch` |
| A92 | `common/agents/designer.md` | ラベル `重要` のあるタスク | ない |
| A93 | `common/agents/designer.md` | 入力と信頼の表 | ない |
| A94 | `common/agents/designer.md` | 設計との差を受けたとき | ない |
| A95 | `common/agents/designer.md` | 実装のフェーズ | ない |
| A96 | `common/agents/designer.md` | 成功の条件と確認の方法 | ない |
| A97 | `common/agents/designer.md` | 人間に確認するとき | ない |
| A98 | `common/agents/ci-monitor.md` | 題 | ない |
| A99 | `common/agents/ci-monitor.md` | 実行の始めの確認 | ない |
| A100 | `common/agents/ci-monitor.md` | 担当すること・しないこと | `common/monitor/squad-pr-watch` |
| A101 | `common/agents/ci-monitor.md` | 結果の出し方 | ない |
| A102 | `common/agents/dependabot-merger.md` | 題 | ない |
| A103 | `common/agents/dependabot-merger.md` | 実行の始めの確認 | ない |
| A104 | `common/agents/dependabot-merger.md` | 担当すること・しないこと | `common/monitor/squad-dependabot-merge`、`common/guard/gh` |
| A105 | `common/agents/dependabot-merger.md` | 人間に回すとき | `common/monitor/squad-dependabot-merge` |
| A106 | `common/agents/dependabot-merger.md` | 結果の出し方 | ない |
| A107 | `common/agents/usage-monitor.md` | 題 | ない |
| A108 | `common/agents/usage-monitor.md` | 実行の始めの確認 | ない |
| A109 | `common/agents/usage-monitor.md` | 担当すること・しないこと | `common/monitor/squad-usage-check`、`common/monitor/squad-usage-lib` |
| A110 | `common/agents/usage-monitor.md` | 結果の出し方 | ない |
| A111 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 題 | ない |
| A112 | `common/agents/claude-implementer.md` | 担当すること・しないこと | `common/monitor/squad-run-cut` |
| A113 | `common/agents/codex-implementer.md` | 担当すること・しないこと | ない |
| A114 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 受け取ったら最初に確認すること | `common/guard/gh`、`common/guard/pre-push` |
| A115 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 変えてよいもの | ない |
| A116 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 短い道の実装 | ない |
| A117 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | バグの再現のテスト | ない |
| A118 | `common/agents/claude-implementer.md` | push の前の照合 | ない |
| A119 | `common/agents/codex-implementer.md` | push の前の照合 | ない |
| A120 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 結果の出し方 | `common/monitor/squad-pr-link`、`common/monitor/squad-pr-link-lib`、`common/monitor/squad-pr-watch`、`common/guard/pre-push` |
| A121 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 結果の出し方（成功の条件の確認） | ない |
| A122 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 人間に確認するとき | ない |
| A123 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 題 | ない |
| A124 | `common/agents/claude-fixer.md` | 担当すること・しないこと | `common/monitor/squad-run-cut` |
| A125 | `common/agents/codex-fixer.md` | 担当すること・しないこと | ない |
| A126 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 受け取ったら最初に確認すること | `common/guard/gh`、`common/guard/pre-push` |
| A127 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 変えてよいもの | ない |
| A128 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき | ない |
| A129 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（手元で流す検証） | ない |
| A130 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（テストが落ちたとき） | ない |
| A131 | `common/agents/claude-fixer.md` | コンフリクトを解消するとき（見直し） | ない |
| A132 | `common/agents/codex-fixer.md` | コンフリクトを解消するとき（見直し） | ない |
| A133 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（コンフリクトを解消したときの報告） | ない |
| A134 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | push の前の設計との照合 | ない |
| A135 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 結果の出し方 | `common/guard/pre-push` |
| A136 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 結果の出し方（成功の条件の確認） | ない |
| A137 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 人間に確認するとき | ない |
| A138 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 題 | ない |
| A139 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 担当すること・しないこと | ない |
| A140 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 受け取ったら最初に確認すること | ない |
| A141 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 変えてよいもの | ない |
| A142 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A143 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 結果の出し方（診断で返すこと） | ない |
| A144 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 人間に確認するとき | ない |
| A145 | `common/agents/code-reviewer.md` | 題 | ない |
| A146 | `common/agents/code-reviewer.md` | 判断の原則 | ない |
| A147 | `common/agents/code-reviewer.md` | 担当すること・しないこと | ない |
| A148 | `common/agents/code-reviewer.md` | 受け取ったら最初に確認すること | `common/guard/gh` |
| A149 | `common/agents/code-reviewer.md` | 変えてよいもの | ない |
| A150 | `common/agents/code-reviewer.md` | 成功の条件と結果の確認 | ない |
| A151 | `common/agents/code-reviewer.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A152 | `common/agents/code-reviewer.md` | 人間に確認するとき | ない |
| A153 | `common/agents/ux-reviewer.md` | 題 | ない |
| A154 | `common/agents/ux-reviewer.md` | 担当すること・しないこと | ない |
| A155 | `common/agents/ux-reviewer.md` | 受け取ったら最初に確認すること | `common/guard/gh` |
| A156 | `common/agents/ux-reviewer.md` | スクショを読むとき | ない |
| A157 | `common/agents/ux-reviewer.md` | 変えてよいもの | ない |
| A158 | `common/agents/ux-reviewer.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A159 | `common/agents/ux-reviewer.md` | 人間に確認するとき | ない |
| A160 | `common/agents/security-reviewer.md` | 題 | ない |
| A161 | `common/agents/security-reviewer.md` | 担当すること・しないこと | ない |
| A162 | `common/agents/security-reviewer.md` | 受け取ったら最初に確認すること | `common/guard/gh` |
| A163 | `common/agents/security-reviewer.md` | 設計の見直しを頼まれたとき | ない |
| A164 | `common/agents/security-reviewer.md` | 依存の監査を頼まれたとき | ない |
| A165 | `common/agents/security-reviewer.md` | 変えてよいもの | ない |
| A166 | `common/agents/security-reviewer.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A167 | `common/agents/security-reviewer.md` | 人間に確認するとき | ない |
| A168 | `common/agents/performance-reviewer.md` | 題 | ない |
| A169 | `common/agents/performance-reviewer.md` | 担当すること・しないこと | ない |
| A170 | `common/agents/performance-reviewer.md` | 受け取ったら最初に確認すること | `common/guard/gh` |
| A171 | `common/agents/performance-reviewer.md` | 変えてよいもの | ない |
| A172 | `common/agents/performance-reviewer.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A173 | `common/agents/performance-reviewer.md` | 人間に確認するとき | ない |
| A174 | `common/agents/qa.md` | 題 | ない |
| A175 | `common/agents/qa.md` | 担当すること・しないこと | ない |
| A176 | `common/agents/qa.md` | 受け取ったら最初に確認すること | `common/guard/gh` |
| A177 | `common/agents/qa.md` | スクショを読むとき | ない |
| A178 | `common/agents/qa.md` | 変えてよいもの | ない |
| A179 | `common/agents/qa.md` | 結果の出し方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| A180 | `common/agents/qa.md` | 人間に確認するとき | ない |

## 共通スキルの対応表

共通スキルは、`common/skills/squad-handoff/` の `SKILL.md` と、`references/` のうちリーダー用でない 8 件と、`leader-` の参照 21 件のすべてを並べる。書き方は文書の対応表と同じで、行の番号の頭は `S` にする。

| 行 | ファイル | 節 | 仕組み |
| --- | --- | --- | --- |
| S01 | `common/skills/squad-handoff/SKILL.md` | 題 | ない |
| S02 | `common/skills/squad-handoff/SKILL.md` | このプロジェクトの値を使う | `common/guard/gh`、`common/guard/pre-push` |
| S03 | `common/skills/squad-handoff/SKILL.md` | タスクのコメントを書く | `common/guard/stop` |
| S04 | `common/skills/squad-handoff/SKILL.md` | 引き継ぐとき | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S05 | `common/skills/squad-handoff/SKILL.md` | 人間を呼んで止まるとき | ない |
| S06 | `common/skills/squad-handoff/SKILL.md` | 場面と参照の索引 | ない |
| S07 | `common/skills/squad-handoff/SKILL.md` | 実行の始めの確認 | ない |
| S08 | `common/skills/squad-handoff/SKILL.md` | 書き込んでよいリポジトリ | `common/guard/gh`、`common/guard/git-credential`、`common/guard/git-ssh`、`common/guard/pre-push` |
| S09 | `common/skills/squad-handoff/SKILL.md` | タスクの状態と担当 | ない |
| S10 | `common/skills/squad-handoff/SKILL.md` | 呼ぶ人間 | ない |
| S11 | `common/skills/squad-handoff/SKILL.md` | 本文の書き方 | ない |
| S12 | `common/skills/squad-handoff/SKILL.md` | 本文の書き方（言い回し） | ない |
| S13 | `common/skills/squad-handoff/SKILL.md` | 読み方 | ない |
| S14 | `common/skills/squad-handoff/references/human-ops.md` | 呼ぶ人間: 持ち主とオーナー、担当からたどる | ない |
| S15 | `common/skills/squad-handoff/references/human-ops.md` | 人間に操作を頼む前に | `common/guard/gh`、`common/guard/pre-tool-use` |
| S16 | `common/skills/squad-handoff/references/human-ops.md` | 更新を知らされたときに照合する | ない |
| S17 | `common/skills/squad-handoff/references/missing-fill.md` | 記入が足りずに止まるとき | ない |
| S18 | `common/skills/squad-handoff/references/missing-fill.md` | 記入のタスクを探す | ない |
| S19 | `common/skills/squad-handoff/references/missing-fill.md` | 未記入の報告を返す | `common/monitor/squad-review-next` |
| S20 | `common/skills/squad-handoff/references/missing-fill.md` | リーダーが報告を受けたとき | ない |
| S21 | `common/skills/squad-handoff/references/new-task.md` | 新しいタスクを作るとき | ない |
| S22 | `common/skills/squad-handoff/references/new-task.md` | サブエージェントに分けるとき | ない |
| S23 | `common/skills/squad-handoff/references/pr.md` | PR を作る・実装を積む | `common/monitor/squad-pr-link`、`common/monitor/squad-pr-link-lib`、`common/monitor/squad-pr-watch`、`common/guard/gh` |
| S24 | `common/skills/squad-handoff/references/pr.md` | PR の本文の置き場所と順序 | ない |
| S25 | `common/skills/squad-handoff/references/pr.md` | 設計文書の決まっていないこと | ない |
| S26 | `common/skills/squad-handoff/references/pr.md` | PR にレビューやテストの結果を書く | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S27 | `common/skills/squad-handoff/references/pr.md` | PR の状態を書く | `common/monitor/squad-pr-watch` |
| S28 | `common/skills/squad-handoff/references/pr.md` | 画像を載せる | ない |
| S29 | `common/skills/squad-handoff/references/repo-target.md` | タスクの作業先を決める | `common/guard/gh`、`common/guard/pre-push` |
| S30 | `common/skills/squad-handoff/references/review-reply.md` | レビューと E2E の返事を返す | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S31 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り | `common/monitor/squad-run-cut`、`common/monitor/squad-run-cut-values` |
| S32 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切るかを決める） | `common/monitor/squad-run-cut`、`common/monitor/squad-run-cut-values` |
| S33 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切るとき） | `common/monitor/squad-run-cut`、`common/monitor/squad-run-cut-values` |
| S34 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切りの続きで起きたとき） | `common/monitor/squad-run-cut` |
| S35 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型 | ない |
| S36 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型（共通の項目名） | ない |
| S37 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型（タスクの本文） | ない |
| S38 | `common/skills/squad-handoff/references/leader-design-diff.md` | 題 | ない |
| S39 | `common/skills/squad-handoff/references/leader-dispatch.md` | 題 | ない |
| S40 | `common/skills/squad-handoff/references/leader-fix-request.md` | 題 | ない |
| S41 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 題 | ない |
| S42 | `common/skills/squad-handoff/references/leader-pr-link.md` | 題 | ない |
| S43 | `common/skills/squad-handoff/references/leader-pr-merge.md` | 題 | ない |
| S44 | `common/skills/squad-handoff/references/leader-principal-design.md` | 題 | ない |
| S45 | `common/skills/squad-handoff/references/leader-principal-diagnose.md` | 題 | ない |
| S46 | `common/skills/squad-handoff/references/leader-principal-final.md` | 題 | ない |
| S47 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 題 | ない |
| S48 | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 題 | ない |
| S49 | `common/skills/squad-handoff/references/leader-design-diff.md` | 設計との差の扱い | ない |
| S50 | `common/skills/squad-handoff/references/leader-design-diff.md` | 設計との差の受け渡し | ない |
| S51 | `common/skills/squad-handoff/references/leader-dispatch.md` | 回し先と使用率 | `common/monitor/squad-dispatch-pick`、`common/monitor/squad-usage-wait`、`common/monitor/squad-run-cut` |
| S52 | `common/skills/squad-handoff/references/leader-dispatch.md` | 役の選び方 | `common/monitor/squad-usage-wait`、`common/monitor/squad-dispatch-pick` |
| S53 | `common/skills/squad-handoff/references/leader-dispatch.md` | 使用率の待ちの起こしで起きたとき | `common/monitor/squad-usage-wait` |
| S54 | `common/skills/squad-handoff/references/leader-dispatch.md` | 使用率の待ちで人間が答えたとき | `common/monitor/squad-usage-wait` |
| S55 | `common/skills/squad-handoff/references/leader-dispatch.md` | `decide` が人間を呼んだ回の続き | `common/monitor/squad-review-next`、`common/monitor/squad-usage-wait` |
| S56 | `common/skills/squad-handoff/references/leader-fix-request.md` | 自動の依頼の数え方 | `common/monitor/squad-review-next` |
| S57 | `common/skills/squad-handoff/references/leader-fix-request.md` | 修正の依頼の前に確認する順 | `common/monitor/squad-review-next` |
| S58 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 紐付いていない PR のその場の確認 | `common/monitor/squad-pr-watch` |
| S59 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 紐付いていない PR を受け取ったときの知らせ | ない |
| S60 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 起きたときの確認 | `common/monitor/squad-pr-watch` |
| S61 | `common/skills/squad-handoff/references/leader-pr-ci.md` | CI | `common/monitor/squad-pr-watch` |
| S62 | `common/skills/squad-handoff/references/leader-pr-ci.md` | CI（CI の待ち） | `common/monitor/squad-pr-watch` |
| S63 | `common/skills/squad-handoff/references/leader-pr-link.md` | PR の紐付けの確認 | `common/monitor/squad-pr-watch` |
| S64 | `common/skills/squad-handoff/references/leader-pr-link.md` | 食い違いの知らせで起きたとき | `common/monitor/squad-pr-watch` |
| S65 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認 | `common/monitor/squad-review-next`、`common/monitor/squad-pr-watch` |
| S66 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（head の照合の表） | `common/monitor/squad-review-next` |
| S67 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（手で書くマージの依頼の行） | `common/monitor/squad-review-next` |
| S68 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（decide が流すマージの前の確認） | `common/monitor/squad-review-next`、`common/monitor/squad-pr-watch` |
| S69 | `common/skills/squad-handoff/references/leader-pr-merge.md` | コンフリクトの状態の確認 | `common/monitor/squad-pr-watch` |
| S70 | `common/skills/squad-handoff/references/leader-pr-merge.md` | 規則の入れ直し | `common/monitor/squad-pr-watch` |
| S71 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージ待ちの定期確認で起きたとき | `common/monitor/squad-pr-watch` |
| S72 | `common/skills/squad-handoff/references/leader-pr-merge.md` | 人間を呼ぶコメントに添える行 | `common/monitor/squad-pr-watch` |
| S73 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（要件の見直し） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S74 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の見直し） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S75 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の役がない構成の設計の見直し） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S76 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（手戻りの見直しと重なるとき） | `common/monitor/squad-review-next` |
| S77 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の役がない構成の設計の直し） | ない |
| S78 | `common/skills/squad-handoff/references/leader-principal-diagnose.md` | 診断を頼む | `common/monitor/squad-review-next`、`common/monitor/squad-usage-wait` |
| S79 | `common/skills/squad-handoff/references/leader-principal-final.md` | 設計と PR の見直しと最終レビュー（設計と PR の見直し） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S80 | `common/skills/squad-handoff/references/leader-principal-final.md` | 設計と PR の見直しと最終レビュー（最終レビュー） | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S81 | `common/skills/squad-handoff/references/leader-principal-final.md` | security-reviewer への依頼 | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S82 | `common/skills/squad-handoff/references/leader-principal-final.md` | 2 つの役の結果の扱い | ない |
| S83 | `common/skills/squad-handoff/references/leader-principal-final.md` | 見る範囲 | `common/monitor/squad-review-next` |
| S84 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役を呼ぶところ | `common/monitor/squad-review-next` |
| S85 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 返事の待ち方 | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| S86 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方 | `common/monitor/squad-usage-wait`、`common/monitor/squad-dispatch-pick` |
| S87 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方（実装した系統の決め方） | ない |
| S88 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方（pick の結果） | `common/monitor/squad-usage-wait` |
| S89 | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 承認し直しと見せ直し | ない |
| S90 | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 見せ直し | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S91 | `common/skills/squad-handoff/references/leader-principal.md` | 題 | ない |
| S92 | `common/skills/squad-handoff/references/leader-repeat.md` | 題 | ない |
| S93 | `common/skills/squad-handoff/references/leader-request.md` | 題 | ない |
| S94 | `common/skills/squad-handoff/references/leader-review-reply.md` | 題 | ない |
| S95 | `common/skills/squad-handoff/references/leader-review-request.md` | 題 | ない |
| S96 | `common/skills/squad-handoff/references/leader-review-stuck.md` | 題 | ない |
| S97 | `common/skills/squad-handoff/references/leader-run-cut.md` | 題 | ない |
| S98 | `common/skills/squad-handoff/references/leader-run-status.md` | 題 | ない |
| S99 | `common/skills/squad-handoff/references/leader-run-stop.md` | 題 | ない |
| S100 | `common/skills/squad-handoff/references/leader-run-wake.md` | 題 | ない |
| S101 | `common/skills/squad-handoff/references/leader-principal.md` | 重要のマークと最上位の役 | ない |
| S102 | `common/skills/squad-handoff/references/leader-principal.md` | 判断する時機 | `common/monitor/squad-review-next` |
| S103 | `common/skills/squad-handoff/references/leader-principal.md` | 重要のマークの記録 | `common/monitor/squad-review-next` |
| S104 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し | ない |
| S105 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（合図と時機） | `common/monitor/squad-review-next` |
| S106 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（頼むかの判定） | ない |
| S107 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（記録の行と結果の扱い） | `common/monitor/squad-review-next` |
| S108 | `common/skills/squad-handoff/references/leader-principal.md` | 修正の依頼の数え方 | `common/monitor/squad-review-next` |
| S109 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき | ない |
| S110 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（診断に入る条件） | ない |
| S111 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（用語） | ない |
| S112 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ誤りが続くとき） | ない |
| S113 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ誤りの対象） | ない |
| S114 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（数え方の行） | `common/monitor/squad-review-next` |
| S115 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（診断の検証待ち） | ない |
| S116 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ部品に指摘が続くとき） | `common/monitor/squad-review-next` |
| S117 | `common/skills/squad-handoff/references/leader-request.md` | 作業先を決める | ない |
| S118 | `common/skills/squad-handoff/references/leader-request.md` | 作業先を決める（複数のリポジトリにまたがる要望） | ない |
| S119 | `common/skills/squad-handoff/references/leader-request.md` | 要件と設計を進める | `common/monitor/squad-usage-wait` |
| S120 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道 | ない |
| S121 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（小さいタスクの基準） | ない |
| S122 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（同意の記録） | ない |
| S123 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（道の記録） | `common/monitor/squad-review-next` |
| S124 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（短い道の実装の依頼） | ない |
| S125 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（通常の道へ戻す） | `common/monitor/squad-review-next` |
| S126 | `common/skills/squad-handoff/references/leader-request.md` | フェーズを頼む | ない |
| S127 | `common/skills/squad-handoff/references/leader-request.md` | 依頼の書き方と受け渡し | ない |
| S128 | `common/skills/squad-handoff/references/leader-review-reply.md` | 返事で起きたとき | `common/monitor/squad-review-wait`、`common/monitor/squad-review-next` |
| S129 | `common/skills/squad-handoff/references/leader-review-request.md` | レビューと E2E の役がないとき | ない |
| S130 | `common/skills/squad-handoff/references/leader-review-request.md` | レビューと E2E の依頼 | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait`、`common/monitor/squad-pr-watch` |
| S131 | `common/skills/squad-handoff/references/leader-review-request.md` | 確認したコミットの照合 | `common/monitor/squad-review-next` |
| S132 | `common/skills/squad-handoff/references/leader-review-request.md` | 手で書く依頼の確認 | `common/monitor/squad-review-next`、`common/monitor/squad-review-wait` |
| S133 | `common/skills/squad-handoff/references/leader-review-request.md` | 他のきっかけで起きたとき | `common/monitor/squad-review-wait` |
| S134 | `common/skills/squad-handoff/references/leader-review-stuck.md` | `decide` が決められないときの理由 | `common/monitor/squad-review-next` |
| S135 | `common/skills/squad-handoff/references/leader-run-cut.md` | 状態を読む | `common/monitor/squad-run-cut` |
| S136 | `common/skills/squad-handoff/references/leader-run-cut.md` | 頼み直す | ない |
| S137 | `common/skills/squad-handoff/references/leader-run-cut.md` | 区切りの途中 | `common/monitor/squad-pr-watch` |
| S138 | `common/skills/squad-handoff/references/leader-run-status.md` | 実行の状態を確認して答える | ない |
| S139 | `common/skills/squad-handoff/references/leader-run-status.md` | 依頼の中身を変える追加をするとき | ない |
| S140 | `common/skills/squad-handoff/references/leader-run-stop.md` | 実行を止める | ない |
| S141 | `common/skills/squad-handoff/references/leader-run-stop.md` | 止めたあと | ない |
| S142 | `common/skills/squad-handoff/references/leader-run-wake.md` | 起きたときの確認 | ない |

## 手順でない節の一覧

説明や定義だけで、役や変える人に何もさせない節は、対応表に入れずここに並べる。

| ファイル | 節 | 理由 |
| --- | --- | --- |
| `AGENTS.md` | 構成 | ファイルの役割を並べた表で、読み手に何もさせない |
| `.agents/rules/tests.md` | 題 | 正本と参照先を示すだけである |
| `CONTRIBUTING.md` | 決まりの要約 | ほかの節の決まりを並べ直した要約である |
| `STYLE.md` | 題 | 検査とレビューの役割と節の書き方を説明する |
| `STYLE.md` | 言い回し | 言い回しの決まりが何を決めるかを説明する |
| `STYLE.md` | 決まりごとの例 | 直す前と直した後の例を並べる |
| `common/agents/orchestrator.md` | このスクワッドの役（役のメンション・有効な役の並び・CI の見張りの ID） | 役の有無で変わるメンションと ID を並べ、系統の有無を説明する |
| `common/agents/orchestrator.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/squad.md` | 流れ（実装・修正・最上位・観点ごとの役の名前） | 役の名前を並べるだけである |
| `common/squad.md` | 流れ（スクワッドの外の Dependabot の確認） | 別の指示に従うことを示すだけである |
| `common/squad.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/autopilots.md` | 週 1 回の依存ライブラリの脆弱性チェック（登録する値と説明） | 範囲・担当・実行・スケジュールと理由を定義する |
| `common/autopilots.md` | Dependabot の PR の週次の確認（登録する値と説明） | 範囲・担当・実行・スケジュールと理由を定義する |
| `common/autopilots.md` | 使用上限の見張り（登録する値と説明） | 範囲・担当・実行・スケジュールと使い方を定義する |
| `common/agents/planner.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/designer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/ci-monitor.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/dependabot-merger.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/usage-monitor.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/code-reviewer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/ux-reviewer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/security-reviewer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/performance-reviewer.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/agents/qa.md` | このプロジェクトの値 | 導入先ごとの値を並べるだけである |
| `common/skills/squad-handoff/references/human-ops.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/missing-fill.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/new-task.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/pr.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/repo-target.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/review-reply.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/run-cut.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/writing-forms.md` | 題 | 読む場面を示すだけである |
| `common/skills/squad-handoff/references/writing-forms.md` | 言い回しの見本 | 直す前と直した後の例を並べる |
| `common/skills/squad-handoff/references/writing-forms.md` | 引き継ぐときの見本 | 引き継ぎのコメントの例を並べる |
