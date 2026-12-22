#!/usr/bin/env bash
source "$(dirname "$0")/review-next-machine-check-lib.sh"

data=$root/tests/fixtures/machine-check-walk

walk_ready() {
	local name=$1 conclusion=$2 first=${3:-} body
	ready
	echo '[]' >"$test_dir/pr-comments.json"
	echo '[]' >"$test_dir/comments.json"
	body=$(sed -e "2s/.*/確認したコミット: $sha/" -e "3s/.*/base のコミット: $base/" ${first:+-e "1s/.*/$first/"} "$data/$name.txt")
	add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$body"
	add_task_comment handoff-1 agent claude-implementer "$stamp" "$(sed -e "s|https://[^ ]*|$(url_of 9001)|" -e "s|機械検査: 通った|機械検査: $conclusion|" "$data/handoff.txt")"
	fixture gh-pr-files | jq --rawfile list "$data/$name.txt" '. as $base
		| [$list | split("\n")[] | select(test("^- [0-9]+ [0-9]+ .+ → ")) | capture("^- (?<a>[0-9]+) (?<d>[0-9]+) (?<f>.+) → ")
		| $base + {filename: .f, additions: (.a | tonumber), deletions: (.d | tonumber), status: "modified"}]' >"$test_dir/files.json"
}

walk_ready passed 通った
expect_mc 0 "機械検査: 通った $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た通った結果の本文と引き継ぎの本文を、確認の関数が読んで通す'

walk_ready passed 通った
jq 'del(.[-1])' "$test_dir/files.json" >"$test_dir/files-short.json"
last=$(jq -r '.[-1].filename' "$test_dir/files.json")
mv "$test_dir/files-short.json" "$test_dir/files.json"
expect_stop "対象の一覧が PR の差分と違う $(url_of 9001): ${last}（ほか 0 件）"
echo 'PASS machine-check-walk: 実地で出た本文の対象の一覧より PR の差分が 1 件少ないと止まる'

walk_ready failed-violation 失敗
expect_stop "結果が失敗 $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た、失敗の結果の本文は、失敗の結論で止まる'

walk_ready failed-violation 通った "機械検査: 通った"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た本文の結論だけを通ったに替えても、検出の行があれば止まる'

walk_ready failed-unclassified 通った "機械検査: 通った"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た本文の結論だけを通ったに替えても、種類なしがあれば止まる'
