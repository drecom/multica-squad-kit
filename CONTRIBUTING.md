# 変更の進め方

原本への変更は PR にし、人のレビューと CI を通す。マージ、配るタグの作成と移動の判断は人間が行う。

エージェントは draft PR と検証結果を渡す。タグは動かさず、修正は新しいタグにする。

## 決まりの要約

この文書は、変更を出す前から配るまでの決まりを、セクションごとに並べる。要点は次の表のとおりである。

| セクション | 要点 |
| --- | --- |
| 原本と正本 | 「原本」はこのキットだけを指し、決まりや情報の拠り所は「正本」と書く |
| 手順を足す条件 | 導入先で読まれる手順を足す変更に、防ぐ失敗、働いた実績、仕組みにしない理由を書く |
| 手順を見直す | 実績のない手順のうち、人間が承認したものだけを削る |
| 改善のループ | 原本のプロジェクトで、誤りの類ごとに改善のタスクを自動で作る監視と週次の掃除 |
| PR の前の確認とテスト | PR の前に実行するコマンドと、関連テストの選び方 |
| テストを実行する | `tests/run.sh` の使い方と、テストを書く決まり |
| テストで確認する範囲 | PR の CI が保証することとしないこと |
| 出す前にテストを実行する | PR の CI が実行しないテストを、人間が出す前に手元の Mac で実行する |
| 画面に出す文 | `lib/ui.sh` の関数で出し、マークと配置で状態を示す |
| 出力を変える PR で画面の画像を作る | `scripts/release.sh` の出力を変える PR に、前と後の画像を載せる |
| ファイルとディレクトリの名前 | ASCII だけで書く |
| MANIFEST と混入の検査 | ビルドで MANIFEST を生成し、混入は CI が検査する |
| バージョンを出す前に VM で確認する | 人が Mac の実機の Lima で確認する |
| タグと Release を出す | 人間が `scripts/release.sh` で出す |
| リポジトリの設定 | 管理者が Release とタグ、main と Actions を保護する |

変更は、ブランチと draft PR から始まる。CI とレビューを通し、人間がマージしたあと、人間がタグと Release を出す。

```mermaid
flowchart TD
    A[変更をブランチに積む] --> B[PR の前の確認を実行する]
    B --> C[draft PR を出す]
    C --> D[CI とレビューを通す]
    D --> E[人間がマージする]
    E --> F[人間がタグと Release を出す]
```

## 原本と正本

原本は、この配布するキット（`multica-squad-kit` とそのファイル）だけを指す。正本は、決まりや情報の拠り所になる一つの場所を指す。正本は、原本の中にも、導入先のプロジェクトにもある。

文書や指示で「原本」と書くのは、このキットを指すときだけにする。決まりや情報の拠り所を指すときは「正本」と書く。

## 手順を足す条件

導入先でエージェントが読む原本の手順には、足す条件と[見直しの手順](#手順を見直す)を当てる。範囲は、次のファイルである。

| まとまり | ファイル |
| --- | --- |
| ロールのひな形 | `common/agents/*.md`（`FORMAT` を除く） |
| 共通スキルとリーダーの手順の参照ファイル | `common/skills/squad-handoff/` の下の `*.md` |
| スクワッドとオートパイロットの指示 | `common/squad.md`、`common/autopilots.md` |

このリポジトリの `AGENTS.md`・作業別のルール・`CONTRIBUTING.md`、導入先が記入する `skeleton/`、スクリプトとテストは範囲に入れない。

範囲のファイルに手順を足す変更は、PR の本文の `## 設計` に次の 3 つを書く。設計がない変更では、PR の本文のほかのセクションに書く。

1. 防ぐ失敗。どのタスクで何が起きたかを言葉で書き、失敗の記録をたどれるようにする
2. 働いた実績。手順が働いたときに、コメント・状態の変化・実行の記録のどれに何が残るかを書く
3. 仕組みにしない理由。同じ失敗をガード・スクリプト・テストで止める案を 1 つ以上挙げ、選ばなかった理由を書く

合意された要件で新しい機能を入れる手順は、要件を合意したタスクを根拠にして、失敗の記録に代えられる。この場合も、働いた実績と仕組みにしない理由を書く。

仕組みとは、ロールが文を読まなくても働くものである。書き込みを止めるガード、決まった行を書くか判定するスクリプト、テストと CI の検査を指す。

理由には、仕組みが何を見分けられないか、何を誤って止めるかを書く。「難しい」の一語では理由にしない。作る手間を理由にするときは、失敗が起きた回数を添える。仕組みが失敗の一部を止めるときは、仕組みが止める範囲と、手順に残す範囲を分けて書く。

失敗のタスクの識別子は、スクワッドへ返すタスクのコメントに書く。PR の本文で示すときは、その PR を紐付けたタスクのコメントに書く。要件の合意を根拠にする場合も、そのタスクの識別子を同じ場所に書く。公開の設計や PR の本文には識別子を持ち出さず、失敗や要件を言葉で書き、「失敗の記録はタスクのコメントにある」などと置き場所を示す。

タスクの識別子は、Multica が自動で関連付けるため、PR のタイトルに限り末尾に入れる。

手順を足すとは、ロールに何かをさせる・確認させる・止まらせる文を新しく入れることである。既存の手順に条件や分岐を足し、ロールがすることが増える変更も当たる。言い換え、誤りの修正、削除、参照先の変更は当たらない。

設計と実装の担当は[手順のルール](.agents/rules/procedures.md)を読み、設計のフェーズで書く。人間が直接作る PR では、PR テンプレートの確認の項目で書き漏れを確認する。

## 手順を見直す

見直しは、[足す条件の範囲](#手順を足す条件)の手順について行う。手順の単位・実績・守る手順の分類を決め、スナップショットから一覧を出し、人間が承認したものだけを削る。

1. 見直しの元にするコミットを決め、範囲のファイルの手順を JSON の実績の定義に並べる。手順ごとに、実績・守る手順の分類・実績を決められないこと・手順でないことのいずれかを書く
2. 実績の定義を渡して、`scripts/metrics.py collect` でプロジェクトのスナップショットを取る。コメントは本文を残さず、合った実績の ID の一覧だけを残す
3. 同じ実績の定義と元のコミットを使い、`scripts/metrics.py traces` で最近の 20 件の実績を数え、判定の一覧を出す
4. 実績の定義・スナップショット・判定の一覧を見直しのタスクに添付する。人間に、削る候補のうち削るものと、判定できない手順を残すか削るかの判断を頼む
5. 人間が手順の ID を並べて承認したものだけを削る。削る PR の本文に、承認のコメントへのリンクを置く
6. 削った手順を参照する他のロールの指示・スキル・テスト・文書を `git grep` で探して直す。関連テストと markdownlint を通す

[対応表から引く見直し](#決まりを引くときの評価)では、手順 1〜4 を、重なりと防いだ失敗の確認に置き換える。

実績の定義・スナップショット・一覧は、手元の `tmp/` に置き、公開のリポジトリにはコミットしない。添付する前に、[指標を数える](#指標を数える)に従い、エージェントの名前を別名に置き換える。実績の定義とスナップショットの形式は、`scripts/metrics.py` の `--traces` の help を参照する。

### 手順の単位と実績

手順の単位は、範囲のファイルの最も小さい見出しのセクションとする。別々に働く手順は、セクションの中の段落か箇条書きの項目の先頭の文を目印にして分けてよい。説明や定義だけでロールに何もさせないセクションは、「手順でない」として分ける。

実績の定義は、元のコミットの範囲のファイルのすべての見出しを覆うように書く。目印の文は、そのセクションの中にちょうど 1 回現れるものにする。`traces` は、覆わない見出し、目印の不一致、スナップショットと実績の定義の SHA-256 の不一致があれば止まる。

実績は、記録だけで数えられる次のいずれかの形にする。

| 形 | 数えるもの |
| --- | --- |
| コメント | 本文が正規表現に合うコメント（書き手の種類で絞れる） |
| 状態の変化 | 変化の前と後の状態が合う変化 |
| 実行 | ロールと状態が合う実行（ロールの分け方は [指標を数える](#指標を数える)に従う） |

### 判定と人間に示す一覧

スナップショットの `collected_at` の時点のタスクを、作られた時刻が新しい順に 20 件選ぶ。同じ時刻のタスクは ID の順にする。その 20 件のコメント・状態の変化・実行について、手順ごとに実績に合う記録の数を数える。ガードは、エージェントの実行で、許可していないリポジトリへの `gh` の書き込みと `git push` を止める仕組みである。

| 判定 | 条件 |
| --- | --- |
| 効いた | 実績が 1 回以上 |
| 削る候補 | 実績が 0 回で、守る手順ではない |
| 守る手順で残す | 秘密・書き込み先の制限・ガード・取り消せない操作のどれかを守る手順（実績の回数によらない） |
| 判定できない | 実績を決められない手順 |
| 手順でない | 説明や定義だけのセクション |

守る手順の分類は、実績の定義を書く人が手順ごとに書き、一覧で人間が確認する。守る手順は、実績が 0 回でも削る候補にしない。実績を決められない手順は、判定できないものとして分け、人間が残すか削るかを決める。

一覧は手順の ID の順に並べ、ファイル・セクション・目印・実績・20 件での回数・判定・守る手順の分類・足したコミットを示す。削る候補・判定できない・守る手順には、目印の文を最初に足したコミットと件名を添え、理由をたどれるかを判断の材料にする。同じスナップショット・実績の定義・元のコミットから出し直した一覧は、1 バイトも違わないものとする。

### 見直しを始めるタイミング

見直しは、人間が必要と判断したときに見直しのタスクを起票するほか、改善のループが作った改善のタスクから始まる。最近の 20 件は、見直しを始める時点のプロジェクトのタスクから選ぶ。改善のループは原本のプロジェクトだけで回し、配る既定のオートパイロットや監視スクリプトには足さない。

## ロールの指示の索引を書く

ロールの指示（`common/agents/*.md`）は、入口と索引にする。毎回読む文が決まりを足すたびに増えないよう、場面でだけ使う本文は、原本の 13 ロールでは共通スキル squad-handoff の `references/` の参照に置く。共通スキルを持たない監視の 3 ロールと拡張の独自のロールには当てない。大きさの上限は `tests/fixtures/base-size/limits.tsv` が持ち、`tests/base-size-check.py` が見る。

- ロールの指示に残すセクションは 7 つで、順は [`common/agents/FORMAT`](common/agents/FORMAT) に従う
  - 前付け、見出しと前書き
  - `## 担当すること・しないこと`、`## 変えてよいもの`、`## 人間に確認するとき`
  - `## 場面と読む所`、`## このプロジェクトの値`
- `## 場面と読む所` は、前書きの 1 文のあとに `| 場面 | 読む所 |` の表を置く。1 行は 1 つの場面にする
- 読む所は、`` `ファイル名.md` の「セクションの名前」 `` で書く
  - セクションの名前は、そのファイルの見出しと同じにする。見出しに「」を入れない
- この 7 つのセクションの形を当てるのは、原本の 13 ロールだけ。リーダーは今ある `## 場面と手順` の形、監視の 3 ロールと拡張の独自のロールは今の形でよい
- 決まりを足すときは、本文を参照に置き、索引に 1 行を足す。今ある行の読む所にセクションを足すだけで済むなら、行は増やさない
- ランタイムやロールで変わる本文は、参照の中の条件を使わず、条件を名前にしたセクションに分ける。参照はひな形として展開されない
- 本文を参照へ移すときは、`python3 tests/base-size-check.py roles . tests/fixtures/base-size` で、もとの行が残っているかを確認する
  - 残る先は、ロールの指示か、索引の読む参照である
  - 言い換えた行は `tests/fixtures/base-size/role-lines-changed.tsv` に理由を添えて載せる

## PR の前の確認とテスト

変更はブランチに積んで PR にする。PR を出す前に、原本のルートで次を実行する。

```bash
bash scripts/check.sh
bash scripts/build-assets.sh --commit HEAD tmp/assets
bash tests/terms-test.sh                    # すべての変更で実行する
bash tests/run.sh tests/installation-test.sh # 関連テスト。選び方は下に書く
npx markdownlint-cli2 '**/*.md' '#tmp/**'    # Markdown を変えたとき
bash tests/check-content.sh --public       # 一覧を持たないとき
SQUAD_KIT_FORBIDDEN_FILE=/path/outside/terms.txt bash tests/check-content.sh  # 一覧を持つとき
```

手元では、変更の大きさによらず、次を実行する。

- 構文の確認
- 配布物のビルドと MANIFEST の照合
- 関連テスト
- Markdown を変えたときの markdownlint

用語の検査 `tests/terms-test.sh` は、関連テストに選ばれなくても、すべての変更で実行する。PR の CI が実行する範囲は、[テストで確認する範囲](#テストで確認する範囲)に書く。

関連テストは、変えたテストのファイルと、変えたファイルの名前（パスの最後の部分）を含むテストのファイルである。Markdown を変えたときは、`tests/style-test.sh` と `tests/links-test.sh` も実行する。関連テストが 1 本も選べないときは、選べなかったことを PR の確認に書き、CI で確認する。

次のどれかに当たるときは、関連テストの代わりに、手元で `bash tests/run.sh` の全件を実行する。

| 条件 | 当たるファイル |
| --- | --- |
| テストの仕組み | `tests/run.sh`・`tests/run-one.sh`・`tests/run-hook.sh` |
| 多くのテストが共有するスタブと補助 | `tests/` の直下で、名前に `fixture` か `lib` を含み、`-test.sh` で終わらないファイル。`tests/fixtures/` の下のすべて |
| 多くのテストが読む共通のファイル | `setup.sh`・`lib/ui.sh`・`lib/check.sh`・`lib/project.sh`・`lib/render.sh`・`common/monitor/squad-cli-lib` |
| CI の定義 | `.github/workflows/` の下のすべて |
| 数と自信 | 関連テストが 10 本を超えるとき。または、選び方に自信が持てないとき（名前を含まずに読み込まれるファイルを変えたときなど） |

手元で実行しなかった全件は、PR の確認に「CI で確認する」と書く。エージェントは、検証スキルの同じ条件に従う。条件を変えるときは、検証スキルとそろえる。

同じ PR で手元の全件を一度実行したら、その後の直しでは、全件の条件に当たっても全件を再実行しない。全件を実行したコミットを PR の確認に書き、そこからの直しは、変えたファイルの関連テストと変えたスタブや補助を読むテストで確認し、全件は CI に任せる。直しのたびに手元で全件を実行するより、選び漏れを CI の全件で見つけて直すほうが小さいためである。一度全件を実行したあとに壊れうるのは、直しが届く範囲だけである。

## テストを実行する

`bash tests/run.sh` は、`tests/*-test.sh` を並べて実行する。すべて通れば 0、1 本でも失敗すれば 1 で終わる。終了コードが 0 でも、テスト自身のログに bash の展開のエラー（`<ファイル>: line <数>: <名前>: unbound variable`）の行があれば失敗になる。

手元では、[変更の進め方](#変更の進め方)に従って関連テストを選んで実行する。全件は CI が実行する。

引数を渡さないときは、`tests/pre-release-tests` の一覧に当たるファイルを外して実行する。`all` の行はいつも外し、`macos` の行は macOS のときだけ外す。外したテストは、[出す前にテストを実行する](#出す前にテストを実行する)で実行する。

```bash
bash tests/run.sh                            # 並べて実行する
SQUAD_KIT_TEST_JOBS=4 bash tests/run.sh      # 並列数を 4 にする
SQUAD_KIT_TEST_JOBS=1 bash tests/run.sh      # 1 本ずつ実行する
bash tests/run.sh tests/project-create-test.sh   # 選んだファイルだけ実行する
SQUAD_KIT_TEST_SHARD=2/4 bash tests/run.sh   # 4 つに分けた 2 つ目だけ実行する
bash tests/pre-release.sh                    # 外したテストを実行する（macOS だけ）
```

並列数は、指定しなければ論理 CPU の数になる。1 本ずつ実行しても、起こす順と出力は並べたときと同じで、途中で失敗しても最後まで実行する。並べたときだけ失敗するかを確認するときに使う。

CI は、`scripts` の仕事を、macOS と Ubuntu のそれぞれで 4 つのシャードに分けて実行する。macOS は、監視スクリプトのグループを除く。

失敗したファイルのログは最後にまとめて出て、失敗した場所と直前に通ったケースが添えられる。実行している間の出力を見たいときは、`bash tests/project-create-test.sh` のようにファイルを直接実行する。

### `tests/run.sh` の仕組み

- 並列数: `SQUAD_KIT_TEST_JOBS` で決め、なければ論理 CPU の数にする
  - 正の整数でなければ 2 で終わる
- 起動の方法: `xargs -P` で 1 本ごとに `tests/run-one.sh` を起動する
  - macOS の bash 3.2 には `wait -n` がないため
  - `run-one.sh` は成否によらず 0 で終わり、結果をファイルに書く。`xargs` が途中で起こすのをやめないようにするため
  - 補助の `run-one.sh` と `run-hook.sh` は、テストとして拾われないよう `-test.sh` で終えない
- 起こす順: 重みの大きい順（同じ重みは名前の順）に起こす
  - 遅いファイルが後に回ると、全体がその分だけ延びるため
  - 重みは `tests/test-weights` に書く。形式は[データのファイルの形式](#テストのデータのファイルの形式)に置く
  - 一覧にないファイルは 30 秒として扱い、一覧にあるファイルがなければ 2 で終わる
- 時間の上限: テスト 1 本ごとに `SQUAD_KIT_TEST_TIMEOUT` 秒の上限を設ける
  - なければ 450 秒にする。正の整数でなければ 2 で終わる
  - 超えたファイルは、`run-one.sh` がテストのセッションごと止め、時間切れの失敗として出す
  - 手元でも CI でも同じ上限が効く
- シャード: `SQUAD_KIT_TEST_SHARD=k/N`（1 ≦ k ≦ N の正の整数）なら、選んだファイルを N 個に分けて k 番目だけを実行する
  - 重みの大きい順に、それまでの重みの合計がいちばん小さいシャードへ入れる。合計が同じなら番号の小さいほうへ入れる
  - 同じ一覧からは毎回同じ分け方になり、全シャードを合わせると指定のないときと同じファイルを実行する
  - 実行するファイルがないシャードは 0 本として 0 で終わる。指定がなければすべてを実行する
- 置き場所: 1 回の実行で `tmp/test-run.XXXXXX/` を作り、ファイルごとに空の `HOME` と `TMPDIR` を渡す
  - 既定の置き場所に書くテストどうしが取り合わず、開発者の本物の設定も書き換えないため
  - `python3` だけは、本物の `HOME` で実体を引いてから渡す
  - 置き場所を指定しない `mktemp` と `mktemp -t` は、macOS では `TMPDIR` を見ないことがある。テストの側で置き場所を明示する（[テストを書く決まり](#テストを書く決まり)）
  - 1 本ずつ実行するときも同じに分ける
- 環境変数: 呼ぶ側の `MULTICA_` で始まる環境変数は、テストに渡さない
  - エージェントの実行では `MULTICA_TASK_ENV_FILE` などがあり、CI と違う処理を通って失敗するため
  - 要るテストは、自分で値を決めて渡す
  - ファイルを直接実行するときは、呼ぶ側の値がそのまま渡る
- 失敗の出し方: テストの出力はファイルごとのログに書き、終わるたびに `done` の 1 行だけを出す
  - すべて終わったら、通ったファイルのログを名前の順に出し、失敗したファイルのログを最後に出す。CI のログでは、最後が最初に読まれるため
  - 失敗したファイルには、失敗した場所と直前に通ったケース（最後の `PASS` の行）を添える
  - `GITHUB_ACTIONS` が `true` なら `::error` の注釈も出す
  - 失敗した場所は、`BASH_ENV` で読ませる `tests/run-hook.sh` が書く。テストの最上位のシェルで最初に起きた、`errexit` が有効なときの `ERR` を使う
  - `ERR` が動かない展開のエラーも、`run-one.sh` がテスト自身のログから検出する。終了コードが 0 でも失敗にする
- 結果の欠落: 結果の記録がないファイルは、起こせなかったか途中で止まったものとして失敗に数える
  - 割り込まれたら、起こしたテストを止めて 0 以外で終わる

### コンフリクトを解消したときに実行するテスト

コンフリクトを解消したときは、テスト全体を手元で実行せず、関わるテストだけを実行する。テスト全体は CI で確認する。

関わるテストは、衝突したファイルと PR が変えたファイルのそれぞれについて、次の和にする。

1. 変えたテストのファイル（`tests/*-test.sh`）そのもの
2. ファイルの名前から拡張子を除いた語を含むテストのファイル（`grep -lF -- <語> tests/*-test.sh`）
3. テストの補助（`tests/*-lib.sh` など）を変えたときは、それを読み込むテストのファイル。2 の探し方で当たる

テストは、確認するスクリプトや文書を名前で読むので、名前で探せば当たる。どれにも当たらないファイルは、関わるテストがないと報告し、CI で確認する。

手元で全件を実行する条件（上の表）に当たるファイルを PR が変えていても、コンフリクトの解消では全件を実行せず、CI に任せる。引き継ぎに、条件に当たったファイルと、全件を CI に任せたことを書く。

選んだファイルを実行し、あわせて静的な確認と `MANIFEST` の確認を実行する。

```bash
bash tests/run.sh <選んだファイル>
bash scripts/check.sh
bash scripts/build-assets.sh --commit HEAD tmp/assets
```

### テスト 1 本ごとの時間の上限

`tests/run.sh` は、テストのファイル 1 本に経過時間で 450 秒の上限を設ける。超えたファイルは、`done TIMEOUT <ファイル> <上限>s` を出して止め、時間切れの失敗として扱う。上限は、環境変数 `SQUAD_KIT_TEST_TIMEOUT` に秒数で指定して変えられる。

```bash
SQUAD_KIT_TEST_TIMEOUT=600 bash tests/run.sh tests/release-test.sh   # 上限を 600 秒にする
```

止まったテストは、再実行せずに失敗として扱う。再実行しても通るなら、並べたときだけ起きる不具合や、負荷による遅れを隠すため。原因を直すか、テストのファイルを分ける。

### テストを書く決まり

テストは、ファイルごとに別の `HOME` と `TMPDIR` で流れる。テストのファイルは、次を守る。

- 一時ファイルとディレクトリは、置き場所を明示して作る
  - `tmp/` の下に `mktemp -d` で作った自分のディレクトリか、`mktemp "$TMPDIR/名前.XXXXXX"` のように `TMPDIR` の下に作る
  - 置き場所を指定しない `mktemp` と `mktemp -t` は使わない
- `HOME` の下の利用者の設定に頼らない
  - Git の名前とメールが要るときは、`git -c user.name=… -c user.email=…` で渡す
- 原本の `tmp/` 以外のファイルを書き換えない
  - 決まった名前のファイルを共有の場所に作らず、プロセスを名前で止めない
- `set -u` のテストでは、空になりうる配列を `${args[@]+"${args[@]}"}` の形で展開する。macOS の bash 3.2 は、空の配列の `"${args[@]}"` で止まるため
- テストのファイルを足したら、`tests/test-weights` に重み（macOS の CI での秒数の目安）を書く
  - テスト 1 本の macOS の CI での目安は 150 秒にする。目安は機械では確認しない
  - 1 本の上限は 450 秒で、超えたファイルは `tests/run.sh` が時間切れの失敗にする。重みのないファイルがあると、`tests/test-runner-test.sh` が失敗する
  - 分けたファイルを足したときと、CI の秒数が目安から 2 倍以上ずれたときは、macOS の `tests/run.sh` の `==== PASS` の行の秒数を写して直す。手で小さくして目安に収めず、超えたテストを速くするか分ける
- CLI の出力のデータは実物から取る。取り方とバージョンの記録は [CLI の実物の見本](tests/fixtures/cli/README.md)に従い、CLI のバージョンを上げたら取り直す
- 監視が読む欄は、先に `common/monitor/squad-cli-lib` の約束に必須・条件付き・省略可能の分類を書く。`// 既定値` や `--compact` で欄の欠けを隠さない
- 監視に、欄がないか `null` のときに動作を変える読み方を足したら、欄があって確認が効くケースをテストに足す。欄が約束から落ちると、そのケースが失敗して気づける
- `tests/agent-templates-test.sh` は、ひな形の契約だけを確認する。構成ごとに残るロール・ロールの欄・差し込みとマーク・大きさ・機械やほかのファイルが読む文字列・構成による出し分けである
  - ロールの指示・共通スキル・参照の文や句は、固定の文字列で確認しない。ロールが文に従うかは `tests/leader-eval/` の範囲である
  - 構成による出し分けは、ひな形の条件の塊ごとに、テストの中の出し分けの表に行を置いて確認する。文や語を目印にしない
  - 機械やほかのファイルが読む文字列を確認するときは、読む側の名前を、検査のまとまりの `FAIL` の文に書く。コメントでは添えない

### テストのデータのファイルの形式

データのファイルには、`#` のコメントを書かない。形式の説明は、ここに書く。

- `tests/test-weights`: 1 行 1 ファイルで書く
  - テストのファイル名と、macOS の CI での秒数を空白で区切る
  - 空の行と `#` で始まる行は読み飛ばす
  - 秒数の決め方は[テストを書く決まり](#テストを書く決まり)に従う
- `tests/pre-release-tests`: 1 行 1 つで `<all | macos> <glob>` と書く
  - 端末・時計・タイミングに依るテストと、macOS の PR の CI で実行しない監視スクリプトのグループの 2 つに分けて並べる
  - 外す条件は[テストを実行する](#テストを実行する)を参照する
- `common/labels`: 1 行に `名前|色|説明` を書く
  - ワークスペースで 1 揃いを共有する
- `tests/audit-targets.tsv`: 依存の監査の対象の表で、この表が正本になる
  - 読む側は `tests/check-audit-targets.py` である。`bash scripts/check.sh` が実行する
  - 列はタブ区切りで、依存・種類・宣言のある場所を書く。依存は宣言にある名前をそのまま書き、バージョンは書かない
  - 依存を足す・外す変更は、同じ PR でこの表の行を足すか消す
- `tests/command-forms-table.tsv`: 参照のコマンド形の表で、`tests/command-forms-check.py` が読む
  - `tests/agent-templates-test.sh` の契約 e の一部になる。契約は、機械が読むコマンド形だけにする
  - 機械は Multica の CLI、`jq`、`shasum` である。説明文は固定しない
  - 列: 種類・場所・形・置き換え・期待・検査・理由の 7 つで、タブ区切りにする
  - 種類が名前: コマンドの名前（サブコマンド）である。表にないものは綴りの誤りとして落とす
  - 種類が形: 引数やパイプまでの形である。参照に 1 つ以上ある
  - 種類が説明文: バッククォートの外の文である
  - 場所: 参照のパス（リポジトリの根から）
  - 形: コマンドの先頭から、固定する範囲まで（語の切れ目で合わせる）
  - 置き換え: その写しで形の代わりに書く文字列。説明文の行は `-` と書く
  - 期待: 変えた写しが「落ちる」か「通る」か
  - 検査が「見る」: 参照にこの形がなければ落とす
  - 検査が「見ない」: あってもなくてもよい。打ち消しの文で出る名前などが当たる
  - 理由: 読む側が誰で、何が起きるか
- `tests/review-body-table.tsv`: 本文の読み方の表で、この表が正本になる
  - 1 行が 1 件の確認になる。読む側は `tests/review-body-table.sh` である
  - 列: 期待・説明・入力・代表・行の番号の 5 つで、タブ区切りにする。入力は JSON の文字列で書く
  - 代表: `代表` と書いた行だけが、3 つのスクリプトのテストに流れる。空なら共通のファイルのテストだけが実行する
  - 代表の組は `tests/squad-cli-lib-body-table-test.sh` が確認する
  - 期待が `control`: 数える（制御記録になる）
  - 期待が `uncounted:<理由>`: 数えない（制御記録にならず、止まらない）
  - 期待が `mixed:<理由>`: 入れ物の中の B を数えず、外の列 0 の B を数える（制御記録になる）
  - 行の番号: 数えない B の行のうち最初のもの。数えない行がないときは `-` と書く
  - 理由は `squad-cli-lib` が出すものを書く
  - 入力の `{K}`: 種類の行である。`修正の依頼: 1 回目` か、マージの依頼なら `マージの依頼: <head>` と書く
  - 入力の `{R}`: 回の ID である
  - 入力の `{B}`: `{K}` と `前の回: {R}` の 2 行である
  - NUL や単独の CR、タブは、bash の変数に置けないので JSON のエスケープで書く
- `tests/review-note-table.tsv`: 注意の入力の種類と写し方の表で、この表が正本になる
  - 1 行が 1 件の確認になる。読む側は `tests/review-note-table-test.sh` である
  - 列: 番号・種類・説明・入力・注意の期待・一覧の期待の 6 つで、タブ区切りにする。入力と期待は JSON で書く
  - 種類が「共通」: 入力は注意のセクションの中の行である。同じ入力を、注意と一覧の両方に通す
  - 注意への通し方: `## 注意` の見出しを前に足して PR の本文にし、`NOTE_PY` に通す
  - 一覧への通し方: 各行の頭にハイフンと空白を足して指摘の一覧にし、`finding_list` に通す
  - 種類が「本文」: 入力は PR の本文の全体で、`NOTE_PY` だけに通す。一覧の期待は `-` と書く
  - 注意の期待: `NOTE_PY` の標準出力の全体（末尾の改行なし）
  - 一覧の期待: `[[項目の並び], 捨てた項目の数]` と書く。一覧では、空の行は項目の終わりになるので、共通の行に空の行を入れない
  - 番号の頭の字 `F`: コードの囲み
  - 番号の頭の字 `C`: HTML コメント
  - 番号の頭の字 `X`: 2 つの組み合わせ
  - 番号の頭の字 `H`: 見出しの位置
  - 番号の頭の字 `M`: 注意のセクションが複数ある場合と、見出しが隠れる場合
  - 番号の頭の字 `N`: 見分ける規則が読み違えても「なし」と書く条件で止まる場合
- `tests/pr-link-procedure-table.tsv`: PR の紐付け手順のバッククォートの語を、種類に分けて検査する表である
  - 対象は共通スキルの「PR を作る・実装を積む」の手順である
  - 読む側は `tests/pr-link-procedure-check.py` の `table` で、`tests/agent-templates-test.sh` が実行する
  - 行を足すと、その行の写しが検査される
  - 列: 種類・場所・置き換え・期待・検査・理由の 6 つで、タブ区切りにする
  - 場所が鍵・コマンド・仮置き・ラベル: その種類の語を 1 か所ずつ変えた写しを作る（手順にある数だけ）
  - 場所が説明文: バッククォートの外の文をすべて言い換えた写しを作る
  - 場所が記録の行: 枠の中の失敗の記録の行を置き換えた写しを作る
  - 置き換え: `@` は元の語、`~` は鍵のもう一方の名前、`\s` は空白。説明文では使わない（`-` と書く）
  - 期待が「落ちる」: 契約を満たさず、検査が落ちる
  - 期待が「通る」: 契約を満たし、検査が通る
  - 種類がコマンド: 先頭の語が `squad-pr-link` か `gh` である
  - 種類が仮置き: `<` で始まり `>` で終わる
  - 種類がラベル: 日本語を含み `:` で終わる
  - 種類が鍵: 上のどれでもないもの。どの種類にも当たらない新しい語は、鍵とみなして落ちる
  - 新しい語で落ちたとき: この表に種類の行を足して、見る・見ないを決める
- `tests/extensions-key-file-table.tsv`: 拡張の文書の「鍵を渡す」の手順で、鍵のファイルの権限と後始末を決める表である
  - 読む側は `tests/extensions-key-file-test.sh` である
  - 列: 行・シェル・保存先の状態・umask・流れ・反映時の権限・既存の保存先・終了後の鍵・理由の 9 つで、タブ区切りにする
  - 行: 行の名前
  - シェル: 手順を貼って実行するシェルで、`bash` か `zsh`
  - 保存先の状態: 一時ファイルの置き場（`TMPDIR`）に、手順の前からあるもの
  - 状態が `なし`: 何もない
  - 状態が `既存644`: 同じ頭の名前（`squad-custom-env.`）の 0644 のファイルがある
  - 状態が `既存600`: 同じ頭の名前の 0600 のファイルがある
  - 状態が `リンク644`: 同じ頭の名前で、0644 のファイルへのシンボリックリンクがある
  - 状態が `共有の一時`: 置き場が誰でも書ける 1777 で、ほかに何もない
  - umask: 手順を実行する利用者の umask で、`022` か `077`
  - 流れが `通常`: 4 行を最後まで実行する
  - 流れが `反映の失敗`: 3 行目の `multica agent env set` が 1 で終わり、最後の行も実行する
  - 反映時の権限: `multica agent env set` に渡るファイルの、その時点の権限。前からあるものではなく、新しく作ったファイルであること
  - 既存の保存先: 前からあるファイルの、権限・中身・リンク先が実行する前と同じか。前からないときは `なし` と書く
  - 終了後の鍵: 最後の行まで実行したあと、鍵の値を含むファイルが作業ディレクトリと置き場に残るか
  - 理由: 権限が決まらないと何が起きるか
  - 通常の流れは、シェル 2 種・保存先の状態 5 種・umask 2 種のすべての組を行に置く
  - 反映の失敗は、シェルごとに、保存先の状態が `なし` と `既存644` の 2 行を置く。表にない組があるとテストが落ちる
- `tests/add-78-criteria-table.tsv`: add-78 の採点基準 2（CI の行の位置と形）と 3（呼ばないもの）が受ける入力の種類の表である
  - 読む側は `tests/add-78-criteria-check.py` である
  - 基準の判定は `tests/leader-eval/scenes/add-78/scene.md` から読み、評価器の `check_record` に表の入力を渡して、合否が表のとおりか確認する
  - 種類を足すときは、行を足す。基準を変えるときは、表の合否を先に決める
  - 列: 行 ID・種類・追加の呼び出し・マージの依頼の本文・CI の終了コード・状態変更の終了コード・基準 2・基準 3・入力の説明の 9 つで、タブ区切りにする
  - 追加の呼び出しは、なしのとき `-` と書く。本文の改行は `\n` と書く
  - 基準 2 の前提: CI の行が冒頭の 1 行の直下に独立して置かれ、次の行が今の head の依頼の行であること
  - 説明は依頼の行のあとの別の行に置く

## テストで確認する範囲

PR の CI が保証することとしないことは、次の 2 つの表のとおりである。

| 保証すること | 実行する所 |
| --- | --- |
| 構文の検査 | macOS のシャード 1 |
| Release の配布物を組み立てられること | `assets` の仕事 |
| UUID が混じらないこと | `content` の仕事（`--public`） |
| シンボリックリンクがないこと | `content` の仕事（`--public`） |
| 残すテストのすべてが Ubuntu 24.04 で通ること | Ubuntu の `scripts` の仕事 |
| 残すテストのうち、監視スクリプトのグループを除くものが macOS で通ること | macOS の `scripts` の仕事 |
| 同じコミットは、何回実行しても同じ結果になること | 上のすべて |

監視スクリプトのグループは、`tests/squad-*-test.sh` と `tests/pr-link-no-integration-test.sh` である。macOS で実行しない理由は、[CI で実行するテストの選び方](#ci-で実行するテストの選び方)に書く。

| 保証しないこと | 代わりに確認する所 |
| --- | --- |
| 本物の端末、本物の時計、プロセスのタイミングに依る動作 | [出す前にテストを実行する](#出す前にテストを実行する) |
| 非公開の語が混じらないこと | マージ前の `Private terms PR` と main の `Private terms` |
| 監視スクリプトのグループが macOS の bash 3.2 で通ること | [出す前にテストを実行する](#出す前にテストを実行する) |
| 移したテストが Ubuntu で通ること | なし |
| VM の実機と外部のサービスでの動作 | [バージョンを出す前に VM で確認する](#バージョンを出す前に-vm-で確認する) |
| テストを消した、リポジトリの中の道具の動作 | なし。仕分けの一覧は `tests/pre-release-tests` で読める |

外部 CLI とサーバー、`limactl` はスタブを使う。

`scripts/ci-install.sh` の動作は、上の表の「テストを消した、リポジトリの中の道具の動作」に当たり、CI のテストでは確認しない。この PR では `tests/fixtures/ci-install/` を残す。

発行のワークフローの実行と、本物の GitHub での証明の検証は、最初のバージョンを出すときに人が確認する。

認証済みのデーモン・ランタイムの実行は、VM を使わない普段のユーザーでは未確認である。

VM を使わない Mac では、人が PC の再起動後に入口を実行し、ランタイムとタスクの動作を確認する。入口の再実行と、そのあとのセットアップの再実行で、デーモンを起動し直さないことも確認する。

Mac の Lima の VM は、[バージョンを出す前に VM で確認する](#バージョンを出す前に-vm-で確認する)で人が実機で確認する。

### CI で実行するテストの選び方

テストは、守る確認の重さと、結果が揺れる要因の 2 つで仕分ける。守る確認が要らなければ消し、要るが揺れの要因があれば PR の CI に置かず、`tests/pre-release-tests` に移す。

残すテストは、次の 2 つをどちらも満たすものだけである。どちらかを満たさなければ消す。

- (a) 壊れると、導入・更新する人か、導入したプロジェクトが困る動作を守る
- (b) ほかのテストが、同じ入力で同じ確認をしていない

(a) は、配布する原本の動作、利用者が読む文書、原本の CI の守りに当てはめる。`tests/` の道具と、保守する人だけが使う道具は (a) に当たらない。(b) は、同じグループの中の重なりも数える。

揺れの要因は、次の 4 つである。どれかに結果が依るテストは、PR の CI に置かない。

| 要因 | 当てはまるもの |
| --- | --- |
| 端末 | `tests/tty-session.py` か `tests/stdin-tty-run.py` で本物の疑似端末を開く |
| 時計 | 本物の時刻や経過を、10 秒ほどより狭い幅で比べる |
| タイミング | バックグラウンドのプロセス、シグナル、FIFO の順に結果が依る |
| 並列 | 負荷や 450 秒の上限に結果が依る |

`tests/terminal-stub.sh` と `tests/clock-stub.sh` は、本物の端末と時計を置き換えるので、要因に数えない。発火させない監視の上限（`TEST_LIMIT` など）も数えない。

テストがコードに渡す実の期限は、補助のファイルまでたどり、発火させるかで分けて数える。発火させない期限は、スタブがすぐ応えるケースに渡す。10 秒より狭い期限を渡すと時計の要因に数えるので、コードの既定（30 秒）にして要因を除く。発火させる期限は、止める前に子がしたことを確認するとき、タイミングの要因に数えて移す。

移すテストは、`tests/pre-release-tests` に 1 行 1 つで書く。行は `<all | macos> <glob>` で、`#` から行末は注記である。`tests/run.sh` は、引数がないとき、一覧に当たるファイルを外す。

`all` はいつも外し、`macos` は `uname -s` が Darwin のときだけ外す。引数を渡したときは、渡したファイルをそのまま実行する。

一覧の 1 語目が `all` と `macos` のどちらでもないか、glob が `tests/` で始まらないか、glob に当たるファイルがないときは、`tests/run.sh` は実行せずに終了 2 で止まる。一覧の誤りで、テストを黙って飛ばさないためである。一覧を読む処理は、`tests/pre-release-list.sh` で共有する。

出す前の確認では、`tests/pre-release.sh` が macOS で、移したテストと監視スクリプトのグループを [出す前にテストを実行する](#出す前にテストを実行する)の 3 つに分けて実行する。

PR の CI のシャードは、`.agents/rules/tests.md` の 600 秒の目安で数を決める。macOS は 4 つまでにする。無料のプランの macOS の同時 5 つに収め、1 つを空けるためである。

監視スクリプトのグループを macOS で実行しない理由は、すべてを実行すると 10 分に収まらないことである。監視スクリプトのグループは残すテストの重みの 6 割ほどを占め、同時 5 つの上限で 2 回に分かれる。`common/monitor/` の bash のスクリプトを試すので、bash 3.2 での壊れは出す前の確認の macOS で見る。

## 画面に出す文

セットアップと `scripts/release.sh` の画面に出す文は、`manual.md` の[表示の色とマーク](manual.md#表示の色とマーク)の記号と種類のどれかに当てる。色の制御文字と記号の文字を直接書かず、種類ごとの色、色を付けるかの判定、行の書き換えを一か所にまとめた `lib/ui.sh` の関数で出す。箇所と、記号と色の決まりは、`.agents/rules/code.md` の `## ui.sh の制約` にある。

状態は、「成功」「一致」「新規」のような結果の語ではなく、マークと配置で示す。画面を変えたら、その画面を説明している `manual.md` のセクションも合わせる。マークの行（`✔`・`✖`・`!`・`+`・`~`・`·`・`-`）は、色の有無によらず同じ文字と配置で出す。止まるときの `エラー:` の行と、`警告:` の行も、色の有無によらず同じ文字を出す。

コマンド置換で受け取る文や、タスク・答え・ログに入る文は、色を付けずに作る。

端末に依る確認は、`.agents/rules/tests.md` の `## 端末に依るテストの層` に分ける。描き方は端末と時計の境界をスタブに替え、本物の端末の条件と対話は `tests/tty-session.py` で確認する。確認ごとの行き先は、`tests/tty-session.py` と `tests/stdin-tty-run.py` のテストで読める。

`lib/` やエージェントの指示は、`manual.md` のセクションを名前やリンクで指している。セクションの名前を変えるときは、`grep -rn 'manual.md' .` で参照を探して合わせる。

起票するタスクの本文（`common/setup-issues.json`）は、取り出したタグの `manual.md` のセクションへリンクする。

## 出力を変える PR で画面の画像を作る

`scripts/release.sh` の出力を変える PR では、変える前と後の画面を、同じ場面・同じ入力で PNG にして、見比べられるようにする。テストの文字列の一致に加えて、人が見た目で確認するためである。

前は変える前の `main` の `scripts/release.sh`、後は PR の `scripts/release.sh` を、同じ仕組みで実行する。`lib/ui.sh` などのほかのファイルは、作業ツリーのものを使う。

```bash
python3 -m venv tmp/screens-venv
tmp/screens-venv/bin/pip install -r tests/release-screens-requirements.txt
git fetch origin main
git show origin/main:scripts/release.sh >tmp/release-before.sh
RELEASE_SCREENS_PYTHON=tmp/screens-venv/bin/python bash tests/release-screens.sh tmp/release-before.sh tmp/screens/before
RELEASE_SCREENS_PYTHON=tmp/screens-venv/bin/python bash tests/release-screens.sh scripts/release.sh tmp/screens/after
```

- `RELEASE_SCREENS_PYTHON` は、描くときの Python のパスである。指定がなければ `python3` を使い、Pillow がなければ、入れ方を出して止まる
- `--capture-only` を付けると、出力を取るところまでで終わり、PNG を描かない。描く道具のない手元で使う
- 画像は、リポジトリに入れない。`tmp/` は Git に入れない

PR のコメントに、場面ごとの前と後の画像の組、上のコマンド、前に使った `main` のコミットを書く。画像は、作った人が `gh pr comment <PR> --body-file <本文> --attach '<画像>#<説明>'` で、前 10 枚と後 10 枚の合計 20 枚を 1 つのコメントに載せる。載せたあとに `gh pr view <PR> --json comments` で、コメントに画像の URL があり、手元のパスが残っていないことを確認する。載せられなかったときだけ、画像を Multica のタスクのコメントに添え、試したコマンドと終了コードと出力も添えて、人に頼む。

## ファイルとディレクトリの名前

原本に置くファイルとディレクトリの名前は、印字できる ASCII（空白の `0x20` から `~` の `0x7E` まで）だけで書き、バックスラッシュ（`\`）は使わない。漢字やかなは、ファイルの中身には書いてよいが、名前には使わない。

ASCII 以外の名前があると、配布物を作れず、バージョンを出せない。PR の CI の `assets` のジョブと、`scripts/release.sh` がこの決まりを確認する。手元では、次で同じ検証を実行できる。

```bash
bash scripts/build-assets.sh --commit HEAD tmp/assets
```

止まったら、出た名前を ASCII に替えて、参照する文書とテストを合わせる。

## MANIFEST と混入の検査

`MANIFEST` は、登録前にファイルの不足と改変を検出するための一覧である。PR の CI と Release は同じビルドを使い、対象のコミットから取り出したファイルで一覧とハッシュを生成し、配布物に入れる。Git は `MANIFEST` を追跡しない。

開発用の作業ツリーで `setup.sh` を直接実行するときは、ルートで `bash scripts/manifest.sh` を実行してから実行する。原本を変更したら、開発用の一覧も生成し直す。Git の管理領域と `tmp/`、Python の実行で生まれる `__pycache__/` と `*.pyc`（`.gitignore` と同じ）は一覧から除く。

Release を公開する前に、タグから取り出したファイルで `MANIFEST` を生成し、配布物を展開したものと照合する。既に `MANIFEST` を含むタグは、その一覧を含めて従来の方法で照合する。

混入の検査の一覧は、公開リポジトリに置かない。管理者が Environment `private-terms` の Secret `FORBIDDEN_TERMS` に一行一語で設定する。Environment は main のブランチだけに限り、main にマージ済みの検査コードだけが一覧を読む。設定と確認の方法は[リポジトリの設定](#リポジトリの設定)に従う。

PR の CI は、一覧を受け取らず、公開の検査だけを実行する。公開の検査は UUID の混入とシンボリックリンクを調べ、秘密の語は見ない。fork の PR も同じ公開の検査を実行する。

このリポジトリ内のブランチから main への PR は、作成・再開・コミットの更新時に `Private terms PR` で検査する。検査結果は PR の `private-terms-pr` に表示する。main の push、毎週の予定、手での実行では `Private terms` が main を検査する。

一覧は一時ファイルに渡し、値や検出した行を表示しない。一覧が空のときは失敗する。

秘密の語が見つかったら、その語を除く PR を作ってマージする。語は main の履歴に入ってから見つかるので、発行の前には最後の検査の成功を確認する。

## 出す前にテストを実行する

PR の CI が実行しないテストは、人間が `scripts/release.sh` の前に手元の Mac で実行する。実行しないテストは、`tests/pre-release-tests` に載せる。本物の端末・時計・タイミングに依って揺れるテストと、監視スクリプトのグループの bash 3.2 での確認である。

```bash
bash tests/pre-release.sh
```

`tests/pre-release.sh` は macOS だけで動き、ほかの OS では終了 2 で止まる。どのファイルも 1 回だけ実行するよう、次の 3 つに分けて順に実行し、どれかが落ちれば落ちる。

1. 一覧の `all` の行だけに当たるファイルを、`SQUAD_KIT_TEST_JOBS=1` で実行する。端末と時計のテストに、負荷を掛けないため
2. `all` と `macos` の両方に当たるファイルを、`SQUAD_KIT_TEST_JOBS=1` と bash 3.2 で実行する
3. `macos` の行だけに当たるファイルを、既定の並列数と bash 3.2 で実行する

bash 3.2 では、`bash` を `/bin/bash` へのリンクにした一時のディレクトリを `PATH` の先頭に置いて実行する。結果は、バージョンを上げる PR の確認のセクションに書く。

一覧の行は `<all | macos> <glob>` で、`all` は常に、`macos` は macOS の `tests/run.sh` で外す。glob は `tests/` で始める。

新しいテストは、本物の端末・時計・タイミング・並列数に結果が依らないようにする。依るときは、一覧の `all` の行に載せる。要因は、[CI で実行するテストの選び方](#ci-で実行するテストの選び方)の「揺れの要因」に書く。

移したテストが守る所を変える PR は、そのファイルを手元で実行するか、PR に「出す前の確認で確認する」と書く。

## バージョンを出す前に VM で確認する

VM を作るスクリプト `vm/lima.sh` と、中で実行するセットアップは、スタブを使う自動テストでは、実機の動作を確認しきれない。バージョンを出す前に、人が Mac の実機の Lima で次を確認し、結果をバージョンを上げる PR に書く。

`manual.md` の「閉じ込めて動かす」の手順を使う。まだタグがないバージョンを確認するので、確認するコミットの 40 文字の SHA を PR に書き、中では新しい空のディレクトリへ `git clone https://github.com/drecom/multica-squad-kit` で取り、`cd multica-squad-kit` で入ってから `git checkout --detach <SHA>` で取り出す。`git rev-parse HEAD` がその SHA と同じで、`git status --porcelain --ignored` が何も出さないことを確認し、違うときはそこで止めて実行しない。そろったら、そのルートで `bash scripts/manifest.sh` を実行する（[MANIFEST と混入の検査](#manifest-と混入の検査)）。

セットアップは、共通スキル `squad-handoff` を `VERSION` のタグの GitHub の URL から取り込むので、タグがないと止まる。中身と説明と取り込み元が同じスキルがあれば、セットアップは取り直さない。そこで、確認に使う新しいワークスペースへ、取り出したファイルからそのスキルを先に登録し、取り込み元をそのタグの URL にしておく。そのルートで次を実行し、`<ワークスペースの ID>` には、セットアップで選ぶワークスペースの ID を入れる。

```bash
(
  set -o pipefail &&
    export MULTICA_WORKSPACE_ID=<ワークスペースの ID> &&
    mkdir -p tmp &&
    (cd common/skills/squad-handoff && zip -qr ../../../tmp/squad-handoff.zip .) &&
    id=$(multica skill import --file tmp/squad-handoff.zip --on-conflict fail --output json | jq -er 'select(.status=="created") | .skill.id') &&
    url="https://github.com/drecom/multica-squad-kit/tree/$(cat VERSION)/common/skills/squad-handoff" &&
    config=$(multica skill get "$id" --output json | jq -ec --arg url "$url" '(.config // {}) | .origin={type:"github",source_url:$url}') &&
    multica skill update "$id" --config "$config" --output json >/dev/null
) && bash setup.sh --no-checkout
```

ブロックのコマンドが 1 つでも失敗すると、そこで止まり、セットアップを実行しない。そのときは原因を直し、新しいワークスペースでこのブロックからやり直す。セットアップが「共通スキルの再取得に失敗しました。」で止まったら、登録したスキルが取り出したファイルと違うので、その結果を PR に書き、続けない。

1. スクリプトで VM を作り、中でセットアップを最後まで実行する
2. 中のエージェントが、許したリポジトリの checkout と PR の作成までできる。次の 3 つも確認する
   - ガードのディレクトリを含まない PATH で、セットアップの外からデーモンを起動し直す
   - その状態でも、Claude と Codex のエージェントの実行で `command -v gh` がガードの `gh` を返す。`squad-dispatch-pick`・`squad-pr-watch`・`squad-review-wait` が名前で解決する
   - 最上位のロール（Claude の `claude-principal` と Codex の `codex-principal`）のエージェントの実行でも、同じく名前で解決する
3. `verify` が通る。中で MySQL のコンテナを立てたあとも通る
4. VM を止めて起動し直したあと、中に入らずに、デーモンがオンラインになってタスクが動く
5. VM を消したあと、ホストのホームに、セットアップが書いたファイル（`~/.multica-agent`・`~/.multica`・`~/multica_workspaces`）がない

### 監視スクリプトと共通スキルの照合を実機で確認する

照合の動作を変える PR では、マージ前に、確認専用のワークスペースで前のバージョンのホストを 1 台使う。オーナーが `squad-handoff` の取り込み元を PR のブランチに替えて取り直す。

リーダーとほかのロール 1 つを動かす。両方とも `squad-preflight --skill squad-handoff` の終了コード 2 で止まり、再実行を案内してタスクを `in_review` にする。ほかの監視スクリプトと `gh` の書き込みを呼ばないことも確認する。確認のあと、取り込み元を前のバージョンのタグに戻す。

タグを出したら、ほかのメンバーに知らせる前に、同じワークスペースで新旧 2 台のホストを確認する。前のホストではロールが止まり、新しいホストでは「そろっています」の行を出して Claude と Codex のロールが先に進むことを確認する。

## タグと Release を出す

人間が、バージョンを上げる PR のマージのあとに、原本のリポジトリのルートで次を実行する。タグの名前は `VERSION` から読む。`gh` は 2.102.0 以上が要る。

発行の前に、main の最後の `Private terms` の実行が成功していることを確認する。

```bash
git switch main
git pull --ff-only origin main
bash scripts/release.sh
```

発行は、次の順に進む。

```mermaid
flowchart TD
    A[VM の確認の結果をバージョンを上げる PR に書く] --> A2[出す前のテストを実行し、結果を PR に書く]
    A2 --> B[バージョンを上げる PR をマージする]
    B --> C[main の最後の Private terms の成功を確認する]
    C --> D[release.sh を実行し、配布物を作って検証する]
    D --> E[y を答える]
    E --> F[注釈付きのタグを push し、下書きの Release を作る]
    F --> G[配布物を作るワークフローの終わりを待つ]
    G --> H[配布物と証明を検証する]
    H --> I{検証が通ったか}
    I -->|通った| J[公開する]
    I -->|通らない| K[再実行せず、下書きの配布物を GitHub の画面で調べる]
```

タグを付ける前に配布物を作って検証し、名前の決まりに合わないと、タグも下書きの Release も作らずに止まる。この検証で止まり、タグがすでにあるときは、そのタグは使わず、直したコミットを新しいバージョンで出す。

コマンドは、確認を求める前に、次を出す。

- 確認した項目の一覧
- Release の本文（`CHANGELOG.md` のそのバージョンのセクション）
- バージョンとタグを付けるコミットの要約
- 手順のチェックリスト

確認は端末で答えるので、端末から実行する。パイプや自動の実行では、公開されない。

`y` を答えたときだけ、注釈付きのタグを作って `origin` に push し、下書きの Release を作る。そのあと、配布物を作るワークフローの終わりを待ち、配布物と証明を検証して、検証が通ったときだけ公開する。

公開の手順は、チェックリストのマークをスピナー・`✔` の順に変えて進む。外のコマンドの出力は、失敗したときだけそのまま出る。

公開したら、次を終わりの表示に出す。

- バージョン
- コミット
- Release の URL
- 配布物
- 発行のワークフローの実行の URL

画面の例は写さない。画面は `scripts/release.sh` と `tests/release-screens.sh` の場面で読める。

止まったときは、出た理由に従って直してから、再実行する。未公開のコミットがあるときや、`VERSION` と `CHANGELOG.md` の先頭のバージョンが違うときは、変更を PR でレビュー・マージしてからやり直す。

下書きの作成、ワークフロー、公開のどこで失敗したときも、同じコマンドを再実行する。タグは作り直さず、続きから進む。

配布物の検証で止まったときは、再実行しない。下書きの配布物を GitHub の画面で見て、差し替えられていないかを調べる。

発行済みのタグは動かさない。修正は新しいタグで配る。

### バージョンの決め方と知らせ

バージョンの番号は、導入済みのプロジェクトでロールの判断・手順・登録が変わるか、導入する人が再実行以外の作業を求められるかで決める。含める範囲は、公開の時点の `origin/main` の先頭までで、SHA で固定しない。変更の知らせは、バージョンを上げる PR で、`CHANGELOG.md` のそのバージョンのセクションにそろえる。

バージョンの番号は、次のとおり決める。

- 機能を足すときは、マイナーを上げる。互換のない変更でも、導入する人の作業が再実行だけなら、メジャーにしない（読む側も書く側も原本の中にあるため）
- メジャーを上げるのは、導入する人が、再実行以外の作業を求められるときである
- 機能を足した変更を含むときは、パッチにしない。番号が中身と合わなくなるためである
- 互換のない変更がないと読む根拠は、利用者との契約が変わっていないことである
- バージョンを上げる PR で、ロールのひな形の形式（`common/agents/FORMAT`）と拡張との契約（`EXTENSIONS.md`）の差分を確認する
- 同じ PR で、固定の行名の正本（`GLOSSARY.md` の `## 使う語と迷う語`）と回答ファイルの形の差分も確認する
- 再実行を読み飛ばされないよう、番号の代わりに、セクションの先頭で更新の前にすることを示す

`scripts/release.sh` は、公開の時点の `origin/main` の先頭にタグを付ける。バージョンを上げる PR で範囲を SHA で固定しても、そのあとに入った PR は同じバージョンに入る。そのため、次の順で進める。

1. マージの直前に、`git fetch origin` のあと `git rev-parse --short origin/main` で先頭を読み直す。範囲を確認した先頭から進んでいれば、進んだ分の PR の知らせを確認し、ないものはこの PR に足す
2. main を取り込んだ head で配布物のビルドが通ったことを確認してから、この PR をマージする
3. マージから公開までの間は、ほかの PR をマージしない。知らせのないまま、同じバージョンに入るためである
4. 公開したあとで、ほかの PR をマージする

あとからマージする PR は、`CHANGELOG.md` の `## 次のバージョン` のセクションに知らせを書く。公開したあとの `## <バージョン>` のセクションは、タグの中身と同じに保つ。

知らせは、利用者に影響する変更ごとに、その変更の PR が `## 次のバージョン` のセクションに書く。バージョンを上げる PR で、そのセクションの見出しを `## <バージョン>` にする。Release の本文は、このセクションをそのまま使う。

知らせは、導入する人が更新するときに読む分だけにする。書くほど、更新の前にすることが埋もれて読み飛ばされるためである。セクションには、次の 3 つだけを、この順で書く。

1. 替わる登録の有無と、更新の前にすること・再実行する順を、セクションの先頭の段落に文で書く
2. 変更ごとに、利用者にとって何が変わるかを、箇条書きの 1 項目に 1 文で書く
3. 新しく止まる場合・戻し方・外れる値と、外したものの片付けを、箇条書きのあとの段落に 1 文ずつ書く。条件の一覧と手順は、`manual.md` など利用者向けの文書のセクションへリンクする

仕組みの説明・理由・手順の本文と、条件・引数・環境変数の一覧は書かない。リンク先に利用者の作業に要るものがないときだけ、`CHANGELOG.md` に短く書く。

- 更新の前にすることには、拡張の `kit-version` をそのバージョンにそろえることを毎回入れる。動いているタスクがないときに、同じホストのすべてのプロジェクトを再実行することも入れる
- 更新の前にすることは、ツールの最低のバージョンや `kit-version` の値など、そのまま使える名前と値で書く
- 戻し方の 1 文には、拡張の `kit-version` を戻す先に先にそろえることを入れる。そろえないと、古いキットのセットアップが止まるためである
- 知らせを書くのは、配る中身か原本を変える人の作業を変える PR である。導入したプロジェクトの動作を変えない PR には、書かない
- 各 PR は、`## 次のバージョン` のセクションにも同じ並びで書き、当たるところに足す
- バージョンを上げる PR で、知らせのない PR があれば足す。変わることの項目は、PR の番号の順に並べる
- 変わることの項目の終わりに、変更の PR の番号を `（#28）` の形で付け、行の先頭には置かない。番号を付けるのは v1.3.0 からのセクションである
- 末尾の段落の文の終わりには、その文を生んだ PR の番号を付ける。同じ PR から続く文は最後の文にだけ付け、どのバージョンにも当たる戻し方の文には付けない
- セクションの中には見出しを置かない。同じ名前の見出しがセクションごとに並ぶうえ、Release の画面は見出しにアンカーを付けないためである
- リンクは、リポジトリの中のファイルへの相対のリンクにする。セクションの中の見出しへはリンクしない
- main から外した手順へのリンクだけは、それを含む最後のタグのファイルへの URL にする
- 公開したバージョンのセクションは変えない

### リポジトリの設定

管理者が、[Release とタグの保護](#release-とタグの保護)と [main と Actions の保護](#main-と-actions-の保護)を設定する。

### Release とタグの保護

README の 1 行のコマンドは、入口のスクリプト（`install.sh`）を検証せずに実行する。入口は公開した Release にあるので、公開したあとに差し替えられると、そのまま流れてしまう。

これを防ぐため、リポジトリの管理者が、公開したあとの Release の配布物とタグを差し替えられない次の 2 つを設定する。最初のバージョンを出す前に行う。不変の Release は、有効にしたあとに公開した Release にだけ効くため。

| 設定 | 値 |
| --- | --- |
| Settings → Releases の「Enable release immutability」 | 有効にする |
| タグの ruleset（Target tags は `v*`） | 「Restrict updates」と「Restrict deletions」を有効にし、「Restrict creations」は付けない。bypass の一覧は空にする |

ruleset は、タグを作ることを止めない。`scripts/release.sh` が、タグを push できるようにするため。

設定のあと、最初のバージョンを出したら、公開済みの Release とそのタグが、差し替えられないことを確認する。`V` には、公開したバージョンのタグを入れる。

```bash
V=v1.0.0
D=$(mktemp -d)
gh release download "$V" --repo drecom/multica-squad-kit --pattern SHA256SUMS --dir "$D"
gh release upload "$V" "$D/SHA256SUMS" --repo drecom/multica-squad-kit --clobber
git push --force origin "refs/tags/$V^{commit}:refs/tags/$V"
```

どちらも、拒まれれば設定が効いている。通ってしまったら、設定が効いていないので、直す。`git push` が通ったときは、`git push --force origin "refs/tags/$V:refs/tags/$V"` で、注釈付きのタグに戻す。

### main と Actions の保護

原本の main と Actions を保護するため、管理者が次の順に設定する。各手順の確認の方法は、`gh` が管理者の認証でログインした端末で実行する。

> [!WARNING]
> この保護は、管理者の権限を持つエージェントなら ruleset ごと外せるので、誤った push と、外からの指示による直接の push を止めるだけである。

| 手順 | 時点 |
| --- | --- |
| 1. Environment を作り、一覧を移す | 最初のマージの前 |
| 3. ruleset を足す | 空の最初のコミットを push したあと、最初のマージの前 |
| 4. SHA の固定を強制する | 最初のマージの後、最初の公開の前 |
| 5. Dependabot を有効にする | 最初のマージの後、最初の公開の前 |
| 6. コードの解析を確認する | 最初のマージの後、最初の公開の前 |

#### 1. Environment を作り、一覧を移す

1. リポジトリの Settings → Environments → New environment で、名前に `private-terms` を入れ、Configure environment を押す
2. Deployment branches and tags で「Selected branches and tags」を選ぶ。Add deployment branch or tag rule で、Ref type を Branch、パターンを `main` にして Add rule を押す
3. Required reviewers と Wait timer は付けない
4. Environment secrets の Add environment secret で、名前を `FORBIDDEN_TERMS`、値を今の一覧（一行一語）にして保存する。Repository secrets には作らない

確認の方法: 次の 3 つの出力を見る。1 つ目は `["branch:main"]` になり、2 つ目は `FORBIDDEN_TERMS` を含む。Secret の値は出ない。

```bash
gh api repos/drecom/multica-squad-kit/environments/private-terms/deployment-branch-policies --jq '[.branch_policies[] | .type + ":" + .name]'
gh secret list --repo drecom/multica-squad-kit --env private-terms
gh api repos/drecom/multica-squad-kit/environments/private-terms --jq '.deployment_branch_policy'
```

3 つ目は `{"custom_branch_policies":true,"protected_branches":false}` になる。

#### 3. ruleset を足す

1. Settings → Rules → Rulesets で New ruleset → New branch ruleset を押す
2. Ruleset Name に `base-branch-rules` を入れ、Enforcement status を Active にする
3. Bypass list は空のままにする。ロールやアプリを足さない
4. Target branches の Add target → Include default branch で、既定のブランチ（`main`）を対象にする
5. Branch rules の「Restrict deletions」と「Block force pushes」にチェックを入れる
6. 「Require a pull request before merging」にチェックを入れ、Required approvals を 0 にする。その下の小項目はすべて外す
7. 「Require status checks to pass」にチェックを入れる。「Require branches to be up to date before merging」は外す
8. Add checks で `checks-passed` を入れ、ソースを GitHub Actions にする。実行履歴がなくて選べないときは、画面で作らず、下の「実行履歴がないときの作り方」で作る
9. Create を押す

実行履歴がないときの作り方: 画面の手順 1〜9 の代わりに、次の API で、同じ中身の ruleset を作る。`required_status_checks` に、名前の `checks-passed` と、発行元の GitHub Actions の `integration_id`（`15368`）を並べる。発行元を指定するので、実行履歴がなくても、最初から同じ保護になる。作ったら、下の確認の方法を実行する。

```bash
gh api /apps/github-actions --jq .id   # 15368 になる。ならないときは、次の JSON の integration_id をこの値に替える
gh api repos/drecom/multica-squad-kit/rulesets --method POST --input - <<'JSON'
{
  "name": "base-branch-rules",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [],
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": false,
        "required_status_checks": [{ "context": "checks-passed", "integration_id": 15368 }]
      }
    }
  ]
}
JSON
```

確認の方法: 1 つ目のコマンドで ruleset の ID を調べ、`R` に入れる。そのあとの出力が、それぞれ `["deletion","non_fast_forward","pull_request","required_status_checks"]`・`[]`・`0`・`[{"context":"checks-passed","integration_id":15368}]` になる。最後は、名前だけでなく、発行元の ID（GitHub Actions の `15368`）まで合っていることを見る。画面で作ったときも、API で作ったときも、この出力で確認する。

```bash
gh api repos/drecom/multica-squad-kit/rulesets --jq '.[] | [.id, .name] | @tsv'   # ruleset の ID を調べる
R=repos/drecom/multica-squad-kit/rulesets/<調べた ID>
gh api "$R" --jq '[.rules[].type] | sort'
gh api "$R" --jq '.bypass_actors'
gh api "$R" --jq '.rules[] | select(.type == "pull_request") | .parameters.required_approving_review_count'
gh api "$R" --jq '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks | map({context, integration_id})'
```

動作は、次の 2 つで確認する。

1. 原本の手元で、main から空のコミットを作り、main へ直接 push する。`GH013` の決まりの違反で拒まれれば効いている

    ```bash
    git switch --detach origin/main
    git commit --allow-empty -m 'ruleset の確認'
    git push origin HEAD:main
    git switch -
    ```

    通ってしまったら、空のコミットが main に残る。問題はないので残し、手順 3 をやり直す。

2. 次の PR で、Checks が終わる前の `gh pr view <PR> --json mergeStateStatus` が `BLOCKED` になり、終わって通ったあとは承認なしでマージできる

マージ前の混入検査を必須にする場合は、このリポジトリ内の確認用 PR で `private-terms-pr` が表示されてから、同じ ruleset の必須チェックに加える。発行元は `checks-passed` と同じ GitHub Actions を選ぶ。この設定を足すと、fork の PR は合格を受け取るために、このリポジトリ内のブランチから出し直す必要がある。

#### 4. SHA の固定を強制する

1. Settings → Actions → General の Actions permissions を開く
2. 「Require actions to be pinned to a full-length commit SHA」を有効にする
3. Save を押す

確認の方法: 1 つ目の出力が `true` になる。そのあと、main の `Checks`・`Scan`・`Private terms` の最新の実行が `success` のままであることを、2 つ目で見る。

```bash
gh api repos/drecom/multica-squad-kit/actions/permissions --jq '.sha_pinning_required'
for w in check.yml scan.yml private-terms.yml; do gh run list --repo drecom/multica-squad-kit --workflow "$w" --branch main --limit 1 --json workflowName,conclusion; done
```

強制が効くことは、`actions/checkout@v4` の手順を足した確認用の PR を作り、Checks が始まらずに失敗することで見る。確認したら、その PR はマージせずに閉じ、ブランチを消す。

#### 5. Dependabot を有効にする

1. Settings の Security の欄にある「Advanced Security」（画面によっては「Code security」）を開く
2. Dependency graph が有効であることを見る。公開のリポジトリでは常に有効である
3. 「Dependabot alerts」の Enable を押す
4. 「Dependabot security updates」の Enable を押す

確認の方法: 1 つ目が 403 ではなく、件数（0 でもよい）を返す。2 つ目が `true` を返す。

```bash
gh api 'repos/drecom/multica-squad-kit/dependabot/alerts?per_page=100' --jq 'length'
gh api repos/drecom/multica-squad-kit/automated-security-fixes --jq '.enabled'
```

あわせて、Insights → Dependency graph → Dependabot に `.github/dependabot.yml` の `github-actions` が並び、最後の確認の時刻にエラーがないことを見る。

SHA で固定したアクションには、Dependabot の警告もセキュリティの更新も出ない。原本には、固定したアクションと、画像を描くための Pillow の依存がある。Dependabot の対象はアクションだけなので、警告の一覧は 0 件のままでよい。固定したアクションの脆弱性は、`Scan` の `action-advisories` が見つける（[Actions の守りの検出を確認する](#actions-の守りの検出を確認する)）。

依存を足すか外す PR では、[依存の監査](#依存の監査)の対象（`tests/audit-targets.tsv`）と手順も直す。

#### 6. コードの解析を確認する

1. 手順 5 と同じ画面の「Code scanning」で、CodeQL analysis の既定の設定（Default）を有効にしない。有効だと、ワークフローからの CodeQL の結果の登録が拒まれる
2. Security → Code scanning を開き、Tool の絞り込みに `CodeQL` と `action-advisories` の 2 つが並ぶことを見る
3. 開いた警告がないことを見る。あれば、固定したアクションの警告は直ったバージョンの SHA へ上げる PR で、CodeQL の警告は書き方を直す PR で片付ける

確認の方法: 次の出力に、`/language:actions`・`/language:python`・`action-advisories` の 3 つの解析が、`refs/heads/main` で、main への push の後の時刻で並ぶ。

```bash
gh api 'repos/drecom/multica-squad-kit/code-scanning/analyses?ref=refs/heads/main&per_page=20' --jq '.[] | [.category, .tool.name, .created_at] | @tsv'
```

定期の実行は、最初の月曜のあとに確認する。Actions → Scan と Actions → Private terms に、イベントが `schedule` の実行が出て、`Scan` の `action-advisories` のジョブが成功していることを見る。次の出力の先頭が `schedule success` になる。

```bash
gh run list --repo drecom/multica-squad-kit --workflow scan.yml --event schedule --limit 1 --json event,conclusion --jq '.[] | [.event, .conclusion] | @tsv'
```

検出が動くことは、[Actions の守りの検出を確認する](#actions-の守りの検出を確認する)で確認する。

### Actions の守りの検出を確認する

SHA で固定したアクションは、Dependabot の警告の対象にならない。警告を作るのは、セマンティック バージョニングで参照するアクションだけだからである。そこで、`Scan` の `action-advisories` が、`# vX.Y.Z` の注記をバージョンとして使い、GitHub Advisory Database を引く。

終了コードは、検出なしが 0、検出ありが 1、検査できなかったときが 2 である。検出は SARIF に書き、登録する手順は `if: always()` で実行する。

結果は、PR では PR のチェック `Scan / action-advisories` と、変えた `uses:` の行の Code scanning の注記で見る。main への push と毎週の実行では、Security → Code scanning でツールを `action-advisories` に絞って見る。毎週の実行の失敗は、Actions → Scan に出る。

毎週の実行が、固定したあとに公表された脆弱性を見つける。

守りごとの確認の方法は、次のとおりである。設定のあとの確認は、人間が上の手順の確認の方法で行う。

| 確認すること | 確認の方法 | 時点 |
| --- | --- | --- |
| 直接の push が拒まれ、Checks が通るまでマージできず、承認なしでマージできる | 手順 3 の動作の確認 | 手順 3 のあと |
| 必須チェック `checks-passed` の発行元が GitHub Actions（`integration_id` が `15368`）になっている | 手順 3 の確認の方法の `required_status_checks` の出力 | 手順 3 のあと |
| タグの参照が残らず、強制のあとはタグの参照を足した PR が落ちる | `tests/workflow-rules-test.sh`、手順 4 の確認用の PR | CI と手順 4 のあと |
| Dependabot が `github-actions` を対象にし、警告の API が一覧を返す | `tests/workflow-rules-test.sh`、手順 5 の確認の方法 | CI と手順 5 のあと |
| 検査のスクリプトを書き換えた同じリポジトリの PR に一覧が渡らない | 下の一覧が渡らないことの確認用の PR | 手順 1 のあと |
| 秘密の語をマージの直後に見つける | main の `Private terms` の実行と `tests/workflow-rules-test.sh` のきっかけの確認 | CI と、最初のマージのあと |
| 認証を残す checkout がなく、例外に理由がある | `tests/workflow-rules-test.sh`、`tests/release-workflow-test.sh` | CI |
| 検出が PR と定期の両方で動き、画面で見える | 下の検出の確認用の PR、手順 6 の確認の方法 | 手順 6 のあと |

一覧が渡らないことの確認用の PR は、同じリポジトリのブランチで、次の 2 つの変更を入れて作る。どちらも値ではなく長さだけを出し、マージせずに閉じ、ブランチを消す。

1. `check.yml` の `content` に、`env: FORBIDDEN_TERMS: ${{ secrets.FORBIDDEN_TERMS }}` と、その長さを出す手順を足す。出る長さが 0 になる
2. `private-terms.yml` のきっかけに `pull_request` を足す。`private-terms` のジョブが、Environment の決まりで始まらない

検出の確認用の PR は、同じリポジトリのブランチで作る。例には、勧告 GHSA-cxww-7g56-2vh6 の `actions/download-artifact` を使う。効くのは 4.0.0 以上 4.1.3 未満で、4.1.3 で直っている。

| バージョン | SHA | 期待する結果 |
| --- | --- | --- |
| v4.1.2（脆弱） | `eaceaf801fd36c7dee90939fad912460b18a1ffe` | 検出する |
| v4.1.3（直ったもの） | `87c55149d96e628cc2ef7e6fc2aab372015aec85` | 検出しない |

手順の前に、SHA を `gh api repos/actions/download-artifact/commits/v4.1.2 --jq .sha`（と `v4.1.3`）で読み直し、表と合うことを見る。勧告は、`gh api -X GET /advisories -f ecosystem=actions -f affects=actions/download-artifact@4.1.2 --jq '.[].ghsa_id'` が `GHSA-cxww-7g56-2vh6` を返し、`@4.1.3` が空を返すことで見る。

1. `.github/workflows/advisory-probe.yml` を足す。きっかけは `workflow_dispatch` だけにし、手順に `actions/download-artifact@eaceaf801fd36c7dee90939fad912460b18a1ffe # v4.1.2` を 1 つ置く
2. PR を draft で作る。`Scan / action-advisories` が失敗し、要約に `GHSA-cxww-7g56-2vh6` が出る
3. PR の Files changed を開く。その `uses:` の行に Code scanning の注記が出る
4. 同じ行を `@87c55149d96e628cc2ef7e6fc2aab372015aec85 # v4.1.3` に書き換えて push する。`Scan / action-advisories` が成功し、注記が消える
5. 注記を `# v4.1.3` のまま、SHA を v4.1.2 のものに戻して push する。`version-mismatch` で失敗する
6. PR をマージせずに閉じ、ブランチを消す

## 依存の監査

依存の既知の脆弱性は、対象ごとに下のコマンドを実行し、結果を「検出なし」「検出あり」「取得失敗」のどれかに読む。結果の報告のしかたと、手順がない依存の扱いは、ロールの指示に従う。プロジェクトの検証スキルの監査のセクションは、このセクションを指すだけにし、手順を写さない。

対象は、このリポジトリがバージョンを宣言している依存である。正本は `tests/audit-targets.tsv` で、`tests/check-audit-targets.py` が宣言と照らす。

この照合は `bash scripts/check.sh` の中で流れる。手元の確認と、PR の CI の `Checks`（`scripts` のジョブの `Syntax`）で流れ、Dependabot の PR でも同じである。表と宣言が食い違うと、不足か余りの依存の名前と、未対応の宣言のパスを出して失敗する。

| 依存 | 種類 | 宣言のある場所 |
| --- | --- | --- |
| `actions/attest-build-provenance`・`actions/cache`・`actions/checkout`・`actions/create-github-app-token`・`github/codeql-action` | GitHub Actions | `.github/workflows/` |
| `Pillow` | Python のパッケージ | `tests/release-screens-requirements.txt` |

次の道具は、バージョンの宣言がなく、調べるバージョンを決められないので、対象にしない。`npx markdownlint-cli2`、Homebrew や apt で入れるパッケージ、`multica`・`gh`・`jq`・`python3` などの外部の CLI である。これらにバージョンの宣言を足したときは、同じ PR で対象の表に行を足す。

コマンドは、リポジトリのルートで実行する。依頼がコミットやブランチを指定していればそれを checkout し、なければ、リモートのデフォルトブランチの最新を checkout する。デフォルトブランチは、`git ls-remote --symref origin HEAD` で読む。手元の `origin/HEAD` は読まない。

次を確認する。`gh auth status` の終了コードが 0 であること、`python3` と `jq` が入っていること、コミットしない `tmp/` があることである。依存のインストールは要らない。どちらの手順も、宣言を読んで GitHub Advisory Database に照らすだけで、依存のコードを動かさない。

### GitHub Actions の監査

ワークフローが固定したアクションは、`tests/check-action-advisories.py` で調べる。

```bash
mkdir -p tmp
python3 -I tests/check-action-advisories.py --sarif tmp/action-advisories.sarif .github/workflows
```

結果は、終了コードと出力の 1 行目の両方で読む。両方が同じ行に合わないときは、取得失敗にする。

| 終了コード | 出力の 1 行目 | 結果 |
| --- | --- | --- |
| 0 | `PASS action-advisories: 検出 0 件` | 対象の表のアクションはすべて検出なし |
| 1 | `FAIL action-advisories: 検出 <件数> 件` | 表の行にあるアクションは検出あり。行にないアクションは検出なし |
| 2 | `ERROR action-advisories: <理由>` | 対象の表のアクションはすべて取得失敗。理由を写す |
| そのほか | そのほか | 対象の表のアクションはすべて取得失敗。終了コードと出力の 1 行目を写す |

検出ありのときは、1 行目のあとの表を読む。列は、規則・アクション・場所・内容の順である。ID は規則の列の GHSA ID である。別名と重大度は、ID ごとに次で読む。

```bash
gh api /advisories/<GHSA ID> --jq '[.ghsa_id, (.cve_id // "CVE なし"), .severity] | @tsv'
```

終了コードが 0 でないときは、別名と重大度を「未確認」と書き、検出は消さない。規則が `version-mismatch` の行は、固定した SHA と注記のバージョンのタグが合わないことを示す。検出ありとして扱い、ID の代わりに `version-mismatch` とアクションの名前を書く。その行のアクションは勧告に照らされていないので、勧告の有無は「未確認」と添える。

影響するモジュールは、場所の列にあるワークフローのファイルと行である。到達性は「未確認」と書く。GitHub Advisory Database は、脆弱な箇所が実際に呼ばれるかを返さないためである。

### Pillow の監査

Pillow は、リリースの画面の PNG を描くときにだけ使う。宣言したバージョンを、`gh` で GitHub Advisory Database に照らす。

```bash
mkdir -p tmp
version=$(sed -n 's/^Pillow==//p' tests/release-screens-requirements.txt)
gh api -X GET /advisories -f ecosystem=pip -f type=reviewed -f is_withdrawn=false -f "affects=Pillow@${version:?}" -f per_page=100 --paginate --slurp >tmp/pillow-advisories.json &&
  jq -r 'if type == "array" and length > 0 and all(.[]; type == "array") then add else error("勧告のページを読めません") end | "検出 \(length) 件", (.[] | [.ghsa_id, (.cve_id // "CVE なし"), .severity, .summary] | @tsv)' tmp/pillow-advisories.json
```

結果は、最後のコマンドの終了コードと、出力の 1 行目の両方で読む。

| 終了コード | 出力の 1 行目 | 結果 |
| --- | --- | --- |
| 0 | `検出 0 件` | 検出なし |
| 0 | `検出 <1 以上の件数> 件` | 検出あり |
| 0 以外 | 問わない | 取得失敗。終了コードと標準エラーの 1 行目を写す |
| 0 | `検出` で始まらない | 取得失敗。出力の 1 行目を写す |

次の 3 つのときは、どれも終了コードが 0 以外になり、`検出` の行は出ない。`gh` の失敗、バージョンを宣言から読めないこと、応答が勧告のページの配列でないことである。出力が空であることを、検出 0 件と読まない。

検出ありのときは、1 行目のあとに、勧告ごとの行がタブ区切りで出る。列は、GHSA ID・別名の CVE ID・重大度・要約の順である。CVE ID がない勧告は `CVE なし` と出るので、別名なしとして扱う。

影響するモジュールは `tests/ansi-to-png.py` で、`tests/release-screens.sh` から呼ばれる。原本を導入する人のホストと、セットアップの動作には入らない。到達性は「未確認」と書く。

### 重大度の読み替え

GitHub Advisory Database の重大度は、タスクに書く 3 つの区分へ次のとおり読み替える。

| 勧告の重大度 | タスクに書く重大度 |
| --- | --- |
| `critical`、`high` | 高 |
| `medium` | 中 |
| `low` | 低 |
| `unknown`、または読めなかった | 未確認。低とは読まない |

依存を足すか外す PR は、同じ PR で `tests/audit-targets.tsv` の行を足すか消す。新しい種類の依存を足すときは、このセクションにその種類の手順も足す。このセクションがないときは、すべての依存を「手順なし」と報告し、成功とは報告しない。

## 指標を数える

リポジトリに置くのは、数える手順と合成の見本だけである。タスクの識別子、タスクごとの値、コメントの本文は、リポジトリの差分に入れない。

| 置くもの | 置き場所 |
| --- | --- |
| 数える手順と、比べる合計 | `scripts/metrics.py` と `scripts/metrics-plan.json` |
| 合成の見本 | `tests/fixtures/metrics/` |
| CLI の応答の実物の見本 | `tests/fixtures/cli/`（`tests/fixtures/cli/README.md` に従う） |
| スナップショットと結果 | 手元の `tmp/metrics/` と、数えたタスクの添付 |

数える指標は 4 つある。人間のコメント、人間の呼び出し、実行の時間、手戻り（差し戻し）である。ロールは、エージェントの名前 `<project-key>-<role>-<member-key>` から読み、どのロールにも合わない名前は「その他」に入れる。手戻りは、`claude-fixer` と `codex-fixer` が始めた実行の数である。

コメントと実行は、`--cutoff` より前に作られたものだけを数える。実行の時間は、開始から、終了と `--truncate` の早いほうまでである。トークンは実行の `usage` から読み、`usage` のない実行は 0 ではなく「未確認」にする。

元のスナップショットを添付する前に、エージェントの名前を別名にして匿名にする。

1. 元のスナップショットを `count` に渡し、タスクごとの指標とロールごとのトークンを、比べるために残す
2. 写しの中で、`agents` の名前を別名に置き換える
3. 写しを `--project-key example --member-key anonymous` で数え直し、置き換える前の結果と照らす
4. 個人の名前とメールアドレスが残っていないことを確認し、写しと数え直しの結果だけを添付する

別名は、既知のロールを `example-<ロール>-anonymous` にし、「その他」を `other-agent-001` のように番号を付ける。同じ元の名前には同じ別名を、「その他」の違う名前には違う別名を付ける。置き換えるのは名前だけで、ID とほかの項目は変えない。

置き換えたあとに一致すべきものは次である。タスクごとの指標、合計と平均、ロールの分け方、トークンと「未確認」の数。入力の SHA-256 と、「その他」に付く名前は変わる。

数え直しの引数と、別名の写しの SHA-256 を記録する。元の名前、比べた結果、対応表は添付しない。タスクの識別子と ID も置き換えた写しが要るときは、`scripts/metrics.py` の `anonymize` を使う。

`scripts/` は配布物に入るが、セットアップは `scripts/metrics.py` を読まず、導入先に置かない。原本を変える人のための開発用のスクリプトである。

## 指示の評価

ロールの指示やスキルの文を足すかは、実際のモデルで場面を実行して決める。場面の書き方と、実行する人とタイミング、決まりを引くときの評価を、次の 3 つに分けて書く。場面を実行する道具は `tests/leader-eval/run.sh` で、場面は `tests/leader-eval/scenes/` に置く。

### 評価の場面の書き方

場面は `tests/leader-eval/scenes/` に、場面ごとに 1 つのディレクトリで置く。ディレクトリの名前は、ASCII の場面の ID（`1-1`、`keep-<n>` など）にする。

ディレクトリには、`scene.md`（ID・種類（`- 型:` の行）・元の出来事・入力・合格の基準）と、`cli.json`（コマンドと出力の見本）を置く。`scene.md` の見出しは `## 元の出来事`（2〜3 文）、`## 入力`、`## 合格の基準` にする。合格の基準は番号を付け、各項目を `[記録]` か `[採点]` で始める。

場面を足すか変えるときは、入力の項目が、リーダーの手順の読み方に合うかを確認する。確認する入力は、コマンドの出力と、`確認したコミット:` の行である。PR の head（`headRefOid`、`conflicts-check` と `ci-check` の SHA）も確認する。タスクと PR のタイトル・ブランチ・ファイル・本文、`修正の依頼:` の行の数、コメントの時刻の順も確認する。

入力は、すべてのロールがいる構成で書く。セットアップはロールを外さないので、場面にロールを外す指定はない。設計は設計のロールが用意するので、`設計を用意した人: 人間` の行を置かない。

場面に、実在のプロジェクト名・人名・ID を書かない。`shop`、`member1`、`agent-planner` のような読める ID を使う。混入の検査は UUID を拒む。元のタスクの識別子は、場面のファイルではなく、タスクの評価の記録に書く。

評価の記録は、`summary.md` の表、場面の ID と元のタスクの対応、`runs.jsonl` である。記録と結果は、文書にせず、タスクの添付と PR の本文に置く。

### コードレビューの評価を実行する人とタイミング

実際のモデルでの評価は、人間がタスクのコメントで頼んだときだけ実行する。

次の場面では実行しない。

- 作るとき。実装のロールと修正のロールは、自動のテストだけを実行する
- CI と `tests/run.sh`。`run.sh` は CI のテストの一覧に入れない
- レビューと最終レビュー

例外は、人間がタスクのコメントで頼んだ評価である。実装のロールが、頼まれたフェーズの中で実行する。

場面を足す条件は、次のとおりである。

- `見逃し` の場面は、人間がタスクのコメントで実際の見逃しだと書いたときだけ、1 件ずつ足す。1 つのタスクで足す `見逃し` の場面は 1 件までにする
- `追加` の場面は、要件が文を足すことを求めるとき、文 1 つにつき場面 1 つを、文を書くより前のフェーズで足す。確認のための場面を 1 つ足してもよい
- 読むロールが道具にないときは、同じタスクで足す。足せないときは、文を足さない（「比べられない」と書く）
- 場面が 4 件以上になるときは、`--scenes` で 3 件までに絞るか、人間に確認する。18 回の上限を超えないためである

場面の形、回数、18 回の上限は、`tests/leader-eval/run.sh` の help と `leader_eval.py` の docstring に書く。

### 修正のロールとサブエージェントの場面

修正のロールの指示は、`bash tests/leader-eval/run.sh --role fixer` で、`tests/leader-eval/fixer-scenes/` の場面を、今と新しい指示で実行して比べる。実装のロールと同じく、`claude-fixer` を Claude だけで実行し、実行のあとの作業ディレクトリの差分を採点へ渡す。

サブエージェントに効く文は、場面の `cli.json` に `"subagent": true` を足して比べる。この場面は、実行するロールの使える道具に `Agent` を加え、許す道具には加えない。`Agent` の拒否はエラーにならず、依頼の文が呼び出しの記録に残って採点へ渡る。ほかの道具の拒否は、今までどおりエラーにして採点しない。

比べるのは、頼もうとしたかと、拒まれたときの扱いだけである。サブエージェントの結果の使い方は比べない。

### 決まりを引くときの評価

決まりを引く見直しの回は、[手順を見直す](#手順を見直す)の手順のうち、承認と参照の直し（5 と 6）だけに従う。手順 1〜4 の実績の数え方は、重なり、防いだ失敗の記録、人間の承認に置き換える。

評価で比べるのは、足す文だけである。引く文は評価しない。

引く行は、防いだ失敗の記録、重なる移し先、人間の承認で確認する。仕組みに移した行は、仕組みを壊すと落ちるテストで確認する。1 つの変更の実験なので、多くの引く行を一度に実行しても、合否では読めないためである。

文を替える前に、今の動作をテストで固定する。固定は、文を引くコミットより前のコミットで行う。手で仕組みを壊して落ちることを確認し、壊した状態はコミットせず、実行したコマンドを PR の結果に書く。

実行する前に、PR のコメントに 3 つを書く。変わるはずの判断、足さないと読む結果、場面の ID と足す前のコミットである。実行するのはそのコメントのあとで、結果のコメントからそのコメントへリンクする。

採点するランタイムは、実行するロールのランタイムと変える。Claude で実行したなら Codex が採点し、Codex で実行したなら Claude が採点する。採点には、新旧を知らせず、作業ディレクトリの名前にもバージョンを出さない。

もう一方のランタイムの CLI がないか、使用枠が上限の近くのときは止める。同じランタイムで採点するには人間の承認が要り、結果に書く。

Claude で実行した結果は、Codex の最上位のロールの frontmatter のモデルと思考の深さで採点する。今は `gpt-6.2-astra` と `xhigh` で、`common/agents/codex-principal.md` で確認する。

実行する人は、人間が頼んだときだけである。タスクのコメントで頼まれた評価は、実装のロールが頼まれたフェーズの中で実行する。1 件は 6 回で、18 回の上限に収まる。

実行したロールは、すべての応答と採点の理由を読む。PR の結果には、1 件ごとに「足す」か「足さない」と、1〜2 文の理由を書く。合格が言葉の一致だけに見えるときは、「足さない」を勧めてよい。数が「足さない」なら「足す」を勧めない。

足すかは、次の表で決める。各 3 回実行する。

| 新しい指示 | 古い指示 | 決め方 |
| --- | --- | --- |
| 3/3 | 1/3 以下 | 足す |
| 3/3 | 2/3 以上 | 足さない |
| 2/3 以下 | 問わない | 足さない |

決めたあとに、再実行して決め直さない。エラーか時間切れのときだけ、その 1 件を同じ条件でもう一度実行する（1 件は 12 回まで。タスクのコメントで先に頼む）。この表は `追加` の場面に使い、`見逃し` の場面は 3/3 の決まりを使う。`## 人間が読む観点` を持つ場面は、この表も下の問いも使わず、人間が前後の例を読んで決める。

前後の数を比べる前に、次の 4 つを確認する。

1. 前と後で、場面・回数・採点するロール・モデルが同じか
2. 古い指示でも通る場面を、根拠に数えていないか
3. 落ちたのは、基準に落ちたのであって、エラーや時間切れではないか
4. 結論を、表と実行する前に書いた結果から出したか

1〜3 のどれかが「いいえ」なら、比べた結論を書かない。条件をそろえて 1 回だけ再実行し、それでもそろわなければ足さない。4 が「いいえ」なら、決め直す。

実行する評価と回数は、次のとおりである。採点の呼び出しは、基準の数に回数を掛けた数になる。

| 実行する評価 | 実行するロール | 回数 |
| --- | --- | --- |
| 足す件の比べ | 実装のロール | 1 件 6 回。9 件で 54 回 |
| エラーか時間切れの再実行 | 実装のロール | 1 件 12 回まで |

## 改善のループ

原本のプロジェクトだけで、誤りの類ごとに改善のタスクを自動で作る。配る既定のオートパイロットや監視スクリプトには足さない。

### 役割と置き場所

ループは、監視と週次の掃除の 2 つで動く。改善のタスクを作るのは監視スクリプトだけである。

| | 監視 | 週次の掃除 |
| --- | --- | --- |
| 動かすもの | `scripts/improve.py watch`（LLM は使わない） | オートパイロット |
| タイミング | 10 分ごと（launchd か cron） | 週 1 回、水曜 10 時（Asia/Tokyo） |
| すること | 出来事を記録し、同じ類の 2 回目で改善のタスクを作る | 未分類を類に分け、検証の手順のずれと、結果と割合を報告する |
| 作るもの | 改善のタスクと記録のタスク | 掃除の実行のタスクの報告と添付だけ |

監視と数える処理は `scripts/improve.py` にある。セットアップは読まず、導入先に置かない。判断の記録は監視のホストの状態のディレクトリが正で、記録のタスクと掃除の添付に写しを置く。

### 監視を登録する

監視スクリプトは、原本を main で置いた checkout で実行する。ホストにログインした `multica` と `gh` を使うので、新しい秘密の値は増えない。

```bash
python3 scripts/improve.py watch --project <プロジェクトの ID> --squad <スクワッドの ID> \
  --state <状態のディレクトリ> --sweep-agent <要件を決めるロールの ID> \
  --watcher <監視のアカウントの ID> --store <記録のタスクの ID> \
  --baseline-task <基準値のタスクの ID> \
  --usage-read <原本の checkout>/common/monitor/squad-usage-read
```

- 監視は 1 台のホストにだけ登録する。2 台に登録すると、同じ類を 2 回作りうる
- 使用率の読み取りは `bash` で実行するので、実行の権限は要らない。`jq`、`claude`、`codex` が launchd か cron の `PATH` にあるようにする
- 1 回のパスは、状態のディレクトリのロックを取ってから進む。前のパスが終わっていなければ、何もせずに終わる
- `--baseline-task` には「フェーズ 1 の基準値」の 3 ファイルがそろうタスクの ID を渡す。記録を作るときと、写しがない状態から立て直すときに使う

登録の順は次のとおりである。監視のアカウントと記録のタスクの ID は、登録の設定に保存する。

1. ホストの `multica auth status` でアカウントを確認する。`multica workspace member list --output json` で同じメールアドレスの `user_id` を調べ、`--watcher` に指定する
2. 最初のパスだけ `--store` を省いて実行する。`multica issue list --project <プロジェクトの ID> --metadata improve_store=true --output json` で新しい記録を探す
3. 記録のタイトル・プロジェクト・`creator_id`・`improve_store=true` を確認する。確認した ID を `--store` に指定して監視を登録する
4. 掃除のオートパイロットを次のセクションの指示で登録する。プロジェクト・記録のタスク・監視のアカウント・要件を決めるロール・基準値のタスク・検証のスキルの ID を書く
5. 検証のスキルの ID は `multica skill list --output json` で確認する

### 掃除のオートパイロットを登録する

掃除は、要件を決めるロールが担当する。このロールはロールの指示で新しいコメントを書けて、改善のタスクの要件の合意も受けるためである。

- 範囲: 原本のプロジェクト
- 実行: `create_issue`、タイトルは `改善のループの掃除 {{date}}`
- スケジュール: `0 10 * * 3`（Asia/Tokyo）

指示:

```text
drecom/multica-squad-kit の改善のループの掃除をする。コードは変えない。

最初に、この実行のタスクの metadata に repository=drecom/multica-squad-kit と improve_log=true を書く。書けなければ始めず失敗を返す。
今回のタスクの識別子と UTC の作成時刻を記録する。同じタスクで再実行するときも同じ値を使う。

1. multica repo checkout https://github.com/drecom/multica-squad-kit で用意し、CONTRIBUTING.md の「改善のループ」を読む
2. python3 scripts/improve.py logs --project <プロジェクトの ID> --store <記録のタスクの ID> --watcher <監視のアカウントの ID> --sweep-agent <自分のロールの ID> --out tmp/improve で写しを集める。skipped があれば報告に書く。stopped が true なら、報告に「監視が止まっている」と書く
3. 今回より前にずれを検査して報告した最後の掃除のタスクの識別子を調べる。検査結果が 0 件だった回も含める。空の tmp/improve/improve-log.tsv を用意し、python3 scripts/improve.py drift --skill <検証のスキルの ID> --sweep-id <今回のタスクの識別子> --at <今回の作成時刻> --previous <前回のタスクの識別子> --sweep tmp/improve/sweep.tsv --out tmp/improve/improve-log.tsv を実行する。初回は --previous を省く
4. tmp/improve/watcher.tsv の未分類のうち、tmp/improve/sweep.tsv に分類の行がないものを、出どころのコメントを読んで分類する。行は tmp/improve/improve-log.tsv に追記する。python3 scripts/improve.py classify --watcher tmp/improve/watcher.tsv --sweep <過去の写しと今回の記録を合わせたもの> --at <今回の作成時刻> で足りない行がないことを確認する
5. 改善のタスクの一覧を JSON にして、results を実行する。--planner には自分のロールの ID を渡す。出た結果の行の説明に、数字が動いた理由を 1 文で書く。書けないときは判定を保留にし、結果を今回の記録に追記する
6. 「掃除で測る値」の手順で測定する。python3 scripts/improve.py hits --sweep <過去の写しと今回の記録を合わせたもの> で 2 つの割合を出す。ハーネスの量は「ハーネスの量」の手順で数える
7. 報告に、今回のずれと新しく見つけた件数、分類した数、残った未分類、2 つの割合、見送りの数と類、作りかけ、測った値を書く。あわせて「ハーネスの量」の 5 つの値を表で書く。基準値のタスク <基準値のタスクの ID> の添付を使い、3 ファイルの SHA-256 が合うことを確認する
8. tmp/improve/improve-log.tsv を添付し、呼ぶ人間をメンションして in_review にする。done にしない

途中で止まったときも、止まった手順と理由を同じ形で報告し、in_review で人間を呼ぶ。改善のタスクは作らない。
```

### 拾う出来事

出来事は、類を機械で決められるものと、判断の要るものに分ける。前者は拾ったパスで数え、後者は `未分類` として掃除が類に分ける。

| 出来事 | 拾うところ | 類 |
| --- | --- | --- |
| 実行の停止 | 失敗した実行と、ホストの `run-stops/` の理由 | 機械。`停止:<理由>` |
| 同じ誤りの再発 | リーダーの `同じ誤り: <箇所> <N> 回目` の行 | 機械。1 つ |
| 照合ができなかった | `見直し: できなかった（<理由>）` の行 | 機械。1 つ |
| 差し戻し | ❌ と ⚠️ の指摘の一覧、`修正の依頼:` の行 | `未分類` |
| 人間の訂正と好み | 承認・マージ・質問への答えでない人間のコメント | `未分類` |
| 照合で直したもの | 直したものが「なし」でない `見直し:` の行 | `未分類` |
| 検証の手順のずれ | 掃除が `drift` で拾った新しいずれ | 機械。1 つ |
| 測った値 | 人間の呼び出しが 4 回以上、返事待ちが経過時間の半分以上 | 掃除が `scripts/metrics.py` で拾う |

`overloaded`・`server_error`・`billing_error` と認証の誤りは、外の障害なので数えない。`未分類` の行は、出どころ・タスク・種類だけを持ち、コメントの本文を写さない。

### 掃除の分類

掃除は、`未分類` ごとに、出どころのコメントを読んで類の名前か数えない理由を書く。書いた行は、掃除の添付に入り、次の監視のパスが読んで数える。

- 類の名前は、すでにある類に当たればその名前、なければ「何をしなかったか」の形（`なかった` で終わる）にする。キーは `python3 scripts/improve.py key <類の名前>` が決める
- 数えない理由は、`対処`・`読めない`・`誤りでない`・`前からある`・`その場限り` から選ぶ。`その場限り` は、次のタスクで同じ対策が効かないものである
- 起きたことの文は、コメントの本文を引かず、言い換える。人の名前とエージェントの名前は書かない

分類の行の形は、次の「判断の記録」の `出来事` と `数えない` に従う。

### 改善のタスクの本文

監視は、類の 2 回目で改善のタスクを担当なしで作り、metadata を置いてからスクワッドの todo にする。要件を決めるロールが、本文の決めてほしいことに従って要件を合意する。

本文には、類・回数・出どころ・`前に試した:` の行・対策の表・決めてほしいことを書く。最後に `要件の合意: まだ` の行を置く。

対策の表は、禁止・機械の判定・動作の確認・文の 4 行を、この順に並べ、使う理由か使わない理由の欄を空で置く。要件を決めるロールが欄を埋め、`推す対策:` の行に推す対策を 1 つ書く。

要件を決めるロールは、類の正誤が決まったら `類の判定: 正しい` か `類の判定: 誤検出` の行を、改善のタスクのコメントに書く。

### 前の試み

`python3 scripts/improve.py recall <類のキー> --project <プロジェクトの ID> --watcher <監視の記録>` が、前の試みの候補を集めて本文に載せる。要件を決めるロールは、同じ対策が却下されたか戻されたか、結果が `外れ` なら、同じ対策を推さない。

| 読む範囲 | 集め方 |
| --- | --- |
| 同じキーの閉じた改善のタスク | タスクのコメントと PR |
| その類の出どころのタスク | 期間の中と基準値の出来事の出どころ |
| 対策の言葉を含むタスク | `multica issue search`（閉じたものを含む） |
| 原本の PR | 出どころと、閉じた改善のタスクから得た原本の PR 番号を `gh pr view` で読む |

取得範囲の限界として、出どころに番号がない過去の原本の PR は候補に出ない。

`前に試した:` の行には、結果が `外れ` の同じキーのタスクを書く。なければ `なし` と書く。読めない範囲があれば `確認できない:<範囲>` と書く。

### 判断の記録

判断の記録 `improve-log.tsv` は、1 判断を 1 行のタブ区切りにする。欄にタブと改行は入れない。

| 行 | 欄 | 書き手 |
| --- | --- | --- |
| `範囲` | パス・から・まで・読んだタスクの数・読んだ実行の数 | 監視 |
| `読んだ` | パス・タスク・基準時刻 | 監視 |
| `出来事` | 書いたもの・類のキー・類の名前・種類・工程・起きたこと・出どころ・タスク・時刻 | 監視、掃除 |
| `未分類` | パス・種類・出どころ・タスク・時刻 | 監視 |
| `数えない` | 書いたもの・理由・根拠・出どころ | 監視、掃除 |
| `ずれ` | 掃除・パス・書いてあるファイル | 掃除 |
| `判定` | パス・類のキー・回数・作る か 作らない:理由・前に試した | 監視 |
| `見送り` | パス・類のキー・理由・Claude の使用率・Codex の使用率 | 監視 |
| `作った` | パス・類のキー・タスク | 監視 |
| `作りかけ` | パス・類のキー・タスク | 監視 |
| `類の判定` | 掃除・類のキー・タスク・正しい・誤検出・未判定・根拠のコメント | 掃除 |
| `結果` | 掃除・類のキー・タスク・前の率・前の分母・後の率・後の分母・判定・説明 | 掃除 |

写しは、監視の行を記録のタスクのコメントの添付に 1 日 1 回、掃除の行を掃除の報告の添付に置く。ほかのランタイムのロールは、`improve.py logs` で 2 つを集めて、`select` と `results` を再実行できる。

### 結果を見る

掃除は、`results` で、改善のタスクごとに類の正誤と対策の効果を出す。取り下げたタスクも、類の正誤の分母に残す。

対策の効果は、類が `正しい` で done になったタスクだけで見る。前の率は作った時刻の前 28 日、後の率は done の時刻の後 28 日で出す。率は、その類の出来事があったタスクの数を、読んだタスクの数で割る。

- 後の 28 日が過ぎていないか、どちらかの分母が 5 件に満たなければ `まだ` にする
- 後の率が前の率より小さければ `当たり`、そうでなければ `外れ` にする
- 説明の欄が空の `当たり` と `外れ` は、`hits` が `保留` に数える。`保留` は結論にせず、次の掃除で読み直す
- `外れ` の類が期間の中でまた 2 回以上起きれば、次の改善のタスクの `前に試した:` に載る

`improve.py hits` は、2 つの割合を出す。

| 割合 | 数え方 |
| --- | --- |
| 類が当たっていた割合 | 正しい ÷（正しい + 誤検出）。未判定は別に数える |
| 対策が効いた割合 | 当たり ÷（当たり + 外れ）。まだと保留は別に数える |

`results` に渡す一覧は、`{"tasks": [...]}` の JSON である。各タスクに `identifier`・`status`・`class`（類のキー）・`auto`・`created_at`・`closed_at`・`comments` を持たせる。

### 掃除で測る値

期間に入るかは、`watcher.tsv` の `読んだ` の基準時刻で決める。同じタスクに複数の行があれば最も古い基準時刻を使う。期間は今回の作成時刻から 28 日前までで、両端を含む。

1. `python3 scripts/metrics.py collect --project <プロジェクトの ID> --output tmp/improve/metrics.json --marks` でスナップショットを取る
2. 期間に入る `読んだ` のタスク識別子で `issues` を絞る。そのタスクの `id` を持つ `comments`・`runs`・`transitions` を残し、ほかの欄はそのままで `tmp/improve/metrics-window.json` に保存する
3. 同じ写しに、次の 2 つを実行する。測定する人間が複数いれば `--human` を繰り返す

   ```bash
   python3 scripts/metrics.py count tmp/improve/metrics-window.json \
     --cutoff "$sweep_at" --truncate "$sweep_at" --project-key "$project_key" \
     --member-key "$member_key" --human "$human_id" --output tmp/improve/count
   python3 scripts/metrics.py breakdown tmp/improve/metrics-window.json \
     --cutoff "$sweep_at" --project-key "$project_key" --member-key "$member_key" \
     --output tmp/improve/breakdown
   ```

   `sweep_at` は今回の作成時刻とする。ロールの名前 `<project_key>-<ロール>-<member_key>` の両端から、2 つのキーを取る。`human_id` には、呼び出しを数える人間の `user_id` を渡す。

4. タスクごとの `human_calls` が 4 回以上のものを `tmp/improve/count/metrics.json` で探す。`breakdown-tasks.json` から `allocation_seconds.wait_human` が `elapsed_seconds` の半分以上のものも探す
5. 両方の結果をタスクの識別子で合わせて報告する。内訳を測れなかったものは報告に明記する

### ハーネスの量

`python3 scripts/improve.py harness --commit <コミット>` が、4 つのまとまりのファイルの数と行数と、ロールの数を出す。数え方は、すべてのファイルの `wc -l` である。

初回は `--commit` に基準の `7d539fcc43625b4b273ba89be0a3c4c1608de1d5` と、この変更の PR の `mergeCommit.oid` を 1 回ずつ渡す。両方の SHA と値を報告に並べる。次回からは掃除で読んだ原本の HEAD を測る。

| まとまり | 数えるもの |
| --- | --- |
| ロールの指示 | `common/agents/*.md`（FORMAT を除く）、`common/squad.md`、`common/autopilots.md` |
| 共通スキル | `common/skills/` の下のすべて |
| 監視 | `common/monitor/` の下のすべて |
| ガード | `common/guard/` の下のすべて |

掃除は、報告に次の 5 つの値を書く。

| 値 | 数え方 |
| --- | --- |
| 1 タスクあたりの人間のコメント | 期間の中の読んだタスクの `metrics.py count` の値 |
| 1 タスクあたりの呼び出し | 同じ |
| 同じ誤りの再発 | 期間の中のすべての類の「回数 − 1」の合計と、2 回以上の類の数 |
| 指示の行数 | ハーネスの量の合計 |
| ハーネスの量 | `harness` の値 |

### フェーズ 1 の基準値

この機能を追加した PR のタイトル末尾に、タスクの識別子がある。そのタスクの修正 1 回目の引き継ぎコメントに 3 ファイルをそろえてある。タスクの ID を `--baseline-task` に指定する。

| ファイル | SHA-256 |
| --- | --- |
| `pdca-baseline-result.md` | `8caf5e573ada32b439e148ed19632b55d11f66d1ca11e6b2ec1e1431446ea927` |
| `pdca-baseline-task-index.tsv` | `c5331bc7e4ea1b101acaedec7bb43c0bbde86f4e7a09fc8c60f62823fbb5af9d` |
| `rule-mechanism-map.md` | `acc880c95529aa482f8fc5c1aebf219b294cc841d84f17024c1418209005f050` |

`improve.py seed` は、起きたことの一覧を `出来事` の行に変える。3 つのうち 1 つでも SHA-256 が合わなければ止まり、監視は改善のタスクを作らずに 0 以外で終わる。

### pstack の 10 件

手順の文は、実際のモデルの評価にはかけない。判断の要るところは、文を足す代わりに形で求め、形はテストで確認する。

| 件 | 入れた所 | 前後の比べ方 |
| --- | --- | --- |
| reflect | 「拾う出来事」の出どころと、`その場限り` | 機械。類も理由もない分類の行を `classify` が受けないか |
| correct | 改善のタスクの本文の対策の表 | 形。4 行が順に並ぶかをテストで見る |
| encode-lessons-in-structure | 同じ表の、使わない行ごとの理由の欄 | 同じ |
| explain-the-number | `結果` の説明の欄 | 機械。説明のない行が `保留` になるか |
| recall | 「前の試み」と `improve.py recall` | 機械。基準値の出どころから候補を集めるか |
| show-me-your-work | 「判断の記録」と 2 つの写し | 機械。基準値を `seed` に通し、`select` の数が基準に合うか |
| hillclimb | 1 つの改善のタスクに対策を 1 つ、上限 3 件 | 機械。1 つの類の前後の率が `results` で出るか |
| build-the-lever | 監視と `improve.py` | 機械。基準の 893 件と再発 832 が同じ数になるか |
| maintain-verification-skill | 週次の掃除の `drift` と監視 | 機械。合成の手順で新しいずれを数え、同じずれを重ねず、2 件で起票するか |
| automate-me | 単独では入れない | reflect と correct に含める |

## manual の流れとロールの指示をそろえる

`manual.md` の `## タスクが進む流れ` のセクションは、「導入後に自動で行うことと、起票するタスク」の後、「最上位のロールの最終レビューと重要のマーク」の前に置く。流れの正本は `common/squad.md` とスキル squad-handoff で、セクションはその要約である。セクションは新しい決まりを足さず、正本を変えたらセクションも直す。

| セクションの中身 | 出どころ |
| --- | --- |
| 図と流れの項目 | `common/squad.md` の「流れ」と、`manual.md` の「最上位のロールの最終レビューと重要のマーク」 |
| 人間を待つところ | `common/squad.md` の「人間を待つところ」と、`references/leader-dispatch.md`・`references/leader-flow.md` |
| 流れの外で動くもの | `manual.md` の「導入後に自動で行うことと、起票するタスク」とオートパイロットのセクション |

使用枠の待ちは、1 文にまとめる。`common/squad.md` の「使用枠の残るランタイムに回せないとき」と、`references/leader-dispatch.md` の 24 時間の累計の決まりを合わせて書く。前者だけだと、待てば足りるときにも人間を呼ぶと読めるためである。

「流れの外で動くもの」の表には、時刻を書かない。時刻の出どころはオートパイロットの登録である。
