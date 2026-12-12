#!/usr/bin/env bash
set -euo pipefail
unset ${!MULTICA_@}

root=$(cd "$(dirname "$0")/.." && pwd)
mode=
seconds=360
iterations=
copies=3
prefix='0000003d-003e-003f-0040-'

usage() {
	printf 'usage: %s --mode diag|plain [--seconds N] [--iterations N] [--copies N]\n' "$0" >&2
	exit 2
}
positive() {
	case $2 in
	'' | *[!0-9]*) printf '%s は正の整数にしてください: %s\n' "$1" "$2" >&2; usage ;;
	esac
	if [[ $((10#$2)) -le 0 ]]; then
		printf '%s は正の整数にしてください: %s\n' "$1" "$2" >&2
		usage
	fi
}
while [[ $# -gt 0 ]]; do
	if [[ $# -lt 2 ]]; then usage; fi
	case $1 in
	--mode) mode=$2 ;;
	--seconds) positive "$1" "$2"; seconds=$((10#$2)) ;;
	--iterations) positive "$1" "$2"; iterations=$((10#$2)) ;;
	--copies) positive "$1" "$2"; copies=$((10#$2)) ;;
	*) usage ;;
	esac
	shift 2
done
if [[ $mode != diag && $mode != plain ]]; then usage; fi

job=${REPRO_JOB:-local}
mkdir -p "$root/tmp"
work=$(mktemp -d "${RUNNER_TEMP:-$root/tmp}/repro-run-stops.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
commit=$(git -C "$root" rev-parse HEAD)

prepare_copy() {
	local dir=$1 name
	mkdir -p "$dir"
	(cd "$root" && git ls-files -z | tar --null -T - -cf -) | (cd "$dir" && tar xf -)
	if [[ $mode == diag ]]; then
		for name in stop-failure session-start session-end; do
			mv "$dir/common/guard/$name" "$dir/common/guard/$name.orig"
			cp "$dir/tests/repro-run-stops-diag.py" "$dir/common/guard/$name"
			chmod +x "$dir/common/guard/$name"
		done
		mkdir -p "$dir/tmp/repro-bin"
		cp "$dir/tests/repro-run-stops-diag.py" "$dir/tmp/repro-bin/jq"
		chmod +x "$dir/tmp/repro-bin/jq"
	fi
}

show_failure() {
	local dir=$1 out=$2 err=$3 record
	printf -- '---- stderr\n'
	cat "$err"
	printf -- '---- stdout (末尾)\n'
	tail -n 40 "$out"
	if [[ $mode == diag && -d $dir/tmp/repro-diag ]]; then
		for record in "$dir"/tmp/repro-diag/*.jsonl; do
			if [[ ! -f $record ]]; then continue; fi
			case ${record##*/} in
			jq-*) ;;
			*) if ! grep -q -- "$prefix" "$record"; then continue; fi ;;
			esac
			printf -- '---- 記録 %s\n' "${record##*/}"
			cat "$record"
		done
	fi
}

run_copy() {
	local index=$1 dir=$2 count=0 fails=0 deadline status out err
	deadline=$(($(date +%s) + seconds))
	out=$work/out-$index
	err=$work/err-$index
	while [[ $(date +%s) -lt $deadline ]]; do
		if [[ -n $iterations && $count -ge $iterations ]]; then break; fi
		count=$((count + 1))
		rm -rf "$dir/tmp/repro-diag"
		mkdir -p "$dir/tmp/repro-diag"
		status=0
		if [[ $mode == diag ]]; then
			(cd "$dir" && PATH="$dir/tmp/repro-bin:$PATH" bash tests/run-stops-test.sh >"$out" 2>"$err") || status=$?
		else
			(cd "$dir" && bash tests/run-stops-test.sh >"$out" 2>"$err") || status=$?
		fi
		if [[ $status -eq 0 ]]; then
			printf 'REPRO PASS job=%s copy=%s iter=%s\n' "$job" "$index" "$count"
		else
			fails=$((fails + 1))
			printf 'REPRO FAIL job=%s copy=%s iter=%s status=%s\n' "$job" "$index" "$count" "$status"
			show_failure "$dir" "$out" "$err"
		fi
	done
	printf '%s %s\n' "$count" "$fails" >"$work/count-$index"
}

index=1
while [[ $index -le $copies ]]; do
	prepare_copy "$work/copy-$index"
	index=$((index + 1))
done

index=1
while [[ $index -le $copies ]]; do
	run_copy "$index" "$work/copy-$index" &
	index=$((index + 1))
done
wait

runs=0
fails=0
index=1
while [[ $index -le $copies ]]; do
	read -r count failed <"$work/count-$index"
	runs=$((runs + count))
	fails=$((fails + failed))
	index=$((index + 1))
done
printf 'REPRO SUMMARY job=%s mode=%s commit=%s runs=%s fails=%s\n' "$job" "$mode" "$commit" "$runs" "$fails"
if [[ $fails -gt 0 ]]; then exit 1; fi
