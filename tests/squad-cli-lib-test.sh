#!/usr/bin/env bash
# squad_cli_normalize と squad_cli_read の契約のうち、multica の応答を確認する。ページごとの検証、CLI のスタブでの読み取り・失敗の境界も確認する。
# 検証の本体は tests/squad-cli-lib-contract.py、gh と codex の応答は tests/squad-cli-lib-gh-test.sh と tests/squad-cli-lib-check-runs-test.sh にある。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/cli-lib-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
python3 - "$test_dir" multica <"$root/tests/squad-cli-lib-contract.py"

# 数えない行の一覧（state の uncounted）。人間のコメント・役の結果・字下げの依頼の 3 件とも、ID・行・理由・種類が出る。
# 種類は、リーダーの回の行なら round、数えない制御記録の行なら record、それ以外の固定の行なら info（判定の元は docs/comment-line-reading.md の「数えない行の種類」）。数えない行がなくても state は uncounted を返し、回がなければ .id がない。
source "$root/common/monitor/squad-cli-lib"
comments=$(jq -n '[
	{id: "h1", author_id: "U", author_type: "member", content: "```\n返事の回: r1\n```", created_at: "2026-11-10T12:00:01Z", source_task_id: "s"},
	{id: "a1", author_id: "qa", author_type: "agent", content: "/note\n返事の回: r1\n> 確認したコミット: abc1234", created_at: "2026-11-10T12:00:02Z", source_task_id: "s"},
	{id: "l1", author_id: "L", author_type: "agent", content: "  確認するコミット: abc1234", created_at: "2026-11-10T12:00:03Z", source_task_id: "s"},
	{id: "l2", author_id: "L", author_type: "agent", content: "```\n返事を待つ役: [@qa](mention://agent/qa)\n```", created_at: "2026-11-10T12:00:04Z", source_task_id: "s"},
	{id: "l3", author_id: "L", author_type: "agent", content: "> 修正の依頼: 1 回目\n前の回: r1", created_at: "2026-11-10T12:00:05Z", source_task_id: "s"}
]')
want='[{"id":"h1","line":2,"reason":"囲み","kind":"info"},{"id":"a1","line":3,"reason":"引用","kind":"info"},{"id":"l1","line":1,"reason":"行頭の空白か書式文字","kind":"info"},{"id":"l2","line":2,"reason":"囲み","kind":"round"},{"id":"l3","line":1,"reason":"引用","kind":"record"},{"id":"l3","line":2,"reason":"引用","kind":"info"}]'
out=$(squad_cli_control state "$comments" '["L"]' null)
jq -e --argjson want "$want" '.id == null and .uncounted == $want' <<<"$out" >/dev/null || { printf '数えない行の一覧が違う: %s\n' "$out" >&2; exit 1; }
echo 'PASS cli-lib: 回がなくても、数えない行を ID・行・理由・種類つきで一覧に出す（人間のコメント・役の結果・字下げの依頼）'

# 道の判定は、リーダーの数える行の `道:` だけを読む。引用・項目・囲みの中の行と、リーダー以外の行は読まず、道は変わらない。
path_of() { squad_cli_control analyze "$1" '["L"]' null | jq -r '.short_path'; }
path_comment() { # 作者 本文
	jq -n --arg author "$1" --arg content "$2" '[{id: "p1", author_id: $author, author_type: "agent", content: $content, created_at: "2026-11-10T12:00:01Z", source_task_id: "s"}]'
}
check_path() { # 期待 作者 本文
	local got
	got=$(path_of "$(path_comment "$2" "$3")")
	[[ $got == "$1" ]] || { printf '道: %s を期待したが %s（本文: %s）\n' "$1" "$got" "$3" >&2; exit 1; }
}
check_path true L $'/note\n道: 短い'
check_path false L $'道: 通常'
check_path false L $'> 道: 短い'
check_path false L $'- 道: 短い'
check_path false L $'```\n道: 短い\n```'
check_path false L $'  道: 短い'
check_path false M $'道: 短い'
echo 'PASS cli-lib: 道の判定は、リーダーの数える行の 道: だけを読み、引用・項目・囲みの中の行とリーダー以外の行では変わらない'

# 認める回も、数える行だけを読む。`返事を待つ役:` の行が数える行なら回として読み、囲みの中・字下げ・引用の中なら回として認めない。
round_of() { # 本文 → その本文のコメントを、リーダー L が書いたとして読んだ回 r1 が ok か
	squad_cli_control analyze "$(path_comment L "$1" | jq '.[0].id = "r1"')" '["L"]' null | jq -r '.rounds.r1.ok // false'
}
check_round() { # 期待 本文
	local got
	got=$(round_of "$2")
	[[ $got == "$1" ]] || { printf '回: %s を期待したが %s（本文: %s）\n' "$1" "$got" "$2" >&2; exit 1; }
}
mention_line='返事を待つ役: [@qa](mention://agent/qa)'
check_round true $'確認するコミット: abc1234\n'"$mention_line"
check_round false $'確認するコミット: abc1234\n```\n'"$mention_line"$'\n```'
check_round false $'確認するコミット: abc1234\n  '"$mention_line"
check_round false $'確認するコミット: abc1234\n> '"$mention_line"
echo 'PASS cli-lib: 数える行の 返事を待つ役: だけを回として認め、囲み・字下げ・引用の中の行は回にしない'
