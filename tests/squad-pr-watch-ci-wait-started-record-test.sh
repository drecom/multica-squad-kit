#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-pr-watch-ci-wait-started-record-test.sh で実行する。
# squad-pr-watch ci-wait が、数えない制御記録を着手したものとして依頼済みと数えること、数えない行を標準エラーに出すこと、止まらないことを確認する。
# 条件は docs/comment-line-reading.md の「着手した制御記録」と「スクリプトごとの動き」。役の結果の見分けで 2 行目が数える行であることも確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"

fence=$'```\nマージの依頼: '"$head"$'\n前の回: final-1\n```'
mention='[@p](mention://agent/principal)'

# 入力を置いて ci-wait を流す。標準出力は out、標準エラーは wait-err、終了コードは code に入る。
run_wait() { # 作者 本文
	wait_fixture
	old_wait
	requested_chain_json "$1" agent 2026-01-01T00:02:00Z "$(jq -nc --arg text "$2" '$text')"
}
fixture issue-runs comment >"$test_dir/comment-run-prototype.json"
set_runs() { # JSON の配列（実行の差分）
	jq -n --slurpfile base "$test_dir/comment-run-prototype.json" --argjson over "$1" '[$over[] | $base[0] + .]' >"$test_dir/runs.json"
}
go() {
	code=0
	out=$(cd "$test_dir" && bash "$script" ci-wait test-issue orchestrator trigger-comment 2>"$test_dir/wait-err") || code=$?
}
requested() {
	[[ $code == 0 && $out == "CI $head: マージを依頼済み" ]] || { printf '（%s）依頼済みを期待したが 終了 %s: %s\n' "$1" "$code" "$out" >&2; exit 1; }
	assert_cleared
}
waiting() {
	[[ $code == 0 && $out == "CI $head: 実行中" ]] || { printf '（%s）実行中の待ちを期待したが 終了 %s: %s\n' "$1" "$code" "$out" >&2; exit 1; }
	[[ ! -s $test_dir/posted.jsonl ]] || { printf '（%s）コメントを書いてはいけない\n' "$1" >&2; exit 1; }
	assert_jq '.metadata.ci_wait_head == "'"$head"'" and (.metadata | has("ci_wait_since") and has("ci_wait_rule"))' "$test_dir/task.json"
}
reported() {
	grep -q "^数えない行: merge-1 2 行目: " "$test_dir/wait-err" || { printf '（%s）数えない行を標準エラーに出していない: %s\n' "$1" "$(<"$test_dir/wait-err")" >&2; exit 1; }
	[[ $out != *数えない行* ]] || { printf '（%s）数えない行を標準出力に出している\n' "$1" >&2; exit 1; }
}

# 数えない制御記録は、実行の一覧に起動のコメントか届けたコメントとして残っていれば、依頼済みと数える。
for author in orchestrator principal; do
	run_wait "$author" "$fence"
	set_runs '[{"agent_id": "principal", "status": "running", "trigger_comment_id": "merge-1", "delivered_comment_ids": []}]'
	go
	requested "起動・$author"
	reported "起動・$author"
	run_wait "$author" "$fence"
	set_runs '[{"agent_id": "principal", "status": "running", "trigger_comment_id": "other", "delivered_comment_ids": ["x", "merge-1"]}]'
	go
	requested "届けた・$author"
done
# 実行の一覧になく、メンションもなければ、依頼済みと数えず、実行中として待つ。止まらず、数えない行を標準エラーに出す。
run_wait principal "$fence"
set_runs '[{"agent_id": "principal", "status": "running", "trigger_comment_id": "other", "delivered_comment_ids": []}]'
go
waiting 着手していない
reported 着手していない
echo 'PASS ci-wait: 数えない制御記録は、実行の一覧に起動か届けたコメントとして残っていれば依頼済みと数え、なければ待ち、数えない行を標準エラーに出す'

# 囲みの外にメンションのある数えない制御記録は、実行の一覧を見ずに依頼済みと数える。囲みの中のメンションと引用だけの記録は数えない。
run_wait principal $'> マージの依頼: '"$head"$'\n前の回: final-1\n\n'"$mention"
go
requested 囲みの外のメンション
for body in \
	$'/note\n> マージの依頼: '"$head"$'\n前の回: final-1\n\n'"$mention" \
	$'> /note\n> '"$mention"$'\n> マージの依頼: '"$head"$'\n> 前の回: final-1'; do
	run_wait principal "$body"
	go
	requested "/note と引用の外のメンション"
done
for body in \
	$'```\n'"$mention"$'\nマージの依頼: '"$head"$'\n前の回: final-1\n```' \
	$'> マージの依頼: '"$head"$'\n> 前の回: final-1' \
	$'> '"$mention"$' マージの依頼: '"$head"$'\n> 前の回: final-1' \
	$'> ```\n> '"$mention"$'\n> マージの依頼: '"$head"$'\n> 前の回: final-1\n> ```' \
	$'/note\n```\n'"$mention"$'\nマージの依頼: '"$head"$'\n前の回: final-1\n```' \
	$'/note\n> ```\n> '"$mention"$'\n> マージの依頼: '"$head"$'\n> 前の回: final-1\n> ```' \
	$'> /note\n> ```\n> '"$mention"$'\n> マージの依頼: '"$head"$'\n> 前の回: final-1\n> ```'; do
	run_wait principal "$body"
	go
	waiting 引用と囲みの中のメンション
done
echo 'PASS ci-wait: 囲みの外のメンションがある数えない制御記録は依頼済み、囲みの中のメンションと引用だけの記録は依頼済みにしない'

# 数える依頼だけなら、実行の一覧を読まない。数えない制御記録があるときだけ読む。
run_wait orchestrator "マージの依頼: $head"
go
requested 数える依頼
[[ $(jq -s '[.[] | select(.[0:2] == ["issue","runs"])] | length' "$test_dir/calls.jsonl") == 0 ]] || { echo '数える依頼だけなのに実行の一覧を読んだ' >&2; exit 1; }
run_wait principal "$fence"
go
waiting 数えない制御記録
[[ $(jq -s '[.[] | select(.[0:2] == ["issue","runs"])] | length' "$test_dir/calls.jsonl") != 0 ]] || { echo '数えない制御記録があるのに実行の一覧を読んでいない' >&2; exit 1; }
echo 'PASS ci-wait: 実行の一覧は、数えない制御記録があるときだけ読む'

# 実行の一覧を読めなければ、依頼済みと読まず、書かずに終了 1 で止まる。待ちの規則と記録は残る。
run_wait principal "$fence"
printf 'issue runs test-issue' >"$test_dir/fail"
go
[[ $code == 1 && $out != *マージを依頼済み* ]] || { printf '終了 1 を期待したが 終了 %s: %s\n' "$code" "$out" >&2; exit 1; }
[[ ! -s $test_dir/posted.jsonl ]] || { echo '実行の一覧を読めないのに書いた' >&2; exit 1; }
assert_jq '[.[] | select(.id == "old-wait")] | length == 1' "$test_dir/rules.json"
echo 'PASS ci-wait: 実行の一覧を読めなければ、書かずに終了 1 で止まる'

# 役の結果の見分けは、2 行目が数える行であることを確認する。コメントの 2 行目が囲みの中なら、結果と見分けない。
source "$root/common/monitor/squad-cli-lib"
second() {
	jq -nc --arg c "$1" '[{id: "a", author_type: "agent", author_id: "x", created_at: "2026-01-01T00:00:00Z", content: $c}]' >"$test_dir/second.json"
	squad_cli_second_line_counted "$(<"$test_dir/second.json")" '確認したコミット:'
}
[[ $(second $'/note\n確認したコミット: abcdef0\n結果') == '["a"]' ]] || { echo '数える 2 行目を見分けていない' >&2; exit 1; }
[[ $(second $'/note ```\n確認したコミット: abcdef0\n```') == '[]' ]] || { echo '囲みの中の 2 行目を見分けている' >&2; exit 1; }
[[ $(second $'/note\n  確認したコミット: abcdef0') == '[]' ]] || { echo '字下げした 2 行目を見分けている' >&2; exit 1; }
echo 'PASS ci-wait: 役の結果の見分けは、2 行目が数える行のコメントだけを結果と見分ける'
