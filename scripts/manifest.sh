#!/usr/bin/env bash
set -euo pipefail

generate_manifest() {
	find . \( -path ./.git -o -path ./tmp -o -name __pycache__ \) -prune -o \
		-type f ! -path ./MANIFEST ! -name '*.pyc' -print0 |
		LC_ALL=C sort -z |
		while IFS= read -r -d '' file; do shasum -a 256 "$file" || exit 1; done
}

if [[ $# == 2 && $1 == --package ]]; then
	cd "$2"
	generate_manifest
	exit
fi
if [[ $# != 0 ]]; then
	echo '使い方: bash scripts/manifest.sh [--package <展開先>]' >&2
	exit 2
fi

cd "$(dirname "$0")/.."
mkdir -p tmp
manifest=$(mktemp tmp/manifest.XXXXXX)
trap 'rm -f -- "$manifest"' EXIT
generate_manifest >"$manifest"
mv "$manifest" MANIFEST
