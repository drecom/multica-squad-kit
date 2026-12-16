#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
export USAGE_FIXTURE_NOW=$(date '+%s')
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/usage-read-test.XXXXXX")
source "$root/tests/arg-limit-lib.sh"
trap 'arg_limit_finish $? "$test_dir"' EXIT
export USAGE_FIXTURE_ROOT=$root
script=$root/common/monitor/squad-usage-read
source "$script"
export TZ=UTC

now=1793059200
assert_reset() {
	local actual
	actual=$(epoch_rfc3339 "$(claude_reset_epoch "$1" "$2")")
	[[ "$actual" == "$3" ]] || { echo "FAIL reset: $1 -> $actual (expected $3)" >&2; exit 1; }
}
assert_reset 'Oct 31 at 4:59am (Asia/Tokyo)' "$now" '2026-10-30T19:59:00+00:00'
assert_reset 'Oct 31 at 5am (Asia/Tokyo)' "$now" '2026-10-30T20:00:00+00:00'
assert_reset '12:29pm (Asia/Tokyo)' "$now" '2026-10-27T03:29:00+00:00'
assert_reset '5am (Asia/Tokyo)' "$now" '2026-10-27T20:00:00+00:00'
assert_reset '12am (UTC)' "$now" '2026-10-27T00:00:00+00:00'
year_end=1798718400
assert_reset 'Jan 2 at 5am (Asia/Tokyo)' "$year_end" '2027-01-01T20:00:00+00:00'
assert_reset '1am (UTC)' "$year_end" '2027-01-01T01:00:00+00:00'
for reset in '読めない' 'Oct 31 at 25:00pm (Asia/Tokyo)' 'Oct 31 at 5:99am (UTC)'; do
	if claude_reset_epoch "$reset" "$now" >/dev/null 2>&1; then
		echo "FAIL reset: 読めない表示を受け入れた: $reset" >&2
		exit 1
	fi
done
echo 'PASS reset: 分の有無・時間帯・今日と明日・年越し・不正な表示'
[[ $(TZ=Asia/Tokyo epoch_rfc3339 "$now") == '2026-10-27T09:00:00+09:00' ]]
[[ $(TZ=UTC usage_epoch_format "$now" '%m/%d %H:%M') == '10/27 00:00' ]]
[[ $(TZ=Asia/Tokyo usage_epoch_format "$now" '%m/%d %H:%M') == '10/27 09:00' ]]
echo 'PASS time zone: ホストの UTC と Asia/Tokyo の表示は同じ秒数を表す'

mkdir -p "$test_dir/bin"
for cmd in python3 bash sed mktemp cat rm grep seq head dirname mkdir; do
	ln -s "$(command -v "$cmd")" "$test_dir/bin/$cmd"
done
install_arg_limit_jq "$test_dir/bin" "$test_dir/rejected-calls"
cat >"$test_dir/bin/date" <<'MOCK'
#!/bin/bash
[[ "$*" == '+%s' ]] || exit 99
echo "$USAGE_FIXTURE_NOW"
MOCK
chmod +x "$test_dir/bin/date"
cat >"$test_dir/bin/claude" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ "$*" == '-p /usage --output-format stream-json --verbose' ]]
python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "$USAGE_TEST_DIR" claude - emit claude-usage "$USAGE_TEST_DIR/claude.json" -- "$@"
cat "$USAGE_TEST_DIR/claude.stderr" >&2
exit "$(cat "$USAGE_TEST_DIR/claude.status")"
MOCK
cat >"$test_dir/bin/codex" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [[ "$*" == --version ]]; then
	jq -r '.versions.codex' "$USAGE_FIXTURE_ROOT/tests/fixtures/cli/USAGE-CAPTURE.json"
	exit 0
fi
[[ "$*" == app-server ]]
stub_args=("$@")
stub() { recorded=1; python3 "$USAGE_FIXTURE_ROOT/tests/cli-stub.py" usage "$USAGE_TEST_DIR" codex - "$@" -- ${stub_args[@]+"${stub_args[@]}"}; }
recorded=
trap '[[ -n $recorded ]] || stub record' EXIT
cat "$USAGE_TEST_DIR/codex.stderr" >&2
for _ in 1 2 3; do IFS= read -r request; done
[[ "$request" == '{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read"}' ]]
if [[ -f "$USAGE_TEST_DIR/codex-defect.json" ]]; then
	jq -cn --slurpfile result "$USAGE_TEST_DIR/codex-defect.json" '{id:2,result:$result[0]}'
else
	stub emit codex-rate-limits "$USAGE_TEST_DIR/codex.jsonl"
fi
cat >/dev/null
MOCK
cat >"$test_dir/bin/sleep" <<'MOCK'
#!/bin/bash
/bin/sleep 0.01
MOCK
cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
echo called >"$USAGE_TEST_DIR/multica-called"
exit 99
MOCK
chmod +x "$test_dir/bin/claude" "$test_dir/bin/codex" "$test_dir/bin/sleep" "$test_dir/bin/multica"
export USAGE_TEST_DIR=$test_dir
future_epoch=$(( (USAGE_FIXTURE_NOW / 60 + 2880) * 60 ))
resets_at=$(epoch_rfc3339 "$future_epoch")

fixtures() {
	echo 0 >"$test_dir/claude.status"
	: >"$test_dir/claude.stderr"
	: >"$test_dir/codex.stderr"
	jq -cn --argjson epoch "$future_epoch" '{slots: [{kind: "session", percent: 20, epoch: $epoch},
		{kind: "weekly_all", percent: 27, epoch: $epoch},
		{kind: "weekly_scoped", percent: 99, epoch: $epoch, model: "Fable"}]}' >"$test_dir/claude.json"
	jq -cn --argjson epoch "$future_epoch" '{id: 2, result: {ordinaryUsageAllowed: true,
		rateLimitsByLimitId: {codex: {primary: {windowDurationMins: 300, usedPercent: 91, resetsAt: $epoch},
		secondary: {windowDurationMins: 10080, usedPercent: 28.9, resetsAt: $epoch}}}}}' >"$test_dir/codex.jsonl"
}
run_read() {
	local status=0
	(cd "$test_dir"; PATH="$test_dir/bin" USAGE_CHECK_STATE="$test_dir/state.json" /bin/bash "$script") \
		>"$test_dir/out.json" 2>"$test_dir/err" || status=$?
	if [[ "$status" != "$1" ]]; then
		echo "FAIL read: status=$status (expected $1)" >&2
		cat "$test_dir/out.json" "$test_dir/err" >&2
		return 1
	fi
	if [[ -s "$test_dir/err" ]]; then
		echo 'FAIL read: 予期しない標準エラー' >&2
		cat "$test_dir/err" >&2
		return 1
	fi
	test ! -e "$test_dir/state.json"
	test ! -e "$test_dir/multica-called"
	jq -se --argjson now "$USAGE_FIXTURE_NOW" '(.[0].read_at | sub("\\+00:00$"; "Z") | fromdateiso8601) as $read
		| length == 1 and $read == $now' "$test_dir/out.json" >/dev/null
}
assert_error() {
	jq -e --arg tool "$1" --arg reason "$2" '.[$tool].error == $reason' "$test_dir/out.json" >/dev/null
}
fixtures
real_now=$USAGE_FIXTURE_NOW
claude_limits='.[0][0].usage_report.rate_limits.limits'
USAGE_FIXTURE_NOW=$(jq -r "[$claude_limits[].resets_at | sub(\"\\\\+00:00$\"; \"Z\") | fromdateiso8601] | min - 3600" "$root/tests/fixtures/cli/claude-usage.json")
jq -c '.[0][]' "$root/tests/fixtures/cli/claude-usage.json" >"$test_dir/claude.json"
jq -c '.[0] | {id:2,result:.}' "$root/tests/fixtures/cli/codex-rate-limits.json" >"$test_dir/codex.jsonl"
run_read 0
jq -e --slurpfile fixture "$root/tests/fixtures/cli/claude-usage.json" '
	($fixture[0][0][0].usage_report.rate_limits.limits | map({key: .kind, value: .}) | map(select(.key != "weekly_scoped")) | from_entries) as $limits
	| ($fixture[0][0][0].usage_report.rate_limits.limits | map(select(.kind == "weekly_scoped")
		| {key: .scope.model.display_name, value: {used_percent: .percent, resets_at: .resets_at}}) | from_entries) as $models
	| .claude == {week: {used_percent: $limits.weekly_all.percent, resets_at: $limits.weekly_all.resets_at},
		session: {used_percent: $limits.session.percent, resets_at: $limits.session.resets_at}, models: $models}
	and ($models | keys) == ["fixture-model-1"]' "$test_dir/out.json" >/dev/null
USAGE_FIXTURE_NOW=$real_now
echo 'PASS 実物: 匿名化した CLI の見本の JSONL をそのまま読み、構造の値とリセット時刻を返す'

fixtures
run_read 0
jq -e --arg resets "$resets_at" '.claude == {week: {used_percent: 27, resets_at: $resets},
	session: {used_percent: 20, resets_at: $resets}, models: {Fable: {used_percent: 99, resets_at: $resets}}}
	and .codex == {week: {used_percent: 28, resets_at: $resets}, allowed: true}' "$test_dir/out.json" >/dev/null
echo 'PASS JSON: 値・リセット時刻・読んだ時刻、週の選択・切り捨て、状態と Multica に触れない'

jq -c '.slots |= map(if .kind == "weekly_all" then .percent = 31 else . end)' "$test_dir/claude.json" >"$test_dir/changed"
mv "$test_dir/changed" "$test_dir/claude.json"
jq '.result.rateLimitsByLimitId.codex.secondary.usedPercent = 32' "$test_dir/codex.jsonl" >"$test_dir/changed"
mv "$test_dir/changed" "$test_dir/codex.jsonl"
run_read 0
jq -e '.claude.week.used_percent == 31 and .codex.week.used_percent == 32' "$test_dir/out.json" >/dev/null
echo 'PASS fresh: 呼ぶたびに両方を読み直し、前の値を返さない'

fixtures
jq -c '.slots |= map(select(.kind != "session"))' "$test_dir/claude.json" >"$test_dir/changed"
mv "$test_dir/changed" "$test_dir/claude.json"
run_read 0
jq -e '.claude.session == null and .claude.week.used_percent == 27' "$test_dir/out.json" >/dev/null
echo 'PASS Claude: 応答から消えた session は null'

for variant in no_limits limits_object element_not_object kind_not_string percent_string percent_bool percent_negative \
	resets_unreadable resets_naive null_report non_object non_assistant two_reports null_and_valid same_key_twice; do
	fixtures
	jq -cn --arg variant "$variant" --argjson epoch "$future_epoch" '{slots: [{kind: "weekly_all", percent: 27, epoch: $epoch}], break: $variant}' >"$test_dir/claude.json"
	run_read 1
	assert_error claude 'claude の応答の形を読めなかった'
	jq -e '.codex.week.used_percent == 28 and (.claude | keys) == ["error"]' "$test_dir/out.json" >/dev/null
done
echo 'PASS Claude 構造: limits の欠落・データ型の違い・負の値・読めない時刻、usage_report の null・2 行・assistant 以外・同じ欄 2 回は形の失敗'

for model in 'all models' 'All Models' '-Fable' 'Fable (x)' 'Fable
x' 'Fable/4' 'ＦａｂＬｅ' 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; do
	fixtures
	jq -cn --arg model "$model" --argjson epoch "$future_epoch" '{slots: [{kind: "weekly_all", percent: 27, epoch: $epoch},
		{kind: "weekly_scoped", percent: 10, epoch: $epoch, model: $model}]}' >"$test_dir/claude.json"
	run_read 1
	assert_error claude 'claude の応答の形を読めなかった'
done
fixtures
jq -cn --argjson epoch "$future_epoch" '{slots: [{kind: "weekly_all", percent: 27, epoch: $epoch},
	{kind: "weekly_scoped", percent: 10, epoch: $epoch, model: "Fable 4.5+_x-y"}, {kind: "weekly_scoped", percent: 11, epoch: $epoch, model: "Fable 4.5+_x-y"}]}' >"$test_dir/claude.json"
run_read 1
assert_error claude 'claude の応答に同じ枠が 2 つある'
fixtures
jq -cn --argjson epoch "$future_epoch" '{slots: [{kind: "weekly_all", percent: 27, epoch: $epoch},
	{kind: "weekly_scoped", percent: 10, epoch: $epoch, model: "Fable 4.5+_x-y"}, {kind: "weekly_scoped", percent: 11, epoch: $epoch, model: "Other"}]}' >"$test_dir/claude.json"
run_read 0
jq -e --arg resets "$resets_at" '.claude.week.used_percent == 27 and .claude.models == {
	"Fable 4.5+_x-y": {used_percent: 10, resets_at: $resets}, Other: {used_percent: 11, resets_at: $resets}}' "$test_dir/out.json" >/dev/null
echo 'PASS Claude 名前: 範囲外・all models・長すぎる表示名は形の失敗、同じ名前の枠は重複の失敗、条件に合う別の名前は読める'

real_now=$USAGE_FIXTURE_NOW
real_future=$future_epoch
USAGE_FIXTURE_NOW=1793102400
future_epoch=$((USAGE_FIXTURE_NOW + 172800))
clock_text() { LC_ALL=C usage_epoch_format "$1" '%I:%M%p' | sed -e 's/^0//' -e 's/AM$/am/' -e 's/PM$/pm/'; }
reset_case() {
	local display=$1 percent=$2 offset=$3 expected=$4 slot
	fixtures
	if [[ "$display" == dateless ]]; then
		slot=$(jq -cn --argjson percent "$percent" --arg text "$(clock_text $((USAGE_FIXTURE_NOW + offset))) (UTC)" '{percent: $percent, text: $text}')
		display=old
	else
		slot=$(jq -cn --argjson percent "$percent" --argjson epoch $((USAGE_FIXTURE_NOW + offset)) '{percent: $percent, epoch: $epoch}')
	fi
	jq -cn --argjson slot "$slot" --argjson epoch "$future_epoch" --arg display "$display" '{slots: [{kind: "session", percent: 20, epoch: $epoch},
		({kind: "weekly_all"} + $slot)]} + (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
	if [[ "$expected" == fail ]]; then
		run_read 1
		assert_error claude 'claude の 80% 以上の枠にリセット時刻がない'
		return
	fi
	run_read 0
	jq -e --argjson percent "${expected%%:*}" --argjson resets "$(jq -cn --arg value "${expected#*:}" 'if $value == "null" then null else $value end')" \
		'.claude.week == {used_percent: $percent, resets_at: $resets}' "$test_dir/out.json" >/dev/null || {
		echo "FAIL reset-done: $display $percent $offset $expected" >&2; cat "$test_dir/out.json" >&2; exit 1; }
	jq -e '.claude.session.used_percent == 20 and .codex.week.used_percent == 28' "$test_dir/out.json" >/dev/null
}
for display in structure old new dateless; do
	reset_case "$display" 90 -300 '0:null'
done
reset_case structure 90 0 '0:null'
reset_case structure 90 -599 '0:null'
reset_case structure 50 -600 '50:null'
reset_case structure 90 -600 fail
reset_case old 50 -900 '50:null'
reset_case new 90 -900 fail
reset_case old 90 -3600 fail
reset_case dateless 90 -900 "90:$(epoch_rfc3339 $((USAGE_FIXTURE_NOW - 900 + 86400)))"
reset_case dateless 50 -900 "50:$(epoch_rfc3339 $((USAGE_FIXTURE_NOW - 900 + 86400)))"
USAGE_FIXTURE_NOW=$real_now
future_epoch=$real_future
echo 'PASS Claude リセット済み: 構造・日付のある表示・日付のない表示で、過ぎた幅が 600 秒以内は 0% と時刻なし、600 秒より前は時刻なしで 80% 以上は失敗、日付のない時刻は翌日へ送る'

soon_epoch=$(( (USAGE_FIXTURE_NOW / 60 + 120) * 60 ))
soon_at=$(epoch_rfc3339 "$soon_epoch")
no_models='{}'
expected_of() {
	jq -cn --argjson week "$1" --argjson session "$2" --argjson models "${3:-$no_models}" --arg week_at "$resets_at" --arg session_at "$soon_at" \
		'{week: {used_percent: $week, resets_at: $week_at}, session: (if $session == null then null else {used_percent: $session, resets_at: (if $session == 0 then null else $session_at end)} end), models: $models}'
}
display_case() {
	local label=$1 slots=$2 expected=$3 display
	for display in structure old new; do
		fixtures
		jq -cn --argjson slots "$slots" --arg display "$display" '{slots: $slots} + (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
		run_read 0
		jq -e --argjson expected "$expected" '.claude == $expected' "$test_dir/out.json" >/dev/null || {
			echo "FAIL 表示の違い: $label $display" >&2; cat "$test_dir/out.json" >&2; exit 1; }
	done
}
display_failure() {
	local label=$1 slots=$2 reason=$3 display
	for display in structure old new; do
		fixtures
		jq -cn --argjson slots "$slots" --arg display "$display" '{slots: $slots} + (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
		run_read 1
		assert_error claude "$reason" || { echo "FAIL 表示の違い: $label $display" >&2; exit 1; }
	done
}
week_at=$(jq -cn --argjson epoch "$future_epoch" '{kind: "weekly_all", epoch: $epoch}')
session_at=$(jq -cn --argjson epoch "$soon_epoch" '{kind: "session", epoch: $epoch}')
slots_of() { jq -cn --argjson week "$week_at" --argjson session "$session_at" "$1"; }
display_case 'すべて 80% 未満' "$(slots_of '[($session + {percent: 10}), ($week + {percent: 20})]')" \
	"$(expected_of 20 10)"
display_case '5 時間の枠なし' "$(slots_of '[($week + {percent: 20})]')" \
	"$(expected_of 20 null)"
display_case '週が 80% 以上' "$(slots_of '[($session + {percent: 10}), ($week + {percent: 85})]')" \
	"$(expected_of 85 10)"
display_case '5 時間が 80% 以上' "$(slots_of '[($session + {percent: 90}), ($week + {percent: 20})]')" \
	"$(expected_of 20 90)"
display_case '5 時間が 0% で時刻なし' "$(slots_of '[{kind: "session", percent: 0}, ($week + {percent: 20})]')" \
	"$(expected_of 20 0)"
scoped_at=$(jq -cn --argjson epoch "$future_epoch" '{kind: "weekly_scoped", model: "Fable", epoch: $epoch}')
scoped_slots() { jq -cn --argjson week "$week_at" --argjson session "$session_at" --argjson scoped "$scoped_at" "$1"; }
display_case 'モデル別の週が 80% 以上' "$(scoped_slots '[($session + {percent: 10}), ($week + {percent: 20}), ($scoped + {percent: 85})]')" \
	"$(expected_of 20 10 "$(jq -cn --arg at "$resets_at" '{Fable: {used_percent: 85, resets_at: $at}}')")"
display_case 'モデル別の週が 80% 未満で時刻なし' "$(scoped_slots '[($week + {percent: 20}), {kind: "weekly_scoped", model: "Fable", percent: 30}]')" \
	"$(expected_of 20 null '{"Fable": {"used_percent": 30, "resets_at": null}}')"
display_case 'モデル別の週が 2 つ' "$(scoped_slots '[($week + {percent: 20}), ($scoped + {percent: 85}), ($scoped + {model: "Opus", percent: 5})]')" \
	"$(expected_of 20 null "$(jq -cn --arg at "$resets_at" '{Fable: {used_percent: 85, resets_at: $at}, Opus: {used_percent: 5, resets_at: $at}}')")"
display_failure 'モデル別の週が 80% 以上で時刻なし' "$(scoped_slots '[($week + {percent: 20}), {kind: "weekly_scoped", model: "Fable", percent: 85}]')" 'claude の 80% 以上の枠にリセット時刻がない'
display_failure '80% 以上で時刻なし（5 時間）' "$(slots_of '[{kind: "session", percent: 90}, ($week + {percent: 20})]')" 'claude の 80% 以上の枠にリセット時刻がない'
display_failure '80% 以上で時刻なし（週）' "$(slots_of '[($session + {percent: 10}), {kind: "weekly_all", percent: 85}]')" 'claude の 80% 以上の枠にリセット時刻がない'
display_failure '同じ週の枠が時刻なし 85% と時刻つき 90%' "$(slots_of '[($session + {percent: 10}), {kind: "weekly_all", percent: 85}, ($week + {percent: 90})]')" 'claude の応答に同じ枠が 2 つある'
echo 'PASS Claude 表示: 構造の応答がなくても、旧・新の表示から同じ値を読む。5 時間の枠なし・80% 以上・時刻なしの 0%、時刻なしの 80% 以上と同じ週の枠 2 つは失敗'

for failure in exit is_error no_rows reset duplicate no_week no_time shape; do
	fixtures
	case "$failure" in
	exit) echo 1 >"$test_dir/claude.status"; reason='claude の使用率の問い合わせに失敗した' ;;
	is_error) echo '{"is_error":true,"result":"ログインが必要"}' >"$test_dir/claude.json"; reason='claude がエラー応答を返した' ;;
	no_rows) echo '{"is_error":false,"result":"使用率なし"}' >"$test_dir/claude.json"; reason='claude の表示から使用率を読めなかった' ;;
	reset) echo '{"is_error":false,"result":"Current week (all models): 20% used · resets 不明"}' >"$test_dir/claude.json"; reason='claude のリセットの時刻を読めなかった' ;;
	duplicate) echo '{"slots":[{"kind":"session","percent":1},{"kind":"session","percent":2},{"kind":"weekly_all","percent":3}]}' >"$test_dir/claude.json"
		reason='claude の応答に同じ枠が 2 つある' ;;
	no_week) echo '{"slots":[{"kind":"session","percent":1}]}' >"$test_dir/claude.json"; reason='claude の応答に全モデルの週の枠がない' ;;
	no_time) echo '{"slots":[{"kind":"weekly_all","percent":80}]}' >"$test_dir/claude.json"; reason='claude の 80% 以上の枠にリセット時刻がない' ;;
	shape) echo '{"slots":[{"kind":"weekly_all","percent":3}],"break":"limits_object"}' >"$test_dir/claude.json"; reason='claude の応答の形を読めなかった' ;;
	esac
	run_read 1
	assert_error claude "$reason"
	jq -e '.codex.week.used_percent == 28 and (.claude | keys) == ["error"]' "$test_dir/out.json" >/dev/null
done
echo 'PASS Claude error: コマンド失敗・エラー応答・使用率なし・時刻不明・同じ枠・週の枠なし・時刻のない 80% 以上・形の不正でも Codex は返す'

for failure in no_response error no_week; do
	fixtures
	case "$failure" in
	no_response) : >"$test_dir/codex.jsonl"; reason='codex から使用量の応答がなかった' ;;
	error) echo '{"id":2,"error":{"message":"ログインが必要"}}' >"$test_dir/codex.jsonl"; reason='codex がエラー応答を返した' ;;
	no_week) echo '{"id":2,"result":{"rateLimitsByLimitId":{},"ordinaryUsageAllowed":true}}' >"$test_dir/codex.jsonl"; reason='codex の応答に週の枠がない' ;;
	esac
	run_read 1
	assert_error codex "$reason"
	jq -e '.claude.week.used_percent == 27 and (.codex | keys) == ["error"]' "$test_dir/out.json" >/dev/null
done
echo 'PASS Codex error: 無応答・エラー応答・週の枠なしでも Claude は返す'

fixtures
jq -c '.result.rateLimitsByLimitId += ([range(200) | {key: ("limit-\(.)-" + ("x" * 1000)), value: {
	primary: {windowDurationMins: 300, usedPercent: 10, resetsAt: 1900000000},
	secondary: {windowDurationMins: 10080, usedPercent: 20, resetsAt: 1900000000}}}] | from_entries)' \
	"$test_dir/codex.jsonl" >"$test_dir/changed"
mv "$test_dir/changed" "$test_dir/codex.jsonl"
(($(wc -c <"$test_dir/codex.jsonl") >= 140000))
run_read 0
jq -e --arg resets "$resets_at" '.codex == {week: {used_percent: 28, resets_at: $resets}, allowed: true}' "$test_dir/out.json" >/dev/null
echo 'PASS 大きい応答: 枠が多く 140,000 バイトを超える Codex の応答も、引数に載せず同じ結果を返す'

fixtures
jq '.result.ordinaryUsageAllowed = false | .result.rateLimitsByLimitId.codex |= {primary: .secondary, secondary: null}' \
	"$test_dir/codex.jsonl" >"$test_dir/changed"
mv "$test_dir/changed" "$test_dir/codex.jsonl"
run_read 0
jq -e '.codex.allowed == false and .codex.week.used_percent == 28' "$test_dir/out.json" >/dev/null
echo 'PASS Codex: primary の週と、使用率と別の利用不可の情報を返す'

fixtures
for field in ordinaryUsageAllowed rateLimitsByLimitId rateLimits.rateLimitReachedType \
	rateLimitsByLimitId.codex.primary rateLimitsByLimitId.codex.secondary \
	rateLimitsByLimitId.codex.primary.windowDurationMins rateLimitsByLimitId.codex.primary.usedPercent \
	rateLimitsByLimitId.codex.primary.resetsAt; do
	jq --arg path "$field" '.[0] | delpaths([$path | split(".")])' \
		"$root/tests/fixtures/cli/codex-rate-limits.json" >"$test_dir/codex-defect.json"
	run_read 1
	jq -e --arg field "${field##*.}" '.codex.error | contains($field)' "$test_dir/out.json" >/dev/null || {
		echo "FAIL Codex 欠落: $field" >&2; cat "$test_dir/out.json" >&2; exit 1;
	}
	jq -e '.claude.week.used_percent == 27' "$test_dir/out.json" >/dev/null
done
rm "$test_dir/codex-defect.json"
echo 'PASS Codex 欠落: 必須・条件付きの欄名を固定の理由に残し、Claude の読み取りを続ける'

for tool in claude codex; do
	fixtures
	mv "$test_dir/bin/$tool" "$test_dir/bin/$tool.off"
	run_read 1
	assert_error "$tool" "$tool が見つからない"
	mv "$test_dir/bin/$tool.off" "$test_dir/bin/$tool"
done
fixtures
echo 1 >"$test_dir/claude.status"
echo '{"id":2,"error":{"message":"Codex も失敗"}}' >"$test_dir/codex.jsonl"
run_read 1
jq -e '.claude.error != null and .codex.error == "codex がエラー応答を返した"' "$test_dir/out.json" >/dev/null
echo 'PASS unavailable: コマンド欠落と両側の失敗を JSON にする'

secret='mock-private-token-DO-NOT-PRINT'
system_row() {
	jq -cn --arg secret "$secret" '{type: "system", subtype: "init", cwd: $secret, original_cwd: $secret, session_id: $secret,
		skills: [$secret], plugins: [{name: $secret, path: $secret}], hook_output: $secret}'
}
week_text() {
	jq -cn --arg text "$1" '{type: "result", subtype: "success", is_error: false, result: $text}'
}
for failure in claude_exit claude_error claude_no_rows claude_reset claude_parse claude_duplicate claude_no_week claude_no_time claude_system codex_error codex_parse; do
	fixtures
	printf '%s\n' "$secret" >"$test_dir/claude.stderr"
	printf '%s\n' "$secret" >"$test_dir/codex.stderr"
	tool=claude
	status=1
	case "$failure" in
	claude_exit)
		echo 1 >"$test_dir/claude.status"
		{ system_row; printf '%s\n' "$secret"; } >"$test_dir/claude.json"
		reason='claude の使用率の問い合わせに失敗した' ;;
	claude_error)
		{ system_row; jq -cn --arg secret "$secret" '{type: "result", subtype: "error", is_error: true, result: $secret}'; } >"$test_dir/claude.json"
		reason='claude がエラー応答を返した' ;;
	claude_no_rows)
		{ system_row; week_text "$secret"; } >"$test_dir/claude.json"
		reason='claude の表示から使用率を読めなかった' ;;
	claude_reset)
		{ system_row; week_text "Current week (all models): 20% used · resets $secret"; } >"$test_dir/claude.json"
		reason='claude のリセットの時刻を読めなかった' ;;
	claude_parse)
		{ system_row; jq -cn --arg secret "$secret" '{type: "assistant", usage_report: {private: $secret}}'; week_text 'Current week (all models): 20% used'; } >"$test_dir/claude.json"
		reason='claude の応答の形を読めなかった' ;;
	claude_duplicate)
		jq -cn --arg secret "$secret" '{slots: [{kind: "session", percent: 1}, {kind: "session", percent: 2}, {kind: "weekly_all", percent: 3}], system: [{type: "system", cwd: $secret}]}' >"$test_dir/claude.json"
		reason='claude の応答に同じ枠が 2 つある' ;;
	claude_no_week)
		jq -cn --arg secret "$secret" '{slots: [{kind: "session", percent: 1}], system: [{type: "system", cwd: $secret}]}' >"$test_dir/claude.json"
		reason='claude の応答に全モデルの週の枠がない' ;;
	claude_no_time)
		jq -cn --arg secret "$secret" '{slots: [{kind: "weekly_all", percent: 90}], system: [{type: "system", cwd: $secret}]}' >"$test_dir/claude.json"
		reason='claude の 80% 以上の枠にリセット時刻がない' ;;
	claude_system)
		jq -cn --arg secret "$secret" --argjson epoch "$future_epoch" '{slots: [{kind: "session", percent: 20, epoch: $epoch}, {kind: "weekly_all", percent: 27, epoch: $epoch}],
			system: [{type: "system", subtype: "init", cwd: $secret, original_cwd: $secret, skills: [$secret], plugins: [$secret], hook_output: $secret}],
			result: {extra: $secret}}' >"$test_dir/claude.json"
		status=0 ;;
	codex_error)
		tool=codex
		jq -cn --arg secret "$secret" '{id: 2, error: {message: $secret}}' >"$test_dir/codex.jsonl"
		reason='codex がエラー応答を返した' ;;
	codex_parse)
		tool=codex
		jq -cn --arg secret "$secret" '{id: 2, result: {rateLimitsByLimitId: {codex: $secret}}}' >"$test_dir/codex.jsonl"
		reason='使用率の読み取りに失敗した' ;;
	esac
	run_read "$status"
	if grep -Fq "$secret" "$test_dir/out.json" "$test_dir/err"; then
		echo "FAIL private diagnostics: $failure" >&2
		exit 1
	fi
	if [[ "$status" == 0 ]]; then
		jq -e '.claude.week.used_percent == 27 and .codex.week.used_percent == 28' "$test_dir/out.json" >/dev/null
		continue
	fi
	assert_error "$tool" "$reason"
	jq -e --arg tool "$tool" 'if $tool == "claude" then .codex.week.used_percent == 28 else .claude.week.used_percent == 27 end' \
		"$test_dir/out.json" >/dev/null
done
echo 'PASS private diagnostics: system 行・result・CLI の標準エラー・応答・時刻表示・未知の解析エラーを固定文言にし、読めた結果にも出さない'

mv "$test_dir/bin/jq" "$test_dir/bin/jq.off"
if PATH="$test_dir/bin" /bin/bash "$script" >"$test_dir/out.json" 2>"$test_dir/err"; then exit 1; fi
test ! -s "$test_dir/out.json"
grep -qx 'jq が見つからない' "$test_dir/err"
echo 'PASS jq: JSON を作れないときだけ標準出力を空にして失敗する'
