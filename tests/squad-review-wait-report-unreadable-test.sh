#!/usr/bin/env bash
# 数える最新の回に返したあとで、数えない行のある候補が見つかったとき、report が結果を回に付け、候補に知らせを書いてから、今の流れに戻ることを確認する。
# 場面は docs/comment-line-reading.md の「report の流れ」の 6〜9 と、結果を付ける回の表。
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"
printf '/note\nqa result\n' >"$test_dir/result.md"

# 最後の役が返す回: 結果は回に付き、候補に知らせを書いたあと、決める記録を書いて decide を流す。
reset_calls
build_comments result:a:r1:5 result:b:r2:6 | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record round
with_raw posted-4 "$b" agent 90 $'/note\n返事の待ち: 次の依頼を決めます\n' run-posted-4 <"$test_dir/comments.3.json" >"$test_dir/comments.5.json"
run_report round
expect_exit 0
assert_jq -s 'length == 4
	and .[0].body == "/note\nqa result\n\n返事の回: round\n"
	and .[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n"
	and (.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 数えない行があります（bad-record、1 行）。\n"))
	and .[3].body == "/note\n返事の待ち: 次の依頼を決めます\n"' "$test_dir/posted.jsonl"
[[ $(decide_calls) == 'decide test-issue round' ]] || { printf 'decide を 1 回流す: %s\n' "$(decide_calls)" >&2; exit 1; }
echo 'PASS report: 最後の役が返した回に候補があれば、結果を回に付け、知らせを書いてから、決める記録を書いて decide を流す'

# 返していない役がいる回: 結果と知らせは書くが、決める記録も decide もない。終了 0。
reset_calls
build_comments result:a:r1:5 | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record round
run_report round
expect_exit 0
expect_notice_posts round bad-record "${bad_line}:${reason}"
expect_no_decide
echo 'PASS report: 返していない役がいる回では、結果と知らせを書き、決める記録も decide も書かない'

# 数える最新の回に、この役の名前がない: 書かずに終了 1。案内と P の数えない行を出す。
reset_calls
build_comments result:a:r1:5 | with_raw other-round orchestrator agent 10 "返事を待つ役: [@qa](mention://agent/agent-a)" >"$test_dir/comments.json"
run_report other-round
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && $(<"$test_dir/error") == *'返事を待つ役の登録がありません'* ]] || { printf '書かずに案内を出す: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: P の回にこの役の名前がなければ、書かずに終了 1 になり、案内を出す'
