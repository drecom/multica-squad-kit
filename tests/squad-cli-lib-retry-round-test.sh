#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/cli-lib-retry-round-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
python3 - "$test_dir" multica <"$root/tests/squad-cli-lib-contract.py"
source "$root/common/monitor/squad-cli-lib"
export SQUAD_CLI_VIEWPOINTS='{"a":"code","x":"code","b":"qa"}'

round_text=$'返事を待つロール: [@a](mention://agent/a) [@b](mention://agent/b)'
retry_text=$'[@x](mention://agent/x) 実行が失敗か取り消しで終わったため、頼み直します。\n\n代わりのロール: a x'
comments_for() {
	local parent=$1 retry_at=$2
	jq -n --arg parent "$parent" --arg round "$round_text" --arg retry "$retry_text" --argjson at "$retry_at" '
		def c($id; $type; $who; $sec; $content; $p): {id: $id, author_id: $who, author_type: $type, content: $content,
			created_at: ("2026-11-10T12:00:" + ($sec | tostring | if length < 2 then "0" + . else . end) + "Z"), source_task_id: "s"} + (if $p == null then {} else {parent_id: $p} end);
		[
			c("p"; "member"; "U"; 1; "お願いします"; null),
			c("n"; "system"; "system"; 2; "実行が失敗しました。"; "p"),
			c("n2"; "system"; "system"; 3; "実行が失敗しました。"; "n"),
			c("r1"; "agent"; "L"; 10; $round; "p"),
			c("r2"; "agent"; "L"; 30; $round; "p"),
			c("retry"; "agent"; "L"; $at; $retry; $parent)
		]'
}
waited_of() {
	squad_cli_control analyze "$1" '["L"]' null | jq -r --arg id "$2" '.rounds[$id].waited | sort | join(" ")'
}
for parent in p n n2; do
	got=$(waited_of "$(comments_for "$parent" 40)" r1)$(printf '/')$(waited_of "$(comments_for "$parent" 40)" r2)
	[[ $got == 'a b/b x' ]] || { printf '後の回だけに結び付く（親 %s）を期待したが %s\n' "$parent" "$got" >&2; exit 1; }
	got=$(waited_of "$(comments_for "$parent" 20)" r1)$(printf '/')$(waited_of "$(comments_for "$parent" 20)" r2)
	[[ $got == 'b x/a b' ]] || { printf '2 つの回の間の頼み直しは前の回だけ（親 %s）を期待したが %s\n' "$parent" "$got" >&2; exit 1; }
done
echo 'PASS cli-lib-retry-round: 回が 2 つあっても、頼み直しは直前の 1 つの回だけに結び付き、前の回の待つロールを置き換えない（親が回の親・知らせ・入れ子の知らせの 6 通り）'
