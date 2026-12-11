#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/cli-lib-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
python3 - "$test_dir" multica <"$root/tests/squad-cli-lib-contract.py"

source "$root/common/monitor/squad-cli-lib"
comments=$(jq -n '[
	{id: "h1", author_id: "U", author_type: "member", content: "```\n返事の回: r1\n```", created_at: "2026-11-10T12:00:01Z", source_task_id: "s"},
	{id: "a1", author_id: "qa", author_type: "agent", content: "/note\n返事の回: r1\n> 確認したコミット: abc1234", created_at: "2026-11-10T12:00:02Z", source_task_id: "s"},
	{id: "l1", author_id: "L", author_type: "agent", content: "  確認するコミット: abc1234", created_at: "2026-11-10T12:00:03Z", source_task_id: "s"},
	{id: "l2", author_id: "L", author_type: "agent", content: "```\n返事を待つロール: [@qa](mention://agent/qa)\n```", created_at: "2026-11-10T12:00:04Z", source_task_id: "s"},
	{id: "l3", author_id: "L", author_type: "agent", content: "> 修正の依頼: 1 回目\n前の回: r1", created_at: "2026-11-10T12:00:05Z", source_task_id: "s"}
]')
want='[{"id":"h1","line":2,"reason":"囲み","kind":"info"},{"id":"a1","line":3,"reason":"引用","kind":"info"},{"id":"l1","line":1,"reason":"行頭の空白か書式文字","kind":"info"},{"id":"l2","line":2,"reason":"囲み","kind":"round"},{"id":"l3","line":1,"reason":"引用","kind":"record"},{"id":"l3","line":2,"reason":"引用","kind":"info"}]'
out=$(squad_cli_control state "$comments" '["L"]' null)
jq -e --argjson want "$want" '.id == null and .uncounted == $want' <<<"$out" >/dev/null || { printf '数えない行の一覧が違う: %s\n' "$out" >&2; exit 1; }
echo 'PASS cli-lib: 回がなくても、数えない行を ID・行・理由・種類つきで一覧に出す（人間のコメント・ロールの結果・字下げの依頼）'

path_of() { squad_cli_control analyze "$1" '["L"]' null | jq -r '.short_path'; }
path_comment() {
	jq -n --arg author "$1" --arg content "$2" '[{id: "p1", author_id: $author, author_type: "agent", content: $content, created_at: "2026-11-10T12:00:01Z", source_task_id: "s"}]'
}
check_path() {
	local got
	got=$(path_of "$(path_comment "$2" "$3")")
	[[ $got == "$1" ]] || { printf 'フロー: %s を期待したが %s（本文: %s）\n' "$1" "$got" "$3" >&2; exit 1; }
}
check_path true L $'/note\nフロー: 短縮'
check_path false L $'フロー: 通常'
check_path false L $'> フロー: 短縮'
check_path false L $'- フロー: 短縮'
check_path false L $'```\nフロー: 短縮\n```'
check_path false L $'  フロー: 短縮'
check_path false M $'フロー: 短縮'
echo 'PASS cli-lib: フローの判定は、リーダーの数える行の フロー: だけを読み、引用・項目・囲みの中の行とリーダー以外の行では変わらない'

round_of() {
	squad_cli_control analyze "$(path_comment L "$1" | jq '.[0].id = "r1"')" '["L"]' null | jq -r '.rounds.r1.ok // false'
}
check_round() {
	local got
	got=$(round_of "$2")
	[[ $got == "$1" ]] || { printf '回: %s を期待したが %s（本文: %s）\n' "$1" "$got" "$2" >&2; exit 1; }
}
mention_line='返事を待つロール: [@qa](mention://agent/qa)'
check_round true $'確認するコミット: abc1234\n'"$mention_line"
check_round false $'確認するコミット: abc1234\n```\n'"$mention_line"$'\n```'
check_round false $'確認するコミット: abc1234\n  '"$mention_line"
check_round false $'確認するコミット: abc1234\n> '"$mention_line"
echo 'PASS cli-lib: 数える行の 返事を待つロール: だけを回として認め、囲み・字下げ・引用の中の行は回にしない'
