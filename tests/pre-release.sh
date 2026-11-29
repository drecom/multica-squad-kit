#!/usr/bin/env bash
# macOS で、時機に依るテストと見張りの bash 3.2 の確認を流す。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [[ $(uname -s) != Darwin ]]; then
	echo '出す前のテストは macOS で流してください' >&2
	exit 2
fi

source tests/pre-release-list.sh
load_pre_release_tests

unset SQUAD_KIT_TEST_JOBS SQUAD_KIT_TEST_SHARD
status=0
if [[ ${#pre_release_all[@]} -gt 0 ]]; then
	SQUAD_KIT_TEST_JOBS=1 bash tests/run.sh "${pre_release_all[@]}" || status=$?
fi
if [[ ${#pre_release_macos[@]} -gt 0 ]]; then
	mkdir -p "$root/tmp"
	bash_dir=$(mktemp -d "$root/tmp/pre-release-bash.XXXXXX")
	trap 'rm -rf -- "$bash_dir"' EXIT
	ln -s /bin/bash "$bash_dir/bash"
	PATH="$bash_dir:$PATH" bash tests/run.sh "${pre_release_macos[@]}" || status=$?
fi
exit "$status"
