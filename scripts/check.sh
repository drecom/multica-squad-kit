#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python_monitors=()
while IFS= read -r -d '' file; do
	if [[ $(head -n 1 "$file") == *python3 ]]; then python_monitors+=("$file"); else bash -n "$file"; fi
done < <(find lib tests scripts common -type f \( -name '*.sh' -o -path 'common/monitor/squad-*' -o -path 'common/host/*' -o -name gh -o -name pre-push \) -print0)
while IFS= read -r -d '' file; do bash -n "$file"; done < <(find vm -type f \( -name '*.sh' -o -path 'vm/guest/*' \) -print0)
bash -n setup.sh
bash -n install.sh
python3 -c 'import ast, sys; from pathlib import Path; [ast.parse(p.read_text()) for p in [*Path("lib").glob("*.py"), *Path("tests").glob("*.py"), *map(Path, sys.argv[1:])]]' ${python_monitors[@]+"${python_monitors[@]}"}
echo 'PASS syntax'
if [[ -d docs ]] && [[ -n $(find docs -type f -print -quit) ]]; then
	find docs -type f | sort | while IFS= read -r file; do echo "FAIL docs: $file" >&2; done
	exit 1
fi
echo 'PASS docs'
python3 scripts/check-comments.py
python3 scripts/flow.py check
python3 -I tests/check-audit-targets.py .
