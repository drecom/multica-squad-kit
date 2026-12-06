#!/usr/bin/env bash
set -euo pipefail
scratch=$1/cache-check
repo=$2
mkdir -p "$scratch/cache"
root=$scratch
printf 'package-one\n' >"$root/MANIFEST"
export TEST_SETUP_VERSION_CACHE="$scratch/cache" TEST_SETUP_VERSION_STUB="$scratch/stub"
printf 'fixture-one\n' >"$TEST_SETUP_VERSION_STUB"
answers=answers-one
ui_color_out=no ui_color_err=no ui_live_out=no ui_live_err=no
confirmation_plan() {
 printf 'plan\n' >>"$scratch/calls"
 cat "$TEST_SETUP_VERSION_STUB"
 printf '%s\n' "$answers"
 if [[ ${TEST_CACHE_FAILURE:-no} == yes ]]; then
  echo 'expected failure' >&2
  return 13
 fi
}
confirmation_show() {
 printf 'show\n' >>"$scratch/calls"
 printf 'stdout:%s\n' "$1"
 printf 'stderr:%s\n' "$1" >&2
}
source "$repo/tests/setup-version-cache.sh"
export TEST_CACHE_FAILURE=yes
for attempt in 1 2; do
 status=0
 value=$(confirmation_plan 2>"$scratch/error") || status=$?
 [[ $status == 13 && $value == $'fixture-one\nanswers-one' ]]
 grep -qxF 'expected failure' "$scratch/error"
done
[[ $(grep -c '^plan$' "$scratch/calls") == 2 ]]
unset TEST_CACHE_FAILURE
value=$(confirmation_plan)
[[ $value == $'fixture-one\nanswers-one' ]]
[[ $(confirmation_plan) == "$value" ]]
[[ $(grep -c '^plan$' "$scratch/calls") == 3 ]]
answers=answers-two
[[ $(confirmation_plan) == $'fixture-one\nanswers-two' ]]
printf 'fixture-two\n' >"$TEST_SETUP_VERSION_STUB"
[[ $(confirmation_plan) == $'fixture-two\nanswers-two' ]]
[[ $(grep -c '^plan$' "$scratch/calls") == 5 ]]
export TEST_AGENTS_FILE="$scratch/agents.json"
[[ $(confirmation_plan) == $'fixture-two\nanswers-two' ]]
[[ $(confirmation_plan) == $'fixture-two\nanswers-two' ]]
[[ $(grep -c '^plan$' "$scratch/calls") == 7 ]]
unset TEST_AGENTS_FILE
confirmation_show plan-one >"$scratch/out-one" 2>"$scratch/err-one"
confirmation_show plan-one >"$scratch/out-two" 2>"$scratch/err-two"
cmp "$scratch/out-one" "$scratch/out-two"
cmp "$scratch/err-one" "$scratch/err-two"
[[ $(grep -c '^show$' "$scratch/calls") == 1 ]]
confirmation_show plan-two >"$scratch/out-two" 2>"$scratch/err-two"
grep -qxF 'stdout:plan-two' "$scratch/out-two"
grep -qxF 'stderr:plan-two' "$scratch/err-two"
[[ $(grep -c '^show$' "$scratch/calls") == 2 ]]
cat >"$scratch/errexit.sh" <<'CHILD'
set -euo pipefail
root=$1
answers=errexit-case
confirmation_plan() { :; }
confirmation_show() { false; echo unreachable; }
source "$2/tests/setup-version-cache.sh"
confirmation_show plan-errexit
CHILD
status=0
/bin/bash "$scratch/errexit.sh" "$scratch" "$repo" >"$scratch/errexit-out" 2>"$scratch/errexit-err" || status=$?
[[ $status == 1 ]]
[[ ! -s $scratch/errexit-out ]]
