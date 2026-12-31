#!/usr/bin/env bash
source "$(dirname "$0")/review-next-test-lib.sh"

add_comment() {
	local base
	base=$(fixture issue-comments agent)
	jq --argjson base "$base" --arg id "$1" --arg at "$2" --arg text "$3" --arg author "${4:-orchestrator}" \
		'. + [$base + {id: $id, author_id: $author, created_at: $at, content: $text}]' \
		"$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}
prev_sha=fedcba9876543210fedcba9876543210fedcba98
mention_of() { printf '[@demo-%s-test](mention://agent/%s)' "$1" "$1"; }
add_first_round() {
	local roles=$1 waited='' role
	for role in ${roles//、/ }; do waited+="${waited:+ }$(mention_of "$role")"; done
	add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: '"$waited"$'\n確認するコミット: '"$prev_sha"$'\n観点: '"$roles"$'（テスト）\nレビューの回: 初回'
}
add_result() {
	local role=$1 mark=$2 at=$3 commit=${4:-$prev_sha}
	add_comment "result-$role" "$at" $'/note\n'"$mark $role: 結果"$'\n設計への指摘: なし\n返事の回: review\n確認したコミット: '"$commit" "$role"
}
add_fix_round() { add_comment fix 2026-11-10T12:10:00Z $'修正の依頼: 1 回目\n前の回: review'; }
set_diff_files() {
	local base
	base=$(fixture gh-pr-files)
	fixture gh-compare | jq --argjson base "$base" --args '.status = "ahead" | .files = [$ARGS.positional[] | $base + {filename: ., status: "modified"}]' -- "$@" >"$test_dir/compare.json"
}
carry() {
	local line out=''
	for line in "$@"; do out+="${out:+$'\n'}頼み直さない観点: $line $prev_sha"; done
	printf '%s' "$out"
}
redo_head='2 回目から選び直した。前の回が ❌・読めない・返事なし: '
range_line="見る範囲: ${prev_sha}..${sha}"

reset
set_files src/run.sh:web/run.tsx
set_diff_files docs/run.md
add_first_round 'code-reviewer、ux-reviewer、qa'
add_result code-reviewer ❌ 2026-11-10T12:02:00Z
add_result ux-reviewer ✅ 2026-11-10T12:03:00Z
add_result qa ✅ 2026-11-10T12:04:00Z
add_fix_round
run
EXPECT_CARRY=$(carry ux-reviewer qa) expect_request code-reviewer "${redo_head}code-reviewer" '' 再確認 "$range_line"
[[ $(<"$test_dir/compare-calls") == $'fedcba9876543210fedcba9876543210fedcba98...0123456789abcdef0123456789abcdef01234567\nfedcba9876543210fedcba9876543210fedcba98...0123456789abcdef0123456789abcdef01234567\nfedcba9876543210fedcba9876543210fedcba98...0123456789abcdef0123456789abcdef01234567' ]] || fail "観点ごとの比べ方が違う: $(<"$test_dir/compare-calls")"
expect_state_calls() {
	grep -qxF "$1" "$test_dir/state-calls" || fail "state-calls に行がない: $1 / 実際: $(<"$test_dir/state-calls")"
}
expect_state_calls 'stage test-issue レビュー ▶ 2 回目を頼んだ posted-comment --reason 2 回目のレビューを頼んだ'
expect_state_calls 'stage test-issue E2E ✅ 前の回の結果を使う --turn agent'
echo 'PASS review-next: 2 回目は、前の回が ❌ の観点だけを頼み、直しの差分が対応に当たらない ✅ の観点は頼み直さずに前の回のコミットを行にして残す（3-1）'

reset
set_files src/run.sh:src/auth/login.py
set_diff_files src/auth/login.py
add_first_round 'code-reviewer、ux-reviewer、security-reviewer'
add_result code-reviewer ❌ 2026-11-10T12:02:00Z
add_result ux-reviewer ✅ 2026-11-10T12:03:00Z
add_result security-reviewer ✅ 2026-11-10T12:04:00Z
add_fix_round
run
EXPECT_CARRY=$(carry ux-reviewer) expect_request 'code-reviewer、security-reviewer' "${redo_head}code-reviewer。直しの差分が対応に当たるか、差分を読めない: security-reviewer" '' 再確認 "$range_line"
echo 'PASS review-next: 直しの差分が対応に当たる ✅ の観点も、前の回が ❌ の観点といっしょに頼む（4-1）'

reset
set_issue_labels label-imp
run
expect_request "$all" 'マーク「重要」があるため、有効な観点をすべて頼む'
reset
set_issue_labels label-imp
set_files src/run.sh:web/run.tsx
set_diff_files docs/run.md
add_first_round "$all"
add_result code-reviewer ❌ 2026-11-10T12:02:00Z
add_result ux-reviewer ✅ 2026-11-10T12:03:00Z
add_result security-reviewer ✅ 2026-11-10T12:04:00Z
add_result performance-reviewer ✅ 2026-11-10T12:05:00Z
add_result qa ✅ 2026-11-10T12:06:00Z
add_fix_round
run
EXPECT_CARRY=$(carry ux-reviewer security-reviewer performance-reviewer qa) expect_request code-reviewer "${redo_head}code-reviewer" '' 再確認 "$range_line"
echo 'PASS review-next: マーク「重要」は、1 回目はすべての観点を頼み、2 回目は同じ選び方で選び直す（5-1）'

reset
set_files web/run.tsx
set_diff_files docs/run.md
add_first_round code-reviewer
add_result code-reviewer ❌ 2026-11-10T12:02:00Z
add_fix_round
run
expect_request 'code-reviewer、ux-reviewer、qa' "${redo_head}code-reviewer。前の回で選ばなかった観点が PR 全体の対応に当たる: ux-reviewer、qa" '' 再確認
echo 'PASS review-next: 前の回で頼まなかった観点は、PR 全体の一覧で初回と同じに照らし、当たれば頼む'

reset
set_files src/run.sh:web/run.tsx
set_diff_files
fixture gh-compare | jq '.status = "identical" | .files = []' >"$test_dir/compare.json"
add_first_round 'code-reviewer、ux-reviewer、qa'
add_result code-reviewer ✅ 2026-11-10T12:02:00Z
add_result ux-reviewer ✅ 2026-11-10T12:03:00Z
add_result qa ✅ 2026-11-10T12:04:00Z
add_fix_round
run
EXPECT_CARRY=$(carry ux-reviewer qa) expect_request code-reviewer '2 回目から選び直した。頼み直す観点がないため code-reviewer を選ぶ' '' 再確認 "$range_line"
echo 'PASS review-next: 頼み直す観点がないときは code-reviewer を選び、code-reviewer の頼み直さない観点の行は置かない'

for broken in compare-fail diverged files-cut no-files redo-commit; do
	reset
	set_files src/run.sh:web/run.tsx
	set_diff_files docs/run.md
	add_first_round 'code-reviewer、ux-reviewer、qa'
	add_result code-reviewer ✅ 2026-11-10T12:02:00Z
	add_result qa ✅ 2026-11-10T12:04:00Z
	if [[ $broken == redo-commit ]]; then
		add_result ux-reviewer ✅ 2026-11-10T12:03:00Z "$sha"
	else
		add_result ux-reviewer ✅ 2026-11-10T12:03:00Z
	fi
	add_fix_round
	case $broken in
	compare-fail) touch "$test_dir/compare-fail" ;;
	diverged) fixture gh-compare | jq '.status = "diverged"' >"$test_dir/compare.json" ;;
	files-cut) fixture gh-compare | jq '.status = "ahead" | .files = [range(300) as $n | {filename: "docs/file\($n).md", status: "modified"}]' >"$test_dir/compare.json" ;;
	no-files) fixture gh-compare | jq 'del(.files) | .status = "ahead"' >"$test_dir/compare.json" ;;
	esac
	run
	expect_status 0
	if [[ $broken == redo-commit ]]; then
		jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -qxF '観点: code-reviewer、ux-reviewer（2 回目から選び直した。前の回が ❌・読めない・返事なし: ux-reviewer。直しの差分が対応に当たるか、差分を読めない: code-reviewer）' \
			|| fail "コミットが合わない結果の扱いが違う: $(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
	else
		jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -qxF '観点: code-reviewer、ux-reviewer、qa（2 回目から選び直した。直しの差分が対応に当たるか、差分を読めない: code-reviewer、ux-reviewer、qa）' \
			|| fail "$broken: 観点の行が違う: $(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
	fi
	if [[ $broken == redo-commit ]]; then
		jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -qxF "頼み直さない観点: qa $prev_sha" || fail "qa の頼み直さない観点の行がない"
	else
		[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^頼み直さない観点:') == 0 ]] || fail "$broken: 頼み直さない観点の行がある"
	fi
done
echo 'PASS review-next: 差分を読めない、祖先でない、一覧が上限で切れている、一覧がない、確認したコミットが合わない結果は、頼み直す側に倒す'

reset
set_files src/run.sh
add_first_round 'code-reviewer、ux-reviewer'
add_result code-reviewer ✅ 2026-11-10T12:02:00Z
add_comment result-ux-reviewer-other 2026-11-10T12:03:00Z $'/note\n✅ ux-reviewer: 結果\n設計への指摘: なし\n返事の回: review\n確認したコミット: '"$prev_sha" qa
add_fix_round
set_diff_files docs/run.md
run
expect_status 0
jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -qxF '観点: code-reviewer、ux-reviewer（2 回目から選び直した。前の回が ❌・読めない・返事なし: ux-reviewer。直しの差分が対応に当たるか、差分を読めない: code-reviewer）' \
	|| fail "ほかのロールの返事を数えた: $(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
echo 'PASS review-next: 観点のロールの返事でないコメントは、前の回の結果に数えない'

mid_sha=1111111111111111111111111111111111111111
add_round_for() {
	local id=$1 commit=$2 waited='' role
	shift 2
	for role in "$@"; do waited+="${waited:+ }$(mention_of "$role")"; done
	add_comment "$id" "$3" $'返事を待つロール: '"$waited"$'\n確認するコミット: '"$commit"$'\n観点: '"$*"$'（テスト）\nレビューの回: 再確認'
}
add_result_in() {
	local round=$1 role=$2 mark=$3 at=$4 commit=$5
	add_comment "result-$round-$role" "$at" $'/note\n'"$mark $role: 結果"$'\n設計への指摘: なし\n返事の回: '"$round"$'\n確認したコミット: '"$commit" "$role"
}
both_sides_setup() {
	reset
	set_roster orchestrator claude-implementer claude-code-reviewer claude-ux-reviewer codex-ux-reviewer qa
	set_files web/run.tsx
	set_diff_files docs/run.md
	add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: '"$(mention_of claude-code-reviewer) $(mention_of "$1") $(mention_of qa)"$'\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer、ux-reviewer、qa（テスト）\nレビューの回: 初回'
	add_result_in review claude-code-reviewer ✅ 2026-11-10T12:02:00Z "$prev_sha"
	add_result_in review "$1" "$2" 2026-11-10T12:03:00Z "$prev_sha"
	add_result_in review qa ✅ 2026-11-10T12:04:00Z "$prev_sha"
	add_comment fix 2026-11-10T12:10:00Z $'修正の依頼: 1 回目\n前の回: review'
	add_comment review2 2026-11-10T12:20:00Z $'返事を待つロール: '"$(mention_of "$3")"$'\n確認するコミット: '"$mid_sha"$'\n観点: ux-reviewer（テスト）\nレビューの回: 再確認\n前の回: fix'
	add_result_in review2 "$3" "$4" 2026-11-10T12:21:00Z "$mid_sha"
	add_comment fix2 2026-11-10T12:30:00Z $'修正の依頼: 2 回目\n前の回: review2'
	run
	expect_status 0
	body=$(jq -rs '.[0].body' "$test_dir/posted.jsonl")
}
both_sides_setup codex-ux-reviewer ❌ claude-ux-reviewer ✅
grep -qxF "頼み直さない観点: ux-reviewer $mid_sha" <<<"$body" || fail "新しい回で ✅ の側の結果を使わない: $body"
grep -qE '^観点: .*ux-reviewer' <<<"$body" && fail "新しい回で ✅ の観点を頼み直した: $body"
both_sides_setup claude-ux-reviewer ✅ codex-ux-reviewer ❌
! grep -q '^頼み直さない観点: ux-reviewer' <<<"$body" || fail "新しい回の ❌ を見ずに頼み直さない: $body"
grep -qE '^観点: .*ux-reviewer' <<<"$body" || fail "新しい回で ❌ の観点を頼み直さない: $body"
echo 'PASS review-next: 1 つの観点に Claude と Codex の両側の結果があるときは、新しい回の結果で頼み直しを決める'

reset
set_files src/run.sh:web/run.tsx
set_diff_files docs/run.md
add_first_round 'code-reviewer、ux-reviewer、qa'
add_result code-reviewer ❌ 2026-11-10T12:02:00Z
add_result ux-reviewer ⚠️ 2026-11-10T12:03:00Z
add_result qa ✅ 2026-11-10T12:04:00Z
add_fix_round
run
EXPECT_CARRY=$(carry ux-reviewer qa) expect_request code-reviewer "${redo_head}code-reviewer" '' 再確認 "$range_line"
grep -qxF "頼み直さない観点: ux-reviewer $prev_sha" <<<"$(jq -rs '.[0].body' "$test_dir/posted.jsonl")" || fail "⚠️ の観点を頼み直さない観点の行にしていない"
echo 'PASS review-next: 前の回が ⚠️ の観点も、直しの差分が対応に当たらなければ頼み直さず、頼み直さない観点の行を置く'
