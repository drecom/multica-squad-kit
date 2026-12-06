#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

reset
ok_round
run round-1
expect_status 0
expected=$(posted_body)
reset
ok_round
for role in code-reviewer qa; do
	add "decision-$role" "$role" $'/note\n決める記録: 返事がそろいました\n❌ demo-'"$role"$'-test: 知らせ'
	add "notice-$role" "$role" $'使用率の待ち: 15 分後に流し直します'
	add "record-$role" "$role" $'/note\n返事の待ち: 次の依頼を決めます'
done
run round-1
expect_status 0
[[ $(posted_body) == "$expected" ]] || fail "返事の回の行がない記録が、組を変えた: $(posted_body)"
echo 'PASS review-next-decide: 結果のあとの記録や知らせは、返事の組を変えない'

reset
ok_round
add next orchestrator $'/note 修正の依頼: 直してください\n前の回: round-1'
run round-1
[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "/note 付きの書き済みを見つけていない: $(<"$test_dir/out")"
echo 'PASS review-next-decide: /note 付きで同じ回に書いた依頼があれば書き済みになる'
