#!/usr/bin/env bash
source "$(dirname "$0")/review-next-machine-check-lib.sh"

data=$root/tests/fixtures/machine-check-walk

walk_ready() {
	local name=$1 conclusion=$2 body
	ready
	echo '[]' >"$test_dir/pr-comments.json"
	echo '[]' >"$test_dir/comments.json"
	body=$(sed -e "2s/.*/確認したコミット: $sha/" -e "3s/.*/base のコミット: $base/" "$data/$name.txt")
	add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$body"
	add_task_comment handoff-1 agent claude-implementer "$stamp" "$(sed -e "s|https://[^ ]*|$(url_of 9001)|" -e "s|機械検査: 通った|機械検査: $conclusion|" "$data/handoff.txt")"
	fixture gh-pr-files | jq --rawfile list "$data/$name.txt" '. as $base
		| [$list | split("\n")[] | select(test("^- [0-9]+ [0-9]+ .+ → ")) | capture("^- (?<a>[0-9]+) (?<d>[0-9]+) (?<f>.+) → ")
		| $base + {filename: .f, additions: (.a | tonumber), deletions: (.d | tonumber), status: "modified"}]' >"$test_dir/files.json"
}

walk_ready passed 通った
expect_mc 0 "機械検査: 通った $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た通った結果の本文と引き継ぎの本文を、確認の関数が読んで通す'

walk_ready failed-violation 失敗
expect_stop "結果が失敗 $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た、違反の行がある失敗の結果の本文で止まる'

walk_ready failed-unclassified 失敗
expect_stop "結果が失敗 $(url_of 9001)"
echo 'PASS machine-check-walk: 実地で出た、種類なしがある失敗の結果の本文で止まる'
