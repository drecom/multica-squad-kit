#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

fail() { echo "失敗: ${0##*/}: $*" >&2; exit 1; }

x=agent-x
impl=agent-impl
fixture agent-get | jq --arg a "$a" --arg b "$b" --arg x "$x" --arg impl "$impl" '. as $base | [
	$base + {id: $a, name: "demo-claude-code-reviewer-squad", archived_at: null},
	$base + {id: $x, name: "demo-codex-code-reviewer-squad", archived_at: null},
	$base + {id: $b, name: "demo-qa-squad", archived_at: null},
	$base + {id: $impl, name: "demo-claude-implementer-squad", archived_at: null},
	$base + {id: "orchestrator", name: "orchestrator", archived_at: null}
]' >"$test_dir/agents.base.json"
fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$a" "$x" "$b" "$impl" >"$test_dir/members.base.json"
fixture squad-list | jq '[. + {id:"squad-test", name:"demo-squad", leader_id:"orchestrator", archived_at:null}]' >"$test_dir/squads.base.json"
export SQUAD_CLI_VIEWPOINT_ISSUE=test-issue

leaders='["orchestrator"]'
principals=null
round_line="返事を待つロール: [@review](mention://agent/$a) [@qa](mention://agent/$b)"
substitute_line="代わりのロール: $a $x"

comments_by() {
	fixture issue-comments agent | jq --arg a "$a" --arg b "$b" --arg x "$x" --arg author "$1" --arg round "$round_line" --arg range "$SQUAD_READ_RANGE_REVIEW" --arg sub "$substitute_line" '. as $base | [
		$base + {id: "round", author_type: "agent", author_id: "orchestrator", created_at: "2026-12-01T00:00:00.000Z",
			content: ($round + "\n観点: qa（テスト）\n" + $range)},
		$base + {id: "retry", parent_id: "round", author_type: "agent", author_id: $author, created_at: "2026-12-01T00:01:00.000Z",
			content: ("[@codex](mention://agent/" + $x + ") 頼み直します。\n\n" + $sub)}]'
}

inputs=(
	'担当がスクワッド|squad|b|orchestrator|'
	'担当がロールで実行者がリーダーでない|agent|b|orchestrator|'
	'担当がロールで実行者がリーダー|agent|orchestrator|orchestrator|'
	'実行者の ID がない|agent||orchestrator|'
	'スクワッドの一覧を読めない|agent|b|orchestrator|squads'
	'メンバーの一覧を読めない|agent|b|orchestrator|members'
	'エージェントを読めない|agent|b|orchestrator|agents'
	'行をリーダーでないエージェントが書いた|agent|b|agent-impl|'
)

entries=(
	'ci-check|skip|second_line'
	'ci-now|skip|squad_author'
	'update-branch|read|merge_requested'
	'ci-wait|read|state'
	'report|read|report_target'
	'scope|read|scope'
	'status|read|state'
	'proceed|read|state'
	'recover|read|state'
	'notice|read|notice'
	'decide|read|analyze'
	'diagnose|read|analyze'
	'pick|skip|explicit_map'
)

call() {
	local comments=$1
	case $2 in
	second_line) squad_cli_second_line_counted "$comments" abc ;;
	squad_author) squad_cli_control squad_author "$comments" "$leaders" null round ;;
	merge_requested) squad_cli_merge_requested test-issue "$comments" "$leaders" abc ;;
	state) squad_cli_state test-issue "$comments" "$leaders" ;;
	report_target) squad_cli_control report_target "$comments" "$leaders" null round "$b" ;;
	scope) squad_cli_scope "$comments" "$leaders" round "$x" ;;
	notice) squad_cli_control notice "$comments" "$leaders" null squad-test round "$a" ;;
	analyze) squad_cli_control analyze "$comments" "$leaders" '["P"]' round ;;
	explicit_map) SQUAD_CLI_VIEWPOINTS='{}' squad_cli_control latest_result "$comments" '[]' null review ;;
	esac
}

run_input() {
	local spec=$1 name type executor writer broken id
	IFS='|' read -r name type executor writer broken <<<"$spec"
	cp "$test_dir/agents.base.json" "$test_dir/agents.json"
	cp "$test_dir/members.base.json" "$test_dir/members.json"
	cp "$test_dir/squads.base.json" "$test_dir/squads.json"
	case $type in
	squad) id=squad-test ;;
	agent) id=$impl ;;
	esac
	jq --arg type "$type" --arg id "$id" '. + {assignee_type: $type, assignee_id: $id}' "$test_dir/issue.base.json" >"$test_dir/issue.json"
	[[ -z $broken ]] || rm -f "$test_dir/$broken.json"
	case $executor in
	b) export MULTICA_AGENT_ID=$b ;;
	orchestrator) export MULTICA_AGENT_ID=orchestrator ;;
	'') unset MULTICA_AGENT_ID ;;
	esac
	comments_by "$writer" >"$test_dir/table-comments.json"
}

for entry in "${entries[@]}"; do
	squad_result=
	IFS='|' read -r label mode what <<<"$entry"
	for spec in "${inputs[@]}"; do
		IFS='|' read -r name _ <<<"$spec"
		run_input "$spec"
		code=0
		out=$(call "$(<"$test_dir/table-comments.json")" "$what" 2>"$test_dir/table-error") || code=$?
		case $name in
		'スクワッドの一覧を読めない' | 'メンバーの一覧を読めない' | 'エージェントを読めない') unreadable=1 ;;
		*) unreadable=0 ;;
		esac
		if [[ $mode == read && $unreadable == 1 ]]; then
			((code != 0)) || fail "${label} / ${name}: 読めないのに終了 0: $out"
			[[ $out != *'読む範囲: 従う'* ]] || fail "${label} / ${name}: 読めないのに従うと出した"
			continue
		fi
		if [[ $what == scope && $name == 行をリーダーでないエージェントが書いた ]]; then
			[[ $out == '読む範囲: 従わない（待つロールにいない）' ]] || fail "${label} / ${name}: リーダーでない行の代わりのロールを数えた: $out"
			continue
		fi
		[[ $what != scope || $unreadable == 1 ]] || [[ $out == '読む範囲: 従う' ]] || fail "${label} / ${name}: 従うと出さなかった: $out"
		((code == 0)) || fail "${label} / ${name}: 終了 ${code}（標準エラー: $(<"$test_dir/table-error")）"
		[[ $name != 行をリーダーでないエージェントが書いた ]] || continue
		if [[ $name == 担当がスクワッド ]]; then
			squad_result=$out
		else
			[[ $out == "$squad_result" ]] || fail "${label} / ${name}: 担当がスクワッドのときと結果が違う"
		fi
	done
	echo "PASS table: ${label}（${mode}）"
done

for spec in "${inputs[@]:0:4}"; do
	run_input "$spec"
	map=$(squad_cli_viewpoints_of_comments "$(<"$test_dir/table-comments.json")") || fail "対応表を読めない: $spec"
	jq -e --arg a "$a" --arg x "$x" --arg b "$b" --arg impl "$impl" \
		'. == {($a): "code-reviewer", ($x): "code-reviewer", ($b): "qa", ($impl): "claude-implementer"}' <<<"$map" >/dev/null || fail "対応表が違う: $map"
done
run_input "${inputs[7]}"
[[ $(squad_cli_viewpoints_of_comments "$(<"$test_dir/table-comments.json")") == '{}' ]] || fail 'リーダーでない行が候補になった'
echo 'PASS table: 対応表は、リーダーの行なら担当に関わらず同じ、リーダーでない行なら空'

run_input "${inputs[0]}"
base_comments=$(comments_by orchestrator)
base_map=$(jq -cn --arg a "$a" --arg x "$x" --arg b "$b" --arg impl "$impl" '{($a): "code-reviewer", ($x): "code-reviewer", ($b): "qa", ($impl): "claude-implementer"}')

waiting_of() {
	SQUAD_CLI_VIEWPOINTS=$2 squad_cli_state test-issue "$1" "$leaders" | jq -c '.waiting | sort'
}

expect_waiting() {
	local label=$1 filter=$2 map=$3 want=$4 comments got
	comments=$(jq --arg a "$a" --arg x "$x" --arg b "$b" --arg impl "$impl" "$filter" <<<"$base_comments")
	got=$(waiting_of "$comments" "$map") || fail "${label}: 待つロールを読めない"
	[[ $got == "$want" ]] || fail "${label}: 待つロールが違う（期待 ${want}、実際 ${got}）"
}

unchanged=$(jq -cn --arg a "$a" --arg b "$b" '[$a, $b] | sort')
swapped=$(jq -cn --arg x "$x" --arg b "$b" '[$x, $b] | sort')
other_map=$(jq -c --arg x "$x" '.[$x] = "claude-implementer"' <<<"$base_map")
failed_map=$(jq -c --arg impl "$impl" '.[$impl] = "code-reviewer"' <<<"$base_map")
waited_map=$(jq -c --arg b "$b" '.[$b] = "code-reviewer"' <<<"$base_map")

expect_waiting '代わりのロール（対照）: リーダーの行は数える' '.' "$base_map" "$swapped"
expect_waiting '数えない: リーダーでない作者' '(.[] | select(.id == "retry") | .author_id) = $impl' "$base_map" "$unchanged"
expect_waiting '数えない: 代わりのロールへのメンションがない' '(.[] | select(.id == "retry") | .content) |= sub("\\[@codex\\]\\(mention://agent/[^)]*\\) "; "")' "$base_map" "$unchanged"
expect_waiting '数えない: 観点が違う' '.' "$other_map" "$unchanged"
expect_waiting '数えない: 待つロールにない失敗したロール' '(.[] | select(.id == "retry") | .content) |= sub("代わりのロール: \\S+"; "代わりのロール: " + $impl)' "$failed_map" "$unchanged"
expect_waiting '数えない: 回のスレッドの外（親がない）' '(.[] | select(.id == "retry")) |= del(.parent_id)' "$base_map" "$unchanged"
expect_waiting '数えない: 回のスレッドの外（別のスレッド）' '. + [.[0] + {id: "other", created_at: "2026-12-01T00:00:30.000Z", content: "別の話"}] | (.[] | select(.id == "retry") | .parent_id) = "other"' "$base_map" "$unchanged"
expect_waiting '数えない: 頼むロールがすでに待つロール' '(.[] | select(.id == "retry") | .content) |= (sub("\\[@codex\\]\\(mention://agent/[^)]*\\)"; "[@qa](mention://agent/" + $b + ")") | sub("代わりのロール: \\S+ \\S+"; "代わりのロール: " + $a + " " + $b))' "$waited_map" "$unchanged"
echo 'PASS table: 担当がスクワッドのタスクで、代わりのロールの行を数えない 6 つの条件が、それぞれ待つロールを変えない'
