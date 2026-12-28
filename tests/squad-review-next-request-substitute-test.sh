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
reason_diff='2 回目から選び直した。直しの差分が対応に当たるか、差分を読めない: code-reviewer'
prev_sha=fedcba9876543210fedcba9876543210fedcba98
add_review_round() { add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'; }
review_result=$'/note\n✅ code-reviewer: 指摘なし\n設計への指摘: なし\n返事の回: review\n確認したコミット: '
add_review_result() { add_comment review-result "${1:-2026-11-10T12:02:00Z}" "$review_result$prev_sha" code-reviewer; }
add_fix_round() { add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: '"${1:-review}"; }

link_of() { printf '[@demo-%s-test](mention://agent/%s)' "$1" "$1"; }
scope_accepts_posted() {
	add_comment posted-request 2026-11-10T12:04:00Z "$(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
	local output
	output=$(cd "$test_dir" && MULTICA_AGENT_ID=$1 SQUAD_CLI_VIEWPOINTS=$2 squad_cli_scope "$(<comments.json)" '["orchestrator"]' posted-request "$1") \
		|| fail "依頼の見る範囲に従えない: $output"
}
EXPECT_KEY_PREFIX=
for pair in 'claude codex' 'codex claude'; do
	read -r from to <<<"$pair"
	failed=${from}-code-reviewer
	new=${to}-code-reviewer
	views=$(jq -cn --arg a "$failed" --arg b "$new" '{($a): "code-reviewer", ($b): "code-reviewer"}')
	for via in none final; do
		reset
		set_roster orchestrator claude-implementer "$failed" "$new"
		add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: '"$(link_of "$failed")"$'\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'
		add_comment retry 2026-11-10T12:01:30Z "$(link_of "$new") 頼み直します。"$'\n\n代わりのロール: '"$failed $new"
		jq 'map(if .id == "retry" then .parent_id = "review" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new"
		mv "$test_dir/comments.new" "$test_dir/comments.json"
		add_comment review-result 2026-11-10T12:02:00Z "$review_result$prev_sha" "$new"
		if [[ $via == final ]]; then
			add_comment pointed 2026-11-10T12:02:30Z $'見直しの種類: 最終レビュー\n返事を待つロール: '"$(link_of claude-principal)"$'\n確認するコミット: '"$prev_sha"
			add_fix_round pointed
		else
			add_comment fix 2026-11-10T12:03:00Z '修正の依頼: 1 回目'
		fi
		printf 'ロール: code-reviewer %s\n' "$new" >"$test_dir/review-pick-out"
		run
		EXPECT_KEY_PREFIX=${to}- expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
		scope_accepts_posted "$new" "$views"
	done
done
echo 'PASS review-next: 回の中で代わりのロールに替わったときも、代わりの結果を前の回の結果にして見る範囲を置き、scope が従う'
