#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
die() { printf '%s\n' "$*" >&2; exit 1; }
source "$root/lib/ui.sh"
source "$root/lib/questions.sh"
project_key=shop member_key=owner
runtimes='["claude","codex"]'

# オートパイロットの名前は、登録に使う common/autopilots.md の見出しと同じになる。
heading() { grep -m1 "^## $1" "$root/common/autopilots.md" | sed "s/^## //; s/{{project_key}}/$project_key/; s/{{member_key}}/$member_key/; s|{{repository}}|${2:-}|"; }
test "$(autopilot_title security-reviewer example/one)" = "$(heading '週 1 回の依存ライブラリの脆弱性チェック' example/one)"
test "$(autopilot_title dependabot-merger example/three)" = "$(heading 'Dependabot の PR の週次の確認' example/three)"
test "$(autopilot_title usage-monitor)" = "$(heading '使用上限の見張り')"
echo 'PASS role-choices: オートパイロットの名前が、登録する見出しと同じになる'
