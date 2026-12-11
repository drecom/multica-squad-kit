#!/usr/bin/env bash
source "$(dirname "$0")/review-next-test-lib.sh"
reset

for f in agents squads labels; do cp "$test_dir/$f.json" "$test_dir/$f.orig.json"; done
inflate() {
	head -c 140000 /dev/zero | tr '\0' a \
		| jq -Rs --slurpfile base "$1" ". as \$big | \$base[0] | $2" >"$test_dir/inflated.json"
	mv "$test_dir/inflated.json" "$1"
	(($(wc -c <"$1") >= 140000))
}
restore_fixtures() {
	for f in agents squads labels; do cp "$test_dir/$f.orig.json" "$test_dir/$f.json"; done
}
many_labels() {
	jq '. + [range(3000) as $n | .[0] + {id: "extra-\($n)", name: "追加のラベル-\($n)-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]' "$test_dir/labels.json" >"$test_dir/inflated.json"
	mv "$test_dir/inflated.json" "$test_dir/labels.json"
	(($(wc -c <"$test_dir/labels.json") >= 140000))
}
set_big_paths() {
	{ cat; printf '# '; head -c 140000 /dev/zero | tr '\0' a; echo; } | base64 | tr -d '\n' \
		| jq -Rs --slurpfile base <(fixture gh-file) '$base[0] + {content: ., encoding: "base64", type: "file"}' >"$test_dir/paths-file.json"
	echo present >"$test_dir/paths-mode"
	(($(wc -c <"$test_dir/paths-file.json") >= 140000))
}

reset
set_files web/App.tsx src/run.sh
run
expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 0 件・既定 2 件）'
reset
set_files web/App.tsx src/run.sh
inflate "$test_dir/files.json" '.[0].patch = $big'
run
expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 0 件・既定 2 件）'
echo 'PASS review-next: 140,000 バイトの patch を持つファイルの一覧でも、小さな一覧と同じ観点を選び、拒まれた jq の呼び出しがない'

reset
set_files docs/design.md src/run.sh
set_paths <<'PATHS'
docs/ qa
PATHS
run
expect_request 'code-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 1 件・既定 1 件）'
reset
set_files docs/design.md src/run.sh
set_big_paths <<'PATHS'
docs/ qa
PATHS
run
expect_request 'code-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 1 件・既定 1 件）'
echo 'PASS review-next: 140,000 バイトを超える .agents/review-paths でも、小さな対応と同じ観点を選び、拒まれた jq の呼び出しがない'

for marked in label-imp label-dev; do
	reset
	set_issue_labels "$marked"
	run
	small_out=$(<"$test_dir/out")
	reset
	set_issue_labels "$marked"
	many_labels
	run
	[[ $(<"$test_dir/out") == "$small_out" ]] || fail "大きなラベルの一覧で観点が変わった: ${marked}: $(<"$test_dir/out")"
	restore_fixtures
done
reset
set_issue_labels label-imp
many_labels
run
expect_request "$all" 'マーク「重要」があるため、有効な観点をすべて頼む'
restore_fixtures
reset
many_labels
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
restore_fixtures
echo 'PASS review-next: 140,000 バイトを超えるラベルの一覧でも、マークの有無の判断が小さな一覧と同じで、拒まれた jq の呼び出しがない'

reset
inflate "$test_dir/agents.json" '[.[] | .instructions = $big]'
inflate "$test_dir/squads.json" '[.[] | .instructions = $big]'
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
restore_fixtures
echo 'PASS review-next: ロールとスクワッドの指示が 140,000 バイトを超えても、ロールの一覧を読めて、拒まれた jq の呼び出しがない'
assert_no_rejected_calls
