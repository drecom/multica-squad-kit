#!/usr/bin/env bash
# 数えない行のある候補があり、決める記録が読み直しで見えないとき、待ちが期限（60 秒から取り置き 10 秒を引いた時刻）を超えないことを確認する。
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"
printf '/note\nqa result\n' >"$test_dir/result.md"

reset_calls
build_comments result:a:r1:5 result:b:r2:6 | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record round
run_report round
expect_exit 1
total=$(slept_total)
((total >= 40 && total <= 50)) || { printf '待ちの合計は 40 秒以上 50 秒以下: %s\n' "$(slept)" >&2; exit 1; }
[[ $(<"$test_dir/error") == *'決める記録が読み直しで見えません'* && -z $(decide_calls) ]] || { printf '決める記録が見えなければ decide を流さず案内を出す: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
assert_jq -s '.[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n" and (.[2].body | startswith("[@demo-squad]"))' "$test_dir/posted.jsonl"
echo 'PASS report: 決める記録が見えないまま待っても、待ちは 50 秒までで、知らせは書いて終了 1 になる'
