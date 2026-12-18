#!/usr/bin/env bash

source "$root/tests/review-wait-test-lib.sh"

export REVIEW_WAIT_RECOVER_A=$a REVIEW_WAIT_RECOVER_B=$b
mkdir -p "$test_dir/keys"
mv "$test_dir/bin/multica" "$test_dir/bin/multica-base"
cp "$test_dir/comment-prototype.json" "$test_dir/comment-object.json"

cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$REVIEW_WAIT_TEST_DIR
lock() { while ! mkdir "$dir/lock" 2>/dev/null; do command sleep 0.05; done; }
unlock() { rmdir "$dir/lock"; }
gate() {
	[[ -d $dir/gate-$1 ]] || return 0
	: >"$dir/gate-$1/$$"
	local i
	for ((i = 0; i < 1200; i++)); do
		(($(ls "$dir/gate-$1" | wc -l) < 2)) || return 0
		command sleep 0.05
	done
	echo "もう一方の投稿が来ない: $1" >&2
	exit 1
}
case "${1-} ${2-} ${3-}" in
'issue comment add') ;;
'issue wakeup create')
	lock
	"$dir/bin/multica-base" "$@"
	n=$(($(<"$dir/clock") + 1))
	echo "$n" >"$dir/clock"
	jq --arg id "watch-$n" --rawfile instruction <(jq -rs '.[-1].instruction' "$dir/instructions.jsonl") --slurpfile base "$dir/rule-object.json" \
		'. + [$base[0] + {id: $id, enabled: true, instruction: $instruction}]' "$dir/rules.json" >"$dir/rules.next"
	mv "$dir/rules.next" "$dir/rules.json"
	unlock
	exit 0
	;;
'issue wakeup delete')
	lock
	"$dir/bin/multica-base" "$@"
	jq --arg id "$5" 'map(select(.id != $id))' "$dir/rules.json" >"$dir/rules.next"
	mv "$dir/rules.next" "$dir/rules.json"
	unlock
	exit 0
	;;
*) exec "$dir/bin/multica-base" "$@" ;;
esac
args=("$@")
parent=
file=
key=
while (($#)); do
	case $1 in
	--parent) parent=$2; shift ;;
	--content-file) file=$2; shift ;;
	--idempotency-key) key=$2; shift ;;
	esac
	shift
done
if [[ -f $dir/hook && -f $dir/hook-match ]] && grep -Fq -f "$dir/hook-match" "$file"; then
	mv "$dir/hook" "$dir/hook-ran"
	bash "$dir/hook-ran" >"$dir/hook-output" 2>&1 || { cat "$dir/hook-output" >&2; exit 1; }
fi
! grep -Fq '返事の待ち: 次の依頼を決めます' "$file" || gate record
lock
trap unlock EXIT
if [[ -n $key && -f $dir/keys/$key ]]; then
	cat "$dir/keys/$key"
	exit 0
fi
out=$("$dir/bin/multica-base" "${args[@]}")
id=$(jq -r .id <<<"$out")
n=$(($(<"$dir/clock") + 1))
echo "$n" >"$dir/clock"
jq --slurpfile base "$dir/comment-object.json" --arg id "$id" --arg who "${MULTICA_AGENT_ID:-orchestrator}" --arg parent "$parent" \
	--rawfile content "$file" --arg time "$(jq -nr --argjson ts "$(($(<"$dir/round-ts") + n))" '$ts | todateiso8601')" \
	'. + [$base[0] + {id: $id, author_type: "agent", author_id: $who, parent_id: $parent, created_at: $time, content: $content, source_task_id: null}]' \
	"$dir/comments.json" >"$dir/comments.next"
mv "$dir/comments.next" "$dir/comments.json"
[[ -z $key ]] || printf '%s\n' "$out" >"$dir/keys/$key"
unlock
trap - EXIT
! grep -Fq '返事の回: ' "$file" || gate result
printf '%s\n' "$out"
EOF
chmod +x "$test_dir/bin/multica"

cat >"$test_dir/model.jq" <<'EOF'
def requests($role): [to_entries[] | select(.value.author_id == "orchestrator"
	and (.value.content | contains("レビュー結果の再報告: round " + $role))) | .key];
. as $comments
| ([requests("")[]] | if length == 0 then "round" else $comments[last].id end) as $epoch
| [$ENV.REVIEW_WAIT_RECOVER_A, $ENV.REVIEW_WAIT_RECOVER_B] | map(. as $role
	| ($comments | requests($role) | last // -1) as $request
	| ([$comments | to_entries[] | select(.value.author_id == $role and .key > $request
		and (.value.content | contains("返事の回: round")))] | last) as $result
	| {role: $role, requested: ($request >= 0), returned: ($result != null),
		readable: (($result.value.content // "") | contains("設計への指摘:"))}) as $roles
| {epoch: $epoch, roles: $roles,
	missing: [$roles[] | select(.returned | not) | .role],
	next: any($comments[]; .content | contains("前の回: round")),
	claim: any($comments[]; (.content | contains("返事の待ち: この回を次へ回します"))
		and (if $epoch == "round" then (.content | contains("世代:") | not) else (.content | contains("世代: " + $epoch)) end)),
	notice: any($comments[]; (.content | contains("返事がそろいました"))
		and (if $epoch == "round" then (.content | contains("世代:") | not) else (.content | contains("世代: " + $epoch)) end))}
EOF

cat >"$test_dir/monitor/squad-review-next" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$REVIEW_WAIT_TEST_DIR
printf '%s\n' "$*" >>"$dir/decide-calls"
if [[ -f $dir/decide-hook ]]; then
	mv "$dir/decide-hook" "$dir/decide-hook-ran"
	bash "$dir/decide-hook-ran" >"$dir/hook-output" 2>&1 || { cat "$dir/hook-output" >&2; exit 1; }
	printf '次の依頼を決められません: 返事の結果が読めない\n返事の一覧:\n- hook\n'
	exit 3
fi
state=$(jq -c -f "$dir/model.jq" "$dir/comments.json")
jq -r .epoch <<<"$state" >>"$dir/decide-epochs"
jq -e '.missing == []' <<<"$state" >/dev/null || printf '%s\n' "$state" >>"$dir/violations"
if [[ $(<"$dir/decide-mode") == auto ]] && jq -e 'all(.roles[]; .readable)' <<<"$state" >/dev/null; then
	mkdir -p tmp
	body=$(mktemp tmp/next.XXXXXX)
	printf '/note\n修正の依頼: 直してください\n前の回: round\n' >"$body"
	MULTICA_AGENT_ID=orchestrator multica issue comment add test-issue --parent round --content-file "$body" --output json >/dev/null
	rm -f -- "$body"
	exit 0
fi
printf '次の依頼を決められません: 返事の結果が読めない\n返事の一覧:\n- demo: 読めない\n'
exit 3
EOF
chmod +x "$test_dir/monitor/squad-review-next"

old_script="$test_dir/monitor/squad-review-wait-old"
sed -e 's/if ! problem=$(squad_cli_control check_report "$parent" <"$body"); then/if false; then/' \
	-e 's/squad_cli_control check_report "$round_id" <"$body" >\/dev\/null || return 1/:/' \
	"$script" >"$old_script"
[[ $(grep -c 'squad_cli_control check_report' "$old_script" || true) == 0 ]] || { echo '古いスクリプトの形を作れない' >&2; exit 1; }

printf '%s\n' '確認したコミット: abc' '✅ qa: 指摘なし' '設計への指摘: なし' >"$test_dir/readable.md"
printf '%s\n' 'result' >"$test_dir/unreadable.md"

fixture issue-wakeups >"$test_dir/rule-object.json"
run_fixture "$a" running "$round_ts" >"$test_dir/run-object.json"

name_of() { if [[ $1 == "$a" ]]; then echo demo-code-reviewer-test; else echo demo-qa-test; fi; }

tick() {
	local n
	n=$(($(<"$test_dir/clock") + 1))
	echo "$n" >"$test_dir/clock"
	echo "$n"
}

set_run() {
	local role=$1 state=$2 trigger=$3 n
	n=$(tick)
	jq --slurpfile base "$test_dir/run-object.json" --arg role "$role" --arg state "$state" --arg trigger "$trigger" --arg id "run-$n" \
		--arg time "$(jq -nr --argjson ts "$((round_ts + n))" '$ts | todateiso8601')" \
		'. + [$base[0] + {id: $id, agent_id: $role, status: $state, trigger_comment_id: $trigger, created_at: $time, error: ""}]' \
		"$test_dir/runs.json" >"$test_dir/runs.next"
	mv "$test_dir/runs.next" "$test_dir/runs.json"
}

end_run() {
	local role=$1 state=$2
	jq --arg role "$role" --arg state "$state" '
		([to_entries[] | select(.value.agent_id == $role) | .key] | last) as $i | .[$i].status = $state' \
		"$test_dir/runs.json" >"$test_dir/runs.next"
	mv "$test_dir/runs.next" "$test_dir/runs.json"
}

run_trigger() {
	jq -r --arg role "$1" '[.[] | select(.agent_id == $role)] | last | .trigger_comment_id' "$test_dir/runs.json"
}

new_round() {
	reset_calls
	round_comments
	jq '.[0].parent_id = "trigger-comment"' "$test_dir/comments.json" >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
	rm -rf "$test_dir/keys" "$test_dir/lock" "$test_dir/gate-record" "$test_dir/gate-result"
	mkdir -p "$test_dir/keys"
	rm -f "$test_dir/hook" "$test_dir/hook-match" "$test_dir/hook-ran" "$test_dir/decide-hook" "$test_dir/decide-hook-ran" \
		"$test_dir/decide-epochs" "$test_dir/violations"
	echo auto >"$test_dir/decide-mode"
	echo 200 >"$test_dir/clock"
	echo "$round_ts" >"$test_dir/round-ts"
	printf '[]' >"$test_dir/runs.json"
	jq -n --slurpfile base "$test_dir/rule-object.json" --arg mark "$mark" '
		[{id: "round-wait", text: ""}, {id: "round-timeout", text: " --timeout trigger-comment"}]
		| map(.text as $text | $base[0] + {id: .id, enabled: true,
			instruction: ($mark + "\n`squad-review-wait status test-issue" + $text + "` を実行し、`leader-review-request.md` の「他のきっかけで起きたとき」に従ってください。\n")})' \
		>"$test_dir/rules.json"
	set_run "$a" running round
	set_run "$b" running round
	export REVIEW_WAIT_TEST_NOW=1792947600
}

in_dir() { (cd "$test_dir" && "$@"); }

report_as() {
	local role=$1 parent=$2 kind=$3 tool=$script file=$test_dir/readable.md
	if [[ $kind == U ]]; then
		tool=$old_script
		file=$test_dir/unreadable.md
	fi
	in_dir env MULTICA_AGENT_ID="$role" bash "$tool" report test-issue "$parent" "$file"
}

return_role() {
	local role=$1 kind=$2 parent
	parent=$(run_trigger "$role")
	! running_for "$role" retry || parent=round
	case $kind in
	R | U)
		report_as "$role" "$parent" "$kind" >"$test_dir/report-output" 2>"$test_dir/report-error" ||
			{ cat "$test_dir/report-output" "$test_dir/report-error" >&2; fail "report が失敗した: $(name_of "$role") $kind"; }
		end_run "$role" completed
		;;
	N) end_run "$role" completed ;;
	F) end_run "$role" failed ;;
	esac
}

leader() {
	in_dir env MULTICA_AGENT_ID=orchestrator bash "$script" "$@" 2>"$test_dir/leader-error" ||
		{ cat "$test_dir/leader-error" >&2; fail "リーダーの $1 が失敗した"; }
}

recover_now() {
	local before after id role
	before=$(jq -s length "$test_dir/posted.jsonl")
	recover_output=$(leader recover test-issue trigger-comment)
	after=$(jq -s length "$test_dir/posted.jsonl")
	for ((id = before; id < after; id++)); do
		role=$(jq -rs --argjson i "$id" '.[$i].body | capture("レビュー結果の再報告: round (?<role>[^\n]+)") | .role' "$test_dir/posted.jsonl")
		set_run "$role" running "posted-$((id + 1))"
	done
}

proceed_now() { proceed_output=$(leader proceed test-issue trigger-comment); }

status_now() { status_output=$(leader status test-issue "$@"); }

model() { jq -c -f "$test_dir/model.jq" "$test_dir/comments.json"; }

state_now() {
	local comments
	comments=$(jq '
		def ts: . as $t
			| ($t | sub("\\.[0-9]+"; "") | sub("[+-]00:00$"; "Z") | fromdateiso8601)
			+ ((($t | capture("\\.(?<f>[0-9]+)") | .f) // "0") | ("0." + .) | tonumber);
		map(. + {ts: (.created_at | ts)}) | sort_by(.ts)' "$test_dir/comments.json")
	squad_cli_control state "$comments" '["orchestrator"]' null
}

decides() { if [[ -f $test_dir/decide-epochs ]]; then wc -l <"$test_dir/decide-epochs" | tr -d ' '; else echo 0; fi; }

decides_of() { if [[ -f $test_dir/decide-epochs ]]; then grep -Fxc "$1" "$test_dir/decide-epochs" || true; else echo 0; fi; }

has_watch() { jq -e --arg text "$1" 'any(.[]; .instruction | contains($text))' "$test_dir/rules.json" >/dev/null; }

comment_count() { jq --arg text "$1" '[.[] | select(.content | contains($text))] | length' "$test_dir/comments.json"; }

label=

fail() {
	printf '失敗: %s: %s\n' "$label" "$*" >&2
	exit 1
}

check_invariants() {
	local before=$1 after epoch role
	[[ ! -s $test_dir/violations ]] || fail "(a) 返っていないロールがいるのに decide が流れた: $(<"$test_dir/violations")"
	[[ ! -f $test_dir/decide-epochs || -z $(sort "$test_dir/decide-epochs" | uniq -d) ]] ||
		fail "(b) 同じ世代の decide が 2 回流れた: $(paste -sd, "$test_dir/decide-epochs")"
	after=$(model)
	epoch=$(jq -r .epoch <<<"$after")
	if jq -e '.missing == []' <<<"$after" >/dev/null; then
		if jq -e --arg epoch "$epoch" '.epoch == $epoch and .missing != [] and (.next | not) and (.claim | not)' <<<"$before" >/dev/null; then
			[[ $(decides_of "$epoch") == 1 ]] || fail "(b) 世代 $epoch の返事がそろったのに decide が $(decides_of "$epoch") 回"
		fi
		jq -e '.next or .claim or .notice' <<<"$after" >/dev/null || fail "(c) 全員が返って止まった回に知らせがない: $after"
	elif jq -e '(.next or .claim) | not' <<<"$after" >/dev/null; then
		for role in $(jq -r '.missing[]' <<<"$after"); do
			if jq -e --arg role "$role" 'any(.roles[]; .role == $role and .requested)' <<<"$after" >/dev/null; then
				has_watch "--recovery-timeout round $role" || fail "(c) 再報告を待つ $(name_of "$role") の期限の監視がない"
			else
				has_watch '--timeout trigger-comment' || fail "(c) 返事を待つ $(name_of "$role") の回の監視がない"
			fi
		done
	fi
}

running_for() {
	jq -e --arg role "$1" --arg kind "$2" --slurpfile comments "$test_dir/comments.json" '
		[.[] | select(.agent_id == $role)] | last
		| .status == "running" and (.trigger_comment_id as $id
			| if $id == "round" then "initial"
			  elif any($comments[0][]; .id == $id and (.content | contains("レビュー結果の再報告"))) then "recovery"
			  else "retry" end) == $kind' "$test_dir/runs.json" >/dev/null
}

retry_failed() {
	local role id
	for role in "$a" "$b"; do
		jq -e --arg role "$role" '[.[] | select(.agent_id == $role)] | last | .status == "failed" and .trigger_comment_id == "round"' \
			"$test_dir/runs.json" >/dev/null || continue
		printf '[@%s](mention://agent/%s) もう一度お願いします。\n' "$(name_of "$role")" "$role" >"$test_dir/retry.md"
		id=$(in_dir env MULTICA_AGENT_ID=orchestrator multica issue comment add test-issue --parent round \
			--content-file "$test_dir/retry.md" --output json | jq -r .id)
		set_run "$role" running "$id"
	done
}

apply_token() {
	local token=$1 kind_a=$2 kind_b=$3 kind
	kind=${token:1}
	kind=${kind:-R}
	case $token in
	a) return_role "$a" "$kind_a" ;;
	b) return_role "$b" "$kind_b" ;;
	c) recover_now ;;
	p) proceed_now ;;
	s) status_now ;;
	r) retry_failed ;;
	v) ! running_for "$a" retry || return_role "$a" R ;;
	w) ! running_for "$b" retry || return_role "$b" R ;;
	x | x[RUFN]) ! running_for "$a" recovery || return_role "$a" "$kind" ;;
	y | y[RUFN]) ! running_for "$b" recovery || return_role "$b" "$kind" ;;
	esac
}

run_order() {
	local kind_a=$1 kind_b=$2 order=$3 token before
	new_round
	for token in $order; do
		label="組 ${kind_a}${kind_b} 順番 [${order}] の出来事 ${token}"
		before=$(model)
		apply_token "$token" "$kind_a" "$kind_b"
		check_invariants "$before"
	done
}
