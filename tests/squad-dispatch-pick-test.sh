#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/dispatch-pick-fixture.sh"

for kind in implement fix; do
	for size in 大きい 小さい; do
		args=("$kind")
		[[ "$kind" == fix ]] || args+=("$size")
		role=implementer
		[[ "$kind" != fix ]] || role=fixer
		fixtures
		run_pick 0 "claude-$role" "${args[@]}"
		assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
		change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
		run_pick 0 "codex-$role" "${args[@]}"
	done
done
[[ $(wc -l <"$test_dir/calls" | tr -d ' ') == 8 ]]
echo 'PASS 余裕: 実装の見積もりと修正によらず選び、依頼ごとに読み直す'

for exclusion in session claude_week codex_week allowed both session_and_codex; do
	fixtures
	case "$exclusion" in
	session) change '.claude.session.used_percent = 80'; chosen=codex ;;
	claude_week) change '.claude.week.used_percent = 80'; chosen=codex ;;
	codex_week) change '.codex.week.used_percent = 80 | .claude.week.used_percent = 79'; chosen=claude ;;
	allowed) change '.codex.allowed = false | .claude.week.used_percent = 79'; chosen=claude ;;
	both) change '.claude.week.used_percent = 80 | .codex.week.used_percent = 80'; chosen=なし ;;
	session_and_codex) change '.claude.session.used_percent = 80 | .codex.allowed = false'; chosen=なし ;;
	esac
	if [[ "$chosen" == なし ]]; then
		run_pick 2 なし fix
		assert_line '振り分け: なし（Claude は'
		assert_line 'Codex は'
	else
		run_pick 0 "$chosen-implementer" implement 小さい
	fi
	case "$exclusion" in
	session) assert_line 'Claude は 5 時間の枠が 80% 以上' ;;
	claude_week) assert_line 'Claude は週の使用率が 80% 以上' ;;
	codex_week) assert_line 'Codex は週の使用率が 80% 以上' ;;
	allowed) assert_line 'Codex は利用不可' ;;
	esac
done
echo 'PASS 読み取り本体: CLI だけを差し替え、本体の usage-read と usage-lib から振り分ける'

fixtures
change '.claude.session = null'
run_pick 0 claude-implementer implement
assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）、Codex 週 50%（使ってよい量 40%）'
if grep -Fq '読めな' "$test_dir/out"; then echo 'FAIL: 5 時間の枠がないだけで読めない扱いになった' >&2; exit 1; fi
change '.claude.week.used_percent = 80'
run_pick 0 codex-implementer implement
assert_line 'Claude は週の使用率が 80% 以上'
change '.codex.week.used_percent = 85'
run_pick 2 なし implement
assert_line 'Claude は週の使用率が 80% 以上'
assert_line '再開: 1793361600'
echo 'PASS 5 時間の枠がない: 週だけで決め、読めない扱いにしない（実読み取り）'

for expired in '2026-10-26T23:59:40Z' '2026-10-27T00:00:00Z'; do
	fixtures
	change ".claude.session = {used_percent: 95, resets_at: \"$expired\"} | .claude.week = {used_percent: 95, resets_at: \"$expired\"}"
	run_pick 0 claude-implementer implement
	assert_line 'Claude 週 0%（使ってよい量 10%）・5 時間 0%'
	if grep -Fq '読めな' "$test_dir/out" || grep -Fq '上限' "$test_dir/out"; then echo 'FAIL: リセット済みの枠が除外または読めない扱いになった' >&2; exit 1; fi
done
fixtures
change '.claude.session = {used_percent: 95, resets_at: "2026-10-27T00:00:01Z"}'
run_pick 0 codex-implementer implement
assert_line 'Claude は 5 時間の枠が 80% 以上'
echo 'PASS リセット済みの枠: 読んだ時刻以前にリセットされた 80% 以上の枠は 0% として除外せず、1 秒先なら除く（実読み取り）'

fixtures
change '.claude.session = {used_percent: 0, resets_at: null}'
run_pick 0 claude-implementer implement
assert_line '5 時間 0%'
change '.claude.session = {used_percent: 79, resets_at: null}'
run_pick 0 claude-implementer implement
assert_line '5 時間 79%'
change '.claude.week = {used_percent: 0, resets_at: null}'
run_pick 0 claude-implementer implement
assert_line 'Claude 週 0%（使ってよい量 10%）・5 時間 79%'
echo 'PASS リセット時刻のない枠: 80% 未満なら読めない扱いにせず、使用率で決める（実読み取り）'

fixtures
change '.claude.session = {used_percent: 90, resets_at: null}'
run_pick 0 codex-implementer implement
assert_line 'Claude: claude の 80% 以上の枠にリセット時刻がない'
fixtures
change '.claude.week = {used_percent: 85, resets_at: null}'
run_pick 0 codex-implementer implement
assert_line 'Claude: claude の 80% 以上の枠にリセット時刻がない'
echo 'PASS リセット時刻のない 80% 以上の枠: 5 時間でも週でも読めない扱いにする（実読み取り）'

mock_usage_read

fixtures
change '.claude.week.used_percent = 79.99 | .claude.session.used_percent = 79.99 | .codex.week.used_percent = 80'
run_pick 0 claude-implementer implement
echo 'PASS 除外: 週・5 時間・利用不可、80% の境界、両方に回せないときの終了コード 2'

fixtures
change '.codex.week.used_percent = 20'
run_pick 0 claude-implementer implement 小さい
change '.claude.week.used_percent = 20.4 | .codex.week.used_percent = 20.2'
run_pick 0 codex-implementer implement 大きい
assert_line 'Claude 週 20%（使ってよい量 40%）'
change '.claude.week.used_percent = 20.2 | .codex.week.used_percent = 20.4'
run_pick 0 claude-implementer implement 小さい
fixtures
change '.codex.week.used_percent = 20 | .claude.week.resets_at = "2026-10-31T09:00:00+09:00" | .codex.week.resets_at = "2026-10-29T17:00:00-07:00"'
run_pick 0 codex-implementer implement 大きい
assert_line 'Claude 週 20%（使ってよい量 34%）'
assert_line 'Codex 週 20%（使ってよい量 46%）'
echo 'PASS 計算: 同点は Claude、小数のまま比較して表示を丸め、各側のリセット時刻と時差を使う'

for reset in '2026-11-04T00:00:00Z' '2026-11-02T23:59:59Z' '2026-10-26T00:00:00Z'; do
	fixtures
	change ".claude.week.resets_at = \"$reset\" | .codex.week.resets_at = \"$reset\""
	if [[ "$reset" == 2026-10-26* ]]; then
		run_pick 0 codex-implementer implement
		assert_line 'Claude 週 0%（使ってよい量 10%）'
		assert_line 'Codex 週 50%（使ってよい量 80%）'
	else
		run_pick 0 claude-implementer implement
		assert_line 'Claude 週 20%（使ってよい量 10%）'
		assert_line 'Codex 週 50%（使ってよい量 10%）'
	fi
done
echo 'PASS 週の割合: 0〜1 に収め、使ってよい量は最小 10%。Claude はリセット済みの週を 0% とし使ってよい量は最小のまま'

for failure in exit claude_error codex_error both_error invalid_json multiple_json stale bad_time bad_shape; do
	fixtures
	case "$failure" in
	exit) echo 1 >"$test_dir/status"; reason='使用率の読み取りに失敗した' ;;
	claude_error) change '.claude = {error: "claude が見つからない"}'; reason='Claude: claude が見つからない' ;;
	codex_error) change '.codex = {error: "codex が見つからない"}'; reason='Codex: codex が見つからない' ;;
	both_error) change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
		echo 1 >"$test_dir/status"; reason='Codex: codex が見つからない' ;;
	invalid_json) echo mock-private-diagnostic >"$test_dir/usage.json"; reason='使用率の出力を JSON として読めなかった' ;;
	multiple_json) echo '{}' >>"$test_dir/usage.json"; reason='使用率の出力を JSON として読めなかった' ;;
	stale) change '.read_at = "2026-10-26T23:29:59Z" | .claude.week.used_percent = 99 | .codex.week.used_percent = 99'
		reason='使用率が 30 分より古い' ;;
	bad_time) change '.read_at = "読めない"'; reason='使用率を読んだ時刻を読めなかった' ;;
	bad_shape) change '.claude.week = "不正"'; reason='Claude: 使用率・リセット時刻・利用可否を読めなかった' ;;
	esac
	old_small=$'\xe5\xb0\x8f\xe3\x81\x95\xe3\x81\xaa'
	case "$failure" in
	claude_error|bad_shape) unreadable=Claude; readable=Codex; readable_role=codex ;;
	codex_error) unreadable=Codex; readable=Claude; readable_role=claude ;;
	*) unreadable= ;;
	esac
	for size in 小さい 大きい 未知 "$old_small" ''; do
		if [[ -n "$unreadable" ]]; then
			run_pick 0 "$readable_role-implementer" implement "$size"
			assert_line "$unreadable の使用率を読めないため、読めた $readable へ回した"
			if grep -Fq '見積もり「' "$test_dir/out"; then echo 'FAIL: 読めた方へ回したのに見積もりの決まりの理由がある' >&2; exit 1; fi
		else
			chosen=claude
			[[ "$size" != 小さい ]] || chosen=codex
			run_pick 0 "$chosen-implementer" implement "$size"
			assert_line '使用率を読めないため、見積もり「'
		fi
		assert_line "$reason"
	done
	if [[ -n "$unreadable" ]]; then
		run_pick 0 "$readable_role-fixer" fix
		assert_line "$unreadable の使用率を読めないため、読めた $readable へ回した"
	else
		run_pick 0 codex-fixer fix
		assert_line '使用率を読めないため、修正の代わりの決まりで決めた'
	fi
	assert_line "$reason"
	if grep -q 'mock-private-diagnostic' "$test_dir/out" "$test_dir/err"; then exit 1; fi
done
echo 'PASS 読めない: 終了 1・片側/両側 error・不正 JSON・古い時刻・不正な形、代わりの決まりと理由'

for field in claude.week.used_percent claude.session.used_percent codex.week.used_percent codex.week.resets_at codex.allowed read_at; do
	fixtures
	change "del(.${field})"
	case "$field" in
	claude.*) reason='Claude: 使用率・リセット時刻・利用可否を読めなかった' ;;
	codex.*) reason='Codex: 使用率・リセット時刻・利用可否を読めなかった' ;;
	read_at) reason='使用率を読んだ時刻を読めなかった' ;;
	esac
	case "$field" in
	claude.*)
		run_pick 0 codex-implementer implement 大きい
		assert_line 'Claude の使用率を読めないため、読めた Codex へ回した'
		run_pick 0 codex-fixer fix
		assert_line 'Claude の使用率を読めないため、読めた Codex へ回した' ;;
	codex.*)
		run_pick 0 claude-implementer implement 小さい
		assert_line 'Codex の使用率を読めないため、読めた Claude へ回した'
		run_pick 0 claude-fixer fix
		assert_line 'Codex の使用率を読めないため、読めた Claude へ回した' ;;
	*)
		run_pick 0 claude-implementer implement 大きい
		assert_line '使用率を読めないため、見積もり「'
		run_pick 0 codex-fixer fix
		assert_line '使用率を読めないため、修正の代わりの決まりで決めた' ;;
	esac
	assert_line "$reason"
done
echo 'PASS 読めない: 読む欄が 1 つ欠けたら、その側は読めた方へ回し、read_at は全体を読めないとして代わりの決まりに回す'

fixtures
change '.read_at = "2026-10-26T23:30:00Z"'
run_pick 0 claude-implementer implement 小さい
if grep -q '読めない' "$test_dir/out"; then exit 1; fi
fixtures
change '.claude = {error: "claude が見つからない"} | .codex.allowed = false'
echo 1 >"$test_dir/status"
run_pick 0 claude-fixer fix
assert_line 'Claude: claude が見つからない'
assert_line 'Codex は利用不可'
fixtures
change '.codex = {error: "codex が見つからない"} | .claude.session.used_percent = 90'
echo 1 >"$test_dir/status"
run_pick 0 codex-implementer implement 大きい
assert_line 'Codex: codex が見つからない'
assert_line 'Claude は 5 時間の枠が 80% 以上'
echo 'PASS 部分的な読み取り: 30 分ちょうどは有効、読めた側が使用上限なら代わりの決まりより優先して除く'


for unread in Claude Codex; do
	if [[ "$unread" == Claude ]]; then
		unread_change='.claude = {error: "claude が見つからない"}'; other=Codex; other_role=codex; other_path='.codex.week.used_percent'
	else
		unread_change='.codex = {error: "codex が見つからない"}'; other=Claude; other_role=claude; other_path='.claude.week.used_percent'
	fi
	for case_pair in 9:0 79:1; do
		other_used=${case_pair%:*}
		for status in ${case_pair#*:}; do
			fixtures
			change "$unread_change | $other_path = $other_used"
			echo "$status" >"$test_dir/status"
			for near in '' --allow-near; do
				run_pick 0 "$other_role-implementer" implement 大きい $near
				assert_line "$unread の使用率を読めないため、読めた $other へ回した"
				run_pick 0 "$other_role-implementer" implement 小さい $near
				assert_line "$unread の使用率を読めないため、読めた $other へ回した"
				run_pick 0 "$other_role-fixer" fix $near
				assert_line "$unread の使用率を読めないため、読めた $other へ回した"
				run_pick 0 "$other_role-principal" principal $near
				assert_line "$unread の使用率を読めないため、読めた $other へ回した"
				for implemented in Claude Codex; do
					run_pick 0 "$other_role-principal" principal "$implemented" $near
					assert_line "$unread の使用率を読めないため、読めた $other へ回した"
					if [[ "$implemented" == "$other" ]]; then
						assert_line '実装と同じランタイムへ回した'
					elif grep -Fq '実装と同じランタイムへ回した' "$test_dir/out"; then
						echo 'FAIL: 優先するランタイムを選んだのに同じランタイムへ回した理由がある' >&2; exit 1
					fi
				done
			done
		done
	done
done
echo 'PASS 片方だけ読めない: 読めた方が除かれなければ、見積もり・修正・最上位・優先するランタイムより先に読めた方を選び、理由を添える'

for unread in Claude Codex; do
	if [[ "$unread" == Claude ]]; then
		unread_change='.claude = {error: "claude が見つからない"}'; other=Codex; other_path='.codex.week.used_percent'; role=claude
	else
		unread_change='.codex = {error: "codex が見つからない"}'; other=Claude; other_path='.claude.week.used_percent'; role=codex
	fi
	for other_used in 80 85; do
		fixtures
		change "$unread_change | $other_path = $other_used"
		for near in '' --allow-near; do
			for kind_args in 'implement 大きい' 'implement 小さい' fix principal 'principal Claude' 'principal Codex'; do
				set -- $kind_args
				case "$1" in fix) suffix=fixer ;; principal) suffix=principal ;; *) suffix=implementer ;; esac
				run_pick 0 "$role-$suffix" "$@" $near
				assert_line "$other は週の使用率が 80% 以上"
				if grep -Fq '読めた' "$test_dir/out" || grep -Fq '再開:' "$test_dir/out"; then
					echo 'FAIL: 読めた方が上限に近いのに読めた方へ回した、または待つ' >&2; cat "$test_dir/out" >&2; exit 1
				fi
			done
		done
	done
done
echo 'PASS 片方だけ読めない: 読めた方が上限に近い（80% 以上）なら、読めない方を選び、待たない'

for kind_args in 'implement 大きい' 'implement 小さい' fix principal 'principal Claude' 'principal Codex'; do
	fixtures
	change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
	echo 1 >"$test_dir/status"
	set -- $kind_args
	if [[ "$kind_args" == 'implement 大きい' ]]; then want=claude-implementer
	elif [[ "$1" == implement || "$1" == fix ]]; then want=codex-$([[ "$1" == fix ]] && echo fixer || echo implementer)
	elif [[ "$kind_args" == 'principal Claude' ]]; then want=codex-principal
	elif [[ "$kind_args" == 'principal Codex' ]]; then want=claude-principal
	else want=codex-principal; fi
	run_pick 0 "$want" "$@"
	if grep -Fq '読めた' "$test_dir/out"; then echo 'FAIL: 両方を読めないのに読めた方へ回した' >&2; cat "$test_dir/out" >&2; exit 1; fi
	assert_line '使用率を読めないため、'
done
echo 'PASS 両方を読めない: 読めた方へ回す理由は出さず、代わりの決まりのまま'


fixtures
run_pick 0 claude-principal principal
assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
run_pick 0 codex-principal principal
for exclusion in session claude_week codex_week allowed both session_and_codex; do
	fixtures
	case "$exclusion" in
	session) change '.claude.session.used_percent = 80'; chosen=codex ;;
	claude_week) change '.claude.week.used_percent = 80'; chosen=codex ;;
	codex_week) change '.codex.week.used_percent = 80 | .claude.week.used_percent = 79'; chosen=claude ;;
	allowed) change '.codex.allowed = false | .claude.week.used_percent = 79'; chosen=claude ;;
	both) change '.claude.week.used_percent = 80 | .codex.week.used_percent = 80'; chosen=なし ;;
	session_and_codex) change '.claude.session.used_percent = 80 | .codex.allowed = false'; chosen=なし ;;
	esac
	if [[ "$chosen" == なし ]]; then
		run_pick 2 なし principal
		assert_line '振り分け: なし（Claude は'
		assert_line 'Codex は'
	else
		run_pick 0 "$chosen-principal" principal
	fi
done
for failure in exit claude_error codex_error both_error invalid_json stale bad_time bad_shape; do
	fixtures
	case "$failure" in
	exit) echo 1 >"$test_dir/status"; reason='使用率の読み取りに失敗した'; chosen=codex ;;
	claude_error) change '.claude = {error: "claude が見つからない"}'; reason='Claude: claude が見つからない'; chosen=codex ;;
	codex_error) change '.codex = {error: "codex が見つからない"}'; reason='Codex: codex が見つからない'; chosen=claude ;;
	both_error) change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
		reason='Claude: claude が見つからない'; chosen=codex ;;
	invalid_json) echo mock-private-diagnostic >"$test_dir/usage.json"; reason='使用率の出力を JSON として読めなかった'; chosen=codex ;;
	stale) change '.read_at = "2026-10-26T23:29:59Z" | .claude.week.used_percent = 0 | .codex.week.used_percent = 99'
		reason='使用率が 30 分より古い'; chosen=codex ;;
	bad_time) change '.read_at = "読めない"'; reason='使用率を読んだ時刻を読めなかった'; chosen=codex ;;
	bad_shape) change '.codex.week = "不正"'; reason='Codex: 使用率・リセット時刻・利用可否を読めなかった'; chosen=claude ;;
	esac
	case "$failure" in
	claude_error) unreadable=Claude; readable=Codex ;;
	codex_error|bad_shape) unreadable=Codex; readable=Claude ;;
	*) unreadable= ;;
	esac
	run_pick 0 "$chosen-principal" principal
	if [[ -n "$unreadable" ]]; then
		assert_line "$unreadable の使用率を読めないため、読めた $readable へ回した"
		if grep -Fq '最上位のロールの代わりの決まり' "$test_dir/out"; then echo 'FAIL: 読めた方へ回したのに代わりの決まりの理由がある' >&2; exit 1; fi
	else
		assert_line '使用率を読めないため、最上位のロールの代わりの決まりで決めた。'
	fi
	assert_line "$reason"
	for implemented in Claude Codex; do
		if [[ "$implemented" == Claude ]]; then preferred=codex; preferred_name=Codex; else preferred=claude; preferred_name=Claude; fi
		if [[ -n "$unreadable" ]]; then
			run_pick 0 "$chosen-principal" principal "$implemented"
			assert_line "$unreadable の使用率を読めないため、読めた $readable へ回した"
			if [[ "$preferred_name" == "$unreadable" ]]; then
				assert_line '実装と同じランタイムへ回した'
			elif grep -Fq '実装と同じランタイムへ回した' "$test_dir/out"; then
				echo 'FAIL: 優先するランタイムを選んだのに同じランタイムへ回した理由がある' >&2; exit 1
			fi
		else
			run_pick 0 "$preferred-principal" principal "$implemented"
			assert_line '使用率を読めないため、最上位のロールの代わりの決まりで決めた。'
		fi
		assert_line "$reason"
	done
	if grep -q 'mock-private-diagnostic' "$test_dir/out" "$test_dir/err"; then exit 1; fi
done
fixtures
change '.claude = {error: "claude が見つからない"} | .codex.allowed = false'
run_pick 0 claude-principal principal
assert_line 'Codex は利用不可'
fixtures
change '.codex = {error: "codex が見つからない"} | .claude.session.used_percent = 90'
run_pick 0 codex-principal principal
assert_line 'Claude は 5 時間の枠が 80% 以上'
echo 'PASS 最上位のロール: 空いている方を選び、閾値以上は除き、両方なら終了コード 2、読めないときは読めた側かなければ Codex'

for implemented in Claude Codex; do
	fixtures
	if [[ "$implemented" == Claude ]]; then
		preferred=codex
		preferred_name=Codex
	else
		preferred=claude
		preferred_name=Claude
		change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
	fi
	run_pick 0 "$preferred-principal" principal "$implemented"
	assert_line "振り分け: ${preferred_name}。"
done
echo 'PASS 最終レビュー: 使ってよい量の余りが少なくても、実装と違うランタイムを優先する'

for exclusion in session claude_week codex_week allowed both session_and_codex; do
	fixtures
	case "$exclusion" in
	session) change '.claude.session.used_percent = 80'; chosen=codex; reason='Claude は 5 時間の枠が 80% 以上' ;;
	claude_week) change '.claude.week.used_percent = 80'; chosen=codex; reason='Claude は週の使用率が 80% 以上' ;;
	codex_week) change '.codex.week.used_percent = 80'; chosen=claude; reason='Codex は週の使用率が 80% 以上' ;;
	allowed) change '.codex.allowed = false'; chosen=claude; reason='Codex は利用不可' ;;
	both) change '.claude.week.used_percent = 80 | .codex.week.used_percent = 80'; chosen=なし ;;
	session_and_codex) change '.claude.session.used_percent = 80 | .codex.allowed = false'; chosen=なし ;;
	esac
	for implemented in Claude Codex; do
		if [[ "$chosen" == なし ]]; then
			run_pick 2 なし principal "$implemented"
			assert_line 'Claude は'
			assert_line 'Codex は'
		else
			run_pick 0 "$chosen-principal" principal "$implemented"
			assert_line "$reason"
			if [[ "$implemented" == Claude && "$chosen" == claude ]] \
				|| [[ "$implemented" == Codex && "$chosen" == codex ]]; then
				assert_line "$reason のため、実装と同じランタイムへ回した"
			elif grep -q '実装と同じランタイムへ回した' "$test_dir/out"; then
				echo 'FAIL: 違うランタイムを選んだのに同じランタイムへ回した理由がある' >&2; exit 1
			fi
		fi
	done
done
echo 'PASS 最終レビュー: 優先するランタイムだけが上限なら理由を添えて同じランタイムへ回し、両方が上限なら終了コード 2'

reason_near='両方のランタイムが上限に近いので、人間の答えで選んだ'
pick_to() {
	local out=$1 status=0
	shift
	rm -f "$test_dir/usage-ready"
	mkfifo "$test_dir/usage-ready"
	(cd "$test_dir"; PATH="$test_dir/bin" BASH_ENV="$test_dir/synchronize.sh" DISPATCH_TEST_INITIALIZE=yes /bin/bash "$script" "$@") \
		>"$out" 2>"$test_dir/err" || status=$?
	return "$status"
}
for free in claude_only codex_only both_free; do
	fixtures
	case "$free" in
	claude_only) change '.codex.week.used_percent = 80'; role=claude ;;
	codex_only) change '.claude.week.used_percent = 80'; role=codex ;;
	both_free) role=claude ;;
	esac
	for kind_args in 'implement 大きい' 'implement 小さい' fix principal 'principal Claude' 'principal Codex'; do
		set -- $kind_args
		kind=$1
		want=$role
		if [[ "$free" == both_free ]]; then
			case "$kind_args" in
			'principal Claude') want=codex ;;
			'principal Codex') want=claude ;;
			esac
		fi
		case "$kind" in fix) suffix=fixer ;; principal) suffix=principal ;; *) suffix=implementer ;; esac
		pick_to "$test_dir/out-plain" "$@" || { echo "FAIL: 引数なしの終了コード: $kind_args" >&2; exit 1; }
		pick_to "$test_dir/out" "$@" --allow-near || { echo "FAIL: --allow-near の終了コード: $kind_args" >&2; exit 1; }
		cmp -s "$test_dir/out-plain" "$test_dir/out" || { echo "FAIL: 片方が空いているのに引数で出力が変わった: $kind_args $free" >&2; cat "$test_dir/out-plain" "$test_dir/out" >&2; exit 1; }
		[[ -s "$test_dir/out" && ! -s "$test_dir/err" ]]
		if grep -Fq "$reason_near" "$test_dir/out"; then echo "FAIL: 片方が空いているのに答えの理由がある: $kind_args $free" >&2; exit 1; fi
		[[ $(head -n 1 "$test_dir/out") == "ロール: $want-$suffix" ]] || { echo "FAIL: 選んだロール: $kind_args $free" >&2; cat "$test_dir/out" >&2; exit 1; }
	done
done
for near in both_near_codex_more_margin both_near_claude_more_margin both_near_tie claude_week_reached claude_session_reached codex_week_reached codex_unavailable; do
	fixtures
	case "$near" in
	both_near_codex_more_margin) change '.claude.week.used_percent = 85 | .codex.week.used_percent = 80'; want=codex ;;
	both_near_claude_more_margin) change '.claude.week.used_percent = 80 | .codex.week.used_percent = 85'; want=claude ;;
	both_near_tie) change '.claude.week.used_percent = 85 | .codex.week.used_percent = 85'; want=claude ;;
	claude_week_reached) change '.claude.week.used_percent = 100 | .codex.week.used_percent = 85'; want=codex ;;
	claude_session_reached) change '.claude.session.used_percent = 100 | .codex.week.used_percent = 85'; want=codex ;;
	codex_week_reached) change '.claude.week.used_percent = 85 | .codex.week.used_percent = 100'; want=claude ;;
	codex_unavailable) change '.claude.week.used_percent = 85 | .codex.allowed = false'; want=claude ;;
	esac
	run_pick 2 なし implement 大きい
	run_pick 0 "$want-implementer" implement 大きい --allow-near
	assert_line "$reason_near"
	assert_line "振り分け: $(if [[ $want == claude ]]; then echo Claude; else echo Codex; fi)（"
	run_pick 0 "$want-fixer" fix --allow-near
	assert_line "$reason_near"
	run_pick 0 "$want-principal" principal --allow-near
	assert_line "$reason_near"
done
fixtures
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 85'
run_pick 0 codex-principal principal Claude --allow-near
run_pick 0 claude-principal principal Codex --allow-near
change '.codex.week.used_percent = 100'
run_pick 0 claude-principal principal Claude --allow-near
change '.claude.week.used_percent = 100 | .codex.week.used_percent = 85'
run_pick 0 codex-principal principal Codex --allow-near
for reached in both_week claude_session_codex_unavailable; do
	fixtures
	case "$reached" in
	both_week) change '.claude.week.used_percent = 100 | .codex.week.used_percent = 100' ;;
	claude_session_codex_unavailable) change '.claude.session.used_percent = 100 | .codex.allowed = false | .claude.week.used_percent = 85' ;;
	esac
	for kind_args in 'implement 大きい' 'implement 小さい' fix principal 'principal Claude'; do
		set -- $kind_args
		run_pick 2 なし "$@" --allow-near
		assert_line '振り分け: なし（Claude は'
		assert_line 'Codex は'
		if grep -Fq "$reason_near" "$test_dir/out"; then echo 'FAIL: 選んでいないのに答えの理由がある' >&2; exit 1; fi
	done
done
echo 'PASS --allow-near: 片方が空いていれば出力が同じ、両方が上限に近いときだけ達していないランタイムを選び、両方が達していれば終了コード 2'

for resume_case in claude_week_earlier codex_week_earlier claude_session_earlier codex_unavailable_hour codex_unavailable_week claude_latest claude_session_codex_later both_reached; do
	fixtures
	case "$resume_case" in
	claude_week_earlier) change '.claude.week = {used_percent: 85, resets_at: "2026-10-30T12:00:00Z"} | .codex.week = {used_percent: 85, resets_at: "2026-10-31T12:00:00Z"}'; want=1793361600 ;;
	codex_week_earlier) change '.claude.week = {used_percent: 85, resets_at: "2026-10-31T12:00:00Z"} | .codex.week = {used_percent: 85, resets_at: "2026-10-30T12:00:00Z"}'; want=1793361600 ;;
	claude_session_earlier) change '.claude.session = {used_percent: 90, resets_at: "2026-10-27T00:30:00Z"} | .codex.allowed = false'; want=1793061000 ;;
	codex_unavailable_hour) change '.claude.session = {used_percent: 90, resets_at: "2026-10-27T02:00:00Z"} | .codex.allowed = false'; want=1793062800 ;;
	codex_unavailable_week) change '.claude.session = {used_percent: 90, resets_at: "2026-10-27T02:00:00Z"} | .codex.allowed = false | .codex.week.resets_at = "2026-10-27T00:20:00Z"'; want=1793060400 ;;
	claude_latest) change '.claude.week = {used_percent: 85, resets_at: "2026-10-30T12:00:00Z"} | .claude.session = {used_percent: 90, resets_at: "2026-10-27T03:00:00Z"} | .codex.week = {used_percent: 80, resets_at: "2026-11-05T00:00:00Z"}'; want=1793361600 ;;
	claude_session_codex_later) change '.claude.session = {used_percent: 90, resets_at: "2026-10-27T03:00:00Z"} | .codex.week = {used_percent: 80, resets_at: "2026-10-28T00:00:00Z"}'; want=1793070000 ;;
	both_reached) change '.claude.week = {used_percent: 100, resets_at: "2026-10-31T00:00:00Z"} | .codex.week = {used_percent: 100, resets_at: "2026-10-29T00:00:00Z"}'; want=1793232000 ;;
	esac
	run_pick 2 なし implement 大きい
	assert_line "再開: $want"
	if [[ "$resume_case" == both_reached ]]; then
		run_pick 2 なし fix --allow-near
		assert_line "再開: $want"
	fi
done
fixtures
change '.claude.session = {used_percent: 90, resets_at: "2026-10-27T03:00:00Z"} | .codex.week.used_percent = 20'
run_pick 0 codex-implementer implement 大きい
if grep -Fq '再開:' "$test_dir/out"; then echo 'FAIL: 終了コード 0 で再開の行がある' >&2; exit 1; fi
echo 'PASS 再開の行: 両方が上限のとき、各ランタイムの再開の早い方を同じ読み取りから出し、終了コード 0 では出さない'

for slot in session week; do
	for expired in '2026-10-26T23:59:40Z' '2026-10-27T00:00:00Z'; do
		fixtures
		change ".claude.$slot = {used_percent: 95, resets_at: \"$expired\"}"
		run_pick 0 claude-implementer implement
		if grep -Fq '読めな' "$test_dir/out" || grep -Fq '上限' "$test_dir/out" || grep -Fq '80% 以上' "$test_dir/out"; then
			echo "FAIL: リセット済みの枠が除外または読めない扱いになった: $slot $expired" >&2; cat "$test_dir/out" >&2; exit 1
		fi
		if [[ "$slot" == session ]]; then assert_line 'Claude 週 20%（使ってよい量 40%）・5 時間 0%'; else assert_line 'Claude 週 0%（使ってよい量 10%）・5 時間 10%'; fi
	done
done
fixtures
change '.claude.week = {used_percent: 95, resets_at: "2026-10-27T00:00:01Z"} | .codex.week.used_percent = 20'
run_pick 0 codex-implementer implement
assert_line 'Claude は週の使用率が 80% 以上'
echo 'PASS リセット済みの枠: 本体も読んだ時刻以前にリセットされた枠を 0% として除外せず、1 秒先なら除く'

for unreadable in 'session: {used_percent: 90, resets_at: null}' 'week: {used_percent: 85, resets_at: null}' 'session: {used_percent: 90, resets_at: "不正"}' 'session: {used_percent: "x", resets_at: null}' 'session: "不正"'; do
	fixtures
	change ".claude.${unreadable%%:*} = ${unreadable#*: }"
	run_pick 0 codex-implementer implement 大きい
	assert_line 'Claude の使用率を読めないため、読めた Codex へ回した'
	assert_line 'Claude: 使用率・リセット時刻・利用可否を読めなかった'
done
for fixed in 'claude の応答の形を読めなかった' 'claude の応答に全モデルの週の枠がない' 'claude の応答に同じ枠が 2 つある' 'claude の 80% 以上の枠にリセット時刻がない' 'claude の表示から使用率を読めなかった' 'claude の使用率の問い合わせに失敗した' 'claude がエラー応答を返した' 'claude のリセットの時刻を読めなかった'; do
	fixtures
	change ".claude = {error: \"$fixed\"}"
	run_pick 0 codex-implementer implement 大きい
	assert_line 'Claude の使用率を読めないため、読めた Codex へ回した'
	assert_line "Claude: $fixed"
	run_pick 0 codex-fixer fix
	assert_line "Claude: $fixed"
done
fixtures
change '.claude.session = {used_percent: 0, resets_at: null} | .claude.week = {used_percent: 0, resets_at: null}'
run_pick 0 claude-implementer implement
assert_line 'Claude 週 0%（使ってよい量 10%）・5 時間 0%'
change '.claude.session = null | .claude.week = {used_percent: 20, resets_at: null}'
run_pick 0 claude-implementer implement
assert_line 'Claude 週 20%（使ってよい量 10%）、Codex'
echo 'PASS 読めない枠: 80% 以上でリセット時刻がない・不正な枠は読めた方、両方なら代わりの決まり、固定の理由はそのまま出し、80% 未満の時刻なしは読める'

fable() {
	change ".claude.models = {Fable: {used_percent: $1, resets_at: \"${2:-2026-11-02T00:00:00Z}\"}}"
}
for kind_args in 'claude-implementer implement 小さい' 'claude-fixer fix' 'claude-principal principal' 'claude-principal principal Codex'; do
	set -- $kind_args
	role=$1
	shift
	fixtures
	fable 79
	run_pick 0 "$role" "$@" --claude-model Fable
	assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%・Fable 週 79%、Codex 週 50%（使ってよい量 40%）'
	run_pick 0 "$role" "$@" --claude-model Fable --allow-near
	assert_line 'Claude 週 20%（使ってよい量 40%）・5 時間 10%・Fable 週 79%'
	fable 80
	run_pick 0 "codex-${role#claude-}" "$@" --claude-model Fable
	assert_line 'Claude は Fable の週の使用率が 80% 以上'
	assert_line 'Claude 週 20%（使ってよい量 40%）・5 時間 10%・Fable 週 80%、Codex 週 50%（使ってよい量 40%）'
	run_pick 0 "codex-${role#claude-}" "$@" --claude-model Fable --allow-near
	assert_line 'Claude は Fable の週の使用率が 80% 以上'
	run_pick 0 "$role" "$@"
	assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
	if grep -Fq 'Fable' "$test_dir/out"; then echo 'FAIL: --claude-model がないのに Fable を見た' >&2; exit 1; fi
done
fixtures
fable 85
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 85 | .codex.week.resets_at = "2026-11-10T00:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable
assert_line '振り分け: なし（Claude は週の使用率が 80% 以上、Claude は Fable の週の使用率が 80% 以上。Codex は週の使用率が 80% 以上）'
assert_line '再開: 1793577600'
run_pick 2 なし implement 小さい
assert_line '再開: 1793361600'
change '.claude.models.Fable.resets_at = "2026-10-26T00:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable
assert_line '再開: 1793361600'
echo 'PASS Fable の週: --claude-model があれば Fable の週の 80% 以上で Claude を除き、再開の時刻に入れ、なければ見ない'

fixtures
fable 100
run_pick 0 codex-implementer implement 小さい --claude-model Fable --allow-near
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 85'
fable 90
run_pick 0 claude-implementer implement 小さい --claude-model Fable --allow-near
assert_line '両方のランタイムが上限に近いので、人間の答えで選んだ'
assert_line 'Claude 週 85%'
fable 100
run_pick 0 codex-implementer implement 小さい --claude-model Fable --allow-near
assert_line '両方のランタイムが上限に近いので、人間の答えで選んだ'
change '.codex.week.used_percent = 100'
run_pick 2 なし implement 小さい --claude-model Fable --allow-near
run_pick 0 claude-implementer implement 小さい --allow-near
echo 'PASS Fable の週が 100% 以上: --allow-near でも Claude は選ばず、両方が達していれば終了コード 2'

fixtures
run_pick 0 claude-implementer implement 小さい --claude-model Fable
assert_line '振り分け: Claude（Fable の週の枠の行がなかった）。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 85'
run_pick 0 codex-implementer implement 小さい --claude-model Fable
assert_line '振り分け: Codex（Claude は週の使用率が 80% 以上。Fable の週の枠の行がなかった）。'
change '.claude.models = {}'
run_pick 0 codex-implementer implement 小さい --claude-model Fable
assert_line 'Fable の週の枠の行がなかった'
change '.claude.models = {Opus: {used_percent: 95, resets_at: "2026-11-02T00:00:00Z"}}'
run_pick 0 codex-implementer implement 小さい --claude-model Fable
assert_line 'Fable の週の枠の行がなかった'
if grep -Fq 'Opus' "$test_dir/out"; then echo 'FAIL: 別のモデルの行を見た' >&2; exit 1; fi
fixtures
change '.claude = {error: "claude が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-implementer implement 小さい --claude-model Fable
if grep -Fq 'Fable' "$test_dir/out"; then echo 'FAIL: 読めない側に Fable の行の注記を付けた' >&2; exit 1; fi
fixtures
fable 95 2026-10-26T00:00:00Z
run_pick 0 claude-implementer implement 小さい --claude-model Fable
assert_line 'Fable 週 0%'
fixtures
fable 90
change '.claude.models.Fable.resets_at = null'
run_pick 0 codex-implementer implement 小さい --claude-model Fable
assert_line 'Claude: 使用率・リセット時刻・利用可否を読めなかった'
fable 79
change '.claude.models.Fable.resets_at = null'
run_pick 0 claude-implementer implement 小さい --claude-model Fable
assert_line 'Fable 週 79%'
echo 'PASS Fable の週の行: 行がなければ注記を足して週と 5 時間だけで決め、リセット済みは 0%、時刻のない 80% 以上は読めない扱い'

limit_t=2026-10-28T00:00:00Z
limit_note='Claude は Fable の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）'
for kind_args in 'claude-implementer implement 小さい' 'claude-fixer fix' 'claude-principal principal' 'claude-principal principal Codex'; do
	set -- $kind_args
	role=$1
	shift
	fixtures
	run_pick 0 "codex-${role#claude-}" "$@" --claude-model Fable --claude-limit-until "$limit_t"
	assert_line "$limit_note"
	run_pick 0 "codex-${role#claude-}" "$@" --claude-model Fable --claude-limit-until "$limit_t" --allow-near
	assert_line "$limit_note"
	run_pick 0 "$role" "$@" --claude-model Fable --claude-limit-until 2026-10-26T00:00:00Z
	if grep -Fq '上限のエラーの記録' "$test_dir/out"; then echo 'FAIL: 過ぎた期限を効かせた' >&2; exit 1; fi
done
fixtures
change '.codex.week.used_percent = 85 | .codex.week.resets_at = "2026-11-10T00:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
assert_line "$limit_note"
assert_line '再開: 1793145600'
change '.codex.week.used_percent = 85 | .codex.week.resets_at = "2026-10-27T12:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
assert_line '再開: 1793102400'
run_pick 0 codex-implementer implement 小さい --claude-model Fable --claude-limit-until "$limit_t" --allow-near
change '.codex.week.used_percent = 100'
run_pick 2 なし implement 小さい --claude-model Fable --claude-limit-until "$limit_t" --allow-near
fixtures
change '.claude.week.used_percent = 85 | .claude.week.resets_at = "2026-11-03T00:00:00Z" | .codex.week.used_percent = 85 | .codex.week.resets_at = "2026-10-29T00:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
assert_line '再開: 1793232000'
change '.claude.week.resets_at = "2026-10-27T06:00:00Z"'
run_pick 2 なし implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
assert_line '再開: 1793145600'
fixtures
run_pick 0 codex-implementer implement 小さい --claude-limit-until "$limit_t"
assert_line 'Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）'
fixtures
change '.claude = {error: "claude が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-implementer implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
assert_line "$limit_note"
fixtures
change '.codex = {error: "codex が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-implementer implement 小さい --claude-model Fable --claude-limit-until "$limit_t"
echo 'PASS 上限のエラーの記録: --claude-limit-until が先なら Claude を除き（--allow-near でも）、過ぎた期限は見ず、Codex を読めなくても Codex を選び、両方が除かれると再開は早い方'

fixtures
fable 79
run_pick 0 claude-planner planner --claude-model Fable
assert_line '振り分け: Claude（Fable の planner を選べるため、Claude の planner へ回した）。Claude 週 20%（使ってよい量 40%）・5 時間 10%・Fable 週 79%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 70 | .codex.week.used_percent = 20'
run_pick 0 claude-planner planner --claude-model Fable
change '.codex.week.used_percent = 85'
run_pick 0 claude-planner planner --claude-model Fable
assert_line '振り分け: Claude（Fable の planner を選べるため、Claude の planner へ回した）。'
run_pick 0 claude-planner planner --claude-model Fable --allow-near
assert_line '振り分け: Claude（Fable の planner を選べるため、Claude の planner へ回した）。'
fixtures
change '.codex.week.used_percent = 20'
run_pick 0 claude-planner planner --claude-model Fable
assert_line '振り分け: Claude（Fable の planner を選べるため、Claude の planner へ回した。Fable の週の枠の行がなかった）。'
echo 'PASS planner: Claude が上限に近くなければ、余りの量と Codex の状態によらず Claude'

for near in fable week session all; do
	fixtures
	fable 10
	case "$near" in
	fable) fable 85; cause='Claude Fable 週 85%' ;;
	week) change '.claude.week.used_percent = 80'; cause='Claude 週 80%' ;;
	session) change '.claude.session.used_percent = 90'; cause='Claude 5 時間 90%' ;;
	all) fable 100; change '.claude.week.used_percent = 85 | .claude.session.used_percent = 90'; cause='Claude 週 85%・5 時間 90%・Fable 週 100%' ;;
	esac
	run_pick 0 codex-planner planner --claude-model Fable
	assert_line "振り分け: Codex（${cause} のため、Codex の planner へ回した）。"
	run_pick 0 codex-planner planner --claude-model Fable --allow-near
	assert_line "振り分け: Codex（${cause} のため、Codex の planner へ回した）。"
	change '.codex = {error: "codex が見つからない"}'
	echo 1 >"$test_dir/status"
	run_pick 0 codex-planner planner --claude-model Fable
	assert_line "振り分け: Codex（${cause} のため、Codex の planner へ回した。Codex: codex が見つからない）。"
done
echo 'PASS planner: Claude の週・5 時間・Fable の週が 80% 以上なら Codex。Codex を読めなくても Codex'

fixtures
run_pick 0 codex-planner planner --claude-model Fable --claude-limit-until "$limit_t"
assert_line "振り分け: Codex（${limit_note} のため、Codex の planner へ回した。Fable の週の枠の行がなかった）。"
fable 85
run_pick 0 codex-planner planner --claude-model Fable --claude-limit-until "$limit_t"
assert_line "振り分け: Codex（Claude Fable 週 85%、${limit_note} のため、Codex の planner へ回した）。"
for unread in '.claude = {error: "claude が見つからない"}' '.codex = {error: "codex が見つからない"}' '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'; do
	fixtures
	change "$unread"
	echo 1 >"$test_dir/status"
	run_pick 0 codex-planner planner --claude-model Fable --claude-limit-until "$limit_t"
	assert_line "${limit_note} のため、Codex の planner へ回した。"
done
fixtures
fable 10
run_pick 0 claude-planner planner --claude-model Fable --claude-limit-until 2026-10-26T00:00:00Z
if grep -Fq '上限のエラーの記録' "$test_dir/out"; then echo 'FAIL: 過ぎた期限を効かせた' >&2; exit 1; fi
echo 'PASS planner: 上限のエラーの記録が効いていれば Codex で、理由に記録を書く。Claude を読めなくても同じ'

for failure in claude_error both_error invalid_json stale codex_near; do
	fixtures
	case "$failure" in
	claude_error) change '.claude = {error: "claude が見つからない"}'; reason='Claude: claude が見つからない' ;;
	both_error) change '.claude = {error: "claude が見つからない"} | .codex = {error: "codex が見つからない"}'
		echo 1 >"$test_dir/status"; reason='Claude: claude が見つからない。Codex: codex が見つからない' ;;
	invalid_json) echo mock-private-diagnostic >"$test_dir/usage.json"; reason='使用率の出力を JSON として読めなかった' ;;
	stale) change '.read_at = "2026-10-26T23:29:59Z"'; reason='使用率が 30 分より古い' ;;
	codex_near) change '.claude = {error: "claude が見つからない"} | .codex.week.used_percent = 85'; reason='Claude: claude が見つからない' ;;
	esac
	run_pick 0 claude-planner planner --claude-model Fable
	assert_line "振り分け: Claude（Claude の使用率を読めないため、Fable の planner のままにした。${reason}）。"
	if grep -q 'mock-private-diagnostic' "$test_dir/out" "$test_dir/err"; then exit 1; fi
done
fixtures
change '.codex = {error: "codex が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 claude-planner planner --claude-model Fable
assert_line '振り分け: Claude（Fable の planner を選べるため、Claude の planner へ回した。Codex: codex が見つからない。Fable の週の枠の行がなかった）。'
echo 'PASS planner: Claude を読めず記録がなければ Claude。Codex だけ読めないときは Fable を選べる扱い'

fixtures
fable 85
change '.codex.week.used_percent = 85 | .codex.week.resets_at = "2026-11-10T00:00:00Z"'
run_pick 2 なし planner --claude-model Fable
assert_line '振り分け: なし（Claude は Fable の週の使用率が 80% 以上。Codex は週の使用率が 80% 以上）。'
assert_line '再開: 1793577600'
run_pick 0 claude-planner planner --claude-model Fable --allow-near
assert_line '振り分け: Claude（Claude は Fable の週の使用率が 80% 以上。Codex は週の使用率が 80% 以上。両方のランタイムが上限に近いので、人間の答えで選んだ）。'
change '.codex.week.used_percent = 80 | .claude.week.used_percent = 99'
run_pick 0 claude-planner planner --claude-model Fable --allow-near
fable 100
run_pick 0 codex-planner planner --claude-model Fable --allow-near
assert_line "$reason_near"
change '.codex.week.used_percent = 100'
run_pick 2 なし planner --claude-model Fable --allow-near
fable 85
run_pick 0 claude-planner planner --claude-model Fable --allow-near
fixtures
change '.claude = {error: "claude が見つからない"} | .codex.week.used_percent = 85'
echo 1 >"$test_dir/status"
run_pick 2 なし planner --claude-model Fable --claude-limit-until "$limit_t"
assert_line "振り分け: なし（${limit_note}。Codex は週の使用率が 80% 以上。Claude: claude が見つからない）。"
assert_line '再開: 1793145600'
echo 'PASS planner: 両方が上限に近ければ終了コード 2 と再開の行、--allow-near は達していない方で両方なら Claude'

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
assert_line '振り分け: Claude（Codex は週の使用率が 80% 以上 のため、優先する側と別の側へ回した）。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 80%（使ってよい量 40%）'
run_pick 0 claude-reviewer review --prefer Claude
if grep -Fq '別の側' "$test_dir/out"; then echo 'FAIL: 回していないのに理由を書いた' >&2; exit 1; fi
fixtures
change '.claude.week.used_percent = 80'
run_pick 0 codex-reviewer review --prefer Claude
assert_line '振り分け: Codex（Claude は週の使用率が 80% 以上 のため、優先する側と別の側へ回した）。Claude 週 80%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
fixtures
change '.claude.session.used_percent = 80'
run_pick 0 codex-reviewer review --prefer Claude
assert_line 'Claude は 5 時間の枠が 80% 以上 のため、優先する側と別の側へ回した'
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

limit_t=2026-10-28T00:00:00Z
codex_limit_t=2026-10-29T00:00:00Z
fixtures
run_pick 0 codex-reviewer review --claude-limit-until "$limit_t"
assert_line 'Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）'
run_pick 0 claude-reviewer review --codex-limit-until "$codex_limit_t"
assert_line 'Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで）'
run_pick 0 codex-reviewer review --prefer Claude --claude-limit-until "$limit_t"
run_pick 0 claude-reviewer review --prefer Codex --codex-limit-until "$codex_limit_t"
assert_line 'Codex は上限のエラーの記録がある（2026-10-29T00:00:00Z まで） のため、優先する側と別の側へ回した'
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
assert_line 'Codex は週の使用率が 80% 以上 のため、優先する側と別の側へ回した'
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

fixtures
run_pick 0 claude-fixer fix --prefer Claude
assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
run_pick 0 codex-fixer fix --prefer Codex
assert_line '振り分け: Codex。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 70 | .codex.week.used_percent = 20'
run_pick 0 claude-fixer fix --prefer Claude
echo 'PASS fix: --prefer の側が残っていれば余裕に関係なく選ぶ'

fixtures
change '.claude.week.used_percent = 80'
run_pick 0 codex-fixer fix --prefer Claude
assert_line '振り分け: Codex（Claude は週の使用率が 80% 以上 のため、実装と別のランタイムへ回した）。Claude 週 80%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
fixtures
change '.codex.week.used_percent = 80'
run_pick 0 claude-fixer fix --prefer Codex
assert_line '振り分け: Claude（Codex は週の使用率が 80% 以上 のため、実装と別のランタイムへ回した）。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 80%（使ってよい量 40%）'
run_pick 0 claude-fixer fix --prefer Claude
if grep -Fq '別の' "$test_dir/out"; then echo 'FAIL: 回していないのに理由を書いた' >&2; exit 1; fi
fixtures
run_pick 0 codex-fixer fix --prefer Claude --claude-limit-until 2026-10-28T00:00:00Z
assert_line 'Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで） のため、実装と別のランタイムへ回した'
echo 'PASS fix: --prefer の側だけが上限に近ければもう片方を選び、理由に書く'

fixtures
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 90'
run_pick 2 なし fix --prefer Codex
assert_line '振り分け: なし（Claude は週の使用率が 80% 以上。Codex は週の使用率が 80% 以上）。'
run_pick 0 codex-fixer fix --prefer Codex --allow-near
assert_line '両方のランタイムが上限に近いので、人間の答えで選んだ'
run_pick 0 claude-fixer fix --prefer Claude --allow-near
change '.codex.week.used_percent = 100'
run_pick 0 claude-fixer fix --prefer Codex --allow-near
change '.claude.week.used_percent = 100'
run_pick 2 なし fix --prefer Codex --allow-near
echo 'PASS fix: 両方が上限に近ければ --prefer があっても待ち、--allow-near は達していない側のうち --prefer の側を選ぶ'

fixtures
change '.claude = {error: "claude が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-fixer fix --prefer Claude
assert_line '振り分け: Codex（Claude の使用率を読めないため、読めた Codex へ回した。実装と別のランタイムへ回した。Claude: claude が見つからない）。'
run_pick 0 codex-fixer fix --prefer Codex
if grep -Fq '別の' "$test_dir/out"; then echo 'FAIL: 回していないのに理由を書いた' >&2; exit 1; fi
change '.codex = {error: "codex が見つからない"}'
run_pick 0 claude-fixer fix --prefer Claude
assert_line '振り分け: Claude（使用率を読めないため、修正の代わりの決まりで決めた。Claude: claude が見つからない、Codex: codex が見つからない）。'
run_pick 0 codex-fixer fix --prefer Codex
echo 'PASS fix: --prefer の側を読めなければ読めた側へ回し、両方読めなければ --prefer の側'

fixtures
run_pick 0 designer designer
assert_line '振り分け: Claude。Claude 週 20%（使ってよい量 40%）・5 時間 10%、Codex 週 50%（使ってよい量 40%）'
change '.claude.week.used_percent = 50 | .codex.week.used_percent = 20'
run_pick 0 codex-designer designer
assert_line '振り分け: Codex。Claude 週 50%（使ってよい量 40%）・5 時間 10%、Codex 週 20%（使ってよい量 40%）'
change '.codex.week.used_percent = 80'
run_pick 0 designer designer
assert_line 'Codex は週の使用率が 80% 以上'
change '.claude.week.used_percent = 80 | .codex.week.used_percent = 50'
run_pick 0 codex-designer designer
assert_line 'Claude は週の使用率が 80% 以上'
change '.claude.week.used_percent = 85 | .codex.week.used_percent = 90'
run_pick 2 なし designer
assert_line '振り分け: なし（Claude は週の使用率が 80% 以上。Codex は週の使用率が 80% 以上）。'
run_pick 0 designer designer --allow-near
change '.claude.week.used_percent = 90 | .codex.week.used_percent = 85'
run_pick 0 codex-designer designer --allow-near
fixtures
run_pick 0 codex-designer designer --claude-limit-until 2026-10-28T00:00:00Z
assert_line 'Claude は Claude の上限のエラーの記録がある（2026-10-28T00:00:00Z まで）'
fable 85
run_pick 0 codex-designer designer --claude-model Fable
assert_line 'Claude は Fable の週の使用率が 80% 以上'
echo 'PASS designer: 余裕の大きい側の設計のキーを選び、上限に近い側は除き、両方なら待つ'

fixtures
change '.claude = {error: "claude が見つからない"}'
echo 1 >"$test_dir/status"
run_pick 0 codex-designer designer
assert_line 'Claude の使用率を読めないため、読めた Codex へ回した'
change '.codex = {error: "codex が見つからない"}'
run_pick 0 designer designer
assert_line '振り分け: Claude（使用率を読めないため、設計の代わりの決まりで決めた。Claude: claude が見つからない、Codex: codex が見つからない）。'
echo 'PASS designer: 片方だけ読めなければ読めた側、両方読めなければ designer'

for args in 'review extra' 'review 小さい' 'review Claude' 'review --prefer' 'review --prefer claude' 'review --prefer Claude Codex' 'review --prefer Claude --prefer' 'review --claude-model Fable' 'review --prefer Claude --claude-model Fable' 'review --prefer --allow-near' 'review --codex-limit-until' 'review --codex-limit-until 2026-10-28' 'review --codex-limit-until 2026-10-28T00:00:00' 'review --codex-limit-until x --prefer Claude' 'implement --prefer Claude' 'fix --prefer' 'fix --prefer claude' 'designer --prefer Claude' 'designer 小さい' 'designer extra' 'principal --prefer Claude' 'planner --prefer Claude' 'implement 小さい --prefer Codex --allow-near' '--prefer Claude' 'implement --codex-limit-until' 'implement --codex-limit-until --allow-near' 'fix 小さい --codex-limit-until 2026-10-28T00:00:00Z'; do
	status=0
	PATH="$test_dir/bin" /bin/bash "$script" $args >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ "$status" == 1 && ! -s "$test_dir/out" && -s "$test_dir/err" ]] || { echo "FAIL: $args" >&2; exit 1; }
done
grep -Fq 'squad-dispatch-pick review [--prefer Claude|Codex]' "$test_dir/err"
echo 'PASS review の使い方: 不正な引数は標準エラーと終了コード 1、使い方に review を書く'

for args in '' 'other' 'planner 小さい' 'planner Claude' '--allow-near' '--allow-near implement' 'fix 小さい --allow-near' 'implement 小さい extra --allow-near' 'principal 小さい --allow-near' 'fix 小さい' 'implement 小さい extra' 'principal 小さい' 'principal 大きい' 'principal extra' 'principal Claude extra' 'principal Codex Claude' '--claude-model' '--claude-model Fable' 'implement 小さい --claude-model' 'implement --claude-model fable' 'implement --claude-model Fable-5' 'implement --claude-model Fable2' 'implement --claude-model --allow-near' 'implement --claude-model Fable extra' 'fix 小さい --claude-model Fable' 'principal Claude Codex --claude-model Fable' 'implement --claude-model Fable --claude-model' 'implement --claude-limit-until' 'implement --claude-limit-until 2026-10-28' 'implement --claude-limit-until 2026-10-28T00:00:00' 'implement --claude-limit-until x --claude-model Fable' 'fix 小さい --claude-limit-until 2026-10-28T00:00:00Z' 'implement --claude-limit-until --allow-near'; do
	status=0
	PATH="$test_dir/bin" /bin/bash "$script" $args >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ "$status" == 1 && ! -s "$test_dir/out" && -s "$test_dir/err" ]]
done
for implemented in '' claude codex; do
	status=0
	PATH="$test_dir/bin" /bin/bash "$script" principal "$implemented" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ "$status" == 1 && ! -s "$test_dir/out" && -s "$test_dir/err" ]]
done
mv "$test_dir/bin/jq" "$test_dir/bin/jq.off"
status=0
PATH="$test_dir/bin" /bin/bash "$script" fix >"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ "$status" == 1 && ! -s "$test_dir/out" ]]
grep -qx 'jq が見つからない' "$test_dir/err"
echo 'PASS 使い方: 不正な引数と jq 欠落は標準エラーと終了コード 1'
