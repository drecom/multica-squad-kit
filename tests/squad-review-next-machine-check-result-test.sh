#!/usr/bin/env bash
source "$(dirname "$0")/review-next-machine-check-lib.sh"

ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$later" "$(result_body)"
expect_stop "引き継ぎの結果を使えない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 someone-else "$stamp" "$stamp" "$(result_body)"
expect_stop "引き継ぎの結果を使えない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
expect_stop "引き継ぎの結果を使えない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" $'機械検査: 通った\n確認したコミット: '"$sha"
expect_stop "結果を読めない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body | sed 's/^続き: なし$/続き: /')"
expect_stop "結果を読めない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body | sed 's/^```text$/```bash/')"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS machine-check: 編集した結果、別の人の結果、無い結果、形が違う結果は使えない'

ready
add_pr_comment 9002 "$viewer" "$later" "$later" "$(result_body)"
expect_stop "新しい結果が引き継ぎにない $(url_of 9002)"
ready
add_pr_comment 9002 "$viewer" "$later" "$later" "$(result_body 通った "$other")"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
ready
add_pr_comment 9002 someone-else "$later" "$later" "$(result_body)"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
ready
add_pr_comment 9002 "$viewer" "$stamp" "$stamp" "$(result_body)"
expect_stop "新しい結果が引き継ぎにない $(url_of 9002)"
echo 'PASS machine-check: 同じコミットの新しい結果が引き継ぎにないときは止まる（別のコミット・別の人の結果は数えない）'

ready
set_files src/run.sh README.md
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): src/run.sh（ほか 0 件）"
ready
set_files README.md src/a.sh src/b.sh
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): src/a.sh（ほか 1 件）"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書\n- 25 25 extra.md → 文書\n検出の一覧: なし')"
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): extra.md（ほか 0 件）"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 1 25 README.md → 文書\n検出の一覧: なし')"
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): README.md（ほか 0 件）"
echo 'PASS machine-check: 対象の一覧が PR の差分と違うときは、最初のパスと残りの件数を示して止まる'

ready
set_files new/name.md:old/name.md
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 new/name.md → 文書\n- 0 0 old/name.md → 文書\n検出の一覧: なし')"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
ready
set_files new/name.md:old/name.md
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 new/name.md → 文書\n検出の一覧: なし')"
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): old/name.md（ほか 0 件）"
echo 'PASS machine-check: 名前を変えたファイルは、前のパスの行（0 0）も一覧に要る'

ready
tab_path=$'dir/a\tb.md'
arrow_path='dir/a → b.md'
fixture gh-pr-files | jq --arg a "$tab_path" --arg b "$arrow_path" '[. + {filename: $a, status: "added"}, . + {filename: $b, status: "added"}]' >"$test_dir/files.json"
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 "dir/a\\tb.md" → 文書\n- 25 25 "dir/a → b.md" → 文書\n検出の一覧: なし')"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
ready
fixture gh-pr-files | jq --arg a "$tab_path" '[. + {filename: $a, status: "added"}]' >"$test_dir/files.json"
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 other.md → 文書\n検出の一覧: なし')"
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): \"dir/a\\tb.md\"（ほか 0 件）"
echo 'PASS machine-check: タブや矢印を含むパスは JSON の文字列で書き、差分とのずれの表示も同じ書き方にする'

ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 種類なし（1 件）\n対象の一覧:\n- 25 25 README.md → 種類なし\n検出の一覧: なし')"
expect_stop "結果を読めない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書\n検出の一覧:\n- vendor/sub:-: 検査できない項目（サブモジュール）')"
expect_stop "結果を読めない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書')"
expect_stop "結果を読めない $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし $'対象の一覧:\n- 25 25 README.md → 文書\n種類ごとの扱い:\n- 文書: 対象外\n検出の一覧: なし')"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS machine-check: 種類なし・検出がある、節が足りない・順が違う一覧は、通ったでも読めない'
