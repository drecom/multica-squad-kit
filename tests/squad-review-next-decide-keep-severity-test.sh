#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

conf_line="コンフリクト: MERGEABLE head: $sha"

severity_round() {
	local findings="指摘の一覧: $# 件" number=0 label
	for label in "$@"; do
		number=$((number + 1))
		findings+=$'\n'"- $number. ${label}f$number.js:1 落ちる"
	done
	reset
	set_roster orchestrator security-reviewer qa
	add pr-made orchestrator "PR を作りました ${pr_url}" ""
	review_round round-1 "$sha" security-reviewer qa
	result round-1 security-reviewer ❌ "$sha" なし 結果 "$findings"
	cr=$(jq -r '.[-1].id' "$test_dir/comments.json")
	result round-1 qa ✅ "$sha" なし
	add human-1-ok human-1 'この指摘は直さず残してください'
	add keep-1 orchestrator "残す指摘: $cr 指示: human-1-ok"
}

expect_copied() {
	local number=0 label count=0
	expect_status 0
	for label in "$@"; do
		number=$((number + 1))
		case $label in
		'推奨: ' | '低: ')
			[[ $(posted_body) != *"f$number.js"* ]] || fail "残った指摘の文がある（f$number）: $(posted_body)"
			;;
		*)
			count=$((count + 1))
			expect_merge_numbered_detail "$number" "${label}f$number.js:1 落ちる"
			;;
		esac
	done
	[[ $(posted_body) == *"指摘 $count 件"* ]] || fail "写した指摘の件数が $count でない: $(posted_body)"
}

both() {
	severity_round "$@"
	run round-1
	expect_leader "残った指摘の扱いを待つ（${cr}）"

	severity_round "$@"
	record なし "$cr"
	run round-1
	expect_copied "$@"
	[[ $(posted_body) != *'別タスク:'* ]] || fail "直さない扱いに別タスクの行がある: $(posted_body)"

	severity_round "$@"
	separate_task SHOP-12 todo
	record '別タスク SHOP-12' "$cr"
	run round-1
	expect_copied "$@"
	grep -qxF "$(separate_line SHOP-12)" <<<"$(posted_body)" || fail "別タスクの行がない: $(posted_body)"
	echo "PASS review-next-decide-keep-severity: 写す指摘と残った指摘（$*）は、未記録なら扱いを待ち、記録があれば写す指摘だけを出す"
}

copied_only() {
	severity_round "$@"
	run round-1
	expect_copied "$@"

	severity_round "$@"
	record なし "$cr"
	run round-1
	expect_copied "$@"

	severity_round "$@"
	separate_task SHOP-12 todo
	record '別タスク SHOP-12' "$cr"
	run round-1
	expect_leader '要らなくなった別タスクが残る（SHOP-12）'
	echo "PASS review-next-decide-keep-severity: 写す指摘だけ（$*）は、記録なしで写し、別タスクがあれば要らないとして止まる"
}

remaining_only() {
	local state
	for state in unrecorded none separate; do
		severity_round "$@"
		case $state in
		none) record なし "$cr" ;;
		separate)
			separate_task SHOP-12 todo
			record '別タスク SHOP-12' "$cr"
			;;
		esac
		run round-1
		expect_leader "残した ❌ の明細がない（security-reviewer: ${cr}）"
	done
	echo "PASS review-next-decide-keep-severity: 残った指摘だけ（$*）は、扱いによらず明細がないとして止まる"
}

both '必須: ' '推奨: '
both '高: ' '低: '
both '中: ' '低: '
both '低: ' '中: '
both '' '低: '
copied_only '必須: ' '必須: '
copied_only '高: ' '中: '
remaining_only '推奨: '
remaining_only '低: ' '低: '
