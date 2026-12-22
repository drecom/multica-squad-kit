#!/usr/bin/env bash
source "$(dirname "$0")/review-next-machine-check-lib.sh"

continued() {
	local first=$1 second=$2 follow=$3 total=${4:-1}
	ready
	echo '[]' >"$test_dir/pr-comments.json"
	add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" "$follow" "$first")"
	[[ -z $second ]] || add_pr_comment 9003 "$viewer" "$stamp" "$stamp" "$(part_body 1 "$total" "$second")"
}
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 READ' $'+ ME.md → 文書\n検出の一覧: なし' "$(url_of 9003)"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' $'検出の一覧: なし' "$(url_of 9003)"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
continued $'+ 種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書\n検出の一覧: なし' '' なし
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' $'検出の一覧: なし' "$(url_of 9003)" 2
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' $'検出の一覧: なし' "$(url_of 9004)"
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' $'検出の一覧: なし' "https://github.com/demo/project/pull/8#issuecomment-9003"
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' '' "$(url_of 9003)"
add_pr_comment 9003 "$viewer" "$stamp" "$later" "$(part_body 1 1 $'検出の一覧: なし')"
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' '' "$(url_of 9003)"
add_pr_comment 9003 "$viewer" "$stamp" "$stamp" "$(part_body 1 1 $'検出の一覧: なし' | sed "s/^確認したコミット: .*/確認したコミット: $other/")"
expect_stop "結果を読めない $(url_of 9001)"
continued $'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書' $'検出の一覧: なし' "$(url_of 9003) $(url_of 9005)" 2
add_pr_comment 9005 "$viewer" "$stamp" "$stamp" "$(part_body 2 2 $'検出の一覧: なし')"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS machine-check: 続きのコメントは順に連ね、+ の行は前の行へつなぎ、数・順・コミット・編集のどれかが合わなければ読めない'

ready
add_pr_comment 9006 "$viewer" "$later" "$later" "$(part_body 1 1 $'検出の一覧: なし')"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
echo 'PASS machine-check: 続きのコメントは新しい結果の判定に数えない'

ready
touch "$test_dir/skill-fail"
expect_read_failure
ready
touch "$test_dir/comments-fail"
expect_read_failure
ready
touch "$test_dir/pr-comments-fail"
expect_read_failure
ready
touch "$test_dir/viewer-fail"
expect_read_failure
ready
touch "$test_dir/files-fail"
expect_read_failure
ready
touch "$test_dir/state-pr-fail"
expect_read_failure
ready
fixture gh-pr-files | jq '[range(3000) as $n | . + {filename: "src/file\($n).sh"}]' >"$test_dir/files.json"
expect_read_failure
ready
jq 'map(if .id == "claude-implementer" then .skills = [] else . end)' "$test_dir/agents.json" >"$test_dir/agents.next"
cp "$test_dir/agents.json" "$test_dir/agents.keep"
mv "$test_dir/agents.next" "$test_dir/agents.json"
expect_read_failure
cp "$test_dir/agents.keep" "$test_dir/agents.json"
ready
run_mc abc
expect_status 1
grep -q '完全な SHA' "$test_dir/err" || fail "SHA の誤りの案内がない: $(<"$test_dir/err")"
echo 'PASS machine-check: スキル・コメント・PR・アカウント・差分の一覧・SHA のどれかが読めなければ、標準出力に何も出さず 1 で止まる'

ready
set_roster orchestrator code-reviewer qa
expect_read_failure
ready
status=0
(cd "$test_dir" && bash monitor/squad-review-next machine-check test-issue) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 2
expect_no_writes
echo 'PASS machine-check: 実装・修正のロールがないときと引数が足りないときは止まる'

ready
fixture gh-pr-files | jq '[range(800) as $n | . + {filename: "docs/f\($n).md", status: "added"}]' >"$test_dir/files.json"
big_list=$'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:'
for n in $(seq 0 799); do big_list+=$'\n'"- 25 25 docs/f${n}.md → 文書"; done
big_list+=$'\n検出の一覧: なし'
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$base" なし "$big_list")"
filler=$(head -c 1000 /dev/zero | tr '\0' x)
jq -s --arg filler "$filler" '.[0] + [range(300) as $n | .[1] + {id: (100000 + $n), body: $filler}]' "$test_dir/pr-comments.json" <(fixture gh-pr-comments) >"$test_dir/pr-comments.next"
mv "$test_dir/pr-comments.next" "$test_dir/pr-comments.json"
expect_mc 0 "機械検査: 通った $(url_of 9001)"
echo 'PASS machine-check: 大きな一覧（変えたファイル 800 件、PR のコメント 300 件）でも、引数に載せずに読んで通る'
