#!/usr/bin/env bash
# 自分の決める記録が見えるまで待つ処理を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"
both='result:a:r1:5 result:b:r2:6'
own_record='decide:a:posted-2:90'

# 自分の決める記録が読み直しで見えなければ、待って読み直し、見えたら決める。2 回待っても見えなければ、ID を添えて失敗する。
reset_calls
for n in 1 2 3; do build_comments $both >"$test_dir/comments.$n.json"; done
build_comments $both $own_record >"$test_dir/comments.json"
bash "$script" report test-issue trigger "$test_dir/result.md"
[[ $(slept) == 20 && $(list_count) == 4 && $(decide_calls) == 'decide test-issue round' && $(posted_decide_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
reset_calls
build_comments $both >"$test_dir/comments.json"
if bash "$script" report test-issue trigger "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ ! -s $test_dir/output && $(<"$test_dir/error") == '決める記録が読み直しで見えません: コメント posted-2' && $(slept) == '20,20' && $(list_count) == 5 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ $(posted_decide_count) == 1 && -z $(decide_calls) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 自分の決める記録が見えなければ待って読み直し、2 回待っても見えなければ ID を添えて失敗する'
