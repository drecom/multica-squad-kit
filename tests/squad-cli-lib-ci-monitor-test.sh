#!/usr/bin/env bash
# リーダーの指示の行と、リーダー・見張り役の検証を agent-get のスタブで確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/cli-lib-ci-monitor.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
source "$root/common/monitor/squad-cli-lib"

fixture="$root/tests/fixtures/cli/agent-get.json"
squad=$(jq -c '.[0][0] + {id: "squad-a", name: "DEMO-MEMBERA", leader_id: "leader-a", creator_id: "owner-a"}' \
	"$root/tests/fixtures/cli/squad-list.json")
monitor_id=Monitor-1
id_line='CI の見張り（`squad-pr-watch ci` の ID）: '
absent_line='CI の見張りは置かない。'
values=$'## このプロジェクトの値\n- ci-monitor の ID: '

mkdir "$test_dir/bin"
export CI_MONITOR_TEST_DIR=$test_dir
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
dir=$CI_MONITOR_TEST_DIR
case "$*" in
'agent get leader-a --output json' | 'agent get Monitor-1 --output json')
	printf '%s\n' "$3" >>"$dir/calls"
	if [[ -f $dir/$3.json ]]; then
		cat "$dir/$3.json"
	else
		printf 'agent-get のスタブが失敗: %s\n' "$3" >&2
		exit 7
	fi ;;
version) echo 'multica fixture-version' ;;
*) exit 99 ;;
esac
STUB
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"

leader() {
	jq --arg instructions "$1" '.[0] + {id: "leader-a", owner_id: "owner-a", archived_at: null, instructions: $instructions}' \
		"$fixture" >"$test_dir/leader-a.json"
}
monitor() {
	jq --arg id "$monitor_id" '.[0] + {id: $id, name: "Demo-CI-Monitor-MemberA", owner_id: "owner-a", archived_at: null} | '"$1" \
		"$fixture" >"$test_dir/$monitor_id.json"
}

check() {
	local label=$1 expected_status=$2 expected_output=$3 expected_calls=$4 status=0
	: >"$test_dir/expected"
	[[ -z $expected_output ]] || printf '%s\n' "$expected_output" >"$test_dir/expected"
	: >"$test_dir/calls"
	squad_cli_read_ci_monitor "${5-$squad}" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	if [[ $status != "$expected_status" || $(<"$test_dir/calls") != "$expected_calls" ]] ||
		! cmp -s "$test_dir/expected" "$test_dir/out"; then
		printf '失敗: %s（終了 %s、期待 %s）\n' "$label" "$status" "$expected_status" >&2
		cat "$test_dir/out" "$test_dir/err" "$test_dir/calls" >&2
		exit 1
	fi
	if [[ $status == 1 ]]; then
		[[ -s $test_dir/err ]]
	else
		[[ ! -s $test_dir/err ]]
	fi
	printf 'PASS CI monitor: %s\n' "$label"
}

undecided() {
	check "$1" 3 "CI の見張り役を決められない（$2）" "${3-leader-a}"
}

monitor_calls=$'leader-a\n'"$monitor_id"
monitor '.'
leader "$id_line$monitor_id"$'\n\n'"$values$monitor_id"
check 'ID の行と値の行が一致する' 0 "$monitor_id" "$monitor_calls"
leader "$id_line$monitor_id"
check '値の行がなくても ID の行があれば読める' 0 "$monitor_id" "$monitor_calls"
leader "$absent_line"
check '置かない行は見張り役を読まず、標準出力が空' 0 '' leader-a

leader $'\t'"$id_line$monitor_id"$'\n> '"$absent_line"$'\n'"$values$monitor_id"
undecided '先頭が列 0 でない行と値の行だけでは決めない' 'リーダーの指示に行がない'
leader "$absent_line "
undecided '置かない行に余分な文字がある' 'リーダーの指示に行がない'
leader "$id_line$monitor_id"$'\n'"$id_line$monitor_id"
undecided 'ID の行が 2 つ' 'リーダーの指示の行が 2 つ以上'
leader "$absent_line"$'\n'"$absent_line"
undecided '置かない行が 2 つ' 'リーダーの指示の行が 2 つ以上'
leader "$id_line$monitor_id"$'\n'"$absent_line"
undecided 'ID の行と置かない行が並ぶ' 'リーダーの指示の行が 2 つ以上'
for invalid_id in '' 'Monitor 1' 'Monitor_1' " $monitor_id" "$monitor_id "; do
	leader "$id_line$invalid_id"
	undecided "ID の形が合わない [$invalid_id]" 'ID の形が違う'
done
leader "$id_line$monitor_id"$'\n'"$values$monitor_id"$'\n- ci-monitor の ID: other'
undecided '値の行の中に異なる ID がある' '値の行と食い違う'
leader "$absent_line"$'\n'"$values$monitor_id"
undecided '置かない行と値の行が並ぶ' '値の行と食い違う'
leader "$id_line$monitor_id"$'\n## 別の見出し\n- ci-monitor の ID: other'
check 'このプロジェクトの値の外にある値の行は使わない' 0 "$monitor_id" "$monitor_calls"

leader "$id_line$monitor_id"
monitor '.archived_at = "2026-11-10T23:51:01Z"'
undecided '見張り役がアーカイブ済み' '見張り役がアーカイブ済み' "$monitor_calls"
for name in other-ci-monitor-membera demo-ci-monitor-other demo-usage-monitor-membera; do
	monitor ".name = \"$name\""
	undecided "見張り役の名前が合わない [$name]" '見張り役の名前が合わない' "$monitor_calls"
done
monitor '.owner_id = "other-owner"'
undecided '見張り役の所有者が合わない' '所有者が合わない' "$monitor_calls"
for filter in 'del(.owner_id)' '.owner_id = 1'; do
	monitor "$filter"
	check "見張り役の欄の検証に失敗 [$filter]" 1 '' "$monitor_calls"
done
mv "$test_dir/$monitor_id.json" "$test_dir/monitor.backup"
check '見張り役の CLI の読み取りに失敗' 1 '' "$monitor_calls"

jq '.archived_at = "2026-11-10T23:51:01Z"' "$test_dir/leader-a.json" >"$test_dir/archived"
mv "$test_dir/archived" "$test_dir/leader-a.json"
undecided 'リーダーがアーカイブ済み' 'リーダーがアーカイブ済み'
leader "$absent_line"
jq '.owner_id = "other-owner"' "$test_dir/leader-a.json" >"$test_dir/other-owner"
mv "$test_dir/other-owner" "$test_dir/leader-a.json"
undecided 'リーダーの所有者が合わない' '所有者が合わない'
jq 'del(.instructions)' "$test_dir/leader-a.json" >"$test_dir/no-instructions"
mv "$test_dir/no-instructions" "$test_dir/leader-a.json"
check 'リーダーの欄の検証に失敗' 1 '' leader-a
mv "$test_dir/leader-a.json" "$test_dir/leader.backup"
check 'リーダーの CLI の読み取りに失敗' 1 '' leader-a
check 'スクワッドの欄の検証に失敗' 1 '' '' "$(jq 'del(.creator_id)' <<<"$squad")"
