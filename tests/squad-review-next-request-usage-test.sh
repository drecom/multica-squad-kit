#!/usr/bin/env bash
source "$(dirname "$0")/review-next-test-lib.sh"

reset
set_files src/run.sh:docs/run.md
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
[[ $(<"$test_dir/review-pick-calls") == "pick test-issue review code-reviewer --via request --commit $sha" ]] || fail "使用率の確認の引数: $(<"$test_dir/review-pick-calls")"
echo 'PASS review-next: request は、選んだ観点のロールとコミットを渡して使用率を確認してから頼む'

wait_line='使用率の待ち: review を 2026-12-23T00:00:00Z まで待つ。待ち始め: 2026-12-22T00:00:00Z。上限に達した枠: Codex は利用不可（週 60%）（頼むロール: code-reviewer）'
for code in 3 4; do
	reset
	set_files src/run.sh:docs/run.md
	echo "$code" >"$test_dir/review-pick-status"
	printf '%s\n' "$wait_line" >"$test_dir/review-pick-out"
	run
	expect_status "$code"
	[[ $(<"$test_dir/out") == "$wait_line" ]] || fail "標準出力が違う: $(<"$test_dir/out")"
	expect_no_comment
	[[ ! -s $test_dir/watch-calls && ! -s $test_dir/state-calls ]] || fail "待つのに監視か今の状態を書いた: $(<"$test_dir/watch-calls") $(<"$test_dir/state-calls")"
done
echo 'PASS review-next: request は、頼むロールのランタイムが上限に達していれば依頼も監視も書かず、待ちの行を出して終了 3 か 4'

reset
set_files src/run.sh:docs/run.md
echo 1 >"$test_dir/review-pick-status"
: >"$test_dir/review-pick-out"
run
expect_status 1
expect_no_comment
grep -qF '頼むロールの使用率を確認できない' "$test_dir/err" || fail "理由が違う: $(<"$test_dir/err")"
echo 'PASS review-next: request は、使用率の確認が失敗したら依頼を書かずに終了 1'
