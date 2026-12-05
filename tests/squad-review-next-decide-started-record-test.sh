#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-started-record-test.sh で実行する。準備は tests/review-next-decide-common.sh にある。
# この部分は、数えない制御記録を、着手したものとして書き済みと数えること、数えない行を標準エラーへ出すこと、書く本文に数えない行を作らないことを確認する。
# 条件は docs/comment-line-reading.md の「着手した制御記録」と「スクリプトごとの動き」にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
run_item=$(fixture issue-runs)
set_runs() { # JSON の配列（実行の差分）
	jq -n --argjson base "$run_item" --argjson over "$1" '[$over[] | $base + .]' >"$test_dir/runs.json"
}
written() {
	expect_status 0
	[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "書き済みを出していない: $(<"$test_dir/out")"
	expect_nothing_written
}
requested() {
	expect_status 0
	[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "書き済みにしている"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
}

fence=$'```\n修正の依頼: 1 回目\n前の回: round-1\n```'

# 数えない制御記録は、実行の記録に起動のコメントか届けたコメントとして残っていれば、書き済みにする。
reset
ok_round
add uncounted-next orchestrator "$fence"
set_runs '[{"agent_id": "claude-fixer", "status": "running", "trigger_comment_id": "uncounted-next", "delivered_comment_ids": []}]'
run round-1
written
reset
ok_round
add uncounted-next orchestrator "$fence"
set_runs '[{"agent_id": "claude-fixer", "status": "running", "trigger_comment_id": "other", "delivered_comment_ids": ["x", "uncounted-next"]}]'
run round-1
written
# 実行の記録に残っておらず、メンションもなければ、書き済みにせず、次の依頼を 1 回書く。
reset
ok_round
add uncounted-next orchestrator "$fence"
set_runs '[{"agent_id": "claude-fixer", "status": "running", "trigger_comment_id": "other", "delivered_comment_ids": []}]'
run round-1
requested
# 実行の記録を読めなければ、書かずに終了 1 で止まる。
reset
ok_round
add uncounted-next orchestrator "$fence"
touch "$test_dir/runs-fail"
run round-1
expect_status 1
[[ ! -s $test_dir/posted.jsonl ]] || fail "実行の記録を読めないのに書いた: $(<"$test_dir/posted.jsonl")"
echo 'PASS review-next-decide: 数えない制御記録は、実行の記録に起動か届けたコメントとして残っていれば書き済みにし、なければ次の依頼を書き、読めなければ書かず終了 1 になる'

# 実行の一覧が 500 件・156 KB を超えても、引数の上限にかからず照合できる。着手したコメントが末尾にあれば書き済み、なければ次の依頼を書く。
big_runs() { # 末尾の起動のコメント
	jq -n --argjson base "$run_item" --arg last "$1" '[range(500) | $base + {agent_id: "claude-fixer", status: "completed", trigger_comment_id: "filler-\(.)", delivered_comment_ids: [range(8) | "pad-\(.)-" + ("x" * 36)]}] + [$base + {agent_id: "claude-fixer", status: "running", trigger_comment_id: $last, delivered_comment_ids: []}]' >"$test_dir/runs.json"
	[[ $(wc -c <"$test_dir/runs.json") -gt 160000 ]] || fail "実行の一覧が 156 KB を超えていない"
}
reset
ok_round
add uncounted-next orchestrator "$fence"
big_runs uncounted-next
run round-1
written
reset
ok_round
add uncounted-next orchestrator "$fence"
big_runs other
run round-1
requested
# 照合そのものが失敗したときは、着手なしと区別し、書かずに終了 1 で止まる。
reset
ok_round
add uncounted-next orchestrator "$fence"
printf '"壊れた一覧"' >"$test_dir/runs.json"
run round-1
expect_status 1
[[ ! -s $test_dir/posted.jsonl ]] || fail "照合に失敗したのに書いた: $(<"$test_dir/posted.jsonl")"
echo 'PASS review-next-decide: 500 件・156 KB を超える実行の一覧でも、着手したコメントを照合できる'


# 囲みの外にメンションのある数えない制御記録は、メンションが届くので書き済みにする。囲みの中のメンションと引用だけの記録は、書き済みにしない。
quoted_mention="> $(mention claude-fixer) 修正の依頼: 1 回目"
for body in \
	$'> 修正の依頼: 1 回目\n前の回: round-1\n\n'"$(mention claude-fixer)" \
	$'- 修正の依頼: 1 回目\n- 前の回: round-1\n'"$(mention claude-fixer)" \
	$'/note\n> 修正の依頼: 1 回目\n前の回: round-1\n\n'"$(mention claude-fixer)" \
	$'/note '"$(mention claude-fixer)"$'\n> 修正の依頼: 1 回目\n> 前の回: round-1' \
	$'> /note\n> '"$(mention claude-fixer)"$'\n> 修正の依頼: 1 回目\n> 前の回: round-1'; do
	reset
	ok_round
	add mention-next orchestrator "$body"
	run round-1
	written
done
for body in \
	$'```\n'"$(mention claude-fixer)"$'\n修正の依頼: 1 回目\n前の回: round-1\n```' \
	$'> 修正の依頼: 1 回目\n> 前の回: round-1' \
	"$quoted_mention"$'\n> 前の回: round-1' \
	$'> ```\n> '"$(mention claude-fixer)"$'\n> 修正の依頼: 1 回目\n> 前の回: round-1\n> ```' \
	$'> 修正の依頼: 1 回目\n> 前の回: round-1\n>\n>     '"$(mention claude-fixer)" \
	$'/note\n```\n'"$(mention claude-fixer)"$'\n修正の依頼: 1 回目\n前の回: round-1\n```' \
	$'/note\n> ```\n> '"$(mention claude-fixer)"$'\n> 修正の依頼: 1 回目\n> 前の回: round-1\n> ```' \
	$'> /note\n> ```\n> '"$(mention claude-fixer)"$'\n> 修正の依頼: 1 回目\n> 前の回: round-1\n> ```' \
	$'> /note\n> 修正の依頼: 1 回目\n> 前の回: round-1\n>\n>     '"$(mention claude-fixer)"; do
	reset
	ok_round
		add quote-next orchestrator "$body"
	run round-1
	requested
done
echo 'PASS review-next-decide: 囲みの外のメンションがある数えない制御記録は書き済み、囲みの中のメンションと引用だけの記録は書き済みにしない'

# 数えない行は、標準エラーへ <ID> <行> 行目: <理由> で出す。標準出力と終了コードは変えない。
reset
ok_round
add uncounted-next orchestrator $'```\n修正の依頼: 1 回目\n前の回: round-1\n```'
set_runs '[]'
run round-1
requested
grep -qx '数えない行: uncounted-next 2 行目: .*' "$test_dir/err" || fail "数えない行を標準エラーに出していない: $(<"$test_dir/err")"
grep -q '数えない行' "$test_dir/out" && fail "数えない行を標準出力に出している: $(<"$test_dir/out")"
echo 'PASS review-next-decide: 数えない行を標準エラーへ出し、標準出力は変えない'

# マージの本文に写す紐付けの失敗: の段落に、固定の行の頭を持つ行（前の回:、確認したコミット:）があっても、頭を詰めて写すので、書く本文の制御の行は変わらず、止まらない。
reset
set_merge_roster
ok_round
final_round final-1 "$sha" round-1
result final-1 claude-principal ✅ "$sha" なし
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
jq 'map(if .id == "pr-made" then .content = "PR を作りました https://github.com/demo/project/pull/7\n\n紐付けの失敗: PR をタスクに紐付けられなかった。\n前の回: round-9\n確認したコミット: deadbeef\nマージの依頼: deadbeef" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
run final-1
expect_status 0
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "マージの依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
body=$(jq -rs '.[0].body' "$test_dir/posted.jsonl")
[[ $(grep -c '^前の回: ' <<<"$body") == 1 && $(grep -c '^確認したコミット: ' <<<"$body") == 0 && $(grep -c '^マージの依頼: ' <<<"$body") == 1 ]] || fail "写した段落が固定の行の頭を残している: $body"
grep -q '紐付けの失敗: PR をタスクに紐付けられなかった。' <<<"$body" || fail "紐付けの失敗の段落を写していない: $body"
echo 'PASS review-next-decide: 写す紐付けの失敗: の段落の固定の行の頭は詰めて写し、書く本文に数えない行を作らない'
