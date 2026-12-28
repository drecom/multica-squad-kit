#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

written() {
	expect_status 0
	[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "書き済みを出していない: $(<"$test_dir/out")"
	expect_nothing_written
}
not_written() {
	expect_status 0
	[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "書き済みにしている"
	[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
}

human_new_line=$'使用率の待ち: fix は 2026-11-12T03:00:00Z まで待つと通算 24 時間を超える。待ち始め: 2026-11-11T03:00:00Z。Claude 週 90%'

fix_round() {
	reset
	base_round
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
}
for author in orchestrator qa; do
	fix_round
	[[ $author != qa ]] || add decide-qa qa $'/note\n返事の待ち: 次の依頼を決めます'
	add human-call "$author" "$human_new_line"$'\n前の回: round-1'
	add human-answer human-1 '進める'
	run round-1
	written || fail "$author が書いた人間を呼ぶコメントのあと、同じ回の decide が書き済みにならない"
	expect_no_calls status-calls
done
echo 'PASS review-next-decide: decide が人間を呼んだ回は、答えのあとに再実行しても書き済みで終わり、何も書かない'

proceed_line=$'振り分け: Claude（Codex は週の使用率が 80% 以上）。Claude 週 90%（使ってよい量 62%）。人間の答えで進める（期限 2026-11-12T03:00:00Z、答えのタスク DEMO-90）。工程: fix'
fix_round
printf 'ロール: claude-fixer\n%s\n' "$proceed_line" >"$test_dir/pick-out"
echo 0 >"$test_dir/pick-status"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 修正'* ]] || fail "「進める」で修正の依頼を書いていない: $(<"$test_dir/out")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
body=$(posted_body)
[[ $body == *$'\n'"$proceed_line"$'\n'* || $body == *$'\n'"$proceed_line" ]] || fail "依頼に 1 文を足した振り分けの行がない: $body"
[[ $body != *'通算 24 時間を超えるため'* ]] || fail "「進める」なのに人間を呼んでいる: $body"
expect_no_calls status-calls
echo 'PASS review-next-decide: 「進める」の記録が効いている回は、人間を呼ばずに次の依頼を書き、振り分けの行に答えの 1 文を足す'

wait_line=$'使用率の待ち: fix を 2026-11-12T03:00:00Z まで待つ。待ち始め: 2026-11-11T03:00:00Z。Claude 週 90%。人間の答えで待つ（期限 2026-11-12T03:00:00Z、答えのタスク DEMO-90）'
fix_round
printf '%s\n' "$wait_line" >"$test_dir/pick-out"
echo 3 >"$test_dir/pick-status"
run round-1
expect_posted '使用率の待ち' "$wait_line"$'\n前の回: round-1'
expect_no_calls status-calls
echo 'PASS review-next-decide: 「待つ」の記録が効いている回は、待ちのコメントだけを書き、人間を呼ばず、状態も変えない'

path_value() {
	squad_cli_control analyze "$(<"$test_dir/comments.json")" '["orchestrator"]' '[]' | jq -e --argjson want "$1" '.short_path == $want' >/dev/null \
		|| fail "short_path が $1 でない"
}
reset
path_value false
add path-short orchestrator 'フロー: 短縮'
path_value true
add path-other qa 'フロー: 通常'
path_value true
add path-normal orchestrator 'フロー: 通常'
path_value false
jq 'reverse' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
path_value false
for author in qa human-1; do
	reset
	add path "$author" 'フロー: 短縮'
	path_value false
done
reset
add path orchestrator 'フロー: 短縮'
jq '.[0].author_type = "member"' "$test_dir/comments.json" >"$test_dir/comments.new"
mv "$test_dir/comments.new" "$test_dir/comments.json"
path_value false
for text in $'```\nフロー: 短縮\n```' '> フロー: 短縮' '- フロー: 短縮' '    フロー: 短縮' $'```\nフロー: 短縮'; do
	reset
	add path orchestrator "$text"
	path_value false
done
for text in 'フロー:' 'フロー: 不明' 'フロー: 短縮（人間の同意を得た）'; do
	reset
	add path-short orchestrator 'フロー: 短縮'
	add path-invalid orchestrator "$text"
	path_value false
done
reset
add path orchestrator $'/note フロー: 短縮\r\n'
path_value true
echo 'PASS review-next-decide: フローの記録は作者と置き方を確認し、最新の値だけを使う'

cp "$test_dir/monitor/squad-cli-lib" "$test_dir/control-original"
for value in missing null '"true"' 1; do
	reset
	ok_round
	python3 - "$test_dir/control-original" "$test_dir/monitor/squad-cli-lib" "$value" <<'PYVALUE'
import sys
from pathlib import Path
source, target, value = sys.argv[1:]
text = Path(source).read_text()
line = '        "short_path": flow_is_short(),\n'
assert text.count(line) == 1
value = 'None' if value == 'null' else value
replacement = '' if value == 'missing' else f'        "short_path": {value},\n'
Path(target).write_text(text.replace(line, replacement))
PYVALUE
	run round-1
	expect_failure '返事の組を読めない'
	expect_nothing_written
done
cp "$test_dir/control-original" "$test_dir/monitor/squad-cli-lib"
echo 'PASS review-next-decide: short_path の欠けと読めない値では、何も書かずに失敗する'
