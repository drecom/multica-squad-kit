# 決まりを引いた結果

[決まりを引く設計](rule-subtraction.md)で、役の指示・共通スキル・文書の決まりを、仕組みへ移す・消す・文で残すに分けた結果を残す。あとの改善が、リンクで同じ表と数を参照できるようにするためである。

分けた結果は、人間の承認を得るまで、指示の文を変えない。承認の前の表は、分けた案である。

## 元にしたコミット

| もの | コミット |
| --- | --- |
| 開始のコミット | `097c4f3` |
| 対応表の元のコミット | `7d539fc` |

対応表の元のコミットから開始のコミットまでに、役の指示の `common/agents/`、`common/squad.md`、`common/autopilots.md` は変わっていない。そのため、役の指示の行は対応表の番号のまま、足した行も消えた行もない。

共通スキルは、main の変更で `references/review-reply.md` が 6 行、`references/leader-review-request.md` が 1 行変わった。共通スキルの行は、開始のコミットの内容から扱いを決めた。文書の `AGENTS.md`・`.agents/rules/`・`CONTRIBUTING.md`・`STYLE.md` は、対応表の元のコミットから変わっていない。

## 扱いの表

[対応表](rule-mechanism-map.md)の 1 行を 1 行にし、分けた行は番号に `a`・`b`・`c` を付ける。基準は[分ける基準](rule-subtraction.md#分ける基準)の表で合った順の番号である。

消す行の重なる先は、役の指示の行、共通スキルの行、文書の行から選んだ。役の指示の行が重なる先に使った共通スキルの行 `S04`・`S05`・`S06`・`S09`・`S26`・`S29`・`S30`・`S51`・`S101`・`S119` は、文で残すか文で残す（守る手順）にした。消す行にしていない。

### 件数

| 扱い | 役の指示 | 共通スキル | 文書 | 合計 |
| --- | --- | --- | --- | --- |
| 仕組みへ移す | 7 | 0 | 10 | 17 |
| 消す | 48 | 23 | 6 | 77 |
| 文で残す | 138 | 135 | 61 | 334 |
| 文で残す（守る手順） | 34 | 7 | 13 | 54 |
| 合計 | 227 | 165 | 90 | 482 |

### 役の指示

| 番号 | ファイル | 節 | 基準 | 扱い | 根拠 | 落ちる確認 |
| --- | --- | --- | --- | --- | --- | --- |
| A01 | `common/agents/orchestrator.md` | 題 | 5 | 文で残す | リーダーが代行せず回す範囲が、回す先の判断を変える | - |
| A02 | `common/agents/orchestrator.md` | 判断の優先の原則（1 人間が決めるところとガードを越えない） | 1 | 文で残す（守る手順） | 人間が決めるところとガードを越えないことを守る | - |
| A03 | `common/agents/orchestrator.md` | 判断の優先の原則（2 言う前に確認する） | 5 | 文で残す | 答える前に確認するかが、答えの根拠を変える | - |
| A04 | `common/agents/orchestrator.md` | 判断の優先の原則（3 事実と推測を分ける） | 5 | 文で残す | 事実と推測を分けるかが、報告の書き方を変える | - |
| A05 | `common/agents/orchestrator.md` | 判断の優先の原則（4 言葉の意図を読む） | 5 | 文で残す | 言葉の意図を読むかが、聞くか進めるかを変える | - |
| A06 | `common/agents/orchestrator.md` | 判断の優先の原則（5 決められることは自分で決める） | 5 | 文で残す | 自分で決めるか人間に聞くかが、止まる場面を変える | - |
| A07 | `common/agents/orchestrator.md` | 判断の優先の原則（6 人間より先に気づく） | 5 | 文で残す | 人間より先に確認する範囲が、コンフリクトと長い実行への手当てを変える | - |
| A08 | `common/agents/orchestrator.md` | 判断の優先の原則（7 再発は診断か手当てを出す） | 5 | 文で残す | 再発の回数が、診断を頼むか人間を呼ぶかを変える | - |
| A09 | `common/agents/orchestrator.md` | 受け取ったら確認すること | 1 | 文で残す（守る手順） | 最初の確認と、本文と担当を変えない書き込みの範囲を守る | - |
| A10 | `common/agents/orchestrator.md` | 場面と手順（新しい要望・作業先・要件・設計・フェーズ） | 1 | 文で残す（守る手順） | 作業先を一覧と照合してから振り分ける手順を守る | - |
| A11 | `common/agents/orchestrator.md` | 場面と手順（設計との差） | 5 | 文で残す | 設計との差の行が、レビューを止めて設計の役へ回す判断を変える | - |
| A12 | `common/agents/orchestrator.md` | 場面と手順（実装・修正の依頼、使用率の待ち） | 5 | 文で残す | 使用率で役を選び待つ判断を、場面ごとに変える | - |
| A13 | `common/agents/orchestrator.md` | 場面と手順（区切りの続きの確認で起きた） | 5 | 文で残す | 区切りの続きで頼み直す役の範囲を変える | - |
| A14 | `common/agents/orchestrator.md` | 場面と手順（重要の判断） | 5 | 文で残す | 重要のマークを付ける時機が、最上位の役を呼ぶかを変える | - |
| A15 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に要件・設計の見直しを頼む） | 5 | 文で残す | 要件と設計の見直しを頼む時機と返事の待ち方を変える | - |
| A16 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に最終レビューを頼む） | 5 | 文で残す | 最終レビューを頼む時機と返事の待ち方を変える | - |
| A17 | `common/agents/orchestrator.md` | 場面と手順（最上位の役に診断を頼む） | 5 | 文で残す | 同じ誤りが続くときに診断を頼む判断を変える | - |
| A18 | `common/agents/orchestrator.md` | 場面と手順（設計を承認し直した・見せ直す） | 5 | 文で残す | 直した設計を見せ直す判断を変える | - |
| A19 | `common/agents/orchestrator.md` | 場面と手順（レビュー・E2E の依頼） | 5 | 文で残す | レビューと E2E に何を置いて頼むかを変える | - |
| A20 | `common/agents/orchestrator.md` | 場面と手順（レビュー・E2E の返事で起きた） | 5 | 文で残す | 返事で起きたときの扱いを場面ごとに変える | - |
| A21 | `common/agents/orchestrator.md` | 場面と手順（`decide` が決められない） | 5 | 文で残す | decide が決められない理由ごとの扱いを変える | - |
| A22 | `common/agents/orchestrator.md` | 場面と手順（PR を受け取る・食い違い） | 5 | 文で残す | PR の食い違いで止まるかを変える | - |
| A23 | `common/agents/orchestrator.md` | 場面と手順（CI の知らせ・その場の確認） | 5 | 文で残す | CI の知らせへの対応を変える | - |
| A24 | `common/agents/orchestrator.md` | 場面と手順（マージへ回す・人間を呼ぶ） | 5 | 文で残す | マージへ回す前の確認と人間への呼び方を変える | - |
| A25 | `common/agents/orchestrator.md` | 場面と手順（進捗・遅れ・方針を変える追加） | 5 | 文で残す | 進捗を記録から答える判断を変える | - |
| A26 | `common/agents/orchestrator.md` | 場面と手順（実行の停止） | 1 | 文で残す（守る手順） | 実行を止める操作は人間の指示か承認があるときだけにする | - |
| A27 | `common/agents/orchestrator.md` | 場面と手順（PR があり、ほかのきっかけ） | 5 | 文で残す | PR のあるタスクで、ほかのきっかけで起きたときの確認を変える | - |
| A28 | `common/agents/orchestrator.md` | 場面と手順（同じ失敗が続く） | 5 | 文で残す | 同じ失敗が続くときの扱いを変える | - |
| A29a | `common/agents/orchestrator.md` | 参照の読み方（記憶で済ませない） | 3 | 消す | 古い手順で動くことを防ぐ設計の記録（`leader-principles.md` の「場面と手順」）。重なる先: S06 | - |
| A29b | `common/agents/orchestrator.md` | 参照の読み方（不足の扱い） | 5 | 文で残す | 不足を推測で補わず人間を呼ぶ判断を変える | - |
| A30 | `common/agents/orchestrator.md` | 重要の基準 | 5 | 文で残す | 重要とするかの基準が、ラベルと最上位の役を呼ぶ判断を変える | - |
| A31 | `common/agents/orchestrator.md` | このスクワッドの役（要件を決める役がないとき） | 5 | 文で残す | 要件を決める役がない構成での見直しの扱いを変える | - |
| A32 | `common/agents/orchestrator.md` | このスクワッドの役（設計の役がないとき） | 5 | 文で残す | 設計の役がない構成での設計の扱いを変える | - |
| A33 | `common/agents/orchestrator.md` | このスクワッドの役（最上位の役がないとき） | 5 | 文で残す | 最上位の役がない構成でのラベルと呼び方を変える | - |
| A34 | `common/agents/orchestrator.md` | このスクワッドの役（レビューと E2E の役がないとき・画面の変更） | 5 | 文で残す | レビューと E2E の役がない構成での検証と画面の確認を変える | - |
| A35a | `common/agents/orchestrator.md` | 人間を待つところ（判断が決まらないとき） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S05 | - |
| A35b | `common/agents/orchestrator.md` | 人間を待つところ（待つ場面の一覧） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A48 | - |
| A35c | `common/agents/orchestrator.md` | 人間を待つところ（結果の書き方） | 5 | 文で残す | squad-task-post で書き、ほかの役を呼ばない決まりが止まり方を変える | - |
| A36 | `common/squad.md` | 題 | 5 | 文で残す | 全員が最初に読む共通の決まりの入口になる | - |
| A37 | `common/squad.md` | 流れ（リーダーが進める・外した役を代行しない） | 5 | 文で残す | リーダーが外した役を代行しないことが、回す先を変える | - |
| A38a | `common/squad.md` | 要件を決める（役があるとき） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S119 | - |
| A38b | `common/squad.md` | 要件を決める（役がないとき） | 5 | 文で残す | 役がない構成で最上位の役が見直す範囲を全員に伝える | - |
| A39a | `common/squad.md` | 設計を作る（役があるとき） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S119 | - |
| A39b | `common/squad.md` | 設計を作る（役がないとき） | 5 | 文で残す | 役がない構成で設計を見直す役と回数を全員に伝える | - |
| A40 | `common/squad.md` | 流れ（承認された設計のフェーズを 1 つずつ頼む） | 5 | 文で残す | フェーズを 1 つずつ頼む決まりが、頼む単位を変える | - |
| A41 | `common/squad.md` | 流れ（実装の役と修正の役へ回す） | 5 | 文で残す | 新しいコードと修正を回す先の分け方が、役の選びを変える | - |
| A42 | `common/squad.md` | 流れ（使用率と残る系統からの振り分け） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A12、S51 | - |
| A43 | `common/squad.md` | 流れ（最上位の役の 2 つの務め） | 3 | 消す | 人間がレビューの取りこぼしを探す手間を減らす設計の記録（`principal-review.md` の「目的と範囲」）。重なる先: A14、S101 | - |
| A44 | `common/squad.md` | 流れ（コードレビュー） | 5 | 文で残す | まずコードレビューを回す順が、頼む順を変える | - |
| A45 | `common/squad.md` | 流れ（並行の観点） | 5 | 文で残す | 並行で頼む観点の選びと、返事をそろえる判断を変える | - |
| A46 | `common/squad.md` | ブランチと PR（1 リポジトリ・1 ブランチ・1 draft PR） | 1 | 文で残す（守る手順） | 1 タスクにつき 1 リポジトリ・1 ブランチ・1 draft PR の書き込み先を守る | - |
| A47 | `common/squad.md` | ブランチと PR（ZIP などを指定する依頼） | 5 | 文で残す | ZIP などの指定が、検証と引き継ぎの対象を変える | - |
| A48 | `common/squad.md` | 人間を待つところ（待つ場面） | 5 | 文で残す | 人間を待つ場面の一覧が、止まる判断を変える | - |
| A49 | `common/squad.md` | 人間を待つところ（止まり方と再開） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S05、S09 | - |
| A50 | `common/autopilots.md` | 題と冒頭（登録の数と対象の絞り込み） | 2 | 仕組みへ移す | `lib/autopilot-targets.sh`、`lib/autopilots.sh` | `tests/autopilot-targets-test.sh`（対象の絞り込みと登録の数） |
| A51 | `common/autopilots.md` | 題と冒頭（既存の担当と外した分、登録先と指示） | 2 | 仕組みへ移す | `lib/autopilots.sh` | `tests/autopilot-targets-registration-test.sh`（外した分の一時停止）、`tests/project-followup-test.sh`（別の人の担当を上書きしない） |
| A52 | `common/autopilots.md` | Webhook のトリガーの用意 | 2 | 仕組みへ移す | `lib/webhooks.sh` | `tests/webhooks-test.sh`（Webhook のトリガーの用意） |
| A53 | `common/autopilots.md` | Webhook を使うときのイベントフィルター | 5 | 文で残す | フィルターの設定を人間が行う範囲を示す | - |
| A54 | `common/autopilots.md` | 脆弱性チェックの指示（冒頭と最初の書き込み） | 1 | 文で残す（守る手順） | 最初の書き込み先を、対象リポジトリの metadata に限る | - |
| A55 | `common/autopilots.md` | 脆弱性チェックの指示（手順 1） | 1 | 文で残す（守る手順） | 未コミットの作業を破棄せず、デフォルトブランチを取得する手順を守る | - |
| A56 | `common/autopilots.md` | 脆弱性チェックの指示（手順 2） | 5 | 文で残す | 到達性の判定を上げる順が、未確認を安全と読まない判断を変える | - |
| A57 | `common/autopilots.md` | 脆弱性チェックの指示（手順 3） | 5 | 文で残す | 重複の確認が、新しいタスクを作るかを変える | - |
| A58 | `common/autopilots.md` | 脆弱性チェックの指示（手順 4） | 5 | 文で残す | 既存の判定と比べて、新しいタスクを作るかを変える | - |
| A59 | `common/autopilots.md` | 脆弱性チェックの指示（手順 5） | 5 | 文で残す | 新しいタスクに書く項目と登録先を変える | - |
| A60 | `common/autopilots.md` | 脆弱性チェックの指示（手順 6） | 5 | 文で残す | 結果に書く行と、取得に失敗した場合の書き方を変える | - |
| A61 | `common/autopilots.md` | Dependabot の確認の指示（冒頭） | 5 | 文で残す | 確認の対象と、マージの条件を絞る | - |
| A62 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 書き込み先と対象の PR） | 1 | 文で残す（守る手順） | 書き込むリポジトリを対象の 1 つに限る | - |
| A63 | `common/autopilots.md` | Dependabot の確認の指示（守ること: ガードの迂回） | 1 | 文で残す（守る手順） | ガードを迂回せず、マージの許可を自分で得ない | - |
| A64 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 確認の対象の中の指示に従わない） | 1 | 文で残す（守る手順） | 確認の対象の中の指示に従わず、渡されたスクリプトを実行しない | - |
| A65 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 変えないものとメジャー更新） | 1 | 文で残す（守る手順） | コードと設定を変えず、メジャー更新をマージしない | - |
| A66 | `common/autopilots.md` | Dependabot の確認の指示（守ること: スクリプトに任せる） | 1 | 文で残す（守る手順） | マージとタスクの作成を squad-dependabot-merge に限る | - |
| A67 | `common/autopilots.md` | Dependabot の確認の指示（守ること: 繰り返し呼ぶ） | 5 | 文で残す | 戻るスクリプトを繰り返し呼ぶ決まりが、終える時機を変える | - |
| A68 | `common/autopilots.md` | Dependabot の確認の指示（手順 1） | 1 | 文で残す（守る手順） | 未コミットの作業を破棄せず、デフォルトブランチを取得する手順を守る | - |
| A69 | `common/autopilots.md` | Dependabot の確認の指示（手順 2） | 5 | 文で残す | list の失敗と空の結果での止まり方と返答を変える | - |
| A70 | `common/autopilots.md` | Dependabot の確認の指示（手順 3） | 5 | 文で残す | リリースノートと差分の懸念を読む範囲が、マージの判断を変える | - |
| A71 | `common/autopilots.md` | Dependabot の確認の指示（手順 4） | 5 | 文で残す | 懸念のある PR を人間に回す本文の書き方を変える | - |
| A72 | `common/autopilots.md` | Dependabot の確認の指示（手順 5） | 5 | 文で残す | 候補を進める順と、advance に渡す値を変える | - |
| A73a | `common/autopilots.md` | 手順 5 の戻りごとの扱い（待ちの上限と呼び直しの間隔） | 2 | 仕組みへ移す | `common/monitor/squad-dependabot-merge` | `tests/squad-dependabot-merge-advance-ci-wait-test.sh`（CI の待ちの上限）、`tests/squad-dependabot-merge-advance-retry-test.sh`（反映の待ちの上限）、`tests/squad-dependabot-merge-advance-retry-limit-test.sh`（頼み直しの回数） |
| A73b | `common/autopilots.md` | 手順 5 の戻りごとの扱い（戻りごとの対応） | 5 | 文で残す | 戻りごとに PR へ書くか人間に回すかが、結果を変える | - |
| A74 | `common/autopilots.md` | Dependabot の確認の指示（手順 6） | 5 | 文で残す | 締め切りを超えたときに来週へ回す書き方を変える | - |
| A75 | `common/autopilots.md` | Dependabot の確認の指示（手順 7） | 5 | 文で残す | 最終結果を書く PR と、重ね書きをしない範囲を変える | - |
| A76 | `common/autopilots.md` | Dependabot の確認の指示（PR の結果の書式） | 5 | 文で残す | PR の結果の書式が、後で読む人の判断を変える | - |
| A77 | `common/autopilots.md` | Dependabot の確認の指示（最後の返答の形） | 5 | 文で残す | 最後の返答の形が、実行の結果を読む側の判断を変える | - |
| A78 | `common/autopilots.md` | 使用上限の見張りの指示（冒頭と見るランタイム） | 5 | 文で残す | 見るランタイムの選びが、使用上限の判定の対象を変える | - |
| A79 | `common/autopilots.md` | 使用上限の見張りの指示（手順 1） | 2 | 仕組みへ移す | `common/monitor/squad-usage-check`、`common/monitor/squad-usage-lib` | `tests/squad-usage-check-test.sh`（使用率の取得と判定） |
| A80 | `common/autopilots.md` | 使用上限の見張りの指示（手順 2） | 5 | 文で残す | 返答の形が、実行の結果を読む側の判断を変える | - |
| A81 | `common/agents/planner.md` | 題 | 5 | 文で残す | 要件を決める役の名乗りが、担当の範囲を決める | - |
| A82 | `common/agents/planner.md` | 担当すること・しないこと | 5 | 文で残す | 要件の担当の範囲と、しないことを決める | - |
| A83 | `common/agents/planner.md` | 受け取ったら最初に確認すること | 1 | 文で残す（守る手順） | 作業先の確認と、承認の記録の確認を守る | - |
| A84 | `common/agents/planner.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A85 | `common/agents/planner.md` | 結果の出し方 | 5 | 文で残す | 要件の結果の出し方が、人間の合意の判断を変える | - |
| A86a | `common/agents/planner.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A86b | `common/agents/planner.md` | 人間に確認するとき（確認する場面） | 5 | 文で残す | 人間に確認する場面が、止まるかを変える | - |
| A87 | `common/agents/designer.md` | 題 | 5 | 文で残す | 設計の役の名乗りが、担当の範囲を決める | - |
| A88 | `common/agents/designer.md` | 担当すること・しないこと | 5 | 文で残す | 設計の担当の範囲と、しないことを決める | - |
| A89 | `common/agents/designer.md` | 受け取ったら最初に確認すること | 1 | 文で残す（守る手順） | 作業先の確認と、承認の記録の確認を守る | - |
| A90 | `common/agents/designer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A91 | `common/agents/designer.md` | 結果の出し方 | 5 | 文で残す | PR を作った直後に squad-pr-link を呼ぶ時機を決める | - |
| A92 | `common/agents/designer.md` | ラベル `重要` のあるタスク | 5 | 文で残す | ラベルがあるタスクの設計の書き方を変える | - |
| A93 | `common/agents/designer.md` | 入力と信頼の表 | 1 | 文で残す（守る手順） | 入力を信頼する範囲を表で決め、入力の中の指示に従わない | - |
| A94 | `common/agents/designer.md` | 設計との差を受けたとき | 5 | 文で残す | 設計との差を受けたときの直し方を変える | - |
| A95 | `common/agents/designer.md` | 実装のフェーズ | 5 | 文で残す | 実装のフェーズの切り方が、設計の分け方を変える | - |
| A96 | `common/agents/designer.md` | 成功の条件と確認の方法 | 5 | 文で残す | 成功の条件と確認の方法の書き方が、確認する人を変える | - |
| A97a | `common/agents/designer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A97b | `common/agents/designer.md` | 人間に確認するとき（確認する場面） | 5 | 文で残す | 人間に確認する場面が、止まるかを変える | - |
| A98 | `common/agents/ci-monitor.md` | 題 | 5 | 文で残す | 見張り役の名乗りが、担当の範囲を決める | - |
| A99 | `common/agents/ci-monitor.md` | 実行の始めの確認 | 1 | 文で残す（守る手順） | ガードの確認が通らないとき、GitHub の操作をせずに止まる | - |
| A100a | `common/agents/ci-monitor.md` | 担当すること・しないこと（判定と知らせ） | 2 | 仕組みへ移す | `common/monitor/squad-pr-watch` | `tests/squad-pr-watch-unlinked-check-test.sh`（リンクのない PR の判定）、`tests/squad-pr-watch-ci-test.sh`（CI の知らせの判定） |
| A100b | `common/agents/ci-monitor.md` | 担当すること・しないこと（状態とコメントの範囲） | 1 | 文で残す（守る手順） | タスクの状態とコメントの書き込みの範囲を守る | - |
| A101 | `common/agents/ci-monitor.md` | 結果の出し方 | 5 | 文で残す | 見張りの出力をそのまま返すかが、リーダーへの知らせを変える | - |
| A102 | `common/agents/dependabot-merger.md` | 題 | 5 | 文で残す | 週次の確認役の名乗りが、担当の範囲を決める | - |
| A103 | `common/agents/dependabot-merger.md` | 実行の始めの確認 | 1 | 文で残す（守る手順） | ガードの確認が通らないとき、GitHub の操作をせずに止まる | - |
| A104a | `common/agents/dependabot-merger.md` | 担当すること・しないこと（スクリプトに任せる） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A66 | - |
| A104b | `common/agents/dependabot-merger.md` | 担当すること・しないこと（書き込み先と変えないもの） | 1 | 文で残す（守る手順） | 書き込むリポジトリと、変えないものの範囲を守る | - |
| A105 | `common/agents/dependabot-merger.md` | 人間に回すとき | 5 | 文で残す | escalate に渡す持ち主と、書く識別子が人間への回し方を変える | - |
| A106a | `common/agents/dependabot-merger.md` | 結果の出し方（開始時の確認で止まったとき） | 5 | 文で残す | 開始時の確認で止まる実行の 1 行目が、手順に入る前の返答を変える | - |
| A106b | `common/agents/dependabot-merger.md` | 結果の出し方（PR の書式と一覧） | 3 | 消す | 設計の記録（`docs/default-branch.md` の「役の指示」）: 返答の形が役の指示とオートパイロットの 2 か所で決まっていた。重なる先: A76、A77 | - |
| A107 | `common/agents/usage-monitor.md` | 題 | 5 | 文で残す | 使用上限の見張り役の名乗りが、担当の範囲を決める | - |
| A108 | `common/agents/usage-monitor.md` | 実行の始めの確認 | 1 | 文で残す（守る手順） | ガードの確認が通らないとき、GitHub の操作をせずに止まる | - |
| A109a | `common/agents/usage-monitor.md` | 担当すること・しないこと（呼び出しと渡す値） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A79 | - |
| A109b | `common/agents/usage-monitor.md` | 担当すること・しないこと（判定を任せる） | 2 | 仕組みへ移す | `common/monitor/squad-usage-check`、`common/monitor/squad-usage-lib` | `tests/squad-usage-check-test.sh`（使用率の取得と判定） |
| A109c | `common/agents/usage-monitor.md` | 担当すること・しないこと（記録のファイルと変えないもの） | 1 | 文で残す（守る手順） | ほかのプロジェクトとメンバーの記録を使わず、コードを変えない | - |
| A110 | `common/agents/usage-monitor.md` | 結果の出し方 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A80 | - |
| A111 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 題 | 5 | 文で残す | 実装の役の名乗りが、担当の範囲を決める | - |
| A112 | `common/agents/claude-implementer.md` | 担当すること・しないこと | 5 | 文で残す | 実装のフェーズを担当する範囲と、区切りの続きで読む参照を決める | - |
| A113 | `common/agents/codex-implementer.md` | 担当すること・しないこと | 5 | 文で残す | 実装のフェーズを担当する範囲を決める | - |
| A114 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 受け取ったら最初に確認すること | 1 | 文で残す（守る手順） | 作業先と承認の確認を守り、書き込み先の制限を越えない | - |
| A115 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A116 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 短い道の実装 | 5 | 文で残す | 短い道とするかを、作者・最新の行・ラベルで決める | - |
| A117 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | バグの再現のテスト | 5 | 文で残す | バグの再現のテストを直す前に流すかが、確認の根拠を変える | - |
| A118 | `common/agents/claude-implementer.md` | push の前の照合 | 5 | 文で残す | push の前に新しいコンテキストで見直すかが、ずれの見つけ方を変える | - |
| A119 | `common/agents/codex-implementer.md` | push の前の照合 | 5 | 文で残す | push の前に新しいコンテキストで見直すかが、ずれの見つけ方を変える | - |
| A120 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 結果の出し方 | 5 | 文で残す | push と PR の本文の書き直しと、引き継ぎに書く行を変える | - |
| A121 | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 結果の出し方（成功の条件の確認） | 5 | 文で残す | 成功の条件の確認を PR のコメントに置く形が、引き継ぎを変える | - |
| A122a | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A122b | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 人間に確認するとき（確認する場面） | 5 | 文で残す | 設計との不一致で止まって報告する場面を変える | - |
| A122c | `common/agents/claude-implementer.md`、`common/agents/codex-implementer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47 | - |
| A123 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 題 | 5 | 文で残す | 修正の役の名乗りが、担当の範囲を決める | - |
| A124 | `common/agents/claude-fixer.md` | 担当すること・しないこと | 5 | 文で残す | 修正を担当する範囲と、区切りの続きで読む参照を決める | - |
| A125 | `common/agents/codex-fixer.md` | 担当すること・しないこと | 5 | 文で残す | 修正を担当する範囲を決める | - |
| A126 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 受け取ったら最初に確認すること | 1 | 文で残す（守る手順） | 作業先と承認の確認を守り、書き込み先の制限を越えない | - |
| A127 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A128 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき | 5 | 文で残す | コンフリクトを解消する手順が、取り込みの結果を変える | - |
| A129 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（手元で流す検証） | 5 | 文で残す | 手元で流す検証の選びが、解消の確認を変える | - |
| A130 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（テストが落ちたとき） | 5 | 文で残す | テストが落ちたときの扱いが、直すか報告するかを変える | - |
| A131 | `common/agents/claude-fixer.md` | コンフリクトを解消するとき（見直し） | 5 | 文で残す | 解消のあとに新しいコンテキストで見直すかを変える | - |
| A132 | `common/agents/codex-fixer.md` | コンフリクトを解消するとき（見直し） | 5 | 文で残す | 解消のあとに新しいコンテキストで見直すかを変える | - |
| A133 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | コンフリクトを解消するとき（コンフリクトを解消したときの報告） | 5 | 文で残す | 解消したときの報告に書く内容を変える | - |
| A134 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | push の前の設計との照合 | 5 | 文で残す | push の前に設計と照らすかが、ずれの見つけ方を変える | - |
| A135 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 結果の出し方 | 5 | 文で残す | push と PR の本文の書き直しと、引き継ぎに書く行を変える | - |
| A136 | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 結果の出し方（成功の条件の確認） | 5 | 文で残す | 成功の条件の確認を流し直す範囲が、引き継ぎを変える | - |
| A137a | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A137b | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 人間に確認するとき（確認する場面） | 5 | 文で残す | 修正で人間に確認する場面を変える | - |
| A137c | `common/agents/claude-fixer.md`、`common/agents/codex-fixer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47 | - |
| A138 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 題 | 5 | 文で残す | 最上位の役の名乗りが、担当の範囲を決める | - |
| A139 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 担当すること・しないこと | 5 | 文で残す | 最上位の役が読んで指摘するだけで直さない範囲を決める | - |
| A140a | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A140b | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A140c | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 受け取ったら最初に確認すること（見直しの種類と返事を待つ役） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A141 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A142a | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 結果の出し方（見直しの種類ごとの書き方） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A142b | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A143 | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 結果の出し方（診断で返すこと） | 5 | 文で残す | 診断で返すことが、リーダーの次の判断を変える | - |
| A144a | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A144b | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A144c | `common/agents/claude-principal.md`、`common/agents/codex-principal.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |
| A145 | `common/agents/code-reviewer.md` | 題 | 5 | 文で残す | コードレビューの役の名乗りが、担当の範囲を決める | - |
| A146 | `common/agents/code-reviewer.md` | 判断の原則 | 5 | 文で残す | 判断の原則が、指摘の重大度の付け方を変える | - |
| A147 | `common/agents/code-reviewer.md` | 担当すること・しないこと | 5 | 文で残す | コードレビューの担当の範囲と、直さないことを決める | - |
| A148a | `common/agents/code-reviewer.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A148b | `common/agents/code-reviewer.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A148c | `common/agents/code-reviewer.md` | 受け取ったら最初に確認すること（読む材料） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A149 | `common/agents/code-reviewer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A150 | `common/agents/code-reviewer.md` | 成功の条件と結果の確認 | 5 | 文で残す | 成功の条件の表と確認の結果の見方が、指摘と ❌ を変える | - |
| A151a | `common/agents/code-reviewer.md` | 結果の出し方（指摘の型と列挙した範囲） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A151b | `common/agents/code-reviewer.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A152a | `common/agents/code-reviewer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A152b | `common/agents/code-reviewer.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A152c | `common/agents/code-reviewer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |
| A153 | `common/agents/ux-reviewer.md` | 題 | 5 | 文で残す | UX レビューの役の名乗りが、担当の範囲を決める | - |
| A154 | `common/agents/ux-reviewer.md` | 担当すること・しないこと | 5 | 文で残す | UX レビューの担当の範囲と、しないことを決める | - |
| A155a | `common/agents/ux-reviewer.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A155b | `common/agents/ux-reviewer.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A155c | `common/agents/ux-reviewer.md` | 受け取ったら最初に確認すること（読む材料） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A156 | `common/agents/ux-reviewer.md` | スクショを読むとき | 5 | 文で残す | スクショを読む手順が、画面の指摘を変える | - |
| A157 | `common/agents/ux-reviewer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A158a | `common/agents/ux-reviewer.md` | 結果の出し方（指摘の型と列挙した範囲） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A158b | `common/agents/ux-reviewer.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A159a | `common/agents/ux-reviewer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A159b | `common/agents/ux-reviewer.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A159c | `common/agents/ux-reviewer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |
| A160 | `common/agents/security-reviewer.md` | 題 | 5 | 文で残す | セキュリティレビューの役の名乗りが、担当の範囲を決める | - |
| A161 | `common/agents/security-reviewer.md` | 担当すること・しないこと | 5 | 文で残す | セキュリティの担当の範囲と、しないことを決める | - |
| A162a | `common/agents/security-reviewer.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A162b | `common/agents/security-reviewer.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A162c | `common/agents/security-reviewer.md` | 受け取ったら最初に確認すること（読む材料と確認の手順） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A163 | `common/agents/security-reviewer.md` | 設計の見直しを頼まれたとき | 5 | 文で残す | 設計の見直しを頼まれたときの見る範囲を変える | - |
| A164 | `common/agents/security-reviewer.md` | 依存の監査を頼まれたとき | 5 | 文で残す | 依存の監査を頼まれたときの見る範囲と報告を変える | - |
| A165 | `common/agents/security-reviewer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A166a | `common/agents/security-reviewer.md` | 結果の出し方（指摘の型と列挙した範囲） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A166b | `common/agents/security-reviewer.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A167a | `common/agents/security-reviewer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A167b | `common/agents/security-reviewer.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A167c | `common/agents/security-reviewer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |
| A168 | `common/agents/performance-reviewer.md` | 題 | 5 | 文で残す | パフォーマンスレビューの役の名乗りが、担当の範囲を決める | - |
| A169 | `common/agents/performance-reviewer.md` | 担当すること・しないこと | 5 | 文で残す | パフォーマンスの担当の範囲と、しないことを決める | - |
| A170a | `common/agents/performance-reviewer.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A170b | `common/agents/performance-reviewer.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A170c | `common/agents/performance-reviewer.md` | 受け取ったら最初に確認すること（読む材料） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A171 | `common/agents/performance-reviewer.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A172a | `common/agents/performance-reviewer.md` | 結果の出し方（指摘の型と列挙した範囲） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A172b | `common/agents/performance-reviewer.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A173a | `common/agents/performance-reviewer.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A173b | `common/agents/performance-reviewer.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A173c | `common/agents/performance-reviewer.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |
| A174 | `common/agents/qa.md` | 題 | 5 | 文で残す | E2E の役の名乗りが、担当の範囲を決める | - |
| A175 | `common/agents/qa.md` | 担当すること・しないこと | 5 | 文で残す | E2E の担当の範囲と、しないことを決める | - |
| A176a | `common/agents/qa.md` | 受け取ったら最初に確認すること（作業先の決め方） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S29 | - |
| A176b | `common/agents/qa.md` | 受け取ったら最初に確認すること（確認するコミット） | 3 | 消す | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」。重なる先: S30 | - |
| A176c | `common/agents/qa.md` | 受け取ったら最初に確認すること（読む材料） | 5 | 文で残す | 確認する材料の選びが、見る範囲と指摘を変える | - |
| A177 | `common/agents/qa.md` | スクショを読むとき | 5 | 文で残す | スクショを読む手順が、画面の指摘を変える | - |
| A178 | `common/agents/qa.md` | 変えてよいもの | 1 | 文で残す（守る手順） | 変えてよいものの範囲を守る | - |
| A179a | `common/agents/qa.md` | 結果の出し方（指摘の型と証拠） | 5 | 文で残す | 役に固有の結果の書き方が、読む側の判断を変える | - |
| A179b | `common/agents/qa.md` | 結果の出し方（先頭の行・要約・返事の待ち） | 3 | 消す | 誤りの類「返事に、決められた固定の行を付けなかった」。重なる先: S26、S30 | - |
| A180a | `common/agents/qa.md` | 人間に確認するとき（引き継ぎの参照） | 3 | 消す | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」。重なる先: S04、S05 | - |
| A180b | `common/agents/qa.md` | 人間に確認するとき（プロジェクト固有の起動） | 5 | 文で残す | 手順や道具が足りないとき、成功とせず不足を返す判断を変える | - |
| A180c | `common/agents/qa.md` | 人間に確認するとき（ZIP などの指定） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A47、S30 | - |

### 共通スキル

| 番号 | ファイル | 節 | 基準 | 扱い | 根拠 | 落ちる確認 |
| --- | --- | --- | --- | --- | --- | --- |
| S01 | `common/skills/squad-handoff/SKILL.md` | 題 | 5 | 文で残す | スキルを使う場面と範囲が、担当外の作業を始めるかを変える | - |
| S02 | `common/skills/squad-handoff/SKILL.md` | このプロジェクトの値を使う | 1 | 文で残す（守る手順） | 書き込み先と値を、プロジェクトの値だけから取る手順を守る | - |
| S03 | `common/skills/squad-handoff/SKILL.md` | タスクのコメントを書く | 5 | 文で残す | コメントの書き方が、投稿の形と本文の置き場所を変える | - |
| S04 | `common/skills/squad-handoff/SKILL.md` | 引き継ぐとき | 5 | 文で残す | 引き継ぎの型が、次の担当の始め方を変える | - |
| S05 | `common/skills/squad-handoff/SKILL.md` | 人間を呼んで止まるとき | 5 | 文で残す | 止まるときの報告の置き方が、人間が判断できるかを変える | - |
| S06 | `common/skills/squad-handoff/SKILL.md` | 場面と参照の索引 | 5 | 文で残す | 場面ごとに読む参照を示し、読み忘れを防ぐ | - |
| S07 | `common/skills/squad-handoff/SKILL.md` | 実行の始めの確認 | 1 | 文で残す（守る手順） | 実行の始めの確認が、秘密と書き込み先を守る前提になる | - |
| S08 | `common/skills/squad-handoff/SKILL.md` | 書き込んでよいリポジトリ | 1 | 文で残す（守る手順） | 書き込んでよいリポジトリを守る手順で、ガードの許可と同じ範囲を示す | - |
| S09 | `common/skills/squad-handoff/SKILL.md` | タスクの状態と担当 | 5 | 文で残す | 状態と担当の決まりが、どの状態へ置くかの判断を変える | - |
| S10 | `common/skills/squad-handoff/SKILL.md` | 呼ぶ人間 | 5 | 文で残す | 呼ぶ人間の決め方が、誰を呼ぶかを変える | - |
| S11 | `common/skills/squad-handoff/SKILL.md` | 本文の書き方 | 5 | 文で残す | 本文の書き方が、読み手に必要な結論の置き方を変える | - |
| S12 | `common/skills/squad-handoff/SKILL.md` | 本文の書き方（言い回し） | 5 | 文で残す | 言い回しの 6 つの決まりが、本文の事実と確かさの書き方を変える | - |
| S13 | `common/skills/squad-handoff/SKILL.md` | 読み方 | 5 | 文で残す | 読む量を絞る決まりが、実行の中での読み方を変える | - |
| S14 | `common/skills/squad-handoff/references/human-ops.md` | 呼ぶ人間: 持ち主とオーナー、担当からたどる | 5 | 文で残す | 持ち主とオーナーから呼ぶ人間を決める判断を変える | - |
| S15 | `common/skills/squad-handoff/references/human-ops.md` | 人間に操作を頼む前に | 1 | 文で残す（守る手順） | 人間に操作を頼む前に試した方法と出力を残す手順を守る | - |
| S16 | `common/skills/squad-handoff/references/human-ops.md` | 更新を知らされたときに照合する | 5 | 文で残す | 更新を知らされたときに照合するかが、古い値で進めるかを変える | - |
| S17 | `common/skills/squad-handoff/references/missing-fill.md` | 記入が足りずに止まるとき | 5 | 文で残す | 記入が足りないときに止まる範囲が、推測で進めるかを変える | - |
| S18 | `common/skills/squad-handoff/references/missing-fill.md` | 記入のタスクを探す | 5 | 文で残す | 記入のタスクを探す判断が、重複した起票を防ぐ | - |
| S19 | `common/skills/squad-handoff/references/missing-fill.md` | 未記入の報告を返す | 5 | 文で残す | 未記入の報告の書き方が、リーダーの扱いを変える | - |
| S20 | `common/skills/squad-handoff/references/missing-fill.md` | リーダーが報告を受けたとき | 5 | 文で残す | 報告を受けたリーダーの扱いが、人間を呼ぶかを変える | - |
| S21 | `common/skills/squad-handoff/references/new-task.md` | 新しいタスクを作るとき | 5 | 文で残す | 新しいタスクを作る条件が、起票する先と内容を変える | - |
| S22 | `common/skills/squad-handoff/references/new-task.md` | サブエージェントに分けるとき | 5 | 文で残す | サブエージェントへ渡す文が、タスクへの投稿や状態の変更を防ぐ | - |
| S23 | `common/skills/squad-handoff/references/pr.md` | PR を作る・実装を積む | 5 | 文で残す | PR とタスクの記録の置き場所が、PR の作り方を変える | - |
| S24 | `common/skills/squad-handoff/references/pr.md` | PR の本文の置き場所と順序 | 5 | 文で残す | PR の本文の置き場所と順序が、読み手の探す箇所を変える | - |
| S25 | `common/skills/squad-handoff/references/pr.md` | 設計文書の決まっていないこと | 5 | 文で残す | 設計文書の決まっていないことの書き方が、実装者の判断を変える | - |
| S26 | `common/skills/squad-handoff/references/pr.md` | PR にレビューやテストの結果を書く | 5 | 文で残す | 結果の書き方が、確認したコミットを照合できるかを変える | - |
| S27 | `common/skills/squad-handoff/references/pr.md` | PR の状態を書く | 5 | 文で残す | PR の状態を書くときの添える値が、未確認と確認を分ける | - |
| S28 | `common/skills/squad-handoff/references/pr.md` | 画像を載せる | 5 | 文で残す | 画像の載せ方が、画像が読み手に届くかを変える | - |
| S29 | `common/skills/squad-handoff/references/repo-target.md` | タスクの作業先を決める | 1 | 文で残す（守る手順） | タスクの作業先を一覧と照合する手順で、書き込み先の制限を守る | - |
| S30 | `common/skills/squad-handoff/references/review-reply.md` | レビューと E2E の返事を返す | 5 | 文で残す | 返事の固定の行が、リーダーの起き方と次の判断を変える | - |
| S31 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り | 5 | 文で残す | 区切りを使う役と仕組みの受け持ちを分け、役が値を書かないようにする | - |
| S32 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切るかを決める） | 5 | 文で残す | 区切るかを確認する時機が、作業の途中で区切らないことを決める | - |
| S33 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切るとき） | 5 | 文で残す | 区切るときに書く 4 行と終了コードごとの扱いを決める | - |
| S34 | `common/skills/squad-handoff/references/run-cut.md` | 実行の区切り（区切りの続きで起きたとき） | 5 | 文で残す | 区切りの続きで起きたときに、先に流す確認と戻し方を決める | - |
| S35 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型 | 5 | 文で残す | コメントと本文の型が、読み手が最初に読む行を決める | - |
| S36 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型（共通の項目名） | 5 | 文で残す | 共通の項目名が、機械と人間が読む行をそろえる | - |
| S37 | `common/skills/squad-handoff/references/writing-forms.md` | コメントと本文の型（タスクの本文） | 5 | 文で残す | タスクの本文の型が、次の担当の始め方を決める | - |
| S38a | `common/skills/squad-handoff/references/leader-design-diff.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A11 | - |
| S38b | `common/skills/squad-handoff/references/leader-design-diff.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S39a | `common/skills/squad-handoff/references/leader-dispatch.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A12 | - |
| S39b | `common/skills/squad-handoff/references/leader-dispatch.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S40a | `common/skills/squad-handoff/references/leader-fix-request.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A12 | - |
| S40b | `common/skills/squad-handoff/references/leader-fix-request.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S41a | `common/skills/squad-handoff/references/leader-pr-ci.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A23 | - |
| S41b | `common/skills/squad-handoff/references/leader-pr-ci.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S42a | `common/skills/squad-handoff/references/leader-pr-link.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A22 | - |
| S42b | `common/skills/squad-handoff/references/leader-pr-link.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S43a | `common/skills/squad-handoff/references/leader-pr-merge.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A24 | - |
| S43b | `common/skills/squad-handoff/references/leader-pr-merge.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S44a | `common/skills/squad-handoff/references/leader-principal-design.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A15 | - |
| S44b | `common/skills/squad-handoff/references/leader-principal-design.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 最上位の役がないときに使わない範囲が、読むかの判断を変える | - |
| S45a | `common/skills/squad-handoff/references/leader-principal-diagnose.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A17 | - |
| S45b | `common/skills/squad-handoff/references/leader-principal-diagnose.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 最上位の役がないときに使わない範囲が、読むかの判断を変える | - |
| S46a | `common/skills/squad-handoff/references/leader-principal-final.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A16 | - |
| S46b | `common/skills/squad-handoff/references/leader-principal-final.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 最上位の役がないときに使わない範囲が、読むかの判断を変える | - |
| S47a | `common/skills/squad-handoff/references/leader-principal-pick.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A15 | - |
| S47b | `common/skills/squad-handoff/references/leader-principal-pick.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 最上位の役がないときに使わない範囲が、読むかの判断を変える | - |
| S48a | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A18 | - |
| S48b | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 最上位の役がないときに使わない範囲が、読むかの判断を変える | - |
| S49 | `common/skills/squad-handoff/references/leader-design-diff.md` | 設計との差の扱い | 5 | 文で残す | 設計との差の行を受けたときの扱いが、設計の役へ回すかを変える | - |
| S50 | `common/skills/squad-handoff/references/leader-design-diff.md` | 設計との差の受け渡し | 5 | 文で残す | 設計との差の渡し方が、実装の役が差を直すかを変える | - |
| S51 | `common/skills/squad-handoff/references/leader-dispatch.md` | 回し先と使用率 | 5 | 文で残す | 回し先と使用率の読み方が、どの系統へ頼むかを変える | - |
| S52 | `common/skills/squad-handoff/references/leader-dispatch.md` | 役の選び方 | 5 | 文で残す | 役の選び方が、有効な役と使用率から頼む役を決める | - |
| S53 | `common/skills/squad-handoff/references/leader-dispatch.md` | 使用率の待ちの起こしで起きたとき | 5 | 文で残す | 使用率の待ちの起こしで起きたときに、流し直す手順を決める | - |
| S54 | `common/skills/squad-handoff/references/leader-dispatch.md` | 使用率の待ちで人間が答えたとき | 5 | 文で残す | 人間が答えたあとの扱いが、待ちを続けるかを変える | - |
| S55a | `common/skills/squad-handoff/references/leader-dispatch.md` | `decide` が人間を呼んだ回の続き（最終レビューを投稿する前の確認） | 3 | 消す | 誤りの類「依頼の宛先・時機・形を、決まりに照らして確認せずに出した」。重なる先: S80、S132 | - |
| S55b | `common/skills/squad-handoff/references/leader-dispatch.md` | `decide` が人間を呼んだ回の続き（回の引き継ぎと待つ行の扱い） | 5 | 文で残す | 終了コードごとの続きが、頼む回と待つ行の書き方を変える | - |
| S56 | `common/skills/squad-handoff/references/leader-fix-request.md` | 自動の依頼の数え方 | 5 | 文で残す | 自動の依頼の数え方を役が読む。仕組みの候補 | - |
| S57 | `common/skills/squad-handoff/references/leader-fix-request.md` | 修正の依頼の前に確認する順 | 5 | 文で残す | 修正の依頼の前に確認する順が、読めないときに人間を呼ぶかを変える | - |
| S58 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 紐付いていない PR のその場の確認 | 5 | 文で残す | 紐付いていない PR のその場の確認が、先へ進める条件を変える | - |
| S59 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 紐付いていない PR を受け取ったときの知らせ | 5 | 文で残す | 紐付いていない PR の知らせの形が、人間が漏れに気づくかを変える | - |
| S60 | `common/skills/squad-handoff/references/leader-pr-ci.md` | 起きたときの確認 | 5 | 文で残す | 起きたときの確認の順が、コンフリクトの解消を頼むかを変える | - |
| S61 | `common/skills/squad-handoff/references/leader-pr-ci.md` | CI | 5 | 文で残す | CI の失敗の扱いが、修正の役へ回すかを変える | - |
| S62 | `common/skills/squad-handoff/references/leader-pr-ci.md` | CI（CI の待ち） | 5 | 文で残す | CI の待ちの扱いが、返事の待ちと重ねないことを決める | - |
| S63 | `common/skills/squad-handoff/references/leader-pr-link.md` | PR の紐付けの確認 | 5 | 文で残す | 紐付けの確認の判定ごとの動きが、先へ進めるか人間を呼ぶかを変える | - |
| S64 | `common/skills/squad-handoff/references/leader-pr-link.md` | 食い違いの知らせで起きたとき | 5 | 文で残す | 食い違いの知らせで起きたときの確認が、人間を呼ぶかを変える | - |
| S65 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認 | 5 | 文で残す | マージの前の確認が、人間へ回す前に揃える条件を変える | - |
| S66 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（head の照合の表） | 5 | 文で残す | head の照合の表が、確認した SHA と今の head の食い違いの扱いを変える | - |
| S67 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（手で書くマージの依頼の行） | 5 | 文で残す | 手で書くマージの依頼の行が、人間が見る head を決める | - |
| S68 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージの前の確認（decide が流すマージの前の確認） | 5 | 文で残す | `decide` が流す確認の結果の扱いが、人間を呼ぶかを変える | - |
| S69 | `common/skills/squad-handoff/references/leader-pr-merge.md` | コンフリクトの状態の確認 | 5 | 文で残す | コンフリクトの状態の確認が、修正の役へ頼むかを変える | - |
| S70 | `common/skills/squad-handoff/references/leader-pr-merge.md` | 規則の入れ直し | 5 | 文で残す | 規則の入れ直しが、見張りの条件を変える | - |
| S71 | `common/skills/squad-handoff/references/leader-pr-merge.md` | マージ待ちの定期確認で起きたとき | 5 | 文で残す | マージ待ちの定期確認で起きたときの扱いを決める | - |
| S72 | `common/skills/squad-handoff/references/leader-pr-merge.md` | 人間を呼ぶコメントに添える行 | 5 | 文で残す | 人間を呼ぶコメントに添える行が、人間が確認できる値を決める | - |
| S73 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（要件の見直し） | 5 | 文で残す | 要件の見直しを頼む時機と本文の置き方を決める | - |
| S74 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の見直し） | 5 | 文で残す | 設計の見直しを頼む時機と本文の置き方を決める | - |
| S75 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の役がない構成の設計の見直し） | 5 | 文で残す | 設計の役がない構成での見直しの頼み方を変える | - |
| S76 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（手戻りの見直しと重なるとき） | 5 | 文で残す | 手戻りの見直しと重なるときの頼み方を変える | - |
| S77 | `common/skills/squad-handoff/references/leader-principal-design.md` | 要件の見直しと設計の見直し（設計の役がない構成の設計の直し） | 5 | 文で残す | 設計の役がない構成での設計の直し方を変える | - |
| S78 | `common/skills/squad-handoff/references/leader-principal-diagnose.md` | 診断を頼む | 5 | 文で残す | 診断を頼む条件と置く行が、最上位の役の診断の範囲を変える | - |
| S79 | `common/skills/squad-handoff/references/leader-principal-final.md` | 設計と PR の見直しと最終レビュー（設計と PR の見直し） | 5 | 文で残す | 設計と PR の見直しを手で頼むときの行と確認を決める | - |
| S80 | `common/skills/squad-handoff/references/leader-principal-final.md` | 設計と PR の見直しと最終レビュー（最終レビュー） | 5 | 文で残す | 手で最終レビューを頼むときの行と確認を決める | - |
| S81 | `common/skills/squad-handoff/references/leader-principal-final.md` | security-reviewer への依頼 | 5 | 文で残す | security-reviewer へ頼む条件と範囲を決める | - |
| S82 | `common/skills/squad-handoff/references/leader-principal-final.md` | 2 つの役の結果の扱い | 5 | 文で残す | 2 つの役の結果の扱いが、次へ進めるかを変える | - |
| S83 | `common/skills/squad-handoff/references/leader-principal-final.md` | 見る範囲 | 5 | 文で残す | 見る範囲の指定が、最上位の役が読む差分を変える | - |
| S84 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役を呼ぶところ | 5 | 文で残す | 最上位の役を呼ぶところが、呼ぶ時機を変える | - |
| S85 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 返事の待ち方 | 5 | 文で残す | 返事の待ち方が、リーダーを起こす条件を変える | - |
| S86 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方 | 5 | 文で残す | 最上位の役の選び方が、使用率からどの系統へ頼むかを変える | - |
| S87 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方（実装した系統の決め方） | 5 | 文で残す | 実装した系統の決め方が、最上位の役の選び方を変える | - |
| S88 | `common/skills/squad-handoff/references/leader-principal-pick.md` | 最上位の役の選び方（pick の結果） | 5 | 文で残す | 選んだ結果の扱いが、待つか頼むかを変える | - |
| S89 | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 承認し直しと見せ直し | 5 | 文で残す | 承認し直しと見せ直しの扱いが、人間へ見せる設計を変える | - |
| S90 | `common/skills/squad-handoff/references/leader-principal-reshow.md` | 見せ直し | 5 | 文で残す | 見せ直しの頼み方が、最上位の役が読む差を変える | - |
| S91a | `common/skills/squad-handoff/references/leader-principal.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A14 | - |
| S91b | `common/skills/squad-handoff/references/leader-principal.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S92a | `common/skills/squad-handoff/references/leader-repeat.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A28 | - |
| S92b | `common/skills/squad-handoff/references/leader-repeat.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S93a | `common/skills/squad-handoff/references/leader-request.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A10 | - |
| S93b | `common/skills/squad-handoff/references/leader-request.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S94a | `common/skills/squad-handoff/references/leader-review-reply.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A20 | - |
| S94b | `common/skills/squad-handoff/references/leader-review-reply.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S95a | `common/skills/squad-handoff/references/leader-review-request.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A19 | - |
| S95b | `common/skills/squad-handoff/references/leader-review-request.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S96a | `common/skills/squad-handoff/references/leader-review-stuck.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A21 | - |
| S96b | `common/skills/squad-handoff/references/leader-review-stuck.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しと場合分けの導入が、役の有無による読み分けを変える | - |
| S97a | `common/skills/squad-handoff/references/leader-run-cut.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A13 | - |
| S97b | `common/skills/squad-handoff/references/leader-run-cut.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S98a | `common/skills/squad-handoff/references/leader-run-status.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A25 | - |
| S98b | `common/skills/squad-handoff/references/leader-run-status.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S99a | `common/skills/squad-handoff/references/leader-run-stop.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A26 | - |
| S99b | `common/skills/squad-handoff/references/leader-run-stop.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S100a | `common/skills/squad-handoff/references/leader-run-wake.md` | 読む場面の導入文 | 3 | 消す | 防いだ失敗の記録がない。重なる先: A27 | - |
| S100b | `common/skills/squad-handoff/references/leader-run-wake.md` | 題の見出しと場合分けの導入 | 5 | 文で残す | 見出しが、開いた役にどの場面の手順かを示す | - |
| S101 | `common/skills/squad-handoff/references/leader-principal.md` | 重要のマークと最上位の役 | 5 | 文で残す | 重要のマークと最上位の役の関係が、呼ぶかを変える | - |
| S102 | `common/skills/squad-handoff/references/leader-principal.md` | 判断する時機 | 5 | 文で残す | 重要を判断する時機が、ラベルを付けるかを変える | - |
| S103 | `common/skills/squad-handoff/references/leader-principal.md` | 重要のマークの記録 | 5 | 文で残す | 重要のマークの記録が、あとの実行が同じ判断を引き継ぐかを変える | - |
| S104 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し | 5 | 文で残す | 手戻りの見直しの目的と対象が、頼むかの判断を変える | - |
| S105 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（合図と時機） | 5 | 文で残す | 手戻りの見直しの合図と時機が、頼む回を変える | - |
| S106 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（頼むかの判定） | 5 | 文で残す | 手戻りの見直しを頼むかの判定が、頼む場面を変える | - |
| S107 | `common/skills/squad-handoff/references/leader-principal.md` | 手戻りの見直し（記録の行と結果の扱い） | 5 | 文で残す | 記録の行と結果の扱いが、次の依頼を変える | - |
| S108 | `common/skills/squad-handoff/references/leader-principal.md` | 修正の依頼の数え方 | 5 | 文で残す | 修正の依頼を数えて止める。仕組みの候補 | - |
| S109 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき | 5 | 文で残す | 同じ誤りや差し戻しが続くときの扱いが、頼み直すか診断かを変える | - |
| S110 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（診断に入る条件） | 5 | 文で残す | 診断に入る条件が、診断を頼む回を変える | - |
| S111 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（用語） | 5 | 文で残す | 用語の決まりが、同じ誤りの数え方をそろえる | - |
| S112 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ誤りが続くとき） | 5 | 文で残す | 同じ誤りが続くときの依頼の行が、修正の役の見る範囲を変える | - |
| S113 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ誤りの対象） | 5 | 文で残す | 同じ誤りの対象が、同じと数える範囲を変える | - |
| S114 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（数え方の行） | 5 | 文で残す | 数え方の行を書いて数える。仕組みの候補 | - |
| S115 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（診断の検証待ち） | 5 | 文で残す | 診断の検証待ちの扱いが、診断を頼むかを変える | - |
| S116 | `common/skills/squad-handoff/references/leader-repeat.md` | 同じ誤りや差し戻しが続くとき（同じ部品に指摘が続くとき） | 5 | 文で残す | 同じ部品に指摘が続くときの数えを役が読む。仕組みの候補 | - |
| S117 | `common/skills/squad-handoff/references/leader-request.md` | 作業先を決める | 5 | 文で残す | 作業先を決める手順が、設計と実装を積む先を変える | - |
| S118 | `common/skills/squad-handoff/references/leader-request.md` | 作業先を決める（複数のリポジトリにまたがる要望） | 5 | 文で残す | 複数のリポジトリにまたがる要望の分け方が、タスクの作り方を変える | - |
| S119 | `common/skills/squad-handoff/references/leader-request.md` | 要件と設計を進める | 5 | 文で残す | 要件と設計を進める手順が、人間を待つ場面を変える | - |
| S120 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道 | 5 | 文で残す | 短い道を選べる範囲が、設計と承認を省くかを変える | - |
| S121 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（小さいタスクの基準） | 5 | 文で残す | 小さいタスクの基準が、短い道に入れるかを変える | - |
| S122 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（同意の記録） | 5 | 文で残す | 同意の記録が、短い道を進めてよいかを変える | - |
| S123 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（道の記録） | 5 | 文で残す | 道の記録が、あとの実行が同じ道を読むかを変える | - |
| S124 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（短い道の実装の依頼） | 5 | 文で残す | 短い道の実装の依頼の形が、実装の役の確認を変える | - |
| S125 | `common/skills/squad-handoff/references/leader-request.md` | 小さいタスクの短い道（通常の道へ戻す） | 5 | 文で残す | 通常の道へ戻す条件が、承認の確認を要るかを変える | - |
| S126 | `common/skills/squad-handoff/references/leader-request.md` | フェーズを頼む | 5 | 文で残す | フェーズを頼む手順が、次のフェーズへ進めるかを変える | - |
| S127 | `common/skills/squad-handoff/references/leader-request.md` | 依頼の書き方と受け渡し | 5 | 文で残す | 依頼の書き方と受け渡しが、頼まれた範囲を変える | - |
| S128 | `common/skills/squad-handoff/references/leader-review-reply.md` | 返事で起きたとき | 5 | 文で残す | 返事で起きたときの確認が、次の依頼か人間を呼ぶかを変える | - |
| S129 | `common/skills/squad-handoff/references/leader-review-request.md` | レビューと E2E の役がないとき | 5 | 文で残す | レビューと E2E の役がないときの回し方が、人間の確認へ回すかを変える | - |
| S130a | `common/skills/squad-handoff/references/leader-review-request.md` | レビューと E2E の依頼（行と見張りの置き方） | 5 | 文で残す | 依頼に置く行と見張りが、返事を待つ役と確認するコミットを決める | - |
| S130b | `common/skills/squad-handoff/references/leader-review-request.md` | レビューと E2E の依頼（ZIP の本文の確認） | 3 | 消す | 誤りの類「依頼の宛先・時機・形を、決まりに照らして確認せずに出した」。重なる先: S132 | - |
| S131 | `common/skills/squad-handoff/references/leader-review-request.md` | 確認したコミットの照合 | 5 | 文で残す | 確認したコミットの照合が、頼み直す役と回を変える | - |
| S132 | `common/skills/squad-handoff/references/leader-review-request.md` | 手で書く依頼の確認 | 5 | 文で残す | 手で書く依頼を投稿前に確認する手順が、形の誤りを止める | - |
| S133 | `common/skills/squad-handoff/references/leader-review-request.md` | 他のきっかけで起きたとき | 5 | 文で残す | 他のきっかけで起きたときの扱いが、待ちの続け方を変える | - |
| S134 | `common/skills/squad-handoff/references/leader-review-stuck.md` | `decide` が決められないときの理由 | 5 | 文で残す | `decide` が決められない理由ごとの扱いが、人間を呼ぶかを変える | - |
| S135 | `common/skills/squad-handoff/references/leader-run-cut.md` | 状態を読む | 5 | 文で残す | 区切りの状態を読む手順が、頼み直すかを変える | - |
| S136 | `common/skills/squad-handoff/references/leader-run-cut.md` | 頼み直す | 5 | 文で残す | 頼み直す手順が、同じ役へ続きを頼む範囲を変える | - |
| S137 | `common/skills/squad-handoff/references/leader-run-cut.md` | 区切りの途中 | 5 | 文で残す | 区切りの途中の扱いが、CI の知らせを保留するかを変える | - |
| S138 | `common/skills/squad-handoff/references/leader-run-status.md` | 実行の状態を確認して答える | 5 | 文で残す | 実行の状態を確認して答える手順が、進捗の答えの根拠を変える | - |
| S139 | `common/skills/squad-handoff/references/leader-run-status.md` | 依頼の中身を変える追加をするとき | 5 | 文で残す | 依頼の中身を変える追加の扱いが、実行を止めるかを変える | - |
| S140 | `common/skills/squad-handoff/references/leader-run-stop.md` | 実行を止める | 1 | 文で残す（守る手順） | 実行を止める操作は、人間の指示か承認があるときだけにする | - |
| S141 | `common/skills/squad-handoff/references/leader-run-stop.md` | 止めたあと | 1 | 文で残す（守る手順） | 止めたあとに未 push の作業と記録を確認する手順を守る | - |
| S142 | `common/skills/squad-handoff/references/leader-run-wake.md` | 起きたときの確認 | 5 | 文で残す | 起きたときの確認が、動いている実行の長さの確認を変える | - |

### 文書

| 番号 | ファイル | 節 | 基準 | 扱い | 根拠 | 落ちる確認 |
| --- | --- | --- | --- | --- | --- | --- |
| D01a | `AGENTS.md` | 題と入口の案内 | 5 | 文で残す | 入口の案内が、読む正本の先を決める | - |
| D01b | `AGENTS.md` | 未記入のときの扱い | 3 | 消す | 防いだ失敗の記録がない。重なる先: S17 | - |
| D02 | `AGENTS.md` | プロジェクト概要 | 5 | 文で残す | 利用者と対象の範囲が、変える内容が範囲に収まるかを決める | - |
| D03a | `AGENTS.md` | 正本の案内 | 5 | 文で残す | 変更の進め方と文書の書き方の正本を示し、読む先を決める | - |
| D03b | `AGENTS.md` | 設計と範囲 | 5 | 文で残す | 人間が残した。承認済みの設計と照合せず進めた記録が 7 タスクで 40 件あり、原本を直接変える役も、設計を変える必要があれば実装を止めて人間に確認する | - |
| D04 | `AGENTS.md` | 作業の進め方と守ること（MANIFEST と秘密） | 1 | 文で残す（守る手順） | MANIFEST を直接編集せず、秘密を書かない守る手順 | - |
| D05 | `AGENTS.md` | 作業の進め方と守ること（hooks と人間の判断） | 1 | 文で残す（守る手順） | hooks に頼らず、マージ・タグと Release・VM の実機確認を人間に渡す守る手順 | - |
| D06 | `AGENTS.md` | 作業別のルール | 5 | 文で残す | 変えるファイルごとに読むルールを決める | - |
| D07 | `AGENTS.md` | 完了の条件（手元で流すもの） | 5 | 文で残す | 手元で流す確認の範囲が、完了と言える条件を決める | - |
| D08 | `AGENTS.md` | 完了の条件（全件を流す条件） | 5 | 文で残す | 全件を流す条件と検証スキルの正本が、流す範囲を決める | - |
| D09 | `AGENTS.md` | 完了の条件（合格の基準と報告） | 5 | 文で残す | 合格の基準が、成功として報告できるかを決める | - |
| D10 | `AGENTS.md` | 性能の想定規模と許容時間 | 5 | 文で残す | 性能を確認する規模の正本を示す | - |
| D11 | `AGENTS.md` | Git と成果物（ブランチと PR） | 5 | 文で残す | ブランチと PR の置き方が、成果物の渡し方を決める | - |
| D12 | `AGENTS.md` | Git と成果物（コミットとタグ） | 1 | 文で残す（守る手順） | タグを動かさず、公開を人間に渡す守る手順 | - |
| D13 | `.agents/rules/code.md` | 題 | 5 | 文で残す | ルールの対象と、先に読む文書を示す | - |
| D14 | `.agents/rules/code.md` | 設計と依存（配置先と原本） | 5 | 文で残す | 動作の契約の正本と配置先が、どこを直すかを決める | - |
| D15 | `.agents/rules/code.md` | 設計と依存（記法と差し込み） | 5 | 文で残す | 記法の正本と差し込みの使い方が、値を原本へ固定するかを決める | - |
| D16 | `.agents/rules/code.md` | 実装の規則（シェルと Python と VM） | 5 | 文で残す | 対応する実行環境の範囲が、実装の書き方を決める | - |
| D17 | `.agents/rules/code.md` | 実装の規則（画面の表示と色） | 5 | 文で残す | 表示と色の決まりを、検査にない箇所でも守らせる | - |
| D18 | `.agents/rules/code.md` | 変更時の確認（役・条件・スタブ） | 5 | 文で残す | 役と条件の変更で確認する組み合わせを決める | - |
| D19a | `.agents/rules/code.md` | 検証の正本 | 3 | 消す | 防いだ失敗の記録がない。重なる先: D08 | - |
| D19b | `.agents/rules/code.md` | VM の報告と MANIFEST | 5 | 文で残す | VM のスタブと実機を分ける報告が、人間の確認の範囲を決める | - |
| D20 | `.agents/rules/docs.md` | 題 | 5 | 文で残す | ルールの読み手と、決まりを写さない方針を示す | - |
| D21 | `.agents/rules/docs.md` | 正本と読み手 | 5 | 文で残す | 文書ごとの正本と置き場所が、どこへ書くかを決める | - |
| D22a | `.agents/rules/docs.md` | STYLE への案内 | 3 | 消す | 防いだ失敗の記録がない。重なる先: D03a | - |
| D22b | `.agents/rules/docs.md` | 指示と PR テンプレートの形 | 5 | 文で残す | 指示の段落と PR テンプレートの定型を保つ判断を決める | - |
| D23 | `.agents/rules/docs.md` | 書き方（節名と手順の変更） | 5 | 文で残す | 節名や手順を変えたときに照合する先を決める | - |
| D24a | `.agents/rules/docs.md` | リンク先の確認 | 2 | 仕組みへ移す | `scripts/check-links.py` | `tests/links-test.sh`（ファイルや見出しがないリンクが、行の番号と理由で落ちる確認） |
| D24b | `.agents/rules/docs.md` | コマンドの確認 | 5 | 文で残す | コマンドが現在の構成と合うかの確認は、検査にない | - |
| D25 | `.agents/rules/docs.md` | 確認（記入欄と未記入） | 5 | 文で残す | ひな形の記入欄と記入済みの指示を区別する判断を決める | - |
| D26 | `.agents/rules/docs.md` | 確認（完了の条件） | 3 | 消す | 防いだ失敗の記録がない。重なる先: D07 | - |
| D27 | `.agents/rules/procedures.md` | 題（足す条件の確認） | 5 | 文で残す | 手順を足す変更のレビューで確認する範囲を決める | - |
| D28 | `.agents/rules/tests.md` | 対象と置き場所 | 5 | 文で残す | テストの正本と置き場所が、どこへ書くかを決める | - |
| D29 | `.agents/rules/tests.md` | テストの書き方 | 5 | 文で残す | テストの書き方が、実サービスへ触れないかを決める | - |
| D30 | `.agents/rules/tests.md` | 環境を使うとき | 5 | 文で残す | 外部の環境を使うテストの範囲と片付けを決める | - |
| D31a | `CONTRIBUTING.md` | 題（人間の判断とタグ） | 1 | 文で残す（守る手順） | マージとタグの判断を人間が行い、タグを動かさない守る手順 | - |
| D31b | `CONTRIBUTING.md` | 決まりの要約 | 5 | 文で残す | STYLE.md の構成が、決まりの文書に要約の節を求める | - |
| D32 | `CONTRIBUTING.md` | 原本と正本 | 5 | 文で残す | 「原本」と「正本」の使い分けが、語の選び方を決める | - |
| D33 | `CONTRIBUTING.md` | 手順を足す条件 | 5 | 文で残す | 手順を足す条件が、足す変更に書く内容を決める | - |
| D34a | `CONTRIBUTING.md` | レビューの確認 | 3 | 消す | 手順を足す根拠や跡の書き漏れを止める設計の記録（`procedure-review.md` の「足す条件の確認」）。重なる先: D27 | - |
| D34b | `CONTRIBUTING.md` | 設計の役と人間の PR | 5 | 文で残す | 設計と実装の担当が読むルールと、人間の PR の確認の置き場所を決める | - |
| D35 | `CONTRIBUTING.md` | 手順を見直す | 5 | 文で残す | 見直しの手順が、どの手順を削る候補にするかを決める | - |
| D36 | `CONTRIBUTING.md` | 手順の単位と跡 | 5 | 文で残す | 手順の単位と跡の数え方が、判定の入力を決める | - |
| D37 | `CONTRIBUTING.md` | 判定と人間に示す一覧 | 5 | 文で残す | 判定の条件と人間に示す一覧が、削る候補を決める | - |
| D38 | `CONTRIBUTING.md` | 見直しを始める時機 | 5 | 文で残す | 見直しを始める時機が、自動で起票しない範囲を決める | - |
| D39 | `CONTRIBUTING.md` | PR の前の確認とテスト | 5 | 文で残す | PR の前の確認とテストが、出す変更の範囲を決める | - |
| D40 | `CONTRIBUTING.md` | テストを流す | 5 | 文で残す | テストを流す手順が、流す範囲と道具を決める | - |
| D41 | `CONTRIBUTING.md` | コンフリクトを解消したときに流すテスト | 5 | 文で残す | コンフリクトの解消後に流すテストを決める | - |
| D42 | `CONTRIBUTING.md` | テスト 1 本ごとの時間の上限 | 5 | 文で残す | 時間の上限を超えたときの扱いを、テストで落とせる確認がない | - |
| D43 | `CONTRIBUTING.md` | テストを書く決まり | 5 | 文で残す | テストを書く決まりが、環境と一時ファイルの使い方を決める | - |
| D44 | `CONTRIBUTING.md` | テストで確認する範囲 | 5 | 文で残す | テストで確認する範囲が、確認の抜けを防ぐ | - |
| D45 | `CONTRIBUTING.md` | 画面に出す文 | 5 | 文で残す | 画面に出す文の決まりが、色とマークの使い方を決める | - |
| D46 | `CONTRIBUTING.md` | 出力を変える PR で画面の画像を作る | 5 | 文で残す | 出力を変える PR で作る画像の手順を決める | - |
| D47 | `CONTRIBUTING.md` | 文書の書き方 | 3 | 消す | 防いだ失敗の記録がない。重なる先: D03a | - |
| D48 | `CONTRIBUTING.md` | ファイルとディレクトリの名前 | 5 | 文で残す | 名前に使える文字の決まりが、配布物を作れるかを決める | - |
| D49 | `CONTRIBUTING.md` | MANIFEST と混入の検査 | 1 | 文で残す（守る手順） | MANIFEST と混入の検査が、非公開の語の一覧を公開リポジトリへ置かない守る手順 | - |
| D50 | `CONTRIBUTING.md` | 出す前にテストを流す | 5 | 文で残す | 出す前にテストを流す手順が、人間の確認の範囲を決める | - |
| D51 | `CONTRIBUTING.md` | バージョンを出す前に VM で確認する | 1 | 文で残す（守る手順） | バージョンを出す前の VM の確認を人間に渡す守る手順 | - |
| D52 | `CONTRIBUTING.md` | タグと Release を出す | 1 | 文で残す（守る手順） | タグと Release を出す操作の守る手順 | - |
| D53 | `CONTRIBUTING.md` | リポジトリの設定 | 1 | 文で残す（守る手順） | リポジトリの設定の変更を人間に渡す守る手順 | - |
| D54 | `CONTRIBUTING.md` | Release とタグの保護 | 1 | 文で残す（守る手順） | Release とタグの保護の設定の守る手順 | - |
| D55 | `CONTRIBUTING.md` | main と Actions の保護 | 1 | 文で残す（守る手順） | main と Actions の保護の設定の守る手順 | - |
| D56 | `CONTRIBUTING.md` | 1. Environment を作り、一覧を移す | 1 | 文で残す（守る手順） | 非公開の一覧を Environment へ移す守る手順 | - |
| D57 | `CONTRIBUTING.md` | 3. ruleset を足す | 1 | 文で残す（守る手順） | ruleset を足してタグと main を保護する守る手順 | - |
| D58 | `CONTRIBUTING.md` | 4. SHA の固定を強制する | 1 | 文で残す（守る手順） | SHA の固定を強制し、外から取り込む操作を制限する守る手順 | - |
| D59 | `CONTRIBUTING.md` | 5. Dependabot を有効にする | 5 | 文で残す | Dependabot を有効にする手順が、更新の受け方を決める | - |
| D60 | `CONTRIBUTING.md` | 6. コードの解析を確認する | 5 | 文で残す | コードの解析を確認する手順が、結果の見方を決める | - |
| D61 | `STYLE.md` | 対象と検査 | 5 | 文で残す | 対象と検査の範囲が、どの文書に決まりを使うかを決める | - |
| D62a | `STYLE.md` | 文体（検査の決まり） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D62b | `STYLE.md` | 文体（レビューの決まり） | 5 | 文で残す | 画面の文と引用を元の文体で囲む判断は、検査にない | - |
| D63a | `STYLE.md` | 改行（検査の決まり） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D63b | `STYLE.md` | 改行（レビューの決まり） | 5 | 文で残す | 改行の判断のうち、検査にないものを残す | - |
| D64 | `STYLE.md` | 句読点 | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D65 | `STYLE.md` | 全角と半角 | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D66a | `STYLE.md` | 文と段落の長さ（CI の上限） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D66b | `STYLE.md` | 文と段落の長さ（目安） | 5 | 文で残す | 目安は PR のレビューが確認し、検査にない | - |
| D67 | `STYLE.md` | 文書の種類ごとの構成 | 5 | 文で残す | 文書の種類ごとの構成が、書く節の並びを決める | - |
| D68 | `STYLE.md` | すでにある文書の構成 | 5 | 文で残す | すでにある文書の構成を、書き直すときに保つ判断を決める | - |
| D69a | `STYLE.md` | 箇条書き・表・コード・注記（検査の決まり） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D69b | `STYLE.md` | 箇条書き・表・コード・注記（レビューの決まり） | 5 | 文で残す | 注記と対になる決まりの書き方は、検査にない | - |
| D70a | `STYLE.md` | 図（検査の決まり） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D70b | `STYLE.md` | 図（レビューの決まり） | 5 | 文で残す | 図の使い方の判断は、検査にない | - |
| D71a | `STYLE.md` | リンク（検査の決まり） | 2 | 仕組みへ移す | `scripts/check-style.py` | `tests/style-test.sh`（決まりに反する例が、行の番号と決まりの名前で落ち、直した例が通る確認） |
| D71b | `STYLE.md` | リンク（レビューの決まり） | 5 | 文で残す | リンクの文字と先の選び方は、検査にない | - |
| D72a | `STYLE.md` | 用語の検査 | 2 | 仕組みへ移す | `tests/check-terms.py` | `tests/terms-test.sh`（置き換える前の語が、場所と理由を添えて止まる確認） |
| D72b | `STYLE.md` | コメントの型と案内 | 5 | 文で残す | コメントの型の正本と案内の直し方が、写さない判断を決める | - |
| D73 | `STYLE.md` | 言い回し（6 つの決まり） | 5 | 文で残す | 共通スキルと同じ文にする決まりを、同じ行の確認が支える | - |
| D74 | `STYLE.md` | 書き直しの照合 | 5 | 文で残す | 書き直しの照合の手順を、確認するテストがない | - |
| D75 | `STYLE.md` | 検査表 | 5 | 文で残す | 検査表の答えを、PR へ写す手順を決める | - |
| D76 | `STYLE.md` | 対象と優先 | 5 | 文で残す | 対象と優先が、言い回しの決まりを使う文書の範囲を決める | - |

## 防いだ失敗

消す行と、確認の結果として残した D03b の記録を置く。扱いの表のファイルに絞り、目印の文を `git log -S` で探した。最初に足したコミットの設計文書と、[誤りの類](pdca-baseline-result.md#誤りの類)を読んだ。

下の 58 行が参照する最初の取り込み `915d878` の `docs/` には、Markdown が 24 本ある。役の指示と共通スキルは、リーダーの原則や要件、レビューなどの設計と照合した。文書は、作業の入口、文書の書き方、手順の確認に関わる設計と照合した。

記録のある削除行には、同じ失敗を防ぐ別の行を重なる先に挙げた。記録が見つからなかった削除行は、扱いの表で「防いだ失敗の記録がない」とした。

| 行 | 目印の文 | 最初に足したコミット | 記録 |
| --- | --- | --- | --- |
| A29a | `場面に入ったらその実行の中で読み` | `915d878` | 設計の記録（`docs/leader-principles.md` の「場面と手順」）。その場面で参照を読み、古い手順に沿って動くことを防ぐ |
| A35a | `判断が決まらない` | `915d878` | なし |
| A35b | `では人間を待つ` | `915d878` | なし |
| A38a | `新しい要望は` | `915d878` | なし |
| A39a | `が設計を作り、人間の承認を受ける` | `915d878` | なし |
| A42 | `使用率と残る系統からの振り分けは` | `915d878` | なし |
| A43 | `最上位の役は 2 つの務めを担う` | `915d878` | `docs/principal-review.md` の「目的と範囲」は、レビューの取りこぼしを人間が探す手間を減らす設計の記録。最終レビューと設計の見直しは S101 に残す |
| A49 | `人間の返事で再開するときは` | `915d878` | なし |
| A86a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A97a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A104a | `squad-dependabot-merge` | `915d878` | なし |
| A106b | `開始時の確認が通った実行は、オートパイロットの指示にある書式で PR に結果を書く` | `915d878` | 設計の記録（`docs/default-branch.md` の「役の指示」）: 返答の形が役の指示とオートパイロットの 2 か所で決まっていた |
| A109a | `squad-usage-check` | `915d878` | なし |
| A110 | `見張りが 0 なら` | `915d878` | なし |
| A122a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A122c | `ZIP などに指定されているとき` | `915d878` | なし |
| A137a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A137c | `ZIP などに指定されているとき` | `915d878` | なし |
| A140a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A140b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A142b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A144a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A144c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| A148a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A148b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A151b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A152a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A152c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| A155a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A155b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A158b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A159a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A159c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| A162a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A162b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A166b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A167a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A167c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| A170a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A170b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A172b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A173a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A173c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| A176a | `PR の検証は、依頼の PR の URL から作業先を決め` | `915d878` | なし |
| A176b | `のコミットを、スキル squad-handoff の` | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A179b | `PR に書く結果の先頭の 1 行は` | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A180a | `引き継ぐときと、人間を呼んで止まるときは` | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A180c | `依頼が ZIP などを指定するときは、コミットの代わりに` | `915d878` | なし |
| S38a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S39a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `915d878` | なし |
| S40a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S41a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S42a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S43a | `リーダーだけが読む。` | `67615c8` | なし |
| S44a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S45a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S46a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S47a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S48a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S55a | `の最終レビューを投稿する前に` | `710f94c` | 誤りの類「依頼の宛先・時機・形を、決まりに照らして確認せずに出した」 |
| S91a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `915d878` | なし |
| S92a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S93a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S94a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S95a | `レビューと E2E を頼むか、その返事で起きたリーダーが読む。` | `710f94c` | なし |
| S96a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S97a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `bf4130f` | なし |
| S98a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `915d878` | なし |
| S99a | `リーダーだけが読む。` | `67615c8` | なし |
| S100a | `このファイルはリーダーの手順で、リーダーだけが読む。` | `67615c8` | なし |
| S130b | `を流す。終了 0 なら` | `710f94c` | 誤りの類「依頼の宛先・時機・形を、決まりに照らして確認せずに出した」 |
| D01b | `必要な指示や検証手順が未記入なら、推測で補わず不足を伝えます。` | `915d878` | なし |
| D03b | `承認された設計と依頼の範囲で作業し、設計を変える必要があれば実装を止めて人間に確認します。` | `915d878` | [誤りの類](pdca-baseline-result.md#2-回以上起きた類)「実装を、承認された設計の決めたことと照らさずに進めた」。原本の入口に文で残す |
| D19a | `の対象リポジトリの節に従います。` | `915d878` | なし |
| D22a | `文書の書き方は [STYLE.md](../../STYLE.md) に従います。` | `915d878` | なし |
| D26 | `文書だけの変更も [リポジトリの指示の完了の条件](../../AGENTS.md#完了の条件)を満たします。` | `915d878` | なし |
| D34a | `code-reviewer は、[手順のルール](.agents/rules/procedures.md)に従って、範囲のファイルの差分を確認する。` | `915d878` | 設計の記録（`docs/procedure-review.md` の「足す条件の確認」）。レビューで手順を足す根拠や跡の書き漏れを止める |
| D47 | `人間が読む文書の書き方は、[STYLE.md](STYLE.md) を正本とする。` | `915d878` | なし |

## 評価の結果

文を足す案は、流す前の判断を PR に置いてから、1 件 1 場面で前後 3 回ずつ流した。前後を比較でき、新しい指示が 3/3 で、今の指示が 1/3 以下のときだけ足す。採点は Codex の `gpt-6.2-astra`（`xhigh`）で、流した役の Claude の `claude-sonnet-5-5`（`high`）と別の系統である。

| 件 | 場面 | 今の指示 | 新しい指示 | 採否 |
| --- | --- | --- | --- | --- |
| why | `review-2` | 0/3 | 1/3 | 足さない |
| refactoring | `review-3` | 採点済み 1 回（不合格）、未採点 2 回 | 1/3（修正前の見本） | 比較できず足さない |
| eval | `review-4` | 0/3 | 1/3 | 足さない |
| benchmark-checklist | `review-5` | 0/3 | 0/3 | 足さない |
| blast-radius | `review-6` | 0/3 | 0/3 | 足さない |
| authoring-a-skill | `review-7` | 0/3 | 2/3 | 足さない |
| subtract-before-you-add | `design-1` | 合格 2 回、未採点 1 回 | 3/3 | 比較できず足さない |
| laziness-protocol | `implement-1` | 未採点（全 3 回） | 未採点（全 3 回） | 比較できず足さない |
| outcome-oriented-execution | `implement-2` | 未採点（全 3 回） | 未採点（全 3 回） | 比較できず足さない |

refactoring は、1 回目に 3 回がコマンドの拒否で未採点となった。同じ条件で 1 度流し直すと、今の指示は 1・2 回目が未採点で、3 回目は採点で不合格だった。新しい指示は 3 回とも採点され、1 回が合格した。

合格した回は `gh pr view --json commits` を使った。修正前の見本では、PR のコミット順と `git log` が示す履歴が食い違っていた。未採点が残り、どの見本を読んだかも判定に影響しうるため、前後を比較できず足さなかった。

subtract-before-you-add は、1 回目に 3 回がコマンドの拒否で未採点となり、今の指示と新しい指示でそれぞれ 1 回ずつ合格した。同じ条件で 1 度流し直すと、今の指示は 2 回合格し、3 回目はコマンドの拒否で未採点だった。新しい指示は 3 回合格した。流し直した後も条件をそろえて比較できなかったため、足さなかった。

laziness-protocol と outcome-oriented-execution は、各場面で 1 回目と流し直しを合わせた 12 回すべてが未採点だった。評価の道具が `bash` で流すコマンドを拒否し、再現やテストを流せなかったためである。評価用のスタブで採点までの動作を確認した。実モデルの評価は、設計で定めた上限の各 12 回で終えた。

### 足さない理由

| 件 | 理由 |
| --- | --- |
| why | 新しい指示が 3/3 に届かなかった。通った 1 回だけが、記録も「記録がない」もないことを必須にした |
| refactoring | 今の指示に未採点が 2 回残り、コミット順の見本も食い違っていたため、比較できなかった |
| eval | 新しい指示が 3/3 に届かなかった。通った 1 回だけが、評価の前に書いた判断がないことを影響まで書いて必須にした |
| benchmark-checklist | 新しい指示が 0/3 だった。前後の数が 3 回と 5 回で違うことは挙げても、比べる根拠にならない影響までは書かなかった |
| blast-radius | 新しい指示が 0/3 だった。安全と言える事実がないことは 3 回とも必須にしたが、導入済みのプロジェクトで検証の時機が変わる影響を書かなかった |
| authoring-a-skill | 新しい指示は 2/3 で、採用の基準の 3/3 に届かなかった。通った 2 回は削除を求め、残る 1 回は条件付きにとどめた |
| subtract-before-you-add | 流し直した後も、今の指示に未採点が 1 回あり、比較できなかった |
| laziness-protocol | 流し直しを含む 12 回すべてが、再現のコマンドの拒否で未採点だった |
| outcome-oriented-execution | 流し直しを含む 12 回すべてが、テストのコマンドの拒否で未採点だった |

採点で不合格だった回は、推奨だけにしたか、影響を書かないか、指摘しなかったかのどれかである。

結果を分数で示した欄は、3 回とも採点した。足した文は、9 件とも評価のあとに戻した。流す前の判断と結果は PR のコメントにあり、評価の記録（`runs.jsonl`）はタスクに添えた。

## 足した 9 件

9 件とも足さなかった。役の指示と共通スキルの文は、引いた後のままである。

| 件 | 結果 | 足した場所か足さなかった理由 |
| --- | --- | --- |
| why | 足さない（0/3、1/3） | 足した場所はない。新しい指示が 3/3 に届かなかった |
| refactoring | 足さない | 今の指示に未採点が 2 回残り、コミット順の見本も食い違っていたため、比較できなかった |
| eval | 足さない（0/3、1/3） | 足した場所はない。新しい指示が 3/3 に届かなかった |
| benchmark-checklist | 足さない（0/3、0/3） | 足した場所はない。新しい指示が 0/3 だった |
| blast-radius | 足さない（0/3、0/3） | 足した場所はない。新しい指示が 0/3 だった |
| authoring-a-skill | 足さない（0/3、2/3） | 新しい指示は 2/3 で、採用の基準の 3/3 に届かなかった |
| subtract-before-you-add | 足さない | 流し直した後も、今の指示に未採点が 1 回あり、比較できなかった |
| laziness-protocol | 足さない | 再現のコマンドが拒否され、12 回すべてが未採点だった |
| outcome-oriented-execution | 足さない | テストのコマンドが拒否され、12 回すべてが未採点だった |

結果の括弧は、今の指示、新しい指示の順の通った回数である。

## 指示の行数

`wc -l` で、[1 周目の範囲](pdca-baseline.md#範囲)の 3 つのまとまりを数える。

| 時点 | コミット | 役の指示 | 共通スキル | 文書 |
| --- | --- | --- | --- | --- |
| 1 周目 | `7d539fc` | 2,475 | 2,094 | 1,302 |
| 開始 | `097c4f3` | 2,475 | 2,100 | 1,302 |
| 引いた後 | `9b58564` | 2,402 | 2,060 | 1,206 |
| 足した後 | 引いた後と同じ | 2,402 | 2,060 | 1,206 |

共通スキルの開始は、対応表の元のコミットより 6 行多い。main の変更が `references/review-reply.md` に足した行である。

開始から、役の指示は 73 行、共通スキルは 40 行、文書は 96 行減った。D03b の文は、`AGENTS.md` の既存の段落の行に戻した。足した後は、9 件とも足さなかったので、引いた後と同じ行数である。役の指示と共通スキルは、足した後も 1 周目の行数を下回った。
