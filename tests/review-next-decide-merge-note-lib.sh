conf_line="コンフリクト: MERGEABLE head: $sha"
final_ok() {
	set_merge_roster
	ok_round
	final_round final-1 "$sha" round-1
	result final-1 claude-principal ✅ "$sha" なし
}

plain_lines=('✅ demo-code-reviewer-test: 結果' '✅ demo-qa-test: 結果')
note_case() {
	local note=$1 line
	shift
	reset
	set_roster orchestrator code-reviewer qa
	ok_round
	set_pr_body "$note"
	run round-1
	expect_merge_posted "$(merge_body round-1 "$sha" "$conf_line" "${plain_lines[@]}")"
	expect_calls body-calls 'pr view 7 --repo demo/project --json body'
	if (($# == 0)); then
		[[ $(posted_body) == *'マージ前の作業（注意なし）'* && $(posted_body) != *'data-squad-card="list"'* ]] ||
			fail '注意なしで一覧が出た'
	else
		for line; do expect_merge_detail "$line"; done
	fi
}
