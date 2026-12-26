#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

fail() { echo "失敗: ${0##*/} の ${BASH_LINENO[0]} 行目の確認: $*" >&2; exit 1; }

x=agent-x
fixture agent-get | jq --arg a "$a" --arg b "$b" --arg x "$x" '. as $base | [
	$base + {id: $a, name: "demo-claude-code-reviewer-squad", archived_at: null},
	$base + {id: $x, name: "demo-codex-code-reviewer-squad", archived_at: null},
	$base + {id: $b, name: "demo-qa-squad", archived_at: null},
	$base + {id: "orchestrator", name: "orchestrator", archived_at: null}
]' >"$test_dir/agents.json"
fixture squad-list | jq '[. + {id:"squad-test", name:"demo-squad", leader_id:"orchestrator", archived_at:null}]' >"$test_dir/squads.base.json"
fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$a" "$x" "$b" >"$test_dir/members.json"
export MULTICA_AGENT_ID=orchestrator

watched() { jq -sr '[.[] | select(.[0:3] == ["issue", "wakeup", "create"]) | index("--filter-agent-id") as $i | select($i != null) | .[$i+1]] | sort | join(" ")' "$test_dir/calls.jsonl"; }
retry_now() { (cd "$test_dir" && bash "$script" retry test-issue trigger-comment); }
retry_text='実行が失敗か取り消しで終わったため、頼み直します。'

prepare() {
	reset_calls
	jq 'map(if .id == "round" then . + {parent_id: "trigger-comment"} else . end)' <<<"$(round_comments; cat "$test_dir/comments.json")" >"$test_dir/comments.json"
	: >"$test_dir/runs.json"
	{
		run_fixture "$a" running "$((round_ts + 30))" '' trigger-comment | jq --arg id "$reply_run_id" '.id = $id | .agent_id = "orchestrator"'
		for spec in "$@"; do
			IFS=: read -r who state ts error trigger <<<"$spec"
			case $who in a) who=$a ;; b) who=$b ;; x) who=$x ;; esac
			run_fixture "$who" "$state" "$((round_ts + ts))" "$error" "${trigger:-round}" | jq --arg id "run-$who-$ts" '.id = $id'
		done
	} | jq -s '.' >"$test_dir/runs.json"
	export MULTICA_TASK_ID=$reply_run_id
}

with_retry_comment() {
	local content=$1
	jq --slurpfile comment "$test_dir/comment-prototype.json" --arg content "$content" --arg time "$(jq -nr --argjson ts "$((round_ts + 20))" '$ts | todateiso8601')" \
		'. + [$comment[0] + {id: "retry-comment", parent_id: "trigger-comment", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' \
		"$test_dir/comments.json" >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
}

prepare a:failed:1:利用上限
printf 'ロール: code-reviewer codex-code-reviewer\n前の結果: code-reviewer [prev](#comment-prev)\n振り分け: code-reviewer 側を替えた\n使用率の確認: review は待たない\n' >"$test_dir/usage-out"
[[ $(retry_now) == '頼み直しの依頼: posted-1' ]] || fail "$(retry_now 2>&1 || true)"
[[ $(<"$test_dir/usage-calls") == "pick test-issue review $a --via retry" ]] || fail "$(<"$test_dir/usage-calls")"
assert_jq -s --arg x "$x" --arg a "$a" '
	length == 1 and (.[0] | (.args | index("--parent") as $i | .[$i+1] == "trigger-comment")
	and (.body | startswith("[@demo-codex-code-reviewer-squad](mention://agent/" + $x + ") " + "'"$retry_text"'\n")
		and contains("\n代わりのロール: " + $a + " " + $x + "\n")
		and contains("\n前の結果: code-reviewer [prev](#comment-prev)")
		and (contains("振り分け:") | not))
	and (.args | index("--idempotency-key") != null))' "$test_dir/posted.jsonl"
[[ $(watched) == "$b $x" ]] || fail "$(watched)"
echo 'PASS retry: 側を替えて頼み、代わりのロールの行と前の結果の行を書き、監視を代わりのロールで入れ直す'

prepare a:failed:1:タイムアウト
printf 'ロール: code-reviewer claude-code-reviewer\n' >"$test_dir/usage-out"
[[ $(retry_now) == '頼み直しの依頼: posted-1' ]] || fail
assert_jq -s --arg a "$a" '.[0].body | contains("[@demo-claude-code-reviewer-squad](mention://agent/" + $a + ")") and (contains("代わりのロール:") | not) and (contains("前の結果:") | not)' "$test_dir/posted.jsonl"
[[ $(watched) == "$a $b" ]] || fail "$(watched)"
echo 'PASS retry: 側が変わらないときは同じロールを頼み、代わりのロールの行を書かない'

prepare a:cancelled:1: b:failed:2:利用上限
printf 'ロール: code-reviewer codex-code-reviewer\nロール: qa qa\n' >"$test_dir/usage-out"
[[ $(retry_now) == '頼み直しの依頼: posted-1' ]] || fail
[[ $(<"$test_dir/usage-calls") == "pick test-issue review $a $b --via retry" || $(<"$test_dir/usage-calls") == "pick test-issue review $b $a --via retry" ]] || fail "$(<"$test_dir/usage-calls")"
assert_jq -s --arg x "$x" --arg a "$a" --arg b "$b" '.[0].body | contains("mention://agent/" + $x) and contains("mention://agent/" + $b)
	and contains("代わりのロール: " + $a + " " + $x) and (contains("代わりのロール: " + $b) | not)' "$test_dir/posted.jsonl"
echo 'PASS retry: 失敗した観点が複数あれば 1 回の投稿でまとめて頼む'


cp "$test_dir/agents.json" "$test_dir/agents.normal.json"
cp "$test_dir/squads.base.json" "$test_dir/squads.normal.json"
long_member=$(python3 -I -c 'print("member" * 25)')
jq --arg name "$long_member" 'map(.name |= sub("-squad$"; "-" + $name))' \
	"$test_dir/agents.normal.json" >"$test_dir/agents.json"
jq --arg name "$long_member" '.[0].name = ("demo-" + $name)' \
	"$test_dir/squads.normal.json" >"$test_dir/squads.base.json"
prepare a:cancelled:1: b:failed:2:利用上限
printf 'ロール: code-reviewer claude-code-reviewer\nロール: qa qa\n' >"$test_dir/usage-out"
[[ $(retry_now) == '頼み直しの依頼: posted-1' ]] || fail '長い名前のロールを頼み直せない'
jq -rs '.[0].body' "$test_dir/posted.jsonl" | "$root/common/monitor/squad-card" count -
assert_jq -s --arg a "$a" --arg b "$b" 'length == 1 and (.[0].body | contains("返事の待ち: 頼み直すロール ") and contains("mention://agent/" + $a) and contains("mention://agent/" + $b))' "$test_dir/posted.jsonl"
with_retry_comment "$(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
squad_cli_control state "$(<"$test_dir/comments.json")" '["orchestrator"]' null |
	jq -e --arg a "$a" --arg b "$b" '.retry_triggers["retry-comment"] == ([$a, $b] | sort)' >/dev/null
mv "$test_dir/agents.normal.json" "$test_dir/agents.json"
mv "$test_dir/squads.normal.json" "$test_dir/squads.base.json"
echo 'PASS retry: ロールの名前が長くても、すべてのロールに 300 字以内の 1 件で頼む'

for code in 3 4; do
	prepare a:failed:1:利用上限
	printf '使用率の待ち: 両方のランタイムが上限に達した\n再開: 2026-12-23T00:00:00Z\n' >"$test_dir/usage-out"
	echo "$code" >"$test_dir/usage-status"
	status=0
	retry_now >"$test_dir/retry-output" || status=$?
	[[ $status == "$code" && $(<"$test_dir/retry-output") == '使用率の待ち: 両方のランタイムが上限に達した' && ! -s $test_dir/posted.jsonl && $(watched) == '' ]] || fail "終了 $status: $(<"$test_dir/retry-output")"
done
echo 'PASS retry: 使用率の待ちは使用率の待ちの行だけを出し、投稿も監視もしない'

prepare a:failed:1:利用上限
echo 1 >"$test_dir/usage-status"
status=0
retry_now >/dev/null 2>&1 || status=$?
[[ $status == 1 && ! -s $test_dir/posted.jsonl ]] || fail
echo 'PASS retry: 使用率を確認できなければ、投稿せず失敗で止まる'

prepare
[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl && ! -f $test_dir/usage-calls ]] || fail
prepare a:running:1:
[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl ]] || fail
echo 'PASS retry: 失敗も取り消しもなければ、頼まない'

prepare a:failed:1:利用上限
bash "$script" status test-issue >"$test_dir/status-output" || fail
grep -Fq '`squad-review-wait retry test-issue <きっかけのコメント>` を実行する。' "$test_dir/status-output" || fail "$(<"$test_dir/status-output")"
(cd "$test_dir" && MULTICA_AGENT_ID=$a bash "$script" retry test-issue trigger-comment) >/dev/null 2>&1 && fail 'リーダー以外が頼み直せた'
[[ ! -s $test_dir/posted.jsonl ]] || fail
echo 'PASS retry: status が retry を案内し、リーダー以外は頼み直せない'

prepare a:failed:1:利用上限 x:failed:25:利用上限:retry-comment
with_retry_comment "[@demo-codex-code-reviewer-squad](mention://agent/$x) ${retry_text}"$'\n\n'"代わりのロール: $a $x"
bash "$script" status test-issue >"$test_dir/status-output" || fail
[[ $(<"$test_dir/status-output") == *'返事の待ち: 頼み直しても失敗しました。致命的な問題（進められない）で止まる'* ]] || fail "$(<"$test_dir/status-output")"
[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl ]] || fail
echo 'PASS retry: 代わりのロールも失敗したら、回の数に入れて致命的な問題で止め、もう頼まない'

prepare a:failed:1:利用上限 x:running:25::retry-comment
with_retry_comment "[@demo-codex-code-reviewer-squad](mention://agent/$x) ${retry_text}"$'\n\n'"代わりのロール: $a $x"
bash "$script" status test-issue >"$test_dir/status-output" || fail
[[ $(<"$test_dir/status-output") != *'頼み直し'* ]] || fail "$(<"$test_dir/status-output")"
[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* ]] || fail
echo 'PASS retry: 代わりのロールが動いている間は、待つだけで頼み直さない'

with_notice() {
	local id=$1 parent=$2 sec=$3
	jq --slurpfile comment "$test_dir/comment-prototype.json" --arg id "$id" --arg parent "$parent" \
		--arg time "$(jq -nr --argjson ts "$((round_ts + sec))" '$ts | todateiso8601')" \
		'. + [$comment[0] + {id: $id, parent_id: $parent, author_type: "system", author_id: "system", created_at: $time, content: "実行が失敗しました。"}]' \
		"$test_dir/comments.json" >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
}
with_retry_under() {
	local parent=$1 content=$2
	jq --slurpfile comment "$test_dir/comment-prototype.json" --arg parent "$parent" --arg content "$content" \
		--arg time "$(jq -nr --argjson ts "$((round_ts + 21))" '$ts | todateiso8601')" \
		'. + [$comment[0] + {id: "retry-comment", parent_id: $parent, author_type: "agent", author_id: "orchestrator", created_at: $time, content: $content}]' \
		"$test_dir/comments.json" >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
}
status_text() { bash "$script" status test-issue 2>&1; }

for parent in notice notice-2; do
	subs=$'\n\n'"代わりのロール: $a $x"
	build() {
		with_notice notice trigger-comment 10
		if [[ $parent == notice-2 ]]; then with_notice notice-2 notice 15; fi
		with_retry_under "$parent" "[@${2:-demo-codex-code-reviewer-squad}](mention://agent/${3:-$x}) ${retry_text}${1}"
	}

	prepare a:failed:1:利用上限 x:running:25::retry-comment
	build "$subs"
	out=$(status_text) || fail "$out"
	[[ $out != *'頼み直'* ]] || fail "$parent 動いている: $out"
	[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl ]] || fail "$parent 動いている"

	prepare a:failed:1:利用上限 x:failed:25:利用上限:retry-comment
	build "$subs"
	out=$(status_text) || fail "$out"
	[[ $out == *'頼み直しても失敗しました。致命的な問題（進められない）で止まる'* ]] || fail "$parent 側が変わって失敗: $out"
	[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl ]] || fail "$parent 側が変わって失敗"

	prepare a:failed:1:利用上限 a:failed:25:利用上限:retry-comment
	build "" demo-claude-code-reviewer-squad "$a"
	out=$(status_text) || fail "$out"
	[[ $out == *'頼み直しても失敗しました。致命的な問題（進められない）で止まる'* ]] || fail "$parent 同じロールで失敗: $out"
	[[ $(retry_now) == '頼み直しを頼まない: 頼み直すロールがいない'* && ! -s $test_dir/posted.jsonl ]] || fail "$parent 同じロールで失敗"

	prepare a:failed:1:利用上限 x:failed:25:利用上限:retry-comment
	build "$subs"
	with_raw result-x "$x" agent 30 $'/note\n返事の回: round\n確認したコミット: abc\n設計への指摘: なし' <"$test_dir/comments.json" >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
	out=$(status_text) || fail "$out"
	[[ $out == *'codex-code-reviewer: '*'result-x'* && $out != *'頼み直しても失敗しました'* ]] || fail "$parent 結果: $out"
done
echo 'PASS retry: 失敗の知らせの下に頼み直しを投稿しても（知らせの入れ子も）、回に結び付けて数える'

prepare a:failed:1:利用上限 x:running:25::retry-comment
with_notice notice missing-comment 10
with_retry_under notice "[@demo-codex-code-reviewer-squad](mention://agent/$x) ${retry_text}"$'\n\n'"代わりのロール: $a $x"
out=$(status_text) || fail "$out"
[[ $out == *'1 回だけ頼み直す'* ]] || fail "回に結び付かない頼み直しを数えた: $out"
echo 'PASS retry: 親をたどっても回に着かない頼み直しは、止まらずに回へ結び付けない'
