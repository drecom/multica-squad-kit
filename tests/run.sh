#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [[ ${SQUAD_KIT_TEST_JOBS+x} ]]; then
	jobs=$SQUAD_KIT_TEST_JOBS
else
	jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || jobs=1
	if [[ ! $jobs =~ ^[0-9]+$ || ! $jobs =~ [1-9] ]]; then jobs=1; fi
fi
if [[ ! $jobs =~ ^[0-9]+$ || ! $jobs =~ [1-9] ]]; then
	echo 'SQUAD_KIT_TEST_JOBS は正の整数にしてください' >&2
	exit 2
fi
while [[ $jobs == 0* ]]; do jobs=${jobs#0}; done
shard=
shard_index=1 shard_count=1
if [[ ${SQUAD_KIT_TEST_SHARD+x} ]]; then
	shard=$SQUAD_KIT_TEST_SHARD
	if [[ ! $shard =~ ^([0-9]{1,6})/([0-9]{1,6})$ ]]; then
		echo 'SQUAD_KIT_TEST_SHARD は k/N の形（1 ≦ k ≦ N の正の整数、例: 2/4）にしてください' >&2
		exit 2
	fi
	shard_index=$((10#${BASH_REMATCH[1]})) shard_count=$((10#${BASH_REMATCH[2]}))
	if ((shard_index < 1 || shard_index > shard_count)); then
		echo 'SQUAD_KIT_TEST_SHARD は k/N の形（1 ≦ k ≦ N の正の整数、例: 2/4）にしてください' >&2
		exit 2
	fi
fi
if [[ ${SQUAD_KIT_TEST_TIMEOUT+x} ]]; then
	timeout_seconds=$SQUAD_KIT_TEST_TIMEOUT
else
	timeout_seconds=450
fi
if [[ ! $timeout_seconds =~ ^[0-9]+$ || ! $timeout_seconds =~ [1-9] ]]; then
	echo 'SQUAD_KIT_TEST_TIMEOUT は正の整数（秒）にしてください' >&2
	exit 2
fi
while [[ $timeout_seconds == 0* ]]; do timeout_seconds=${timeout_seconds#0}; done
export SQUAD_KIT_TEST_TIMEOUT=$timeout_seconds
default_weight=30
weights_file=tests/test-weights
if [[ ! -f $weights_file ]]; then
	printf '重みの一覧がありません: %s\n' "$weights_file" >&2
	exit 2
fi
weight_names=() weight_values=()
while IFS= read -r line || [[ -n $line ]]; do
	if [[ $line =~ ^[[:space:]]*(#|$) ]]; then continue; fi
	read -r name seconds extra <<<"$line"
	if [[ -n $extra || ! $seconds =~ ^[0-9]{1,9}$ ]]; then
		printf '重みの一覧の行が正しくありません（名前と秒を空白で区切る）: %s\n' "$line" >&2
		exit 2
	fi
	for existing in ${weight_names[@]+"${weight_names[@]}"}; do
		if [[ $existing == "$name" ]]; then
			printf '重みの一覧に同じファイルが 2 回あります: %s\n' "$name" >&2
			exit 2
		fi
	done
	if [[ ! -f $name ]]; then
		printf '重みの一覧にあるファイルがありません: %s\n' "$name" >&2
		exit 2
	fi
	weight_names+=("$name") weight_values+=("$((10#$seconds))")
done <"$weights_file"
weight_of() {
	local i
	for ((i=0; i<${#weight_names[@]}; i++)); do
		if [[ ${weight_names[$i]} == "$1" ]]; then printf '%s' "${weight_values[$i]}"; return; fi
	done
	printf '%s' "$default_weight"
}
source tests/pre-release-list.sh
load_pre_release_tests || exit $?
if [[ $# == 0 ]]; then
	excluded=(${pre_release_all[@]+"${pre_release_all[@]}"})
	if [[ $(uname -s) == Darwin ]]; then
		excluded+=(${pre_release_macos[@]+"${pre_release_macos[@]}"})
	fi
	for test in tests/*-test.sh; do
		if ! has_pre_release_file "$test" ${excluded[@]+"${excluded[@]}"}; then
			set -- "$@" "$test"
		fi
	done
	if [[ $# == 0 ]]; then
		echo '出す前のテストの一覧がすべてのテストを外しているので、実行しません' >&2
		exit 2
	fi
fi
selected=("$@")
for test in "$@"; do
	if [[ ! -f $test ]]; then
		printf 'テストのファイルがありません: %s\n' "$test" >&2
		exit 2
	fi
done
mkdir -p "$root/tmp"
run_dir=$(mktemp -d "$root/tmp/test-run.XXXXXX")
if real_python=$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null) && [[ -n $real_python && -x $real_python ]]; then
	mkdir -p "$run_dir/bin"
	ln -s "$real_python" "$run_dir/bin/python3"
	export PATH="$run_dir/bin:$PATH"
fi
worker_pid=
cleanup() {
	if [[ -n $worker_pid ]]; then
		kill -TERM -- "-$worker_pid" 2>/dev/null || kill -TERM -- "$worker_pid" 2>/dev/null || :
		kill -KILL -- "-$worker_pid" 2>/dev/null || kill -KILL -- "$worker_pid" 2>/dev/null || :
		wait "$worker_pid" 2>/dev/null || :
	fi
	for session_file in "$run_dir"/*/session; do
		[[ -f $session_file ]] || continue
		read -r session <"$session_file" || continue
		[[ $session =~ ^[0-9]+$ ]] && { python3 -I "$root/tests/stop-session.py" "$session" KILL 2>/dev/null || :; }
	done
	rm -rf -- "$run_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for test in "$@"; do
	printf '%09d\t%s\0' "$((999999999 - $(weight_of "$test")))" "$test"
done >"$run_dir/keyed"
if ! LC_ALL=C sort -z <"$run_dir/keyed" >"$run_dir/selected"; then
	echo '起こす順の並べ替えに失敗しました' >&2
	exit 1
fi
ordered=()
shard_totals=()
for ((i=0; i<shard_count; i++)); do shard_totals+=(0); done
while IFS= read -r -d '' line; do
	test=${line#*$'\t'}
	weight=$((999999999 - 10#${line%%$'\t'*}))
	target=0
	for ((i=1; i<shard_count; i++)); do
		if ((shard_totals[i] < shard_totals[target])); then target=$i; fi
	done
	shard_totals[target]=$((shard_totals[target] + weight))
	if ((target == shard_index - 1)); then ordered+=("$test"); fi
done <"$run_dir/selected"
suite_note=
if [[ -n $shard ]]; then suite_note="、シャード $shard_index/$shard_count"; fi
if [[ ${#ordered[@]} == 0 ]]; then
	printf 'PASS suite: すべてのテスト（0 本、並列 %s%s）\n' "$jobs" "$suite_note"
	exit 0
fi
serial_count=0
for ((i=0; i<${#ordered[@]}; i++)); do
	mkdir -p "$run_dir/$i/home" "$run_dir/$i/tmp"
	queue=queue
	for listed in ${pre_release_all[@]+"${pre_release_all[@]}"}; do
		if [[ ${ordered[$i]} -ef $listed ]]; then
			queue=queue-serial
			serial_count=$((serial_count + 1))
			break
		fi
	done
	printf '%s\0%s\0' "$i" "${ordered[$i]}" >>"$run_dir/$queue"
done
launch_status=0
run_queue() {
	local queue=$1 parallel=$2 stage_status=0
	[[ -f $run_dir/$queue ]] || return 0
	python3 -c 'import os, sys; os.setpgrp(); os.execvp(sys.argv[1], sys.argv[1:])' \
		xargs -0 -n 2 -P "$parallel" bash "$root/tests/run-one.sh" "$root" "$run_dir" <"$run_dir/$queue" &
	worker_pid=$!
	wait "$worker_pid" || stage_status=$?
	worker_pid=
	if [[ $stage_status != 0 ]]; then
		printf 'テストを起こす処理が失敗しました（終了コード %s）\n' "$stage_status" >&2
		if [[ $launch_status == 0 ]]; then launch_status=$stage_status; fi
	fi
}
run_queue queue-serial 1
run_queue queue "$jobs"

annotation_escape() {
	local value=$1
	value=${value//%/%25}
	value=${value//$'\r'/%0D}
	value=${value//$'\n'/%0A}
	value=${value//:/%3A}
	value=${value//,/%2C}
	printf '%s' "$value"
}
failed=()
report_order=()
sort_status=0
if printf '%s\0' "${selected[@]}" | LC_ALL=C sort -zu >"$run_dir/report-order"; then
	while IFS= read -r -d '' test; do
		for ((i=0; i<${#ordered[@]}; i++)); do
			if [[ ${ordered[$i]} == "$test" ]]; then report_order+=("$i"); fi
		done
	done <"$run_dir/report-order"
else
	echo '結果の並べ替えに失敗しました。起こした順で結果を確認します' >&2
	sort_status=1
	for ((i=0; i<${#ordered[@]}; i++)); do report_order+=("$i"); done
fi
for outcome in PASS FAIL; do
	for i in "${report_order[@]}"; do
		test=${ordered[$i]}
		status=missing elapsed=0 limit=
		if [[ -f $run_dir/$i/result ]]; then read -r status elapsed limit <"$run_dir/$i/result" || status=missing; fi
		actual=FAIL
		if [[ $status == 0 ]]; then actual=PASS; fi
		[[ $actual == "$outcome" ]] || continue
		if [[ $actual == PASS ]]; then
			printf '==== PASS %s（%s 秒）\n' "$test" "$elapsed"
		elif [[ -n $limit ]]; then
			failed+=("$test")
			printf '==== FAIL %s（時間切れ: %s 秒で止めた）\n' "$test" "$limit"
		else
			failed+=("$test")
			printf '==== FAIL %s（終了コード %s、%s 秒）\n' "$test" "$status" "$elapsed"
		fi
		if [[ -f $run_dir/$i/log ]]; then cat "$run_dir/$i/log"; fi
		if [[ $actual == FAIL ]]; then
			file=$test line=1 command='失敗した場所の記録なし'
			if [[ -s $run_dir/$i/error ]]; then
				{ IFS= read -r file; IFS= read -r line; IFS= read -r command; } <"$run_dir/$i/error"
				printf '失敗した場所: %s:%s: %s\n' "$file" "$line" "$command"
				sed '1,3d' "$run_dir/$i/error"
			else
				printf '失敗した場所: %s（記録なし）\n' "$test"
			fi
			previous=$(awk '/^PASS / {last=$0} END {print last}' "$run_dir/$i/log" 2>/dev/null || :)
			printf '直前に通ったケース: %s\n' "${previous:-なし}"
			if [[ $status == missing ]]; then echo '結果の記録なし: 起こせなかったか途中で止まりました'; fi
			if [[ -n $limit ]]; then command="時間切れ: $limit 秒で止めた"; fi
			if [[ ${GITHUB_ACTIONS:-} == true ]]; then
				printf '::error file=%s,line=%s::%s\n' "$(annotation_escape "$file")" "$line" "$(annotation_escape "$test: $command / 直前に通ったケース: ${previous:-なし}")"
			fi
		fi
	done
done
if [[ ${#failed[@]} != 0 || $launch_status != 0 || $sort_status != 0 ]]; then
	printf 'FAIL suite: %s 本が失敗:' "${#failed[@]}"
	if [[ ${#failed[@]} != 0 ]]; then printf ' %s' "${failed[@]}"; fi
	printf '\n'
	exit 1
fi
serial_note=
if ((serial_count > 0)); then serial_note="、うち $serial_count 本は 1 本ずつ"; fi
printf 'PASS suite: すべてのテスト（%s 本、並列 %s%s%s）\n' "${#ordered[@]}" "$jobs" "$serial_note" "$suite_note"
