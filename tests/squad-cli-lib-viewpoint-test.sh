#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/common/monitor/squad-cli-lib"

keys=(
	code-reviewer ux-reviewer security-reviewer performance-reviewer
	claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer
	claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer
	qa claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal
	designer ci-monitor claude-qa claude-planner claude-code-reviewer-2 other-code-reviewer claude-claude-code-reviewer '' codex-qa
)
expected=(
	code-reviewer ux-reviewer security-reviewer performance-reviewer
	code-reviewer code-reviewer ux-reviewer ux-reviewer
	security-reviewer security-reviewer performance-reviewer performance-reviewer
	qa claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal
	designer ci-monitor claude-qa claude-planner claude-code-reviewer-2 other-code-reviewer claude-claude-code-reviewer '' qa
)
for i in "${!keys[@]}"; do
	[[ $(squad_cli_viewpoint_of "${keys[$i]}") == "${expected[$i]}" ]] || {
		printf '観点が違う: %s → %s（期待: %s）\n' "${keys[$i]}" "$(squad_cli_viewpoint_of "${keys[$i]}")" "${expected[$i]}" >&2
		exit 1
	}
done
echo 'PASS squad-cli-lib-viewpoint: 観点のキーは、claude- か codex- を外して 4 つの観点になるキーと codex-qa だけが変わり、ほかのキーはそのまま返す'

for key in "${keys[@]}"; do
	printf '%s\t%s\n' "$key" "$(squad_cli_viewpoint_of "$key")"
done | python3 -I -c '
import re
import sys

source = open(sys.argv[1], encoding="utf-8").read()
found = re.search(r"^VIEWPOINT_KEY = re\.compile\(r\"(.+)\"\)$", source, re.M)
if not found:
    sys.exit("squad-review-next に VIEWPOINT_KEY がない")
pattern = re.compile(found.group(1))
count = 0
for line in sys.stdin.read().splitlines():
    key, want = line.split("\t")
    match = pattern.fullmatch(key)
    got = match.group(1) if match else key
    if got != want:
        sys.exit(f"Python の観点が bash と違う: {key} → {got}（bash: {want}）")
    count += 1
if count < 20:
    sys.exit("照らしたキーが少ない")
' "$root/common/monitor/squad-review-next"
echo 'PASS squad-cli-lib-viewpoint: squad-review-next の Python の対応は、bash の squad_cli_viewpoint_of と同じ'
