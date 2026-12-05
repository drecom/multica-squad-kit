#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/preflight-transition.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

skill="$root/common/skills/squad-handoff/SKILL.md"
awk '/^## 実行の始めの確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' \
	"$skill" >"$test_dir/section"
# 共通スキルが役に示す 2 つのコマンドを、その節から取る。
commands=$(awk -F '`' '/タスクのある実行は/ {print $6; print $8}' "$test_dir/section")
old_usage='使い方: squad-preflight [<タスク>]'
rerun='このホストで、動いているタスクがないときにセットアップを流し直してください'
grep -F "\`$old_usage\` の行があれば" "$test_dir/section" | grep -qF "$rerun"

mkdir "$test_dir/old" "$test_dir/current" "$test_dir/guard"
cp "$root/tests/fixtures/preflight/squad-preflight-v1.4.0" "$test_dir/old/squad-preflight"
cp "$root"/common/monitor/squad-* "$test_dir/current/"
cp "$root/common/guard/task_env.py" "$test_dir/guard/"
# 今のバージョンは引数を受け付け、後続の CLI 確認に達する。ID を空にし、外部 CLI は呼ばせない。
touch "$test_dir/current/gh"
chmod +x "$test_dir/old/squad-preflight" "$test_dir/current/"*

count=0
while IFS=' ' read -r command option skill_name task; do
	[[ $command == squad-preflight && $option == --skill && $skill_name == squad-handoff ]]
	args=("$option" "$skill_name")
	case $task in
	'<タスク>') args+=(fixture-task) ;;
	'') ;;
	*) echo "不明な引数: $task" >&2; exit 1 ;;
	esac

	status=0
	PATH="$test_dir/old:$PATH" "$command" "${args[@]}" >"$test_dir/old-output" 2>&1 || status=$?
	[[ $status == 2 ]]
	grep -qxF "$old_usage" "$test_dir/old-output"

	status=0
	PATH="$test_dir/current:$PATH" MULTICA_AGENT_ID= MULTICA_TASK_ID=fixture-run MULTICA_TASK_ENV_FILE= \
		"$command" "${args[@]}" >"$test_dir/current-output" 2>&1 || status=$?
	[[ $status == 1 ]]
	grep -qF 'MULTICA_AGENT_ID がないため agent-get を確認できません' "$test_dir/current-output"
	if grep -qxF "$old_usage" "$test_dir/current-output"; then
		echo '今のバージョンが前のバージョンの使い方を出しました' >&2
		exit 1
	fi

	count=$((count + 1))
	echo "PASS preflight transition: ${task:-タスクなし} の呼び方は前のバージョンで止まり、今のバージョンは引数を受け付ける"
done <<<"$commands"
[[ $count == 2 ]]
