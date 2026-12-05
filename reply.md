修正の依頼 5 回目（最終レビュー 1〜3）を直し、push しました。

コミット: `7d25cf395e3d2e00134de59357d942d36bf99691`（PR の本文の `## 設計` は触らず、「確認」の SHA だけ更新）

## 指摘ごとの結果

- 1（`leader-review-stuck.md:11`）: 直した。❌ のうち設計への指摘は設計の役へ、コードだけの指摘は保留中の修正の依頼へ戻す書き方にした。評価の add-23 は期待がすでにこの扱いだったので、合格の基準 3 に「コードの指摘は止めた修正の依頼 `c-6` へ戻す扱い」を明記した。add-24 は変更なし（コードだけの指摘を修正の役へ回す期待がすでに合っている）
- 2（`leader-pr-merge.md:26`、`leader-principal-design.md:35`）: 直した。head の照合の表から「レビューと E2E の役」の列と行（旧 2）を外し、4 行（短い+マークあり、短い+マークなし、通常+最上位あり、通常+最上位なし）にした。行番号の参照は「3 か 4」「表の 1」「表の 3 と 4」に合わせた。`tests/agent-templates-test.sh` の表駆動テストは、軸を 3 つ・組み合わせ 8・行 4 にした。UX は「変更の中身（画面や文言）だけ」で決め、`画面や文言の判断:` の行で記録する文にした
- 3（`manual.md:404`、`tests/agent-templates-test.sh:213`）: 直した。モデルの表のレビュー 4 役は「両方」が Codex、「Claude だけ」が Claude、「Codex だけ」が Codex。構成のテストから `claude-only`・`codex-only` を消し、`all`・`runtime-claude-only`・`runtime-codex-only` だけにした

## 同じ種類の残り

| 場所 | 残り | 扱い |
| --- | --- | --- |
| `leader-pr-merge.md` の head の照合の表と行番号の参照 | レビューと E2E の役の有無の列・行 | 直した（指摘 2） |
| `leader-principal-design.md` の画面や文言の判断 | ux-reviewer がいるときだけ判断する文 | 直した（指摘 2） |
| `leader-review-stuck.md` の設計の見直しの行 | ❌ を設計を書いた役か人間へ戻す | 直した（指摘 1） |
| `manual.md` のモデルの表 | Codex の実装・修正を外したら Claude | 直した（指摘 3） |
| `tests/agent-templates-test.sh` の構成 | `claude-only`・`codex-only`、それを使う 6 か所の確認 | 直した（指摘 3） |
| `common/agents/{code,security,performance,ux}-reviewer.md` | `codex-implementer` の有無でモデル・スクショの節・`/security-review` の節を分ける入れ子の分岐 | 直した。ランタイムだけで分け、出し分けの表のテストも合わせた |
| `tests/agent-templates-test.sh` の要件を決める役の確認 | コメントと PASS の文に「役があるとき・ないとき」 | 直した（文言のみ） |
| `leader-pr-merge.md` 冒頭 | 「役の有無で分かれる手順」 | 「最上位の役の有無やランタイムで」に直した |
| `leader-pr-link.md`・`leader-pr-ci.md`・`leader-review-reply.md`・`leader-review-stuck.md` の冒頭 | 同じ「役の有無」の一文 | 残した。CI の見張り役を決められない・読めない場合と最上位の役の有無の分岐がまだあるため |
| `common/monitor/squad-review-next` の `レビューと E2E の役がない` 失敗 | 名簿に役がないときの止め方 | 残した。古い名簿を読んだときの防御で、役を外す構成の分岐ではない（今回はスクリプトを変えない） |
| `manual.md` の「使うランタイムを変える」「外した役のエージェントを消すか決める」 | ランタイムを変えたときと拡張が役を外したときの手順 | 残した。方針が残すランタイムと拡張の分岐 |

## 確認

- `bash tests/leader-eval/self-check.sh` → 通った
- `../batch-state.sh`（`squad_cli_control` を実物で通す）→ add-23・add-24 は `そろった c-7 知らせ=true`、見本 proceed は `返事の待ち: 次に進む`
- `bash tests/squad-review-next-decide-merge-short-test.sh`・`-merge-check-test.sh`・`-merge-test.sh`・`-final-test.sh` → 通った（実物の `squad-review-next`）
- `LC_ALL=en_US.UTF-8 bash tests/agent-templates-test.sh` → 通った
- `tests/human-line-test.sh`・`tests/base-size-test.sh`・`tests/style-test.sh`・`tests/links-test.sh`・`tests/human-stop-test.sh`・`tests/terms-test.sh` → 通った（human-line と base-size のフィクスチャは、変えた表と文に合わせて更新）
- `bash scripts/check.sh` → 通った（pwsh がなく wsl.ps1 の構文は SKIP）
- `bash scripts/manifest.sh` を 2 回 → 2 回目の差分なし
- `npx markdownlint-cli2 '**/*.md' '#tmp/**'` → 0 件
- `tests/run.sh` の全体は手元では流さず、CI で確認する

直さなかったもの: add-29 の SHA、変えていない 34 場面、ux の推奨（依頼どおり）。

設計との差: `common/agents/{code,security,performance,ux}-reviewer.md` 設計の変更の一覧にないファイル。`codex-implementer` の入れ子の分岐を消した（指摘 3 の「Codex の実装・修正を外したら Claude」をなくすために要る。決めたことは変えていない）
設計との差: `tests/fixtures/human-line/replacements.tsv`・`tests/human-line-test.sh`・`tests/fixtures/base-size/rule-lines-changed.tsv`・`tests/leader-eval/scenes/add-23/scene.md` 設計の変更の一覧にないファイル。変えた表と文に検査を合わせるため（`replacements.tsv` は `\n` を改行として読む）

修正の依頼: 5 回目 / 同じ部品: リーダーの参照と指示の索引 2 回目、manual とモデルの表 1 回目
