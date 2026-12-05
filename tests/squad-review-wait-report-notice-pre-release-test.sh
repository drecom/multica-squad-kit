#!/usr/bin/env bash
# 名乗りの期限と、ほぼ同時の名乗りの順を確認する。
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"
printf '/note\nqa result\n' >"$test_dir/result.md"

# 5-2: 名乗りが 1 回目の読み直しで見えなければ、もう 1 回待つ。合わせて 40 秒以内。見えなければ知らせずに終了 1 になる。
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
cp "$test_dir/comments.json" "$test_dir/comments.3.json"
nominated_at_3 bad-record bad-record
cp "$test_dir/comments.3.json" "$test_dir/comments.4.json"
cp "$test_dir/comments.json" "$test_dir/comments.3.json"
run_report bad-record
expect_exit 0
[[ $(slept) == 20,20 && $(list_count) == 4 ]] || { printf '待ちは 20 秒を 2 回: %s %s\n' "$(slept)" "$(list_count)" >&2; exit 1; }
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
reset_calls
printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
run_report bad-record
expect_exit 1
[[ $(slept) == 20,20 ]] || { printf '待ちは 20 秒を 2 回で打ち切る: %s\n' "$(slept)" >&2; exit 1; }
assert_jq -s 'length == 2 and (.[1].body | startswith("/note\n数えない行の知らせ:"))' "$test_dir/posted.jsonl"
[[ $(<"$test_dir/error") == *'名乗りが読み直しで見えません'* && $(<"$test_dir/error") == *'squad-handoff'* ]] || { printf '見えないときの案内: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: 名乗りが 40 秒以内に見えなければ、知らせを書かずに終了 1 になる'

# 8-2: 2 つの役がほぼ同時に名乗ったとき、最も早い名乗りの役だけが知らせを書く。
# 先に名乗った a の知らせが待ったあとの読み直しで見えれば、b は書かない。見えなければ引き継いで b が書く。
base() { printf '[]\n' | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"; }
reset_calls
base
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" | with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.3.json"
notice_var bad-record a-result "${bad_line}:${reason}"
with_raw a-notice "$a" agent 13 "$notice_value" run-a-result <"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
run_report bad-record
expect_exit 0
assert_jq -s 'length == 2 and .[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n"' "$test_dir/posted.jsonl"
[[ $(slept) == 20,20 ]] || { printf '名乗りの待ちと、先に名乗った役の知らせの待ちで 20 秒を 2 回: %s\n' "$(slept)" >&2; exit 1; }
reset_calls
base
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" | with_claim a-claim "$a" 11 bad-record squad-test a-result >"$test_dir/comments.3.json"
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
# a の名乗りが b より遅ければ、b が選ばれて、待たずに書く。
reset_calls
base
with_claim posted-2 "$b" 12 bad-record squad-test posted-1 <"$test_dir/comments.json" | with_claim a-claim "$a" 13 bad-record squad-test a-result >"$test_dir/comments.3.json"
run_report bad-record
expect_exit 0
expect_notice_posts bad-record bad-record "${bad_line}:${reason}"
[[ $(slept) == 20 ]] || { printf '自分が選ばれたら、名乗りの待ちだけ: %s\n' "$(slept)" >&2; exit 1; }
echo 'PASS report: ほぼ同時の名乗りでは、最も早い名乗りの役だけが知らせを書き、書かなければ引き継ぐ'
