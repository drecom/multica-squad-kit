#!/usr/bin/env bash
# 名乗りの期限と、ほぼ同時の名乗りの順を確認する。
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"

# 5-2: 名乗りが 1 回目の読み直しで見えなければ、もう 1 回待つ。合わせて 40 秒以内。見えなければ知らせずに終了 1 になる。
reset_calls
build_comments | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
cp "$test_dir/comments.json" "$test_dir/comments.3.json"
with_claim posted-2 "$b" 12 diagnosis squad-test <"$test_dir/comments.json" >"$test_dir/comments.4.json"
run_report
expect_exit 0
[[ $(slept) == 20,20 && $(list_count) == 4 ]] || { printf '待ちは 20 秒を 2 回: %s %s\n' "$(slept)" "$(list_count)" >&2; exit 1; }
assert_jq -s 'length == 3' "$test_dir/posted.jsonl"
reset_calls
build_comments | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
run_report
expect_exit 1
[[ $(slept) == 20,20 ]] || { printf '待ちは 20 秒を 2 回で打ち切る: %s\n' "$(slept)" >&2; exit 1; }
assert_jq -s 'length == 2 and (.[1].body | startswith("/note\n読めない制御記録の知らせ:"))' "$test_dir/posted.jsonl"
[[ $(<"$test_dir/error") == *'名乗りが読み直しで見えません'* && $(<"$test_dir/error") == *'squad-handoff'* ]]
echo 'PASS report: 名乗りが 40 秒以内に見えなければ、知らせを書かずに終了 1 になる'

# 8-2: 2 つの役がほぼ同時に名乗ったとき、最も早い名乗りの役だけが知らせを書く。
# 先に名乗った agent-a の知らせが待ったあとの読み直しで見えれば、自分は書かない。見えなければ、引き継いで自分が書く。
reset_calls
build_comments | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
with_claim posted-2 "$b" 12 diagnosis squad-test <"$test_dir/comments.json" | with_claim other-claim agent-a 11 diagnosis squad-test >"$test_dir/comments.3.json"
with_result earlier-result agent-a 10 <"$test_dir/comments.3.json" |
	with_raw other-notice agent-a agent 13 "$(notice_body diagnosis 6 行頭の空白)" run-earlier-result >"$test_dir/comments.4.json"
run_report
expect_exit 0
assert_jq -s 'length == 2 and .[1].body == "/note\n読めない制御記録の知らせ: diagnosis squad-test\n"' "$test_dir/posted.jsonl"
[[ $(slept) == 20,20 ]] || { printf '名乗りの読み直しの待ちと、先に名乗った役の知らせの待ちで 20 秒を 2 回: %s\n' "$(slept)" >&2; exit 1; }
reset_calls
build_comments | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
with_claim posted-2 "$b" 12 diagnosis squad-test <"$test_dir/comments.json" | with_claim other-claim agent-a 11 diagnosis squad-test >"$test_dir/comments.3.json"
run_report
expect_exit 0
expect_notice_posts '未定（読めない依頼 diagnosis）' diagnosis 6 '行頭の空白'
reset_calls
build_comments | with_raw diagnosis orchestrator agent 10 "$diagnosis_body" >"$test_dir/comments.json"
with_claim posted-2 "$b" 12 diagnosis squad-test <"$test_dir/comments.json" | with_claim other-claim agent-a 13 diagnosis squad-test >"$test_dir/comments.3.json"
run_report
expect_exit 0
expect_notice_posts '未定（読めない依頼 diagnosis）' diagnosis 6 '行頭の空白'
echo 'PASS report: ほぼ同時の名乗りでは、最も早い名乗りの役だけが知らせを書く'
