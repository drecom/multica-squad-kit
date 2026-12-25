# CLI の実物の見本

`squad-cli-lib` の `squad_cli_contracts` が、読む欄の分類と見本の形を返す。`fields` は応答全体の欄、`items.fields` は `items.path` の配列の各要素の欄である。条件と見本の `where` は、その要素を入力とする jq の式である。

各 JSON ファイルは、実物の CLI 応答を並べた配列である。配列を返すコマンドの見本は、二重配列になる。配列の要素は、約束が求める形ごとに選んでいる。読む欄以外も残し、鍵と値のデータ型を変えずに匿名化している。

見本の `scope: response` は、配列の要素ではなく応答全体に `where` を当てる。空の `pull_requests` のように、要素のない実物の応答も保存するために使う。

UUID は、同じ採取の全見本で共通の対応表を使って `fixture-id-` と固定桁の連番へ置き換える。元の ID の文字列順に番号を付け、同一性と ID 同士の比較順を保つ。元の ID と対応表は保存しない。値は採取ごとのもので、別の採取の番号とは比較しない。

`VERSION` は、採取時の `multica version` と `gh --version` の各 1 行目である。`CAPTURE.json` は、形ごとの採取元の件数と、「見本なし」の理由を記録する。件数は選ぶ前の応答に対する数なので、保存した見本の数とは異なる。

読み取りの見本は 2026-11-11 に 5 件のタスクから再採取した。書き込みの 3 応答は、初回に CLI 0.7.0 から保存したものを再利用し、同じ対応表で匿名化し直した。今回の CLI のバージョンも `VERSION` と同じである。書き込みを再実行した記録ではない。

原本のルートで、必要な形を含むタスクを複数渡して取り直す。

```bash
bash tests/capture-cli-fixtures.sh <タスク>...
```

書き込みのコマンドは取り込み処理では実行しない。別途、許可された見本用タスクで実行した応答を、作業ディレクトリの中のディレクトリに保存する。ファイル名は `issue-create.json`、`issue-comment-add.json`、`issue-wakeup-create.json` とし、1 ファイルに 1 回の応答をそのまま保存する。

```bash
bash tests/capture-cli-fixtures.sh --write-samples tmp/採取した応答 <タスク>...
```

求める形がないときは、名前を出して失敗し、既存の見本を書き換えない。約束で「見本なし」とした形は、理由と 0 件を知らせる。後から採取できた場合は、その応答を保存する。

現在の「見本なし」は、CI が使わない `StatusContext` である。コメント追加の応答は、承認された見本用タスクに `/note` で投稿して採取した。

## 検証して読む

監視は `squad-cli-lib` を source し、`squad_cli_read <読み取りの名前> <引数>...` で呼ぶ。引数は約束のコマンドの `{引数}` の順で渡す。その後には `--limit` などを追加できる。`--compact` と JSON の出力指定の上書きは拒否する。

`squad_cli_normalize <読み取りの名前> [<CLI のバージョン>]` は、標準入力の JSON だけを検証・整形する。バージョンを省くと実物の CLI から読む。必須・条件付きの欠落と null の不一致は、すべて標準エラーに書き、出力を返さず失敗する。省略された鍵は補わず、約束外の欄を除いて返す。null 可の親が null なら、その値を維持する。

`issue-pull-requests.json` は、2026-11-13 に CLI 0.7.0（`VERSION` と同じ）で `multica issue pull-requests <タスク> --output json` から追加採取した空の一覧である。応答数と要素の「見本なし」は `CAPTURE.json` に記録した。要素の見本は取れていないので、テストでは宣言した必須欄 `html_url` だけで要素を作る。採取のコマンドは約束から組み立てるため、`capture-cli-fixtures.sh` でも対象になる。

`issue-list.json` は、2026-11-17 に CLI 0.7.0 で `multica issue list --metadata <マーク> --limit 100 --offset 0 --output json` から追加採取した（その後、約束のコマンドに `--sort created_at --direction asc` を足した。応答の鍵と形は同じなので、見本は採り直していない）。要素の見本は PR の URL のマーク（`pr_url=<URL>`）で 1 件に絞った応答、空の見本はスクワッドごとのマーク `usage_answer_squad=<スクワッドの ID>` の応答である。`has_more` が真の実物は 100 件を超えて見本が大きくなるため採らず、「見本なし」を `CAPTURE.json` に記録した。採取のコマンドは約束から組み立てるため、`capture-cli-fixtures.sh` でも対象になる。

`skill-get.json` は、2026-12-03 に CLI 0.7.0 で、1 つのタスクのエージェントに付いた 2 つのスキルから `multica skill get <スキル> --output json` で追加採取した。1 つは取り込み元が GitHub の `squad-handoff`（v1.4.0、補助ファイル 29 件）、もう 1 つは取り込み元も補助ファイルもない `squadkit-verify` である。`--with-content` を付けないので、応答に本文と補助ファイルの中身はなく、中身のハッシュ `content_hash` と補助ファイルの `path` がある。保存するのは契約の検証に必要なキー（`id`・`name`・`content_hash`・`config.origin` の `type` と `source_url`・補助ファイルの `path` と `content_hash`）だけで、取り込み元の URL は `https://example.invalid/skill-source`、補助ファイルの `path` は `references/fixture-<番号>.md` の固定値にしてある。スキルの設定は書き手が決めるので、URL やパスに非公開の値が入りうるため。スキルの ID は `fixture-skill-id-` で始め、ほかの見本の ID とは比較しない。`agent-get` の `skills`（`id`・`name`）は、保存済みの実物の見本が元から持つ欄のため採り直していない。Multica が常に返す欄は、欠けた形を実物から採れないので、`CAPTURE.json` に「見本なし」を記録した。採取のコマンドは約束から組み立てるため、`capture-cli-fixtures.sh` でも対象になる。

`skill-get-content.json` は、2026-12-22 に CLI 0.14.0 で、1 つのスキルから `multica skill get <スキル> --with-content --output json` で追加採取した。保存するのは契約が読む `id`・`name`・`content` だけで、`content`（スキルの本文）は `fixture` に置き換えている。本文の読み方は、テストが本文を組み立てて確認する。この応答には `content_hash` がないので、`skill-get` の見本とは別の約束にしている。採取のコマンドは約束から組み立てるため、`capture-cli-fixtures.sh` でも対象になる。

`issue-list-all.json` は、2026-11-17 に CLI 0.7.0 で、絞り込みのない `multica issue list --limit 100 --offset 0 --output json` から追加採取した（その後、約束のコマンドに `--sort created_at --direction asc` を足した。応答の鍵と形は同じなので、見本は採り直していない）。実物の応答は全件（採取時は 94 件）を返して大きいので、要素の見本は選んだ 1 件だけを残し、`total` などほかの鍵は実物のままにした。`last_activity_at` を欠く実物と、`has_more` が真の実物は採れず、「見本なし」を `CAPTURE.json` に記録した。採取のコマンドは約束から組み立てるため、`capture-cli-fixtures.sh` でも対象になる。

`issue-runs.json` の 3 件目の実行（`coalesced_comment_ids` を持つもの）は、2026-12-15 に 1 件目の実行（`kind` が `comment`）を写し、`id`・`delivered_comment_ids` を置き換えて `coalesced_comment_ids` を足した合成の見本である。Multica は、まとめて届いたコメントのない実行ではこの欄を返さず、採取したタスクにもなかったため、実物ではない。照らす側のテストが、欄のある応答を読めることの確認に使う。取り直すと外れるので、実物が採れたら置き換える。

`issue-runs.json` の 4 件目の実行（`failure_reason` を持つもの）は、1 件目の実行を写し、`id`・`delivered_comment_ids`・`status`・`error`・`failure_reason` を置き換えた合成の見本である。採取したタスクの実行に失敗したものがなく、同じ形の `agent-tasks` が失敗した実行にだけ持つ欄を、`issue-runs` の契約でも読めるようにするために置いた。実物が採れたら置き換える。

書き込みも `squad_cli_read` を通せる。応答の検証が失敗しても書き込み自体は済んでいることがあるので、投稿を繰り返さない。

監視スクリプトのテストで実物の見本からケースを作るときは、`tests/cli-fixture-lib.py` の `assert_fixture_response` に原本・ケース・その読み取りの約束を渡す。新しい鍵の追加と、必須の鍵の削除を拒否する。`allow_required_deletion=True` は、欠落時の失敗を確認するケースだけに使う。

追加の採取として、2026-11-11 に同じ CLI のバージョンから、`repository` のないタスクの `issue-get` と `issue-metadata` を追加した。この採取の 2 応答で共通の対応表を使い、ID は `fixture-supplement-id-` で始まる。同じ採取の中の同一性・比較順を保ち、先の採取の ID とは比較しない。`CAPTURE.json` の追加した `repository` の形の件数は、保存済み見本と追加応答で数え、その範囲を `scope` に残した。

`SQUAD_CLI_TEST_KEEP_FIELDS=1` はテストだけの切り替えで、必須・条件付きの検証は行い、約束外の欄を除かずに返す。この切り替えは、ライブラリの約束のテストと GitHub の見本の採取で使う。監視スクリプトのテストは整形の後の 1 回だけを実行する。欄がないか `null` のときに動作を変える読み方には、欄があって確認が効くケースを置く。決まりは [CONTRIBUTING.md のテストを書く決まり](../../../CONTRIBUTING.md#テストを書く決まり)に従う。

## GitHub の読み取り

GitHub の見本は `GH-CAPTURE.json` に採取した CLI のバージョン、読み取りのコマンド、形ごとの件数を記録する。公開の `actions/checkout` の Dependabot の PR、`vitejs/vite` の main の規則、公開の GitHub の issue コメントから採取した。`gh-viewer` は認証した利用者の `login` だけを CLI で取り出し、公開前に置き換える。自由文・人名・login・URL・差分の本文は、鍵とデータ型を保って匿名化する。

保存済みのコマンドで取り直すには、次を実行する。読み取りだけを許し、採取した全応答が約束と合うことと、必要な見本の形を確認してから保存する。

```bash
mkdir -p tmp
jq .sources tests/fixtures/cli/GH-CAPTURE.json > tmp/gh-sources.json
python3 tests/capture-gh-fixtures.py --sources tmp/gh-sources.json
```

Multica と合わせた取り込みでは、外部で採取した応答のディレクトリを `--read-samples` に渡す。書き込みの応答は `--write-samples` に渡す。

`integration_id` がない規則と commit status は今回の公開元で取れず、約束と採取記録に「見本なし」と理由を残した。commit status は `nodejs/node` の main と `facebook/react` の v16.8.0 でも空だった。テストのその形だけは、[GitHub REST API の status の仕様](https://docs.github.com/en/rest/commits/statuses#list-commit-statuses-for-a-reference)の欄を使う。規則は[ブランチの規則の仕様](https://docs.github.com/en/rest/repos/rules#get-rules-for-a-branch)、ファイルは[PR のファイルの仕様](https://docs.github.com/en/rest/pulls/pulls#list-pull-requests-files)も参照する。

`gh-pr-files` は、`patch` のあるファイルと `previous_filename` のあるファイル（名前を変えたもの）を含む 2 件の公開の PR から読む。`gh-file`（ファイルの内容）と `gh-compare`（2 つのコミットの比較）は、`actions/checkout` の公開のタグから読み、比較は `ahead`、`identical`、`behind`、`diverged` の 4 つの `status` を保存した。1 つの約束の見本を複数のコマンドで採取するときは、`GH-CAPTURE.json` の `sources` にコマンドの配列を並べる。

`pagination` のある約束は JSON のページをすべて検証してから連結する。入れ子の `items` は、親の `when` に当たるときだけ中の配列の全要素を検証する。`gh-fixture.py` は見本へケースの値を重ね、見本にない鍵を拒否する。必須欄の欠落を試す `raw` のケースでは重ねずにそのまま返す。

`gh-default-branch.json` は、2026-11-24 に公開の `actions/checkout` から追加採取した。コマンドは `gh api repos/actions/checkout --jq 'with_entries(select(.key == "default_branch"))'` で、空でない `default_branch` の文字列だけを読む。採取時の gh のバージョンは、`GH-CAPTURE.json` の `additional_captures` に記録した。既存の見本のバージョンは同じファイルの `version` のままである。

`gh-pr-body.json` は、2026-11-25 に公開の `actions/checkout` の PR から追加採取した。コマンドは `gh pr view 2599 --repo actions/checkout --json body` で、`body` だけを読む。本文は匿名化の規則で `fixture` に置き換わる。採取時の gh のバージョンは、`GH-CAPTURE.json` の `additional_captures` に記録した。

欄の `validate` は、その欄の値に当てる jq の式である。値が存在し、null でないときに検証し、式が真にならなければ応答を返さず失敗する。`gh-default-branch` は `type == "string" and length > 0` で空文字と文字列以外を拒否する。

PR・コメントの `user`、チェックの `app` は、[GitHub の公開 OpenAPI](https://github.com/github/rest-api-description/blob/main/descriptions/api.github.com/api.github.com.json)で null 可の必須欄である。PR の `author` も [GraphQL の仕様](https://docs.github.com/en/graphql/reference/pulls)では null 可である。公開元で null の形は取れなかったため「見本なし」と記録し、子の欄を条件付きとしてテストする。

## ロールの一覧の読み取り

`squad-member-list.json` は、`capture-cli-fixtures.py` の `{squad}` の読み取りと同じ手順で、同じ CLI のバージョンから `multica squad member list` を採取した。メンバーの種類は `agent` と `member` の 2 つで、ID は採取内で共通の対応表を使い、`fixture-roster-id-` で始める。ほかの見本の ID とは比較しない。`agent-get` の `model` と `squad-list` の `creator_id` は、保存済みの実物の見本が元から持つ欄である。

## 指標の収集の読み取り

`metrics-*.json` と `issue-timeline.json` は、2026-11-13 に CLI 0.7.0 の読み取りから追加採取した。コマンド、バージョン、保存した応答の数は `METRICS-CAPTURE.json` にある。`metrics-comments-cursor.txt` は、同じ採取のコメント読み取りが標準エラーに出した次ページのカーソルである。タスク一覧は途中と最後のページ、状態の変化は `status_changed` とそれ以外、実行は使用量のある完了と使用量のない実行中の形を保存した。

キーと値のデータ型を保ち、自由文・名前・識別子を置き換えた。ID は採取内で共通の対応表を使い、`fixture-metrics-id-` で始め、同一性と比較順を保った。元の ID と対応表は保存していない。既存の採取の ID とは比較しない。

この見本は監視スクリプトの契約には加えず、`metrics-cli-fixture.py` がケースのキーとデータ型を検証する。必須欄の欠落を試すケースだけは削除を許す。実行中の実応答では `usage` が省略されていたので、この欄のない形も許す。コメントの本文とエージェントの指示は見本では匿名化し、収集したスナップショットには残さない。

## 使用量の読み取り

`codex-rate-limits.json` は 2026-11-11 に、`claude-usage.json` は 2026-12-15 に実物から採取した。バージョン・コマンド・形ごとの件数は `USAGE-CAPTURE.json` にある。Codex の自由文と、アカウント・クレジットの ID は匿名化している。

`claude-usage.json` は、`claude -p /usage --output-format stream-json --verbose` の 1 回の応答を、許す行だけの配列にして、その配列を 1 つ持つ配列（`[[行, 行]]`）にした。実応答は保存せず、`squad-usage-lib` が検証して読んだ値（種類・使用率の整数・リセット時刻）から、決まった形で組み直している。`system` の行と、検証した値以外の欄は置かない。モデル名は `fixture-model-1`、`fixture-model-2` に置き換え、リセット時刻は時間単位に切り上げる。`usage_report` の行は、実応答にその鍵があったときだけ置く。`result` の行の本文は、枠ごとに `<名前>: <N>% used` の 1 行で、全モデルの週の行には `day 1 of 7` が、リセット時刻のある行には `resets <月> <日> at <時>am|pm (UTC)` が、いずれも ` · ` で区切って付く。

次のコマンドはモデルを呼ばず、使用量を読み直す。保存した実応答を使うときは、`codex-rate-limits.json`（JSON-RPC の `result`）と `claude-usage.jsonl`（`claude` の標準出力そのもの）を置いたディレクトリを `--response-dir` に渡す。`--response-dir` の応答は採取のときに読むため、採取の時刻より前に過ぎたリセット時刻の枠は、リセット済みとして 0% で読む。80% 以上で、10 分より前に過ぎたリセット時刻の枠があると、読めない応答として何も書かずに止まる。Claude の応答を読めないときは、応答の中身を出さず、決まった 1 文で止まる。

```bash
python3 tests/capture-usage-fixtures.py
```

`values.path` は、名前が値で決まるオブジェクトの各値を検証・整形する。Codex の枠の名前を保ち、その中の `primary`・`secondary` と、null でない枠の各欄を検証する。`usage-fixture.py` は Codex の実物にケースの値を重ね、枠の名前以外の新しい鍵を拒否する。非 null の `secondary` は取れなかったため「見本なし」と記録し、同じ枠の形を持つ実物の `primary` からテスト用の値を作る。Claude のテストでは、`usage-fixture.py` が枠の種類・使用率・リセット時刻の有無・モデル名から、`usage_report` の行と `result` の行を組み立てる。`usage_report` を外して表示だけにする、`system` の行と秘密の文字列を足す、構造を壊す、といった変形も、この口から作る。

## 実行の一覧とランタイムの一覧の読み取り

`agent-tasks.json` は `multica agent tasks <id> --limit 200` を、`runtime-list.json` は `multica runtime list` を、実物から読んで採取した。保存の欄は `capture-cli-fixtures.py` の `reduce_agent_tasks` と `reduce_runtime_list` が決め、実行の一覧は上限のエラーの記録の条件に使う欄（`status`・`error`・`failure_reason`・`squad_id`・`runtime_id`・`usage`・時刻）だけを残す。`error` は null でなければ `fixture` に置き換え、ランタイムの名前と状態も `fixture` にした。`daemon_id`（同じ PC の Claude と Codex のランタイムで同じ値）は、`squad-preflight` の新しいバージョンの知らせの鍵に使うため、`runtime-list` の契約の欄（null を許す必須）として残し、見本では `fixture-daemon-id-000001` に置いた。`agent-get` の `runtime_id` も、同じ目的で契約の欄（null を許す必須）にした。実行の一覧は 1 つの応答に、失敗（使用量あり・なし・スクワッドなし）、完了、取り消し、実行中の 6 つの形を 1 件ずつ入れた。ランタイムは `claude` と `codex` を 1 件ずつ入れた。

ID は採取内で共通の対応表を使い、`fixture-runs-id-` で始める。ほかの見本の ID とは比較しない。この 2 つは、ほかの見本とは別の実行で採取したため、`capture-cli-fixtures.py` で全体を採り直すと、同じ形のまま新しい実物に入れ替わる。
