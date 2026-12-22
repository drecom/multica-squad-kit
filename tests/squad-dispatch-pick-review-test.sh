#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/dispatch-pick-fixture.sh"

fixtures
run_pick 0 claude-reviewer review
assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
run_pick 0 codex-reviewer review
echo 'PASS review: 上限に近い側がなければ余裕の大きい側を選び、使用率は呼ぶたびに読み直す'

fixtures
run_pick 0 codex-reviewer review --prefer Codex
run_pick 0 claude-reviewer review --prefer Claude
change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
run_pick 0 claude-reviewer review --prefer Claude
run_pick 0 codex-reviewer review --prefer Codex
echo 'PASS review: --prefer の側が残っていれば余裕に関係なく選ぶ'

fixtures
change '.codex.week.used_percent = 80'
run_pick 0 claude-reviewer review --prefer Codex
assert_line '振り分け: Claude（Codex は週の使用率が 80% 以上 のため、前の結果の側と別の側へ回した）。'
run_pick 0 claude-reviewer review --prefer Claude
if grep -Fq '別の側' "$test_dir/out"; then echo 'FAIL: 回していないのに理由を書いた' >&2; exit 1; fi
fixtures
change '.claude.session.used_percent = 80'
run_pick 0 codex-reviewer review --prefer Claude
assert_line 'Claude は 5 時間の枠が 80% 以上 のため、前の結果の側と別の側へ回した'
fixtures
change '.codex.allowed = false'
run_pick 0 claude-reviewer review
assert_line 'Codex は利用不可'
echo 'PASS review: 上限に近い側は --prefer でも除き、理由に書く'

fixtures
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 90'
for args in '' '--prefer Codex' '--allow-near'; do
	run_pick 0 claude-reviewer review $args
	assert_line '振り分け: Claude（Claude は週の使用率が 80% 以上。Codex は週の使用率が 80% 以上。両方のランタイムが上限に近いので、待たずに選んだ）。'
done
change '.claude.week.used_percent = 90 | .codex.week.used_percent = 85'
run_pick 0 codex-reviewer review --prefer Claude
change '.claude.week.used_percent = 100'
run_pick 0 codex-reviewer review
change '.claude.week.used_percent = 85 | .codex.allowed = false'
run_pick 0 claude-reviewer review --prefer Codex
change '.codex.allowed = true | .claude.week.used_percent = 80 | .claude.session.used_percent = 100'
run_pick 0 codex-reviewer review --prefer Claude
echo 'PASS review: 両方が上限に近くても、達していない側のうち余裕の大きい側を待たずに選ぶ（--prefer は見ない）'

fixtures
change '.claude.week.used_percent = 100 | .claude.week.resets_at = "2026-11-03T00:00:00Z" | .codex.week.used_percent = 85 | .codex.week.resets_at = "2026-11-10T00:00:00Z"'
run_pick 0 codex-reviewer review
change '.codex.week.used_percent = 100'
run_pick 2 なし review
assert_line '振り分け: なし（Claude は週の使用率が 80% 以上。Codex は週の使用率が 80% 以上）。'
assert_line '再開: 1793664000'
run_pick 2 なし review --prefer Claude
change '.codex.week.used_percent = 20 | .codex.allowed = true'
run_pick 0 codex-reviewer review --prefer Claude
echo 'PASS review: 両方が上限に達していれば終了コード 2 と再開の行で待つ'

mock_usage_read
limit_t=2026-10-28T00:00:00Z
codex_limit_t=2026-10-29T00:00:00Z
fixtures
run_pick 0 codex-reviewer review --claude-limit-until "$limit_t"
assert_line 'Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）'
run_pick 0 claude-reviewer review --codex-limit-until "$codex_limit_t"
assert_line 'Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで）'
run_pick 0 codex-reviewer review --prefer Claude --claude-limit-until "$limit_t"
run_pick 0 claude-reviewer review --prefer Codex --codex-limit-until "$codex_limit_t"
assert_line 'Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで） のため、前の結果の側と別の側へ回した'
run_pick 0 claude-reviewer review --claude-limit-until 2026-10-26T00:00:00Z --codex-limit-until 2026-10-26T00:00:00Z
if grep -Fq '上限のエラーの記録' "$test_dir/out"; then echo 'FAIL: 過ぎた期限を効かせた' >&2; exit 1; fi
run_pick 0 claude-reviewer review --claude-limit-until 2026-10-26T00:00:00Z --prefer Claude
run_pick 0 claude-reviewer review --codex-limit-until "$codex_limit_t" --allow-near
run_pick 2 なし review --claude-limit-until "$limit_t" --codex-limit-until "$codex_limit_t"
assert_line '振り分け: なし（Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）。Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで））。'
assert_line '再開: 1793145600'
run_pick 2 なし review --claude-limit-until "$limit_t" --codex-limit-until "$codex_limit_t" --allow-near
change '.codex.week.used_percent = 85 | .codex.week.resets_at = "2026-10-27T12:00:00Z"'
run_pick 0 codex-reviewer review --claude-limit-until "$limit_t"
change '.codex.week.used_percent = 100'
run_pick 2 なし review --claude-limit-until "$limit_t"
assert_line '再開: 1793102400'
fixtures
change '.claude = {error: "claude が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-reviewer review --claude-limit-until "$limit_t"
change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
run_pick 2 なし review --claude-limit-until "$limit_t" --codex-limit-until "$codex_limit_t"
echo 'PASS review: --claude-limit-until・--codex-limit-until が先ならその側を除き、過ぎた期限は見ず、両方なら再開は早い方'

fixtures
change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-reviewer review
assert_line '振り分け: Codex（使用率を読めないため、レビューの代わりの決まりで決めた。Claude: claude が見つからない、Codex: codex が見つからない）。'
run_pick 0 claude-reviewer review --prefer Claude
assert_line '使用率を読めないため、レビューの代わりの決まりで決めた。'
run_pick 0 codex-reviewer review --prefer Codex
fixtures
echo mock-private-diagnostic >"$test_dir/usage.json"
run_pick 0 codex-reviewer review
assert_line '使用率の出力を JSON として読めなかった'
run_pick 0 claude-reviewer review --prefer Claude
if grep -q 'mock-private-diagnostic' "$test_dir/out" "$test_dir/err"; then exit 1; fi
fixtures
change '.read_at = "2026-10-26T23:29:59Z"'
run_pick 0 codex-reviewer review
assert_line '使用率が 30 分より古い'
for side_error in claude codex; do
	fixtures
	change ".$side_error = {error: \"$side_error が見つからない\"}"
	echo 1 >"$test_dir/status"
	run_pick 0 codex-reviewer review
	run_pick 0 codex-reviewer review --prefer Codex
	run_pick 0 claude-reviewer review --prefer Claude
done
fixtures
change '.claude = {error: "claude が見つからない"} | .codex.week.used_percent = 85'
echo 1 >"$test_dir/status"
run_pick 0 claude-reviewer review --prefer Codex
assert_line 'Codex は週の使用率が 80% 以上 のため、前の結果の側と別の側へ回した'
fixtures
change '.codex = {error: "codex が見つからない"} | .claude.week.used_percent = 85'
echo 1 >"$test_dir/status"
run_pick 0 codex-reviewer review --prefer Claude
echo 'PASS review: 使用率を読めなければ --prefer の側、なければ Codex。読めた側が上限に近ければもう片方'

fixtures
change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
run_pick 0 claude-implementer implement 小さい --codex-limit-until "$codex_limit_t"
assert_line 'Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで）'
run_pick 0 claude-fixer fix --codex-limit-until "$codex_limit_t"
run_pick 0 claude-principal principal --codex-limit-until "$codex_limit_t"
run_pick 0 claude-planner planner --codex-limit-until "$codex_limit_t"
change '.claude.week.used_percent = 20 | .codex.week.used_percent = 50'
run_pick 0 claude-implementer implement 小さい --codex-limit-until "$codex_limit_t" --allow-near
run_pick 0 claude-principal principal Codex --codex-limit-until "$codex_limit_t"
run_pick 0 codex-implementer implement 小さい --claude-limit-until "$limit_t" --codex-limit-until 2026-10-26T00:00:00Z
echo 'PASS review 以外: --codex-limit-until も実装・修正・最上位・planner で Codex を除く'

for args in 'review extra' 'review 小さい' 'review Claude' 'review --prefer' 'review --prefer claude' 'review --prefer Claude Codex' 'review --prefer Claude --prefer' 'review --prefer --allow-near' 'review --codex-limit-until' 'review --codex-limit-until 2026-10-28' 'review --codex-limit-until 2026-10-28T00:00:00' 'review --codex-limit-until x --prefer Claude' 'implement --prefer Claude' 'fix --prefer Codex' 'principal --prefer Claude' 'planner --prefer Claude' 'implement 小さい --prefer Codex --allow-near' '--prefer Claude' 'implement --codex-limit-until' 'implement --codex-limit-until --allow-near' 'fix 小さい --codex-limit-until 2026-10-28T00:00:00Z'; do
	status=0
	PATH="$test_dir/bin" /bin/bash "$script" $args >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ "$status" == 1 && ! -s "$test_dir/out" && -s "$test_dir/err" ]] || { echo "FAIL: $args" >&2; exit 1; }
done
grep -Fq 'squad-dispatch-pick review [--prefer Claude|Codex]' "$test_dir/err"
echo 'PASS review の使い方: 不正な引数は標準エラーと終了コード 1、使い方に review を書く'
