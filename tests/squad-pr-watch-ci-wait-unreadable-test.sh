#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"

with_second() {
	local json=$1 author=$2 order=$3
	requested_chain_json orchestrator agent 2026-01-01T00:02:00Z "$(jq -nc --arg head "$head" '"マージの依頼: " + $head')"
	jq --slurpfile base "$test_dir/comment-prototype.json" --arg author "$author" --arg order "$order" --argjson text "$json" '
		($base[0] + {id: "merge-2", author_id: $author, author_type: "agent", content: $text,
			created_at: (if $order == "before" then "2026-01-01T00:01:30Z" else "2026-01-01T00:03:00Z" end)}) as $second
		| (. + [$second]) | sort_by(.created_at)' "$test_dir/comments.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/comments.json"
}

wait_fixture
old_wait
requested_chain_json orchestrator agent 2026-01-01T00:02:00Z "$(jq -nc --arg head "$head" '"マージの依頼: " + $head')"
wait_output "CI $head: マージを依頼済み"
assert_cleared

for author in orchestrator principal; do
	for order in before after; do
		while IFS=$'\t' read -r number reason body; do
			wait_fixture
			old_wait
			with_second "$(jq -nc --arg body "$body" --arg head "$head" '$body | gsub("{H}"; $head) | gsub("\\\\n"; "\n")')" "$author" "$order"
			{ wait_output "CI $head: マージを依頼済み" && assert_cleared; } || { printf '（%s・%s・%s・%s 行目）の確認で失敗\n' "$author" "$order" "$reason" "$number" >&2; exit 1; }
		done <<'DATA'
1	引用	> マージの依頼: {H}
1	行頭の空白	  マージの依頼: {H}
2	HTML	マージの依頼: {H}\n<div>
2	閉じない囲み	マージの依頼: {H}\n```\n囲みが閉じない
DATA
	done
done
echo 'PASS ci-wait: 数える依頼と数えない候補が同じ head にあるとき、順序と作者によらず、数える依頼で依頼済みと読む'
