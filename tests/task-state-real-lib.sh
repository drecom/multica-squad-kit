use_real_task_state() {
	local dir=$test_dir/real-state
	posted_id=$(printf 'aaaaaaaa-0000-4000-8000-%012d' 1)
	mkdir -p "$dir/bin" "$dir/monitor"
	cp "$root/common/monitor/squad-task-state" "$root/common/monitor/squad-cli-lib" "$root/common/monitor/squad-ctype-lib" "$dir/monitor/"
	printf '依頼の本文。\n' >"$dir/body.md"
	echo 1 >"$dir/revision"
	cat >"$dir/bin/multica" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
dir=$(cd "$(dirname "$0")/.." && pwd)
case "${1-} ${2-}" in
'issue get')
	jq -n --rawfile body "$dir/body.md" --argjson revision "$(<"$dir/revision")" '{
		id: "i-1", identifier: "TASK-1", title: "件名", status: "in_progress", status_category: "started",
		labels: [], metadata: {}, assignee_type: "squad", assignee_id: "squad-1",
		description: $body, description_revision: $revision}'
	exit ;;
'issue update')
	cp "$5" "$dir/body.md" ;;
'issue edit-description')
	python3 -I -c 'import pathlib, sys
body, old, new = (pathlib.Path(name) for name in sys.argv[1:])
text = body.read_text(encoding="utf-8")
if text.count(old.read_text(encoding="utf-8")) != 1:
    sys.exit(1)
body.write_text(text.replace(old.read_text(encoding="utf-8"), new.read_text(encoding="utf-8")), encoding="utf-8")' "$dir/body.md" "$5" "$7" ;;
*)
	echo "予期しない呼び出し: $*" >&2
	exit 99 ;;
esac
echo $(($(<"$dir/revision") + 1)) >"$dir/revision"
MOCK
	cat >"$test_dir/monitor/squad-task-state" <<EOF
#!/usr/bin/env bash
args=()
for arg; do
	[[ \$arg != posted-comment ]] || arg=$posted_id
	args+=("\$arg")
done
PATH='$dir/bin':\$PATH exec bash '$dir/monitor/squad-task-state' "\${args[@]}"
EOF
	chmod +x "$dir/bin/multica" "$test_dir/monitor/squad-task-state"
	task_body=$dir/body.md
}
