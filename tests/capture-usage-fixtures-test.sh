#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/capture-usage.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
secret='mock-private-token-DO-NOT-PRINT'
captured=$root/tests/fixtures/cli/USAGE-CAPTURE.json

mkdir -p "$test_dir/bin" "$test_dir/resp"
for tool in codex claude; do
	cat >"$test_dir/bin/$tool" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ "$*" == --version ]]
jq -r --arg tool "$(basename "$0")" '.versions[$tool]' "$USAGE_CAPTURE_ROOT/tests/fixtures/cli/USAGE-CAPTURE.json"
MOCK
	chmod +x "$test_dir/bin/$tool"
done
export USAGE_CAPTURE_ROOT=$root
jq -c '.[0]' "$root/tests/fixtures/cli/codex-rate-limits.json" >"$test_dir/resp/codex-rate-limits.json"

capture() {
	local status=0
	rm -rf "$test_dir/out"
	PATH="$test_dir/bin:$PATH" python3 "$root/tests/capture-usage-fixtures.py" \
		--response-dir "$test_dir/resp" --output-dir "$test_dir/out" >"$test_dir/stdout" 2>"$test_dir/stderr" || status=$?
	if [[ "$status" != "$1" ]]; then
		echo "FAIL capture: status=$status (expected $1)" >&2
		cat "$test_dir/stdout" "$test_dir/stderr" >&2
		return 1
	fi
	if grep -Fqr "$secret" "$test_dir/stdout" "$test_dir/stderr" "$test_dir/out" 2>/dev/null; then
		echo 'FAIL capture: 秘密の文字列が出力・標準エラー・見本に残った' >&2
		return 1
	fi
}
system_rows() {
	jq -cn --arg secret "$secret" '
		{type: "system", subtype: "init", cwd: $secret, original_cwd: $secret, session_id: $secret, skills: [$secret],
			plugins: [{name: $secret, path: $secret}], usage_report: {private: $secret}},
		{type: "system", subtype: "hook_response", output: $secret, stdout: $secret, usage_report: null}'
}
result_row() {
	jq -cn --arg secret "$secret" --arg text "$1" '{type: "result", subtype: $secret, is_error: false, result: $text,
		session_id: $secret, total_cost_usd: 0, usage: {private: $secret}, uuid: $secret}'
}

report=$(jq -cn --arg secret "$secret" '{type: "assistant", message: {content: $secret}, usage_report: {
	extra: $secret, rate_limits: {extra: $secret, limits: [
		{kind: "session", percent: 40, resets_at: "2100-01-01T00:20:00+00:00", group: $secret},
		{kind: "weekly_all", percent: 50, resets_at: "2100-01-07T00:00:00+00:00", note: $secret},
		{kind: "weekly_scoped", percent: 60, resets_at: "2100-01-07T00:30:00+00:00", group: $secret,
			scope: {extra: $secret, model: {display_name: "Private Model 9", id: $secret}}},
		{kind: "future_kind", percent: 1, label: $secret}]}}}')
display=$'\nCurrent session: 40% used · resets Jan 1 at 12:20am (UTC) · '"$secret"$'\nCurrent week (all models): 50% used · day 6 of 7 · extra · resets Jan 7 at 12am (UTC)\nCurrent week (Private Model 9): 60% used · resets Jan 7 at 12:30am (UTC)\n'"$secret"$'\nResets elsewhere: '"$secret"
{ system_rows; printf '%s\n' "$report"; result_row "$display"; } >"$test_dir/resp/claude-usage.jsonl"
capture 0
jq -n '[[
	{type: "assistant", usage_report: {rate_limits: {limits: [
		{kind: "session", percent: 40, resets_at: "2100-01-01T01:00:00+00:00"},
		{kind: "weekly_all", percent: 50, resets_at: "2100-01-07T00:00:00+00:00"},
		{kind: "weekly_scoped", percent: 60, resets_at: "2100-01-07T01:00:00+00:00",
			scope: {model: {display_name: "fixture-model-1"}}}]}}},
	{type: "result", subtype: "success", is_error: false, result:
		"Current session: 40% used · resets Jan 1 at 1am (UTC)\nCurrent week (all models): 50% used · day 1 of 7 · resets Jan 7 at 12am (UTC)\nCurrent week (fixture-model-1): 60% used · resets Jan 7 at 1am (UTC)"}]]' \
	>"$test_dir/expected.json"
cmp "$test_dir/expected.json" "$test_dir/out/claude-usage.json"
cmp "$root/tests/fixtures/cli/codex-rate-limits.json" "$test_dir/out/codex-rate-limits.json"
jq -e --slurpfile before "$captured" '.versions == $before[0].versions and .sources == $before[0].sources
	and .coverage["claude-usage"] == [{name: "usage_report", count: 1}, {name: "display", count: 1}]' \
	"$test_dir/out/USAGE-CAPTURE.json" >/dev/null
echo 'PASS 採取: system 行・秘密の欄・未知の枠・余分な文字を落とし、検証した値だけで見本を作る'

{ system_rows; result_row $'\nCurrent week (all models): 50% used · day 6 of 7\nCurrent week (Private Model 9): 70% used'; } \
	>"$test_dir/resp/claude-usage.jsonl"
capture 0
jq -n '[[{type: "result", subtype: "success", is_error: false, result:
	"Current week (all models): 50% used · day 1 of 7\nCurrent week (fixture-model-1): 70% used"}]]' >"$test_dir/expected.json"
cmp "$test_dir/expected.json" "$test_dir/out/claude-usage.json"
jq -e '.coverage["claude-usage"] == [{name: "usage_report", count: 0}, {name: "display", count: 1}]' \
	"$test_dir/out/USAGE-CAPTURE.json" >/dev/null
echo 'PASS 採取: usage_report のない応答は表示だけの見本にし、数を 0 と記録する'

for failure in display_text error no_week two_reports no_time not_json; do
	case "$failure" in
	display_text) { system_rows; result_row "Current week (all models): 50% used · resets 不明 $secret"; } ;;
	error) { system_rows; jq -cn --arg secret "$secret" '{type: "result", subtype: "error", is_error: true, result: $secret}'; } ;;
	no_week) { system_rows; result_row "Current session: 50% used"; } ;;
	two_reports) { system_rows; printf '%s\n%s\n' "$report" "$report"; result_row "$display"; } ;;
	no_time) { system_rows; result_row "Current week (all models): 90% used · $secret"; } ;;
	not_json) { printf '%s\n' "$secret"; } ;;
	esac >"$test_dir/resp/claude-usage.jsonl"
	capture 1
	[[ $(cat "$test_dir/stderr") == 'Claude の使用量の応答を読めなかった' ]] || {
		echo "FAIL capture: 固定の文言でない: $failure" >&2
		cat "$test_dir/stderr" >&2
		exit 1
	}
	[[ ! -e "$test_dir/out" ]] || { echo "FAIL capture: 読めない応答で見本を書いた: $failure" >&2; exit 1; }
done
echo 'PASS 採取: 読めない応答は固定の文言で止まり、見本を書かない'
