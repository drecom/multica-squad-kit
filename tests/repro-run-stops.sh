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

summarize_diag() {
	python3 -I - "$1" "$prefix" "$job" "$2" "$3" <<'PY'
import errno
import json
import os
import sys
from pathlib import Path

directory, prefix, job, copy, iteration = sys.argv[1:]


def count_retried(events):
    after_mkdir = None
    pending = set()
    retried = 0
    for event in events:
        if event["kind"] != "call" or event["fn"] not in ("open", "mkdir"):
            continue
        key = (event["args"][0], event["kwargs"].get("dir_fd", "None"))
        error = event.get("error")
        if event["fn"] == "mkdir":
            pending.discard(key)
            after_mkdir = key if error is None or error["errno"] == errno.EEXIST else None
            continue
        creates = int(event["args"][1]) & os.O_CREAT
        if error and error["errno"] == errno.ENOENT:
            if creates or key == after_mkdir:
                pending.add(key)
        elif key in pending:
            if error is None:
                retried += 1
            pending.remove(key)
        after_mkdir = None
    return retried


times = []
retried = 0
for hook in ("stop-failure", "session-start", "session-end"):
    durations = []
    for path in Path(directory).glob(f"{hook}-*.jsonl"):
        with path.open(encoding="ascii") as handle:
            first = handle.readline()
            if not first:
                continue
            start = json.loads(first)
            if start["kind"] != "start":
                continue
            events = [json.loads(line) for line in handle]
        retried += count_retried(events)
        session = start.get("session")
        if isinstance(session, str) and session.startswith(prefix) and events and events[-1]["kind"] == "end":
            durations.append((events[-1]["t"] - start["t0"]) / 1_000_000)
    times.append(
        f"REPRO TIME job={job} copy={copy} iter={iteration} hook={hook} "
        f"count={len(durations)} max_ms={max(durations, default=0):.3f}"
    )

print(retried)
print(*times, sep="\n")
PY
}

run_copy() {
	local index=$1 dir=$2 count=0 fails=0 total_retried=0 retried deadline status out err summary
	deadline=$(($(date +%s) + seconds))
	out=$work/out-$index
	err=$work/err-$index
	summary=$work/summary-$index
	while [[ $(date +%s) -lt $deadline ]]; do
		if [[ -n $iterations && $count -ge $iterations ]]; then break; fi
		count=$((count + 1))
		rm -rf "$dir/tmp/repro-diag"
		mkdir -p "$dir/tmp/repro-diag"
		status=0
		retried=0
		if [[ $mode == diag ]]; then
			(cd "$dir" && PATH="$dir/tmp/repro-bin:$PATH" bash tests/run-stops-test.sh >"$out" 2>"$err") || status=$?
			summarize_diag "$dir/tmp/repro-diag" "$index" "$count" >"$summary"
			{
				read -r retried
				cat
			} <"$summary"
			total_retried=$((total_retried + retried))
		else
			(cd "$dir" && bash tests/run-stops-test.sh >"$out" 2>"$err") || status=$?
		fi
		if [[ $status -eq 0 ]]; then
			printf 'REPRO PASS job=%s copy=%s iter=%s retried=%s\n' "$job" "$index" "$count" "$retried"
		else
			fails=$((fails + 1))
			printf 'REPRO FAIL job=%s copy=%s iter=%s status=%s retried=%s\n' "$job" "$index" "$count" "$status" "$retried"
			show_failure "$dir" "$out" "$err"
		fi
	done
	printf '%s %s %s\n' "$count" "$fails" "$total_retried" >"$work/count-$index"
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
total_retried=0
index=1
while [[ $index -le $copies ]]; do
	read -r count failed retried <"$work/count-$index"
	runs=$((runs + count))
	fails=$((fails + failed))
	total_retried=$((total_retried + retried))
	index=$((index + 1))
done
printf 'REPRO SUMMARY job=%s mode=%s commit=%s runs=%s fails=%s retried=%s\n' "$job" "$mode" "$commit" "$runs" "$fails" "$total_retried"
if [[ $fails -gt 0 ]]; then exit 1; fi
