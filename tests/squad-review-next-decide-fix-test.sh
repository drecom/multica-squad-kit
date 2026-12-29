#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

fix_body() {
	printf '%s PR の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$1" "$2" "$3" "$pr_url"
}

reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_posted 修正 "$(fix_body "$(mention claude-fixer)" 1 'code-reviewer、qa')"
expect_calls pick-calls 'pick test-issue fix --round round-1'
expect_no_calls watch-calls
for warned in code-reviewer qa; do
	reset
	base_round
	for role in code-reviewer qa; do
		if [[ $role == "$warned" ]]; then mark=⚠️; else mark=✅; fi
		result round-1 "$role" "$mark" "$sha" なし
	done
	run round-1
	expect_posted 修正 "$(fix_body "$(mention claude-fixer)" 1 "$warned")"
	expect_calls pick-calls 'pick test-issue fix --round round-1'
done
echo 'PASS review-next-decide: ⚠️ だけの回は修正の依頼を書き、E2E の ⚠️ も同じ'
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ⚠️ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '修正の依頼が 2 回目から'
expect_no_calls pick-calls
echo 'PASS review-next-decide: ⚠️ だけの修正も回数に数える'
reset
set_roster orchestrator code-reviewer qa
base_round
result round-1 code-reviewer ✅ "$sha" なし '前からある不具合 2 件'
result round-1 qa ✅ "$sha" なし
merge_depth='読む深さ: このコメントと PR の注意（重要でない。注意なし、残した指摘 0 件、前からある不具合 2 件）'
merge_pre='前からある不具合: 2 件（demo-code-reviewer-test 2 件）'
run round-1
expect_merge_posted "$(merge_body round-1 "$sha" "コンフリクト: MERGEABLE head: $sha" '✅ demo-code-reviewer-test: 前からある不具合 2 件' '✅ demo-qa-test: 結果')"
expect_no_calls pick-calls
echo 'PASS review-next-decide: ✅ で前からある不具合の件数だけの結果は、修正の依頼を書かずマージの依頼へ進む'
second_reason='修正の依頼が 2 回目から（同じ誤りと同じ箇所はリーダーが判断する）'
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
expect_no_calls watch-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ❌ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
for i in 1 2 3; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader '修正の依頼が 3 回に達している（手戻りの見直しか続行の確認）'
[[ $(<"$test_dir/out") != *'（共通 4）'* ]] || fail "古い理由の行のまま: $(<"$test_dir/out")"
[[ $(<"$test_dir/out") != *"$second_reason"* ]] || fail "3 回の理由に 2 回目からの理由が混ざった: $(<"$test_dir/out")"
expect_no_calls pick-calls
reset
base_round
add conflict-fix orchestrator $'コンフリクトを解消してください。\n修正の依頼: 1 回目\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
set_issue_labels label-imp
add design-r orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$old"$'\n返事を待つロール: '"$(mentions claude-principal)"
result design-r claude-principal ✅ "$old" なし
for i in 1 2 3 4 5 6; do add "fix-$i" orchestrator "修正の依頼: $i 回目"$'\n'"前の回: older-$i"; done
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: decide の修正の依頼\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ箇所: decide の修正の依頼\n前の回: older-1'
add fix-2 orchestrator $'修正の依頼: 2 回目\n同じ箇所: decide の修正の依頼\n前の回: older-2'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
reset
base_round
add fix-1 orchestrator $'修正の依頼: 1 回目\n同じ誤り: 同じ入力で同じ箇所が落ちる\n前の回: older-1'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$second_reason"
expect_no_calls pick-calls
design_stop='設計の変更が実装を始めたあとで、マークも 手戻りの見直し: もない（手戻りの見直しの判断）'
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_leader "$design_stop"
expect_no_calls pick-calls
reset
base_round
add design-change human-1 $'設計の変更: 実装を始めたあと\n理由: テスト'
add rework-review orchestrator $'手戻りの見直し: 頼まない。兆候: 設計の変更。理由: 見直しの結果が PR にある'
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "リーダーの 手戻りの見直し: があるのに修正でない: $(<"$test_dir/out")"

current_reviewers=(claude-code-reviewer claude-ux-reviewer claude-security-reviewer claude-performance-reviewer qa)
historical_reviewers=()
for i in 1 2 3 4 5 6; do
	historical_reviewers+=("$(printf '%s-%012d' "${reply_uuid%-*}" "$i")")
done
short_pr_url=$pr_url
long_repo=$(printf '%039d/%0100d' 0 0 | tr 0 p)
while read -r roles names url form; do
	pr_url=$short_pr_url
	reset
	case $roles in
	one) reviewers=(qa);;
	current) reviewers=("${current_reviewers[@]}");;
	mixed) reviewers=("${historical_reviewers[@]:0:4}" qa);;
	*) reviewers=("${historical_reviewers[@]:0:$roles}");;
	esac
	set_roster orchestrator claude-implementer claude-fixer "${current_reviewers[@]}"
	jq --arg fixer "$reply_uuid" 'map(if .member_id == "claude-fixer" then .member_id = $fixer else . end)' \
		"$test_dir/members.json" >"$test_dir/members.new"
	mv "$test_dir/members.new" "$test_dir/members.json"
	jq --arg fixer "$reply_uuid" --arg names "$names" 'map(
		if $names == "long" then .name = ("marketfront2-" + .id + "-maintainer01") else . end
		| if .id == "claude-fixer" then .id = $fixer else . end)' \
		"$test_dir/agents.json" >"$test_dir/agents.new"
	mv "$test_dir/agents.new" "$test_dir/agents.json"
	jq --arg names "$names" 'map(if .id == "squad-test" then
		.name = (if $names == "long" then "MARKETFRONT2-MAINTAINER01" else "DEMO-TEST" end)
		else . end)' "$test_dir/squads.json" >"$test_dir/squads.new"
	mv "$test_dir/squads.new" "$test_dir/squads.json"
	if [[ $url == long ]]; then
		pr_url="https://github.com/$long_repo/pull/12345"
		set_metadata repository "$long_repo"
		set_metadata pr_url "$pr_url"
		printf '紐付け: 紐付いている pr: %s\n' "$pr_url" >"$test_dir/link-out"
	fi
	set_metadata ci_wait_head "$sha"
	add pr-made orchestrator "PR を作りました $pr_url" ""
	review_round round-1 "$sha" "${reviewers[@]}"
	for reviewer in "${reviewers[@]}"; do result round-1 "$reviewer" ❌ "$sha" なし; done
	keys=''
	for reviewer in "${reviewers[@]}"; do keys+="${keys:+、}$reviewer"; done
	echo "CASE review-next-decide: 修正依頼 $roles / 名前 $names / PR URL $url / $form"
	run round-1
	case $form in
	full)
		fixer_mention=$(printf '[@demo-claude-fixer-test](mention://agent/%s)' "$reply_uuid")
		expect_posted 修正 "$(fix_body "$fixer_mention" 1 "$keys")"
		;;
	short)
		expect_status 0
		expected=$(printf '[@修正担当](mention://agent/%s) 指摘を直してください。前の回の返事とタスクの PR を確認してください。\n前の回: round-1\n修正の依頼: 1 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s' "$reply_uuid" "$keys")
		expect_posted 修正 "$expected"
		;;
	stop)
		expect_leader '修正の依頼が 300 字に収まらない（直す指摘 6 件）'
		expect_call_lacks pr-watch-calls ci-wait-clear
		continue
		;;
	esac
	posted_body | "$test_dir/monitor/squad-card" count -
	expect_call_has pr-watch-calls 'ci-wait-clear test-issue'
done <<'CASES'
one short short full
5 long long short
current long long short
4 short short short
4 long short short
4 short long short
5 short short short
mixed long long short
6 long long stop
CASES
echo 'PASS review-next-decide: 名前と URL が長くても、5 件の ID までを残して投稿し、字数を超えたら CI の待ちを保って止まる'
