#!/usr/bin/env bash
# 読み取りが遅い場合と時間切れの場合のプロセスの扱いを確認する。
set -euo pipefail
source "$(dirname "$0")/dispatch-pick-fixture.sh"

mock_usage_read
fixtures
mkfifo "$test_dir/slow-ready" "$test_dir/slow-release"
touch "$test_dir/slow"
run_pick 0 claude-implementer implement 大きい
assert_line '振り分け: Claude。Claude 週 20%'
[[ $(wc -l <"$test_dir/slow-ticks" | tr -d ' ') == 5 ]]
rm "$test_dir/slow" "$test_dir/slow-ready" "$test_dir/slow-release" "$test_dir/slow-ticks"
echo 'PASS 遅い読み取り: 仮想の 5 秒後の応答を時間切れにせず待つ'

fixtures
mkfifo "$test_dir/timeout-fifo"
mkfifo "$test_dir/timeout-hold"
touch "$test_dir/hang"
run_pick 0 codex-implementer implement 小さい
assert_line '使用率の読み取りが 90 秒で終わらなかった'
reader_pid_recorded=$(sed -n 1p "$test_dir/pids")
[[ $(sed -n 1p "$test_dir/pgids") == "$reader_pid_recorded" && $(sed -n 2p "$test_dir/pgids") == "$reader_pid_recorded" ]] \
	|| { echo 'FAIL: 読み取りとその子が、読み取り自身のプロセスグループにいない' >&2; exit 1; }
[[ $(wc -l <"$test_dir/timeout-ticks" | tr -d ' ') == 90 ]]
while IFS= read -r pid; do
	state=$(ps -o stat= -p "$pid" || true)
	if [[ -n "$state" && "$state" != *Z* ]]; then
		echo "FAIL: 時間切れの子が動いている: $pid $state" >&2; exit 1
	fi
done <"$test_dir/pids"
rm "$test_dir/hang" "$test_dir/timeout-fifo" "$test_dir/timeout-hold" "$test_dir/timeout-ready" "$test_dir/timeout-ticks"
echo 'PASS 時間切れ: 子の準備後に仮想の 90 回を進め、読み取りとその子を残さない'
