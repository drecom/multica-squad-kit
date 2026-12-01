# 決まりを引いた結果

[決まりを引く設計](rule-subtraction.md)で、役の指示・共通スキル・文書の決まりを、仕組みへ移す・消す・文で残すに分けた結果を残す。あとの改善が、リンクで同じ表と数を参照できるようにするためである。

分けた結果は、人間の承認を得るまで、指示の文を変えない。承認の前の表は、分けた案である。

## 元にしたコミット

| もの | コミット |
| --- | --- |
| 開始のコミット | `849da72` |
| 対応表の元のコミット | `7d539fc` |

対応表の元のコミットから開始のコミットまでに、役の指示の `common/agents/`、`common/squad.md`、`common/autopilots.md` は変わっていない。そのため、役の指示の行は対応表の番号のまま、足した行も消えた行もない。

共通スキルは、main の変更で `references/review-reply.md` が 6 行、`references/leader-review-request.md` が 1 行変わった。共通スキルと文書の行は、共通スキルと文書を分けるフェーズで、開始のコミットの内容から扱いを決める。

## 扱いの表

[対応表](rule-mechanism-map.md)の 1 行を 1 行にし、分けた行は番号に `a`・`b`・`c` を付ける。基準は[分ける基準](rule-subtraction.md#分ける基準)の表で合った順の番号である。

消す行の重なる先は、役の指示の全行と、共通スキルの行 `S04`・`S05`・`S06`・`S09`・`S26`・`S29`・`S30`・`S51`・`S101`・`S119` から選んだ。共通スキルの行は、共通スキルと文書を分けるフェーズで、文で残すか仕組みへ移すにする。そのフェーズで消す行にしない。

### 役の指示

| 扱い | 行数 |
| --- | --- |
| 仕組みへ移す | 7 |
| 消す | 48 |
| 文で残す | 138 |
| 文で残す（守る手順） | 34 |
| 合計 | 227 |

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
| A29a | `common/agents/orchestrator.md` | 参照の読み方（記憶で済ませない） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S06 | - |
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
| A43 | `common/squad.md` | 流れ（最上位の役の 2 つの務め） | 3 | 消す | 防いだ失敗の記録がない。重なる先: A14、S101 | - |
| A44 | `common/squad.md` | 流れ（コードレビュー） | 5 | 文で残す | まずコードレビューを回す順が、頼む順を変える | - |
| A45 | `common/squad.md` | 流れ（並行の観点） | 5 | 文で残す | 並行で頼む観点の選びと、返事をそろえる判断を変える | - |
| A46 | `common/squad.md` | ブランチと PR（1 リポジトリ・1 ブランチ・1 draft PR） | 1 | 文で残す（守る手順） | 1 タスクにつき 1 リポジトリ・1 ブランチ・1 draft PR の書き込み先を守る | - |
| A47 | `common/squad.md` | ブランチと PR（ZIP などを指定する依頼） | 5 | 文で残す | ZIP などの指定が、検証と引き継ぎの対象を変える | - |
| A48 | `common/squad.md` | 人間を待つところ（待つ場面） | 5 | 文で残す | 人間を待つ場面の一覧が、止まる判断を変える | - |
| A49 | `common/squad.md` | 人間を待つところ（止まり方と再開） | 3 | 消す | 防いだ失敗の記録がない。重なる先: S05、S09 | - |
| A50 | `common/autopilots.md` | 題と冒頭（登録の数と対象の絞り込み） | 2 | 仕組みへ移す | `lib/autopilot-targets.sh`、`lib/autopilots.sh` | `tests/autopilot-targets-test.sh`（対象の絞り込みと登録の数） |
| A51 | `common/autopilots.md` | 題と冒頭（既存の担当と外した分、登録先と指示） | 2 | 仕組みへ移す | `lib/autopilots.sh` | `tests/autopilot-targets-registration-test.sh`（既存の担当と登録先の照合） |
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
| A73a | `common/autopilots.md` | 手順 5 の戻りごとの扱い（待ちの上限と呼び直しの間隔） | 2 | 仕組みへ移す | `common/monitor/squad-dependabot-merge` | `tests/squad-dependabot-merge-advance-ci-wait-test.sh`（CI の待ちの上限）、`tests/squad-dependabot-merge-advance-request-test.sh`（反映の待ちの上限） |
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

## 防いだ失敗

消す行の目印の文を `git log -S` で探し、最初に足したコミットの設計文書と、[誤りの類](pdca-baseline-result.md#誤りの類)を読んだ。

目印の文を最初に足したコミットは、`915d878`（最初の取り込み）の行が多い。最初の取り込みには設計文書がないので、記録は誤りの類か、設計文書の該当の節だけで探した。

記録のある行は、同じ失敗を防ぐ別の行を重なる先に挙げた。記録がない行は「防いだ失敗の記録がない」と書いた。

共通スキルと文書の行は、共通スキルと文書を分けるフェーズで足す。

| 行 | 目印の文 | 最初に足したコミット | 記録 |
| --- | --- | --- | --- |
| A29a | 場面に入ったらその実行の中で読み | `915d878` | なし |
| A35a | 判断が決まらない | `915d878` | なし |
| A35b | では人間を待つ | `915d878` | なし |
| A38a | 新しい要望は | `915d878` | なし |
| A39a | が設計を作り、人間の承認を受ける | `915d878` | なし |
| A42 | 使用率と残る系統からの振り分けは | `915d878` | なし |
| A43 | 最上位の役は 2 つの務めを担う | `915d878` | なし |
| A49 | 人間の返事で再開するときは | `915d878` | なし |
| A86a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A97a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A104a | squad-dependabot-merge | `915d878` | なし |
| A106b | 開始時の確認が通った実行は、オートパイロットの指示にある書式で PR に結果を書く | `915d878` | 設計の記録（`docs/default-branch.md` の「役の指示」）: 返答の形が役の指示とオートパイロットの 2 か所で決まっていた |
| A109a | squad-usage-check | `915d878` | なし |
| A110 | 見張りが 0 なら | `915d878` | なし |
| A122a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A122c | ZIP などに指定されているとき | `915d878` | なし |
| A137a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A137c | ZIP などに指定されているとき | `915d878` | なし |
| A140a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A140b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A142b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A144a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A144c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |
| A148a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A148b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A151b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A152a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A152c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |
| A155a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A155b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A158b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A159a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A159c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |
| A162a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A162b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A166b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A167a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A167c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |
| A170a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A170b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A172b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A173a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A173c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |
| A176a | PR の検証は、依頼の PR の URL から作業先を決め | `915d878` | なし |
| A176b | 依頼の 確認するコミット: のコミットを | `915d878` | 誤りの類「指定したコミットに対する成功条件の確認記録を、そろえて出さなかった」 |
| A179b | PR に書く結果の先頭の 1 行は | `915d878` | 誤りの類「返事に、決められた固定の行を付けなかった」 |
| A180a | 引き継ぐときと、人間を呼んで止まるときは | `915d878` | 誤りの類「止まるときの報告に、引き継ぎ先のメンションを付けなかった」 |
| A180c | 依頼が ZIP などを指定するときは、コミットの代わりに | `915d878` | なし |

## 評価の結果

評価を流すフェーズで足す。

## 足した 9 件

9 件を足すフェーズで足す。

## 指示の行数

`wc -l` で、[1 周目の範囲](pdca-baseline.md#範囲)の 3 つのまとまりを数える。

| 時点 | コミット | 役の指示 | 共通スキル | 文書 |
| --- | --- | --- | --- | --- |
| 1 周目 | `7d539fc` | 2,475 | 2,094 | 1,302 |
| 開始 | `849da72` | 2,475 | 2,100 | 1,302 |

共通スキルの開始は、対応表の元のコミットより 6 行多い。main の変更が `references/review-reply.md` に足した行である。

引いた後と足した後の行数は、引くフェーズと足すフェーズで足す。役の指示と共通スキルは、引いた後も足した後も 1 周目の行数を下回らせる。文書は増えてよい。
