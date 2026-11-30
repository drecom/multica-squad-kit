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

# 両方に当たるファイルは、bash 3.2 での直列実行にまとめる。
all_only=() both=() macos_only=()
for file in ${pre_release_all[@]+"${pre_release_all[@]}"}; do
	if has_pre_release_file "$file" ${pre_release_macos[@]+"${pre_release_macos[@]}"}; then
		both+=("$file")
	else
		all_only+=("$file")
	fi
done
for file in ${pre_release_macos[@]+"${pre_release_macos[@]}"}; do
	if ! has_pre_release_file "$file" ${pre_release_all[@]+"${pre_release_all[@]}"}; then
		macos_only+=("$file")
	fi
done

unset SQUAD_KIT_TEST_JOBS SQUAD_KIT_TEST_SHARD
status=0
if [[ ${#all_only[@]} -gt 0 ]]; then
	SQUAD_KIT_TEST_JOBS=1 bash tests/run.sh "${all_only[@]}" || status=$?
fi
if [[ ${#pre_release_macos[@]} -gt 0 ]]; then
	mkdir -p "$root/tmp"
	bash_dir=$(mktemp -d "$root/tmp/pre-release-bash.XXXXXX")
	trap 'rm -rf -- "$bash_dir"' EXIT
	ln -s /bin/bash "$bash_dir/bash"
	if [[ ${#both[@]} -gt 0 ]]; then
		PATH="$bash_dir:$PATH" SQUAD_KIT_TEST_JOBS=1 bash tests/run.sh "${both[@]}" || status=$?
	fi
	if [[ ${#macos_only[@]} -gt 0 ]]; then
		PATH="$bash_dir:$PATH" bash tests/run.sh "${macos_only[@]}" || status=$?
	fi
fi
exit "$status"
