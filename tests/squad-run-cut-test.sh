#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/run-cut-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export RUN_CUT_TEST_DIR=$test_dir
stub_dir=$test_dir/stub
monitor=$test_dir/monitor
work=$test_dir/work
mkdir -p "$test_dir/bin" "$test_dir/guard" "$stub_dir" "$monitor" "$work"

cp common/monitor/squad-run-cut common/monitor/squad-cli-lib common/monitor/squad-run-cut-values "$monitor/"
cp common/monitor/squad-task-id common/monitor/squad-ctype-lib "$monitor/"
cp common/guard/task_env.py "$test_dir/guard/"
script=$monitor/squad-run-cut

cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
dir=$RUN_CUT_TEST_DIR/stub
printf '%s\n' "$*" >>"$dir/calls.log"
if [[ -n ${MULTICA_TASK_ENV_FILE-} && $(env) == *fake-run-cut-env-token* ]]; then
	touch "$dir/token-in-cli-env"
fi
next() {
	local n=0
	[[ -f $dir/count-$1 ]] && n=$(<"$dir/count-$1")
	n=$((n + 1))
	printf '%s\n' "$n" >"$dir/count-$1"
	printf '%s\n' "$n"
}
flag() { [[ -f $dir/$1 ]]; }
case "${1-} ${2-} ${3-}" in
"issue run-messages"*)
	flag run-messages-fail && exit 1
	if flag next-task-env.json; then mv "$dir/next-task-env.json" "$MULTICA_TASK_ENV_FILE"; fi
	cat "$dir/run-messages.json" ;;
"issue comment list")
	flag comment-list-fail && exit 1
	cat "$dir/comments.json" ;;
"issue comment add")
	flag comment-add-fail && exit 1
	flag reject-add && { cat "$dir/reject-add" >&2; exit 1; }
	n=$(next comment)
	body=
	for ((i = 1; i <= $#; i++)); do
		if [[ ${!i} == --content-file ]]; then j=$((i + 1)); body=${!j}; fi
	done
	cp "$body" "$dir/posted-$n.md"
	printf '{"id":"posted-%s"}\n' "$n" ;;
"issue wakeup create")
	n=$(next wakeup)
	file=
	for ((i = 1; i <= $#; i++)); do
		if [[ ${!i} == --instruction-file ]]; then j=$((i + 1)); file=${!j}; fi
	done
	cp "$file" "$dir/wake-$n.txt"
	flag "wakeup-fail-$n" && exit 1
	printf '{"id":"wake-%s"}\n' "$n" ;;
"issue wakeup delete")
	flag wakeup-delete-fail && exit 1
	printf '{}\n' ;;
"issue wakeup list")
	flag wakeups-fail && exit 1
	cat "$dir/wakeups.json" ;;
"issue runs"*)
	flag runs-fail && exit 1
	cat "$dir/runs.json" ;;
"issue get"*)
	flag roster-fail && exit 1
	cat "$dir/issue.json" ;;
"squad list"*)
	flag roster-fail && exit 1
	cat "$dir/squads.json" ;;
"squad member"*)
	cat "$dir/members.json" ;;
"agent get"*)
	cat "$dir/agent-$3.json" ;;
*)
	echo "予期しない呼び出し: $*" >&2
	exit 99 ;;
esac
MOCK
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"

fail() { echo "失敗: $*" >&2; exit 1; }

reset() {
	rm -rf "$stub_dir"
	mkdir -p "$stub_dir" "$work/tmp"
	rm -f "$work"/tmp/*
	: >"$stub_dir/calls.log"
	cp common/monitor/squad-run-cut-values "$monitor/"
	echo '[]' >"$stub_dir/run-messages.json"
	echo '[]' >"$stub_dir/comments.json"
	echo '[]' >"$stub_dir/runs.json"
	echo '[]' >"$stub_dir/wakeups.json"
}

run() {
	status=0
	(cd "$work" && env -u MULTICA_TOKEN MULTICA_AGENT_ID="${CALLER-}" \
		MULTICA_TASK_ID="${RUN_ID-run-1}" MULTICA_TASK_ENV_FILE="${RUN_ENV_FILE-}" \
		SQUAD_KIT_STATE_DIR="$test_dir/state" "$script" "$@") \
		>"$test_dir/out" 2>"$test_dir/err" || status=$?
	out=$(<"$test_dir/out")
	err=$(<"$test_dir/err")
}
expect_status() {
	[[ $status == "$1" ]] || fail "$2: 終了コード ${status}（期待 ${1}）。出力: $out / $err"
}
expect_out() {
	[[ $out == *"$1"* ]] || fail "$2: 標準出力に「${1}」がありません。出力: $out"
}
calls() { cat "$stub_dir/calls.log"; }
no_calls() { [[ ! -s $stub_dir/calls.log ]] || fail "$1: CLI を呼んでいます: $(calls)"; }

write_task_env() {
	(umask 077 && jq -nc --arg id "$1" \
		'{active:true,env:{MULTICA_TASK_ID:$id,MULTICA_TOKEN:"fake-run-cut-env-token"}}' >"$2")
}
expect_no_file_token() {
	if [[ -e $stub_dir/token-in-cli-env ]] ||
		grep -qF 'fake-run-cut-env-token' "$test_dir/out" "$test_dir/err" "$stub_dir/calls.log" "$@" ||
		{ [[ -e $test_dir/state ]] && grep -rqF 'fake-run-cut-env-token' "$test_dir/state"; }; then
		fail '仮のトークンが出力・状態の置き場・CLI に出た'
	fi
}

messages() {
	jq -n --argjson n "$1" '
		[{type: "text", content: "考え中"}]
		+ [range($n) | {type: "tool_use", tool: "Bash", seq: .}]
		+ [range($n) | {type: "tool_result", output: "出力"}]'
}

comment() {
	jq -n --arg id "$1" --arg type "$2" --arg author "$3" --arg at "$4" --arg parent "$5" --arg content "$6" '
		{id: $id, author_type: $type, author_id: $author, created_at: $at,
		 parent_id: (if $parent == "" then null else $parent end), content: $content}
		+ (if $type == "member" then {} else {source_task_id: "task-1"} end)'
}
comments() { jq -s '.' "$@"; }

SELF=agent-self
LEADER=agent-leader
TASK=TASK-1
handoff=$test_dir/handoff.md
write_handoff() {
	cat >"$handoff" <<'EOF'
区切り: 2 回目
済んだこと: 設計と実装の 3 つ目まで
残り: 4 つ目の実装とテスト
次に読む場所: docs の「区切り」のセクション
詰まりそうな所: なし
EOF
}

reset
echo "$(messages 3)" >"$stub_dir/run-messages.json"
run check $TASK $SELF 0
expect_status 0 'check 少ない呼び出し'
[[ $out == '区切り: 要らない 呼び出し=3 圧縮=0' ]] || fail "check の出力が違います: $out"
grep -q '^issue run-messages run-1 --issue TASK-1 --output json$' "$stub_dir/calls.log" || fail "run-messages の呼び出しが違います: $(calls)"

reset
echo "$(messages 99)" >"$stub_dir/run-messages.json"
run check $TASK $SELF 0
expect_status 0 'check 99 回'
expect_out '区切り: 要らない 呼び出し=99' 'check 99 回'
echo "$(messages 100)" >"$stub_dir/run-messages.json"
run check $TASK $SELF 0
expect_status 0 'check 100 回'
expect_out '区切り: 要る 呼び出し=100' 'check 100 回'

reset
run check $TASK $SELF 2
expect_out '区切り: 要らない 呼び出し=0 圧縮=2' 'check 圧縮 2 回'
run check $TASK $SELF 3
expect_status 0 'check 圧縮 3 回'
expect_out '区切り: 要る 呼び出し=0 圧縮=3' 'check 圧縮 3 回'

reset
echo "$(messages 10)" >"$stub_dir/run-messages.json"
run check $TASK $SELF 1
expect_out '区切り: 要らない' 'check 既定の値'
sed -i.bak -e 's/^CALLS=.*/CALLS=5/' "$monitor/squad-run-cut-values"
run check $TASK $SELF 0
expect_out '区切り: 要る 呼び出し=10' 'check CALLS を 5 にした'
cp common/monitor/squad-run-cut-values "$monitor/"
sed -i.bak -e 's/^COMPACTIONS=.*/COMPACTIONS=1/' "$monitor/squad-run-cut-values"
run check $TASK $SELF 1
expect_out '区切り: 要る' 'check COMPACTIONS を 1 にした'

reset
status=0
(cd "$work" && env -u MULTICA_TASK_ID -u MULTICA_TASK_ENV_FILE "$script" check $TASK $SELF 3) >"$test_dir/out" 2>"$test_dir/err" || status=$?
out=$(<"$test_dir/out")
expect_status 0 'check 実行の ID なし'
[[ $out == '区切り: 要る 呼び出し=未確認 圧縮=3' ]] || fail "実行の ID なしの出力が違います: $out"
[[ ! -s $stub_dir/calls.log ]] || fail "実行の ID がないのに run-messages を呼んでいます"
status=0
(cd "$work" && env -u MULTICA_TASK_ID -u MULTICA_TASK_ENV_FILE "$script" check $TASK $SELF 0) >"$test_dir/out" 2>"$test_dir/err" || status=$?
out=$(<"$test_dir/out")
[[ $out == '区切り: 要らない 呼び出し=未確認 圧縮=0' ]] || fail "実行の ID なしで圧縮 0 の出力が違います: $out"

touch "$stub_dir/run-messages-fail"
run check $TASK $SELF 1
expect_status 0 'check 記録を読めない'
expect_out '区切り: 要らない 呼び出し=未確認 圧縮=1' 'check 記録を読めない'
rm "$stub_dir/run-messages-fail"
echo 'not json' >"$stub_dir/run-messages.json"
run check $TASK $SELF 3
expect_status 0 'check 記録が JSON でない'
expect_out '区切り: 要る 呼び出し=未確認 圧縮=3' 'check 記録が JSON でない'
echo '{"type":"tool_use"}' >"$stub_dir/run-messages.json"
run check $TASK $SELF 0
expect_out '呼び出し=未確認' 'check 記録が配列でない'

reset
task_env_file="$test_dir/task-env.json"
inactive_task_env="$test_dir/inactive-task-env.json"
write_task_env file-run "$task_env_file"
(umask 077 && printf '%s\n' '{"active":false}' >"$inactive_task_env")
messages 100 >"$stub_dir/run-messages.json"
RUN_ID= RUN_ENV_FILE="$task_env_file" run check "$TASK" "$SELF" 0
expect_status 0 'check ファイルの ID'
expect_out '区切り: 要る 呼び出し=100 圧縮=0' 'check ファイルの ID'
grep -qx "issue run-messages file-run --issue $TASK --output json" "$stub_dir/calls.log"
expect_no_file_token

write_task_env next-run "$stub_dir/next-task-env.json"
RUN_ID= RUN_ENV_FILE="$task_env_file" run check "$TASK" "$SELF" 0
expect_status 0 'check の途中で ID が替わる'
expect_out '区切り: 要らない 呼び出し=未確認 圧縮=0' 'check の途中で ID が替わる'
expect_no_file_token
write_task_env file-run "$task_env_file"
cp "$inactive_task_env" "$stub_dir/next-task-env.json"
RUN_ID= RUN_ENV_FILE="$task_env_file" run check "$TASK" "$SELF" 3
expect_status 0 'check の途中で active が偽になる'
expect_out '区切り: 要る 呼び出し=未確認 圧縮=3' 'check の途中で active が偽になる'
expect_no_file_token

(umask 077
	printf '%s\n' 'not json' >"$test_dir/invalid-task-env.json"
	printf '%s\n' '{"active":1}' >"$test_dir/wrong-shape.json")
write_task_env file-run "$test_dir/unreadable-task-env.json"
chmod 000 "$test_dir/unreadable-task-env.json"
unconfirmed_files=("$test_dir/missing-task-env.json" "$test_dir/invalid-task-env.json" "$test_dir/wrong-shape.json" "$inactive_task_env")
if [[ $(id -u) != 0 ]]; then
	unconfirmed_files+=("$test_dir/unreadable-task-env.json")
fi
for task_env in "${unconfirmed_files[@]}"; do
	: >"$stub_dir/calls.log"
	RUN_ID=old-run RUN_ENV_FILE="$task_env" run check "$TASK" "$SELF" 0
	expect_status 0 'check ファイルの ID を読めない'
	expect_out '区切り: 要らない 呼び出し=未確認 圧縮=0' 'check ファイルの ID を読めない'
	no_calls 'check ファイルの ID を読めない'
done
echo 'PASS run-cut: ファイルの ID を使い、読めない場合や途中で替わった場合は呼び出しが未確認'

reset
for bad in "" "unknown" \
	"check" "check $TASK $SELF" "check $TASK $SELF x" "check $TASK $SELF 1 extra" "check '' $SELF 1" \
	"post" "post $TASK $handoff $SELF" "post $TASK $handoff $SELF $LEADER extra" "post $TASK '' $SELF $LEADER" \
	"resume" "resume $TASK c1 $SELF" "resume $TASK c1 $SELF $LEADER extra" "resume $TASK '' $SELF $LEADER" \
	"state" "state $TASK extra" "state ''"; do
	# shellcheck disable=SC2086
	eval "run ${bad}"
	expect_status 2 "使い方の誤り「${bad}」"
done
no_calls '使い方の誤り'

reset
sed -i.bak -e 's/^CALLS=.*/CALLS=abc/' "$monitor/squad-run-cut-values"
run check $TASK $SELF 0
expect_status 1 '値が数でない'
[[ $err == *CALLS* ]] || fail "値の誤りの項目名が出ていません: $err"
cp common/monitor/squad-run-cut-values "$monitor/"
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=0/' "$monitor/squad-run-cut-values"
write_handoff
run post $TASK "$handoff" $SELF $LEADER
expect_status 1 '値が 0'
no_calls '値が 0'

reset
for key in '区切り:' '済んだこと:' '残り:' '次に読む場所:' '詰まりそうな所:'; do
	write_handoff
	grep -v "^${key}" "$handoff" >"$handoff.new"
	run post $TASK "$handoff.new" $SELF $LEADER
	expect_status 2 "行がない「${key}」"
	sed "s/^${key}.*/${key}/" "$handoff" >"$handoff.new"
	run post $TASK "$handoff.new" $SELF $LEADER
	expect_status 2 "行が空「${key}」"
done
run post $TASK "$test_dir/none.md" $SELF $LEADER
expect_status 2 'ファイルがない'
run post $TASK "$handoff" $SELF
expect_status 2 '引数が足りない'
no_calls '行の誤り'

reset
write_handoff
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post 起点なし'
[[ $out == $'投稿: posted-1\n監視: wake-1\n再開の予約: wake-2' ]] || fail "post の出力が違います: $out"
grep -q '^issue comment add TASK-1 --content-file .* --output json$' "$stub_dir/calls.log" || fail "最上位の投稿の呼び出しが違います: $(calls)"
! grep -q -- '--parent' <(grep '^issue comment add' "$stub_dir/calls.log") || fail "起点がないのに --parent を付けています"
cmp -s "$handoff" "$stub_dir/posted-1.md" || fail "投稿した本文が引き継ぎのファイルと違います"
! grep -q 'mention://' "$stub_dir/posted-1.md" || fail "投稿にメンションが入っています"

[[ $(grep -c '^issue wakeup create' "$stub_dir/calls.log") == 2 ]] || fail "再開の予約が 2 件ではありません: $(calls)"
first=$(grep '^issue wakeup create' "$stub_dir/calls.log" | sed -n 1p)
second=$(grep '^issue wakeup create' "$stub_dir/calls.log" | sed -n 2p)
[[ $first == *"--kind at"* && $first == *"--after 30m"* && $first == *"--agent-id $LEADER"* ]] || fail "監視の引数が違います: $first"
[[ $second == *"--kind at"* && $second == *"--after 1m"* && $second == *"--agent-id $SELF"* ]] || fail "続きの引数が違います: $second"
[[ $(<"$stub_dir/wake-1.txt") == '区切りの続きの確認: posted-1' ]] || fail "監視の指示が違います: $(<"$stub_dir/wake-1.txt")"
[[ $(<"$stub_dir/wake-2.txt") == '区切りの続きで起きました。 posted-1' ]] || fail "続きの指示が違います: $(<"$stub_dir/wake-2.txt")"
[[ -z $(ls "$work/tmp" 2>/dev/null) ]] || fail "指示の一時ファイルが残っています: $(ls "$work/tmp")"

reset
write_handoff
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=10/' "$monitor/squad-run-cut-values"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post START_WAIT を 10 にした'
grep '^issue wakeup create' "$stub_dir/calls.log" | sed -n 1p | grep -q -- '--after 10m' || fail "START_WAIT が監視に届いていません: $(calls)"

reset
write_handoff
comments \
	<(comment c1 member user-1 2026-11-01T00:00:00Z '' 'はじめ') \
	<(comment c2 agent leader 2026-11-01T01:00:00Z '' "[@自分](mention://agent/$SELF) 頼みます") \
	>"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post 起点が最上位'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- '--parent c2 ' || fail "起点のスレッドへ投稿していません: $(calls)"

reset
write_handoff
comments \
	<(comment c1 member user-1 2026-11-01T00:00:00Z '' 'はじめ') \
	<(comment c2 agent leader 2026-11-01T01:00:00Z c1 "[@自分](mention://agent/$SELF) 頼みます") \
	>"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post 起点が返信'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- '--parent c1 ' || fail "スレッドの最上位へ投稿していません: $(calls)"

reset
write_handoff
comments \
	<(comment c1 agent leader 2026-11-01T00:00:00Z '' "[@自分](mention://agent/$SELF) 1 回目") \
	<(comment c2 agent "$SELF" 2026-11-01T01:00:00Z c1 $'区切り: 1\n済んだこと: a') \
	<(comment c3 agent "$SELF" 2026-11-01T02:00:00Z c1 $'区切り: 2\n済んだこと: b') \
	<(comment c4 agent "$SELF" 2026-11-01T03:00:00Z c1 $'区切り: 3\n済んだこと: c') \
	<(comment c5 agent "$SELF" 2026-11-01T04:00:00Z c1 $'区切り: 4\n済んだこと: d') \
	<(comment c6 agent "$SELF" 2026-11-01T05:00:00Z c1 $'区切り: 5\n済んだこと: e') \
	<(comment c7 agent leader 2026-11-01T06:00:00Z '' "[@自分](mention://agent/$SELF) 2 回目") \
	>"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post 新しい起点で数え直す'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- '--parent c7 ' || fail "新しい起点のスレッドへ投稿していません: $(calls)"

reset
write_handoff
{
	comment c1 agent leader 2026-11-01T00:00:00Z '' "[@自分](mention://agent/$SELF) 頼みます"
	for n in 2 3 4 5; do
		comment "c$n" agent "$SELF" "2026-11-01T0$n:00:00Z" c1 $'区切り: x\n済んだこと: y'
	done
	comment o1 agent other-agent 2026-11-01T06:00:00Z c1 $'区切り: x\n済んだこと: y'
	comment o2 agent "$SELF" 2026-11-01T07:00:00Z c1 '通常の報告です'
} | jq -s '.' >"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post 5 回目'
[[ $(grep -c '^issue wakeup create' "$stub_dir/calls.log") == 2 ]] || fail "5 回目で再開の予約が作られていません"

reset
write_handoff
{
	comment c1 agent leader 2026-11-01T00:00:00Z '' "[@自分](mention://agent/$SELF) 頼みます"
	for n in 2 3 4 5 6; do
		comment "c$n" agent "$SELF" "2026-11-01T0$n:00:00Z" c1 $'区切り: x\n済んだこと: y'
	done
} | jq -s '.' >"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 4 'post 6 回目'
[[ $err == *'続けて区切れる回数'* ]] || fail "超過の理由が出ていません: $err"
! grep -q '^issue comment add\|^issue wakeup' "$stub_dir/calls.log" || fail "超過なのに投稿か再開の予約を作っています: $(calls)"

sed -i.bak -e 's/^MAX_CONSECUTIVE=.*/MAX_CONSECUTIVE=6/' "$monitor/squad-run-cut-values"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post MAX_CONSECUTIVE を 6 にした'
sed -i.bak -e 's/^MAX_CONSECUTIVE=.*/MAX_CONSECUTIVE=1/' "$monitor/squad-run-cut-values"
run post $TASK "$handoff" $SELF $LEADER
expect_status 4 'post MAX_CONSECUTIVE を 1 にした'

reset
write_handoff
sed -i.bak -e 's/^MAX_CONSECUTIVE=.*/MAX_CONSECUTIVE=1/' "$monitor/squad-run-cut-values"
comments <(comment c1 agent "$SELF" 2026-11-01T00:00:00Z '' $'区切り: x\n済んだこと: y') >"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 4 'post 起点なしの 2 回目'

reset
write_handoff
touch "$stub_dir/wakeup-fail-1"
run post $TASK "$handoff" $SELF $LEADER
expect_status 3 'post 監視を作れない'
[[ $(grep -c '^issue wakeup create' "$stub_dir/calls.log") == 1 ]] || fail "監視が作れないのに続きを作っています: $(calls)"
! grep -q '^issue wakeup delete' "$stub_dir/calls.log" || fail "作れていない監視を消そうとしています"
[[ $err == *posted-1* ]] || fail "投稿済みのコメントの ID が出ていません: $err"

reset
write_handoff
touch "$stub_dir/wakeup-fail-2"
run post $TASK "$handoff" $SELF $LEADER
expect_status 3 'post 続きを作れない'
grep -q '^issue wakeup delete TASK-1 wake-1 ' "$stub_dir/calls.log" || fail "監視を消していません: $(calls)"
touch "$stub_dir/wakeup-delete-fail"
rm -f "$stub_dir/count-wakeup" "$stub_dir/count-comment"
run post $TASK "$handoff" $SELF $LEADER
expect_status 3 'post 監視を消せない'

reset
write_handoff
touch "$stub_dir/comment-list-fail"
run post $TASK "$handoff" $SELF $LEADER
expect_status 1 'post コメントを読めない'
! grep -q '^issue comment add\|^issue wakeup' "$stub_dir/calls.log" || fail "読めないのに書いています: $(calls)"
reset
write_handoff
touch "$stub_dir/comment-add-fail"
run post $TASK "$handoff" $SELF $LEADER
expect_status 1 'post 投稿できない'
! grep -q '^issue wakeup' "$stub_dir/calls.log" || fail "投稿できないのに再開の予約を作っています: $(calls)"

cut_body=$'区切り: 2 回目\n済んだこと: a\n残り: b\n次に読む場所: c'
wakeup() {
	jq -n --arg id "$1" --arg agent "$2" --arg text "$3" --argjson cond "$4" '
		{id: $id, created_at: "2026-11-01T00:00:00Z", parent_comment_id: null, agent_id: $agent,
		 mode: "once", enabled: true, instruction: ($text + "\n"), condition: $cond, paused_reason: null}'
}
event_cond='{"type":"task_event","event":"task.failed"}'
resume_fixture() {
	comments <(comment c1 agent "$SELF" 2026-11-01T01:00:00Z '' "$cut_body") >"$stub_dir/comments.json"
	{
		wakeup w-watch "$LEADER" '区切りの続きの確認: c1' null
		wakeup w-event "$LEADER" '区切りの続きの確認: c1' "$event_cond"
		wakeup w-other "$LEADER" '区切りの続きの確認: c9' null
		wakeup w-self "$SELF" '区切りの続きの確認: c1' null
	} | jq -s '.' >"$stub_dir/wakeups.json"
}

reset
resume_fixture
run resume $TASK c1 $SELF $LEADER
expect_status 0 'resume'
[[ $out == '続き: c1' ]] || fail "resume の出力が違います: $out"
create=$(grep '^issue wakeup create' "$stub_dir/calls.log")
[[ $(grep -c '^issue wakeup create' "$stub_dir/calls.log") == 1 ]] || fail "再開の予約が 1 件ではありません: $(calls)"
[[ $create == *"--kind event"* && $create == *"--event task.failed,task.cancelled"* && $create == *"--task-id run-1"* && $create == *"--agent-id $LEADER"* ]] \
	|| fail "実行の監視の引数が違います: $create"
[[ $(<"$stub_dir/wake-1.txt") == '区切りの続きの確認: c1' ]] || fail "実行の監視の指示が違います: $(<"$stub_dir/wake-1.txt")"
[[ $(grep -c '^issue wakeup delete' "$stub_dir/calls.log") == 1 ]] || fail "消した再開の予約が 1 件ではありません: $(calls)"
grep -q '^issue wakeup delete TASK-1 w-watch ' "$stub_dir/calls.log" || fail "リーダーの時刻の監視を消していません: $(calls)"
[[ $(grep -n '^issue wakeup create' "$stub_dir/calls.log" | cut -d: -f1) -lt $(grep -n '^issue wakeup delete' "$stub_dir/calls.log" | head -1 | cut -d: -f1) ]] \
	|| fail "監視を作る前に消しています: $(calls)"
[[ -z $(ls "$work/tmp" 2>/dev/null) ]] || fail "指示の一時ファイルが残っています"

touch "$stub_dir/wakeup-delete-fail"
run resume $TASK c1 $SELF $LEADER
expect_status 0 'resume 監視を消せない'
rm "$stub_dir/wakeup-delete-fail"
touch "$stub_dir/wakeups-fail"
run resume $TASK c1 $SELF $LEADER
expect_status 0 'resume 再開の予約の一覧を読めない'
rm "$stub_dir/wakeups-fail"

reset
resume_fixture
touch "$stub_dir/wakeup-fail-1"
run resume $TASK c1 $SELF $LEADER
expect_status 3 'resume 監視を作れない'
! grep -q '^issue wakeup delete' "$stub_dir/calls.log" || fail "監視を作れないのに、リーダーの監視を消しています: $(calls)"
reset
resume_fixture
status=0
(cd "$work" && env -u MULTICA_TASK_ID -u MULTICA_TASK_ENV_FILE "$script" resume $TASK c1 $SELF $LEADER) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 3 'resume 実行の ID がない'
! grep -q '^issue wakeup' "$stub_dir/calls.log" || fail "実行の ID がないのに再開の予約を触っています: $(calls)"

reset
resume_fixture
write_task_env file-run "$task_env_file"
RUN_ID= RUN_ENV_FILE="$task_env_file" run resume "$TASK" c1 "$SELF" "$LEADER"
expect_status 0 'resume ファイルの ID'
expect_out '続き: c1' 'resume ファイルの ID'
grep -Eq '^issue wakeup create .*--task-id file-run( |$)' "$stub_dir/calls.log"
expect_no_file_token "$stub_dir/wake-1.txt"

for task_env in "${unconfirmed_files[@]}"; do
	: >"$stub_dir/calls.log"
	RUN_ID=old-run RUN_ENV_FILE="$task_env" run resume "$TASK" c1 "$SELF" "$LEADER"
	expect_status 3 'resume ファイルの ID を読めない'
	[[ $err == '実行の ID を読めないため、監視を作れません' ]]
	! grep -q '^issue wakeup' "$stub_dir/calls.log" || fail "実行の ID を読めないのに再開の予約を触っています: $(calls)"
done
echo 'PASS run-cut: ファイルの ID で監視を作り、読めないときは終了 3'

reset
resume_fixture
run resume $TASK c2 $SELF $LEADER
expect_status 1 'resume コメントがない'
run resume $TASK c1 agent-other $LEADER
expect_status 1 'resume 作者が自分でない'
comments <(comment c1 agent "$SELF" 2026-11-01T01:00:00Z '' '通常の報告です') >"$stub_dir/comments.json"
run resume $TASK c1 $SELF $LEADER
expect_status 1 'resume 区切りの行がない'
comments <(comment c1 member user-1 2026-11-01T01:00:00Z '' "$cut_body") >"$stub_dir/comments.json"
run resume $TASK c1 $SELF $LEADER
expect_status 1 'resume 作者が人間'
resume_fixture
touch "$stub_dir/comment-list-fail"
run resume $TASK c1 $SELF $LEADER
expect_status 1 'resume コメントを読めない'
! grep -q '^issue wakeup' "$stub_dir/calls.log" || fail "resume が止まったのに再開の予約を触っています: $(calls)"

IMPL=agent-impl
FIXER=agent-fixer
DESIGNER=agent-designer
CODEX=agent-codex
ago() { jq -nr --argjson s "$1" '(now - $s) | strftime("%Y-%m-%dT%H:%M:%SZ")'; }
run_record() {
	jq -n --arg id "$1" --arg agent "$2" --arg status "$3" --arg at "$4" '
		{id: $id, agent_id: $agent, kind: "direct", status: $status, created_at: $at, delivered_comment_ids: [], error: null}'
}
runs_of() { jq -s '.' "$@"; }
agent_record() {
	jq --arg id "$1" --arg name "$2" '.[0] + {id: $id, name: $name, archived_at: null, model: "m"}' \
		"$root/tests/fixtures/cli/agent-get.json"
}
roster_fixture() {
	local id name
	echo '{"id":"i-1","identifier":"TASK-1","status":"in_progress","status_category":"started","metadata":{},"assignee_type":"squad","assignee_id":"squad-1"}' >"$stub_dir/issue.json"
	echo "[{\"id\":\"squad-1\",\"name\":\"squadkit-membera\",\"leader_id\":\"$LEADER\",\"creator_id\":\"u-1\",\"archived_at\":null}]" >"$stub_dir/squads.json"
	for pair in "$LEADER:squadkit-orchestrator-membera" "$IMPL:squadkit-claude-implementer-membera" "$FIXER:squadkit-claude-fixer-membera" \
		"$DESIGNER:squadkit-designer-membera" "$CODEX:squadkit-codex-implementer-membera"; do
		id=${pair%%:*}
		name=${pair#*:}
		agent_record "$id" "$name" >"$stub_dir/agent-$id.json"
	done
	echo "[{\"member_type\":\"agent\",\"squad_id\":\"squad-1\",\"member_id\":\"$LEADER\"},{\"member_type\":\"agent\",\"squad_id\":\"squad-1\",\"member_id\":\"$IMPL\"},{\"member_type\":\"agent\",\"squad_id\":\"squad-1\",\"member_id\":\"$FIXER\"},{\"member_type\":\"agent\",\"squad_id\":\"squad-1\",\"member_id\":\"$DESIGNER\"},{\"member_type\":\"agent\",\"squad_id\":\"squad-1\",\"member_id\":\"$CODEX\"}]" >"$stub_dir/members.json"
}
state_cut() { comment "$1" agent "$2" "$3" '' $'区切り: 1\n済んだこと: a\n残り: b\n次に読む場所: c'; }

reset
roster_fixture
comments <(state_cut c1 $IMPL "$(ago 600)") >"$stub_dir/comments.json"
run state $TASK
expect_status 0 'state 待ち'
[[ $out == "区切り: $IMPL 待ち c1" ]] || fail "待ちの出力が違います: $out"
comments <(state_cut c1 $IMPL "$(ago 2400)") >"$stub_dir/comments.json"
run state $TASK
expect_status 0 'state 始まらない'
[[ $out == "区切り: $IMPL 始まらない c1" ]] || fail "始まらないの出力が違います: $out"
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=60/' "$monitor/squad-run-cut-values"
run state $TASK
[[ $out == "区切り: $IMPL 待ち c1" ]] || fail "START_WAIT を 60 にしても待ちになりません: $out"
cp common/monitor/squad-run-cut-values "$monitor/"

reset
roster_fixture
comments <(state_cut c1 $IMPL "$(ago 2400)") >"$stub_dir/comments.json"
for running in queued dispatched running; do
	runs_of <(run_record r1 $IMPL "$running" "$(ago 2000)") >"$stub_dir/runs.json"
	run state $TASK
	expect_status 0 "state 動いている（${running}）"
	[[ $out == "区切り: $IMPL 動いている c1" ]] || fail "動いているの出力が違います（${running}）: $out"
done
runs_of <(run_record r1 $IMPL failed "$(ago 2300)") <(run_record r2 $IMPL running "$(ago 1000)") >"$stub_dir/runs.json"
run state $TASK
[[ $out == "区切り: $IMPL 動いている c1" ]] || fail "失敗のあとの実行が動いていても動いているになりません: $out"

for terminal in failed cancelled; do
	runs_of <(run_record r1 $IMPL "$terminal" "$(ago 2000)") >"$stub_dir/runs.json"
	run state $TASK
	[[ $out == "区切り: $IMPL 失敗した c1" ]] || fail "失敗した（${terminal}）の出力が違います: $out"
done
runs_of <(run_record r1 $IMPL completed "$(ago 2000)") >"$stub_dir/runs.json"
run state $TASK
[[ $out == "区切り: $IMPL 終わった c1" ]] || fail "終わったの出力が違います: $out"
runs_of <(run_record r1 $IMPL failed "$(ago 2200)") <(run_record r2 $IMPL completed "$(ago 1000)") >"$stub_dir/runs.json"
run state $TASK
[[ $out == "区切り: $IMPL 終わった c1" ]] || fail "最新が完了なら終わったになりません: $out"
runs_of <(run_record r1 $IMPL completed "$(ago 2200)") <(run_record r2 $IMPL failed "$(ago 1000)") >"$stub_dir/runs.json"
run state $TASK
[[ $out == "区切り: $IMPL 失敗した c1" ]] || fail "最新が失敗なら失敗したになりません: $out"

runs_of <(run_record r1 $IMPL running "$(ago 3000)") <(run_record r2 $FIXER running "$(ago 1000)") >"$stub_dir/runs.json"
run state $TASK
[[ $out == "区切り: $IMPL 始まらない c1" ]] || fail "区切りより前の実行かほかのロールの実行を数えています: $out"

comments <(state_cut c1 $IMPL "$(ago 2400 | sed 's/Z$/.123456Z/')") >"$stub_dir/comments.json"
runs_of <(run_record r1 $IMPL completed "$(ago 1000 | sed 's/Z$/+00:00/')") >"$stub_dir/runs.json"
run state $TASK
expect_status 0 'state 時刻の形'
[[ $out == "区切り: $IMPL 終わった c1" ]] || fail "時刻の形が違っても読めません: $out"

reset
roster_fixture
comments \
	<(state_cut c1 $IMPL "$(ago 3000)") \
	<(comment c2 agent $IMPL "$(ago 2000)" '' '通常の引き継ぎです') \
	>"$stub_dir/comments.json"
run state $TASK
expect_status 0 'state 区切りを終えた'
[[ -z $out ]] || fail "区切りを終えたロールを出しています: $out"
comments \
	<(state_cut c1 $IMPL "$(ago 3000)") \
	<(comment c2 agent $FIXER "$(ago 2000)" '' '通常の引き継ぎです') \
	>"$stub_dir/comments.json"
run state $TASK
[[ $out == "区切り: $IMPL 始まらない c1" ]] || fail "ほかのロールの通常のコメントで消えています: $out"

reset
roster_fixture
comments \
	<(state_cut c1 $IMPL "$(ago 5000)") \
	<(comment c2 agent $IMPL "$(ago 4000)" '' '通常のコメントです') \
	<(state_cut c3 $IMPL "$(ago 600)") \
	>"$stub_dir/comments.json"
run state $TASK
[[ $out == "区切り: $IMPL 待ち c3" ]] || fail "最も新しい区切りで決めていません: $out"

reset
roster_fixture
comments \
	<(state_cut c1 $DESIGNER "$(ago 3000)") \
	<(state_cut c2 $FIXER "$(ago 600)") \
	<(state_cut c3 $IMPL "$(ago 2400)") \
	>"$stub_dir/comments.json"
runs_of <(run_record r1 $IMPL running "$(ago 2000)") <(run_record r2 $DESIGNER failed "$(ago 2000)") >"$stub_dir/runs.json"
run state $TASK
expect_status 0 'state 3 ロール'
[[ $out == "区切り: $IMPL 動いている c3"$'\n'"区切り: $FIXER 待ち c2"$'\n'"区切り: $DESIGNER 失敗した c1" ]] || fail "3 ロールの出力が違います: $out"

reset
roster_fixture
comments \
	<(state_cut o1 "$LEADER" "$(ago 600)") \
	<(state_cut o2 "$CODEX" "$(ago 600)") \
	<(state_cut o3 agent-unknown "$(ago 600)") \
	<(comment o4 member user-1 "$(ago 600)" '' $'区切り: 1\n済んだこと: a') \
	>"$stub_dir/comments.json"
run state $TASK
expect_status 0 'state ロールの一覧にない作者'
[[ -z $out ]] || fail "ロールの一覧の 3 ロールでない作者の区切りを出しています: $out"

comments <(state_cut c1 $IMPL "$(ago 600)") >"$stub_dir/comments.json"
CALLER=$LEADER run state $TASK
[[ $out == "区切り: $IMPL 待ち c1" ]] || fail "リーダーの呼び出しで読めません: $out"

reset
roster_fixture
comments <(state_cut c1 $IMPL "$(ago 600)") >"$stub_dir/comments.json"
touch "$stub_dir/comment-list-fail"
run state $TASK
expect_status 1 'state コメントを読めない'
rm "$stub_dir/comment-list-fail"
touch "$stub_dir/runs-fail"
run state $TASK
expect_status 1 'state 実行の一覧を読めない'
rm "$stub_dir/runs-fail"
touch "$stub_dir/roster-fail"
run state $TASK
expect_status 1 'state ロールの一覧を読めない'
rm "$stub_dir/roster-fail"
echo 'not json' >"$stub_dir/runs.json"
run state $TASK
expect_status 1 'state 実行の一覧が JSON でない'
echo '[]' >"$stub_dir/runs.json"
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=abc/' "$monitor/squad-run-cut-values"
run state $TASK
expect_status 1 'state 値のファイルの誤り'
! grep -q '^issue wakeup' "$stub_dir/calls.log" || fail "state が再開の予約を触っています"

cp common/monitor/squad-run-cut-values "$monitor/"
strip_field() { jq 'map(del(.source_task_id))' "$stub_dir/comments.json" >"$stub_dir/comments.tmp" && mv "$stub_dir/comments.tmp" "$stub_dir/comments.json"; }
reset
roster_fixture
comments <(state_cut c1 $IMPL "$(ago 600)") >"$stub_dir/comments.json"
echo '[]' >"$stub_dir/runs.json"
run state $TASK
with_field=$out
strip_field
jq -e 'all(.[]; has("source_task_id") | not)' "$stub_dir/comments.json" >/dev/null || fail '欄を消せていません'
run state $TASK
expect_status 0 'state 欄のない区切り'
[[ $out == "$with_field" && $out == "区切り: $IMPL 待ち c1" ]] || fail "欄のない区切りで state の結果が変わりました: $out（欄あり: $with_field）"
reset
resume_fixture
strip_field
jq -e 'all(.[]; has("source_task_id") | not)' "$stub_dir/comments.json" >/dev/null || fail '欄を消せていません'
run resume $TASK c1 $SELF $LEADER
expect_status 0 'resume 欄のない区切り'
[[ $out == '続き: c1' ]] || fail "欄のない区切りで resume の出力が変わりました: $out"
[[ $(grep -c '^issue wakeup create' "$stub_dir/calls.log") == 1 ]] || fail "再開の予約が 1 件ではありません: $(calls)"
grep -q '^issue wakeup delete TASK-1 w-watch ' "$stub_dir/calls.log" || fail "リーダーの時刻の監視を消していません: $(calls)"
echo 'PASS run-cut: source_task_id のない区切りのコメントでも、state と resume は欄のあるときと同じ結果を返す'

trigger_id=$(printf '%s-%s-%s-%s-%s' 0a1b2c3d 4e5f 6789 abcd ef0123456789)
other_id=$(printf '%s-%s-%s-%s-%s' 9f8e7d6c 5b4a 3210 fedc ba9876543210)
set_trigger_run() {
	jq --arg trigger "$1" '.[0][0] + {id:"run-1", trigger_comment_id:$trigger, status:"running"}' tests/fixtures/cli/issue-runs.json | jq -s '.' >"$stub_dir/runs.json"
}
reject_add() {
	printf 'Error: 409 parent_id x is not a comment this task may reply under; set parent_id (--parent) to %s or a coalesced comment id' "$trigger_id" >"$stub_dir/reject-add"
}

reset
write_handoff
set_trigger_run "$trigger_id"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post きっかけのある実行'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- "--parent $trigger_id " || fail "きっかけのコメントの下へ投稿していません: $(calls)"

reset
write_handoff
set_trigger_run "$trigger_id"
comments \
	<(comment c1 member user-1 2026-11-01T00:00:00Z '' 'はじめ') \
	<(comment c2 agent leader 2026-11-01T01:00:00Z '' "[@自分](mention://agent/$SELF) 頼みます") \
	>"$stub_dir/comments.json"
run post $TASK "$handoff" $SELF $LEADER
expect_status 0 'post きっかけと起点の両方'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- "--parent $trigger_id " || fail "起点より、きっかけのコメントを優先していません: $(calls)"

reset
write_handoff
set_trigger_run "$trigger_id"
run post $TASK "$handoff" $SELF $LEADER --parent "$trigger_id"
expect_status 0 'post --parent がきっかけと合う'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- "--parent $trigger_id " || fail "--parent の親へ投稿していません: $(calls)"

reset
write_handoff
set_trigger_run "$trigger_id"
run post $TASK "$handoff" $SELF $LEADER --parent "$other_id"
expect_status 5 'post --parent がきっかけと合わない'
[[ $out == "返信先: 合わない 親: $other_id きっかけ: $trigger_id まとめて届いた: なし" ]] || fail "合わない親の出力が違います: $out"
! grep -q '^issue comment add\|^issue wakeup create' "$stub_dir/calls.log" || fail "合わない親なのに書いています: $(calls)"

reset
write_handoff
set_trigger_run "$trigger_id"
reject_add
run post $TASK "$handoff" $SELF $LEADER --parent "$trigger_id"
expect_status 5 'post 投稿が拒否される'
[[ $out == "返信先: 拒否 親: $trigger_id 示された親: $trigger_id" ]] || fail "拒否の出力が違います: $out"
! grep -q '^issue wakeup create' "$stub_dir/calls.log" || fail "拒否されたのに予約を作っています: $(calls)"

reset
write_handoff
printf 'Error: 409 comment-triggered tasks cannot create top-level comments; set parent_id (--parent) to %s or a coalesced comment id' "$trigger_id" >"$stub_dir/reject-add"
run post $TASK "$handoff" $SELF $LEADER
expect_status 5 'post 親なしの投稿が拒否される'
[[ $out == "返信先: 拒否 親: なし 示された親: $trigger_id" ]] || fail "親なしの拒否の出力が違います: $out"
! grep -q '^issue wakeup create' "$stub_dir/calls.log" || fail "拒否されたのに予約を作っています: $(calls)"

reset
write_handoff
set_trigger_run "$trigger_id"
echo 'Error: 409 squad leader recorded no_action; comments are not allowed for this task' >"$stub_dir/reject-add"
run post $TASK "$handoff" $SELF $LEADER --parent "$trigger_id"
expect_status 1 'post 返信先でない 409'
[[ $out != *返信先:* ]] || fail "返信先でない 409 に返信先の行が出ています: $out"

reset
write_handoff
set_trigger_run "$trigger_id"
echo '[]' >"$stub_dir/comments.json"
touch "$stub_dir/runs-fail"
run post $TASK "$handoff" $SELF $LEADER --parent "$other_id"
expect_status 0 'post 実行の一覧を読めないときは照らさない'
grep '^issue comment add' "$stub_dir/calls.log" | grep -q -- "--parent $other_id " || fail "--parent の親へ投稿していません: $(calls)"
echo 'PASS run-cut reply parent: きっかけの下へ投稿し、--parent をきっかけと照らし、合わないか拒否されたら 5 で、予約を作らない'

reset
resume_fixture
set_trigger_run "$trigger_id"
run resume $TASK c1 $SELF $LEADER
expect_status 0 'resume きっかけのある実行'
[[ $out == '続き: c1' ]] || fail "resume の出力が違います: $out"
echo 'PASS run-cut reply parent: resume は親を使わない'

REQ=req-1
all_events='["task.completed","task.failed","task.cancelled"]'
reserve_text='組み直しの記録の判定。 request-state を実行し直す'
later() { jq -nr --argjson s "$1" '(now + $s) | strftime("%Y-%m-%dT%H:%M:%SZ")'; }
rs_run() {
	jq -n --arg id "$1" --arg agent "$2" --arg status "$3" --arg at "$4" --arg trigger "${5-}" --arg delivered "${6-}" --arg ref "${7-}" '
		{id: $id, agent_id: $agent, kind: (if $trigger == "" then "direct" else "comment" end), status: $status,
		 created_at: $at, delivered_comment_ids: (if $delivered == "" then [] else [$delivered] end), error: null}
		+ (if $trigger == "" then {} else {trigger_comment_id: $trigger} end)
		+ (if $ref == "" then {} else {attribution: {evidence: {kind: "issue_wakeup", ref_id: $ref}}} end)'
}
rs_bound() { rs_run "$1" "$IMPL" "$2" "$3" "$REQ"; }
rs_cut() { state_cut "$1" "${3-$IMPL}" "$2" | jq --arg run "$4" '. + {source_task_id: $run}'; }
rs_handoff() { comment "$1" agent "$IMPL" "$2" '' '引き継ぎです'; }
rs_resume() {
	wakeup "$1" "$IMPL" "区切りの続きで起きました。 $2" null | jq --arg last "${3-}" '. + {last_task_id: (if $last == "" then null else $last end)}'
}
rs_res() {
	wakeup "$1" "${2-$LEADER}" "${8-$reserve_text}" null | jq --arg task "$3" --arg exp "$4" \
		--argjson enabled "${5-true}" --arg kind "${6-event}" --argjson types "${7-$all_events}" '
		. + {kind: $kind, event_types: $types, filter_task_id: $task, expires_at: $exp, enabled: $enabled}'
}
rs_files() {
	printf '%s\n' "$1" >"$stub_dir/runs.json"
	printf '%s\n' "$2" >"$stub_dir/comments.json"
	printf '%s\n' "$3" >"$stub_dir/wakeups.json"
}
rs_expect() {
	run request-state $TASK $REQ $IMPL $LEADER
	expect_status 0 "request-state $1"
	[[ $out == "実行の状態: $2" ]] || fail "request-state $1: 出力が違います（期待 ${2}）: $out"
}
j() { jq -sc '.'; }

reset
rs_expect 'ひとつもない' '実行なし - -'
rs_files "$(rs_run r1 "$FIXER" running "$(ago 600)" "$REQ" | j)" '[]' '[]'
rs_expect '別のロールの実行は数えない' '実行なし - -'
rs_files "$(rs_run r1 "$IMPL" completed "$(ago 600)" other-req | j)" '[]' '[]'
rs_expect '依頼に結び付かない終わった実行は対象にしない' '実行なし - -'

for status in running queued dispatched paused unknown-status; do
	rs_files "$(rs_bound r1 "$status" "$(ago 600)" | j)" '[]' '[]'
	rs_expect "動いている（${status}）" '保留 r1 -'
done
rs_files "$({ rs_run r0 "$IMPL" running "$(ago 9000)" older-req; rs_bound r1 completed "$(ago 600)"; } | j)" '[]' '[]'
rs_expect '結び付かない同じロールの動いている実行があれば判定の前に保留する' '保留 r0 -'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" running "$(ago 600)"; } | j)" \
	"$(rs_handoff c2 "$(ago 2000)" | j)" '[]'
rs_expect '前の実行の引き継ぎが動いている実行の created_at より前にある' '保留 r2 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_cut c1 "$(ago 2000)" "$IMPL" r1 | j)" '[]'
rs_expect '区切りのコメントは引き継ぎに数えない' '保留 r1 -'
echo 'PASS run-cut request-state: 動いている実行があり、そのあとに引き継ぎがなければ保留する（知らない status と結び付かない実行を含む）'

future=$(later 3600)
past=$(ago 600)
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" "$(rs_res w-1 "$LEADER" r1 "$future" | j)"
rs_expect '有効な予約がある' '予約済み r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" '[]'
rs_expect '予約がない' '完了待ち r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$({ rs_cut c1 "$(ago 2000)" "$IMPL" r1; rs_handoff c2 "$(ago 1000)"; } | j)" '[]'
rs_expect '区切りのあとに引き継ぎがあり実行がまだ動いている' '完了待ち r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$({ rs_res w-1 "$LEADER" r1 "$past"; rs_res w-2 "$LEADER" r1 "$past"; } | j)"
rs_expect '切れた予約が 2 つ' '完了待ち r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$({ rs_res w-1 "$LEADER" r1 "$past"; rs_res w-2 "$LEADER" r1 "$past"; rs_res w-3 "$LEADER" r1 "$past"; } | j)"
rs_expect '切れた予約が 3 つ' '長く動いている r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$({ rs_res w-1 "$LEADER" r1 "$past"; rs_res w-2 "$LEADER" r1 "$past"; rs_res w-3 "$LEADER" r1 "$past"; rs_res w-4 "$LEADER" r1 "$future"; } | j)"
rs_expect '切れた予約が 3 つあっても有効な予約がある' '予約済み r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" "$(rs_res w-1 "$LEADER" r1 "$future" false | j)"
rs_expect 'enabled が偽の予約は切れた予約' '完了待ち r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$({ rs_res w-1 "$LEADER" r1 "$future" false; rs_res w-2 "$LEADER" r1 "$future" false; rs_res w-3 "$LEADER" r1 "$future" false; } | j)"
rs_expect 'enabled が偽の予約が 3 つ' '長く動いている r1 -'
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$(rs_res w-1 "$LEADER" r1 "$future" | jq '.expires_at = null' | j)"
rs_expect 'expires_at のない予約は切れた予約' '完了待ち r1 -'

for variant in other-run self-wake completed-only at-kind other-text; do
	for when in "$future" "$past"; do
		case $variant in
		other-run) mk() { rs_res "$1" "$LEADER" r9 "$when"; } ;;
		self-wake) mk() { rs_res "$1" "$IMPL" r1 "$when"; } ;;
		completed-only) mk() { rs_res "$1" "$LEADER" r1 "$when" true event '["task.completed"]'; } ;;
		at-kind) mk() { rs_res "$1" "$LEADER" r1 "$when" true at; } ;;
		other-text) mk() { rs_res "$1" "$LEADER" r1 "$when" true event "$all_events" 'ほかの予約'; } ;;
		esac
		rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" "$({ mk w-1; mk w-2; mk w-3; } | j)"
		case $when in
		"$future") rs_expect "数えない予約（${variant}、期限内）" '完了待ち r1 -' ;;
		*) rs_expect "数えない予約（${variant}、期限切れ）" '完了待ち r1 -' ;;
		esac
	done
done
rs_files "$(rs_bound r1 running "$(ago 3000)" | j)" "$(rs_handoff c2 "$(ago 1000)" | j)" \
	"$(rs_res w-1 "$LEADER" r1 "$future" true event '["task.completed","task.failed","task.cancelled","task.started"]' | j)"
rs_expect '終わりの 3 つに加えて別のイベントがある予約も数える' '予約済み r1 -'

two_runs=$({ rs_bound r1 running "$(ago 3000)"; rs_run r2 "$IMPL" running "$(ago 2500)"; } | j)
two_handoff=$(rs_handoff c2 "$(ago 1000)" | j)
rs_files "$two_runs" "$two_handoff" "$(rs_res w-1 "$LEADER" r1 "$future" | j)"
rs_expect '動いている実行が 2 つで先の 1 つだけに予約がある' '完了待ち r2 -'
rs_files "$two_runs" "$two_handoff" "$(rs_res w-2 "$LEADER" r2 "$future" | j)"
rs_expect '動いている実行が 2 つで後の 1 つだけに予約がある' '完了待ち r1 -'
rs_files "$two_runs" "$two_handoff" "$({ rs_res w-1 "$LEADER" r1 "$future"; rs_res w-2 "$LEADER" r2 "$future"; } | j)"
rs_expect '動いている実行 2 つの両方に予約がある' '予約済み r2 -'
rs_files "$two_runs" "$two_handoff" \
	"$({ rs_res w-1 "$LEADER" r1 "$future"; rs_res w-2 "$LEADER" r2 "$past"; rs_res w-3 "$LEADER" r2 "$past"; rs_res w-4 "$LEADER" r2 "$past"; } | j)"
rs_expect '予約のない実行に切れた予約が 3 つ' '長く動いている r2 -'
rs_files "$two_runs" "$(rs_handoff c2 "$(ago 2800)" | j)" "$(rs_res w-1 "$LEADER" r1 "$future" | j)"
rs_expect '引き継ぎが最も新しい動いている実行の前にある' '保留 r2 -'
echo 'PASS run-cut request-state: 予約は起こす相手・イベント・実行 ID・指示の語・期限・enabled がすべて合うものだけを数え、完了待ち・予約済み・長く動いているを決める'

rs_files "$(rs_bound r1 completed "$(ago 3000)" | j)" '[]' '[]'
rs_expect '判定' '判定 r1 -'
rs_files "$(rs_run r1 "$IMPL" completed "$(ago 3000)" '' "$REQ" | j)" '[]' '[]'
rs_expect 'delivered_comment_ids だけで結び付く' '判定 r1 -'
rs_files "$(rs_bound r1 failed "$(ago 3000)" | j)" '[]' '[]'
rs_expect '失敗' '失敗 r1 -'
rs_files "$(rs_bound r1 cancelled "$(ago 3000)" | j)" '[]' '[]'
rs_expect '止めた' '止めた r1 -'
rs_files "$({ rs_bound r1 failed "$(ago 3000)"; rs_bound r2 failed "$(ago 2000)"; } | j)" '[]' '[]'
rs_expect '再試行も結び付く実行に入る' '失敗 r2 -'
rs_files "$({ rs_bound r1 failed "$(ago 3000)"; rs_run r2 "$IMPL" completed "$(ago 1000)" other-req; } | j)" '[]' '[]'
rs_expect '結び付いた実行が failed のあとに完了した依頼と関係のない実行' '失敗 r1 -'
rs_files "$({ rs_bound r1 cancelled "$(ago 3000)"; rs_run r2 "$IMPL" completed "$(ago 1000)" other-req; } | j)" '[]' '[]'
rs_expect '結び付いた実行が cancelled のあとに完了した依頼と関係のない実行' '止めた r1 -'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" failed "$(ago 1000)" other-req; } | j)" '[]' '[]'
rs_expect '完了した結び付いた実行のあとの関係のない失敗' '判定 r1 -'
rs_files "$(rs_bound r1 completed "$(ago 3000)" | j)" "$({ rs_cut c9 "$(ago 2900)" "$IMPL" r-other; rs_cut c8 "$(ago 2900)" "$FIXER" r1; } | j)" '[]'
rs_expect '別の実行の区切りのコメントと別のロールの区切りは使わない' '判定 r1 -'
echo 'PASS run-cut request-state: 判定・失敗・止めたと、関係のない同じロールの実行や別の実行の区切りに引きずられない'

rs_files "$(rs_bound r1 completed "$(ago 600)" | j)" "$(rs_cut c1 "$(ago 600)" "$IMPL" r1 | j)" '[]'
rs_expect '続き待ち' '続き待ち r1 c1'
rs_files "$(rs_bound r1 completed "$(ago 2400)" | j)" "$(rs_cut c1 "$(ago 2400)" "$IMPL" r1 | j)" '[]'
rs_expect '続きが始まらない' '続きが始まらない r1 c1'
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=60/' "$monitor/squad-run-cut-values"
rs_expect 'START_WAIT を 60 にした' '続き待ち r1 c1'
cp common/monitor/squad-run-cut-values "$monitor/"
rs_files "$(rs_bound r1 completed "$(ago 2400)" | j)" "$(rs_cut c1 "$(ago 2400)" "$IMPL" r1 | j)" "$(rs_resume w-r c1 | j)"
rs_expect '再開の予約はあるが続きの実行がない' '続きが始まらない r1 c1'

cut_c1=$(rs_cut c1 "$(ago 2900)" "$IMPL" r1 | j)
for status in completed failed cancelled; do
	rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" "$status" "$(ago 1500)" '' '' w-r; } | j)" "$cut_c1" "$(rs_resume w-r c1 | j)"
	case $status in
	completed) expected='判定 r2 -' ;;
	failed) expected='続きが失敗 r2 c1' ;;
	cancelled) expected='止めた r2 -' ;;
	esac
	rs_expect "ref_id で結び付く続き（${status}）" "$expected"
done
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" failed "$(ago 1500)"; } | j)" "$cut_c1" "$(rs_resume w-r c1 r2 | j)"
rs_expect 'last_task_id で結び付く続き（ref_id がない）' '続きが失敗 r2 c1'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" completed "$(ago 1500)" '' '' w-other; } | j)" "$cut_c1" "$(rs_resume w-r c1 r2 | j)"
rs_expect 'ref_id が別の予約を指していれば last_task_id では足さない' '続きが始まらない r1 c1'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" completed "$(ago 1500)"; } | j)" "$cut_c1" "$(rs_resume w-r c1 | j)"
rs_expect 'ref_id も last_task_id もない続きは足さない' '続きが始まらない r1 c1'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$IMPL" completed "$(ago 1500)" '' '' w-r; } | j)" "$cut_c1" '[]'
rs_expect '再開の予約がなければ続きは足さない' '続きが始まらない r1 c1'
rs_files "$({ rs_bound r1 completed "$(ago 3000)"; rs_run r2 "$FIXER" completed "$(ago 1500)" '' '' w-r; } | j)" "$cut_c1" "$(rs_resume w-r c1 | j)"
rs_expect '別のロールの実行は続きにしない' '続きが始まらない r1 c1'

chain_runs() {
	rs_bound r1 completed "$(ago 6000)"
	rs_run r2 "$IMPL" completed "$(ago 4000)" '' '' w-1
	rs_run r3 "$IMPL" "$1" "$(ago 2000)" '' '' w-2
}
chain_cuts=$({ rs_cut c1 "$(ago 5900)" "$IMPL" r1; rs_cut c2 "$(ago 3900)" "$IMPL" r2; } | j)
chain_wakes=$({ rs_resume w-1 c1; rs_resume w-2 c2; } | j)
rs_files "$(chain_runs completed | j)" "$chain_cuts" "$chain_wakes"
rs_expect '2 回続いた区切り（最後が完了）' '判定 r3 -'
rs_files "$(chain_runs failed | j)" "$chain_cuts" "$chain_wakes"
rs_expect '2 回続いた区切り（最後が失敗）' '続きが失敗 r3 c2'
rs_files "$(chain_runs cancelled | j)" "$chain_cuts" "$chain_wakes"
rs_expect '2 回続いた区切り（最後が止めた）' '止めた r3 -'
rs_files "$(chain_runs running | j)" "$chain_cuts" "$chain_wakes"
rs_expect '2 回続いた区切りの最後が動いている' '保留 r3 -'
rs_files "$({ rs_bound r1 completed "$(ago 6000)"; rs_run r2 "$IMPL" completed "$(ago 700)" '' '' w-1; } | j)" \
	"$({ rs_cut c1 "$(ago 5900)" "$IMPL" r1; rs_cut c2 "$(ago 600)" "$IMPL" r2; } | j)" "$chain_wakes"
rs_expect '2 回目の区切りの続きを待つ' '続き待ち r2 c2'
echo 'PASS run-cut request-state: 区切りの続きを ref_id か last_task_id でたどり、続き待ち・続きが始まらない・続きが失敗を決める'

for flag in runs-fail comment-list-fail wakeups-fail; do
	rs_files "$(rs_bound r1 completed "$(ago 3000)" | j)" '[]' '[]'
	touch "$stub_dir/$flag"
	run request-state $TASK $REQ $IMPL $LEADER
	expect_status 1 "request-state 読み取りの失敗（${flag}）"
	[[ -z $out ]] || fail "読み取りに失敗したのに出力しています（${flag}）: $out"
	rm "$stub_dir/$flag"
done
reset
echo 'not json' >"$stub_dir/runs.json"
run request-state $TASK $REQ $IMPL $LEADER
expect_status 1 'request-state 実行の一覧が JSON でない'
reset
sed -i.bak -e 's/^START_WAIT=.*/START_WAIT=abc/' "$monitor/squad-run-cut-values"
run request-state $TASK $REQ $IMPL $LEADER
expect_status 1 'request-state 値のファイルの誤り'
cp common/monitor/squad-run-cut-values "$monitor/"
for args in '' "$TASK" "$TASK $REQ" "$TASK $REQ $IMPL" "$TASK $REQ $IMPL $LEADER extra"; do
	reset
	run request-state $args
	expect_status 2 "request-state 使い方の誤り（${args}）"
	no_calls "request-state 使い方の誤り（${args}）"
done
reset
run request-state $TASK '' $IMPL $LEADER
expect_status 2 'request-state 空の引数'
no_calls 'request-state 空の引数'
reset
rs_files "$(rs_bound r1 completed "$(ago 3000)" | j)" '[]' '[]'
run request-state $TASK $REQ $IMPL $LEADER
expect_status 0 'request-state 読む回数'
[[ $(grep -c '^issue runs' "$stub_dir/calls.log") == 1 && $(grep -c '^issue comment list' "$stub_dir/calls.log") == 1 && $(grep -c '^issue wakeup list' "$stub_dir/calls.log") == 1 ]] \
	|| fail "実行・コメント・予約を 1 回ずつ読んでいません: $(calls)"
[[ $(wc -l <"$stub_dir/calls.log" | tr -d ' ') == 3 ]] || fail "request-state が読む 3 回のほかに CLI を呼んでいます: $(calls)"
echo 'PASS run-cut request-state: 読み取りの失敗は 1、使い方の誤りは 2、実行・コメント・予約を 1 回ずつ読み、書かない'

echo 'squad-run-cut-test: ok'
