#!/usr/bin/env bash
# 原本のルートで bash tests/run-stops-test.sh を実行する。
# 役の実行の止まった理由を残すフックを確認する（設計は docs/agent-run-stops.md「止まった理由の記録」）。
# StopFailure のスクリプト（common/guard/stop-failure）が、入力の 13 の値と知らない値を表の理由で記録し、
# モデルの出力を写さず、記録できないときは何もせずに 0 で終わることを確認する。
# SessionStart と SessionEnd のスクリプト（common/guard/session-start・session-end）が、始めの長さを残し、
# 手数の上限で終わった実行だけを max_turns で記録することを確認する。
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
hook="$root/common/guard/stop-failure"
start_hook="$root/common/guard/session-start"
end_hook="$root/common/guard/session-end"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/run-stops-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
home="$test_dir/home"
state="$test_dir/state"
mkdir -p "$home"

hook_rc=0
fail() {
	printf 'FAIL %s\n' "$1" >&2
	printf '  終了コード: %s\n  標準出力: %s\n  標準エラー: %s\n' "$hook_rc" "$(cat "$test_dir/out")" "$(cat "$test_dir/err")" >&2
	exit 1
}
# StopFailure のスクリプトを流す。引数: 入力の JSON。task_id と agent_id が空でなければ環境変数で渡す。
task_id=task-1
agent_id=agent-1
run_hook() {
	hook_rc=0
	env -i PATH="$PATH" HOME="$home" ${task_id:+MULTICA_TASK_ID="$task_id"} ${agent_id:+MULTICA_AGENT_ID="$agent_id"} \
		SQUAD_KIT_STATE_DIR="$state" "$hook" <<<"$1" >"$test_dir/out" 2>"$test_dir/err" || hook_rc=$?
}
expect_silent_pass() { # ラベル
	if [[ $hook_rc -ne 0 || -s $test_dir/out || -s $test_dir/err ]]; then fail "何も出さずに 0 で終わるはず（$1）"; fi
}
# 記録はフックが選んだ月のファイルから読む。
record_paths() {
	local path
	for path in "$state"/run-stops/*.jsonl; do
		[[ -e $path || -L $path ]] || continue
		printf '%s\n' "$path"
	done
}
record_lines() {
	local path
	while IFS= read -r path; do
		cat "$path" || return
	done < <(record_paths)
}
expect_record_permissions() {
	local path
	[[ $(perm "$state/run-stops") == 700 ]] || fail '記録の置き場は 700 のはず'
	while IFS= read -r path; do
		[[ $(perm "$path") == 600 ]] || fail '記録のファイルは 600 のはず'
	done < <(record_paths)
}

# 前もって置く見本は、実行中に UTC の月が替わってもフックが見つけられる形にする。
read -r current_month next_month < <(python3 - <<'PYMONTH'
from datetime import datetime, timezone

now = datetime.now(timezone.utc)
next_year = now.year + (now.month == 12)
next_month = now.month % 12 + 1
print(f"{now:%Y-%m} {next_year:04d}-{next_month:02d}")
PYMONTH
)
fixture_month_paths() {
	printf '%s/run-stops/%s.jsonl\n' "$state" "$current_month" "$state" "$next_month"
}
expect_empty_month_files() {
	local path
	while IFS= read -r path; do
		[[ ! -s $path ]] || fail "$1"
	done < <(fixture_month_paths)
}
input() { # error の値（空なら欄なし） session_id
	jq -cn --arg e "$1" --arg s "$2" '{hook_event_name: "StopFailure", session_id: $s, error: $e,
		last_assistant_message: "SECRET-MODEL-OUTPUT /work/private/repo"} | if $e == "" then del(.error) else . end'
}
perm() { # ファイル 権限（stat の形式の差を吸収する）
	local mode
	mode=$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")
	printf '%s' "$mode"
}

uuid=$(printf '%08x-%04x-%04x-%04x-%012x' 1 2 3 4 5) # 混入の検査に UUID の形を直書きしない

# --- 1. 13 の値は、そのまま理由になる ---

known=(authentication_failed oauth_org_not_allowed account_on_hold verification_required cloud_credential_error
	rate_limit billing_error overloaded server_error invalid_request model_not_found max_output_tokens unknown)
if [[ ${#known[@]} -ne 13 ]]; then fail '13 の値を並べるはず'; fi
for value in "${known[@]}"; do
	rm -rf -- "$state"
	run_hook "$(input "$value" "$uuid")"
	expect_silent_pass "$value"
	if [[ $(record_lines | wc -l | tr -d ' ') -ne 1 ]]; then fail "$value: 記録が 1 行のはず"; fi
	if ! record_lines | jq -e --arg v "$value" --arg s "$uuid" '
		(keys | sort) == ["agent", "reason", "session", "source", "task", "time"]
		and .reason == $v and .task == "task-1" and .agent == "agent-1" and .session == $s and .source == "claude"
		and (.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"))' >/dev/null; then
		fail "$value: 記録の欄が表のとおりではない: $(record_lines)"
	fi
done
echo 'PASS StopFailure: 13 の値が、理由とその他の欄の表のとおりに記録される'

# --- 2. 知らない値と欄のない入力は unknown になる ---

for bad in made_up_reason RATE_LIMIT 'rate_limit ' ../etc; do
	rm -rf -- "$state"
	run_hook "$(input "$bad" "$uuid")"
	expect_silent_pass "$bad"
	if ! record_lines | jq -e '.reason == "unknown"' >/dev/null; then fail "知らない値 '$bad' は unknown のはず: $(record_lines)"; fi
done
rm -rf -- "$state"
run_hook "$(input '' "$uuid")"
expect_silent_pass 'error の欄なし'
if ! record_lines | jq -e '.reason == "unknown"' >/dev/null; then fail 'error の欄がなければ unknown のはず'; fi
rm -rf -- "$state"
run_hook "{\"hook_event_name\":\"StopFailure\",\"session_id\":\"$uuid\",\"error\":[\"rate_limit\"]}"
expect_silent_pass 'error が文字列でない'
if ! record_lines | jq -e '.reason == "unknown"' >/dev/null; then fail 'error が文字列でなければ unknown のはず'; fi
echo 'PASS StopFailure: 知らない値・欄のない入力・文字列でない値は unknown で記録される'

# --- 3. モデルの出力と入力の余分な欄は写さない ---

rm -rf -- "$state"
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'モデルの出力'
if grep -rq 'SECRET-MODEL-OUTPUT\|/work/private' "$state"; then fail 'last_assistant_message を記録に写した'; fi
rm -rf -- "$state"
run_hook "{\"hook_event_name\":\"StopFailure\",\"session_id\":7,\"error\":\"rate_limit\"}"
expect_silent_pass 'session_id が文字列でない'
if ! record_lines | jq -e '.session == ""' >/dev/null; then fail '文字列でない session_id は空にするはず'; fi
echo 'PASS StopFailure: last_assistant_message を写さず、文字列でない session_id は空で記録する'

# --- 4. 置き場と記録の権限、追記 ---

rm -rf -- "$state"
run_hook "$(input rate_limit "$uuid")"
run_hook "$(input overloaded "$uuid")"
expect_silent_pass '2 回目'
if [[ $(record_lines | wc -l | tr -d ' ') -ne 2 ]] || [[ $(record_lines | jq -r .reason | paste -sd, -) != rate_limit,overloaded ]]; then
	fail "2 回の記録が順に足されるはず: $(record_lines)"
fi
expect_record_permissions
echo 'PASS StopFailure: 記録は順に足され、置き場は 700、ファイルは 600 になる'

# --- 5. 記録しない場合は、何も出さずに 0 で終わる ---

rm -rf -- "$state"
task_id=
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'MULTICA_TASK_ID がない'
if [[ -e $state ]]; then fail 'MULTICA_TASK_ID がなければ、何も作らないはず'; fi
task_id=task-1

agent_id=
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'MULTICA_AGENT_ID がない'
if ! record_lines | jq -e '.agent == ""' >/dev/null; then fail 'MULTICA_AGENT_ID がなければ agent は空のはず'; fi
agent_id=agent-1

rm -rf -- "$state"
run_hook 'これは JSON ではない'
expect_silent_pass '壊れた入力'
run_hook '["StopFailure"]'
expect_silent_pass 'object でない入力'
run_hook ''
expect_silent_pass '空の入力'
run_hook "$(input rate_limit "$uuid" | jq -c '.hook_event_name = "Stop"')"
expect_silent_pass '別のフックの入力'
if [[ -e $state ]]; then fail '記録しない入力では、何も作らないはず'; fi

# 置き場が通常のファイルで、作れない
rm -rf -- "$state"
: >"$state"
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass '置き場を作れない'
# 記録のファイルの場所がシンボリックリンクなら、たどらない
rm -rf -- "$state"
mkdir -p "$state/run-stops"
: >"$test_dir/elsewhere"
while IFS= read -r path; do
	ln -s "$test_dir/elsewhere" "$path"
done < <(fixture_month_paths)
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass '記録のファイルがシンボリックリンク'
if [[ -s $test_dir/elsewhere ]]; then fail 'シンボリックリンクの先に書いた'; fi
echo 'PASS StopFailure: タスクなし・壊れた入力・別のフック・書けない置き場では、何も出さずに 0 で終わる'

# --- SessionStart と SessionEnd ---

config="$test_dir/config"
proj="$config/projects/-work-repo"
sid=$(printf '%08x-%04x-%04x-%04x-%012x' 6 7 8 9 10)
other_sid=$(printf '%08x-%04x-%04x-%04x-%012x' 11 12 13 14 15)
transcript="$proj/$sid.jsonl"

# SessionStart か SessionEnd のスクリプトを流す。引数: スクリプト 入力の JSON
run_session() {
	hook_rc=0
	env -i PATH="$PATH" HOME="$home" ${task_id:+MULTICA_TASK_ID="$task_id"} ${agent_id:+MULTICA_AGENT_ID="$agent_id"} \
		CLAUDE_CONFIG_DIR="$config" SQUAD_KIT_STATE_DIR="$state" "$1" <<<"$2" >"$test_dir/out" 2>"$test_dir/err" || hook_rc=$?
}
start_input() { # session_id transcript_path [source]
	jq -cn --arg s "$1" --arg p "$2" --arg source "${3:-startup}" \
		'{hook_event_name: "SessionStart", session_id: $s, transcript_path: $p, source: $source}'
}
end_input() { # session_id transcript_path
	jq -cn --arg s "$1" --arg p "$2" '{hook_event_name: "SessionEnd", session_id: $s, transcript_path: $p, reason: "other"}'
}
stamp() { jq -nr --argjson ago "$1" 'now - $ago | strftime("%Y-%m-%dT%H:%M:%S.000Z")'; }
line_user() { jq -cn --arg s "$1" --arg t "$(stamp 5)" '{type: "user", uuid: "line-user", sessionId: $s, timestamp: $t}'; }
line_max() { # session_id 何秒前か [添付の型]
	jq -cn --arg s "$1" --arg t "$(stamp "$2")" --arg a "${3:-max_turns_reached}" \
		'{type: "attachment", attachment: {type: $a, maxTurns: 1, turnCount: 1}, uuid: "line-max", sessionId: $s, timestamp: $t}'
}
line_admin() { jq -cn --arg s "$1" '{type: "last-prompt", sessionId: $s}'; }
start_file() { printf '%s/run-stops/start/%s' "$state" "$1"; }
fresh() {
	rm -rf -- "${state:?}" "${config:?}"
	mkdir -p "$proj"
}
set_start() { # session_id 長さ [タスク]
	mkdir -p -m 700 "$state" "$state/run-stops" "$state/run-stops/start"
	(umask 077 && printf '%s %s\n' "${3-task-1}" "$2" >"$(start_file "$1")")
}
file_size() { wc -c <"$1" | tr -d ' '; }
expect_no_record() { # ラベル
	expect_silent_pass "$1"
	if [[ -n $(record_paths) ]]; then fail "$1: 記録しないはず: $(record_lines)"; fi
}
expect_record() { # ラベル
	expect_silent_pass "$1"
	if [[ $(record_lines | wc -l | tr -d ' ') -ne 1 ]]; then fail "$1: 記録が 1 行のはず"; fi
	if ! record_lines | jq -e --arg s "$sid" '
		(keys | sort) == ["agent", "reason", "session", "source", "task", "time"]
		and .reason == "max_turns" and .task == "task-1" and .agent == "agent-1" and .session == $s and .source == "claude"
		and (.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"))' >/dev/null; then
		fail "$1: 記録の欄が表のとおりではない: $(record_lines)"
	fi
}

# --- 6. SessionStart は、記録の長さを残す ---

fresh
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass '記録のファイルがまだない'
if [[ $(cat "$(start_file "$sid")") != 'task-1 0' ]]; then fail "ファイルがないときは長さ 0 を書くはず: $(cat "$(start_file "$sid")")"; fi
if [[ $(perm "$state/run-stops/start") != 700 || $(perm "$(start_file "$sid")") != 600 ]]; then
	fail '始めの長さの置き場は 700、ファイルは 600 のはず'
fi
{ line_user "$sid"; line_admin "$sid"; } >"$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass '再開'
if [[ $(cat "$(start_file "$sid")") != "task-1 $(file_size "$transcript")" ]]; then fail '今のファイルの長さを書き直すはず'; fi
if [[ -n $(record_paths) ]]; then fail 'SessionStart は理由の記録に書かないはず'; fi
echo 'PASS SessionStart: 始めの長さをバイトの数で書き（ファイルがなければ 0）、置き場は 700、ファイルは 600 になる'

# 圧縮で渡す文は、設計の文書の囲みと 1 文字も違わず、作業を続けさせる。スキルの呼び直しも、
# 報告の催促も、返し先と報告の型の指示もしない（設計は docs/agent-quality.md「圧縮のあとに足す文」）。
fresh
set_start "$sid" 7
printf '圧縮後の記録\n' >"$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript" compact)"
[[ $hook_rc == 0 && ! -s $test_dir/err ]] || fail 'compact は成功し、標準エラーに何も出さないはず'
jq -se 'length == 1 and (.[0] | keys == ["hookSpecificOutput"] and
	(.hookSpecificOutput | keys == ["additionalContext", "hookEventName"] and .hookEventName == "SessionStart"))' "$test_dir/out" >/dev/null ||
	fail 'compact の出力は SessionStart の additionalContext だけのはず'
# 設計の文書の「圧縮のあとに足す文」の囲みの中身と、フックの出力の additionalContext を、
# 末尾の改行も含めて 1 バイトも違わず比べる（シェルの $(...) は末尾の改行を落とすので使わない）。
python3 -I - "$root/docs/agent-quality.md" "$test_dir/out" <<'PY_COMPACT_EQUAL' || fail '圧縮のあとの文が設計の文書の囲みと 1 文字も違わない形でない'
import json
import sys

lines = open(sys.argv[1], encoding="utf-8", newline="").read().split("\n")
in_section = in_fence = False
body = []
for line in lines:
    if not in_section:
        in_section = line == "### 圧縮のあとに足す文"
    elif not in_fence:
        if line.startswith("#"):
            break
        in_fence = line == "```text"
    elif line == "```":
        break
    else:
        body.append(line)
else:
    sys.exit("囲みの終わりがない")
if not body:
    sys.exit("設計の文書の「圧縮のあとに足す文」の囲みが読めない")
design = "\n".join(body)
out = json.loads(open(sys.argv[2], encoding="utf-8", newline="").read())
actual = out["hookSpecificOutput"]["additionalContext"]
if actual != design:
    sys.exit("違う: 設計 %r / フック %r" % (design, actual))
PY_COMPACT_EQUAL
compact_context=$(jq -sr '.[0].hookSpecificOutput.additionalContext' "$test_dir/out")
printf '%s' "$compact_context" | python3 -c '
import re, sys
text = sys.stdin.read()
if not 0 < len(text) <= 1000:
    sys.exit("1,000 字以内ではない: %d" % len(text))
for word in ("今の場面の参照 1 つまで", "作業を続けて"):
    if word not in text:
        sys.exit("文に %s がない" % word)
for word in ("呼び直", "すぐ", "急", "squad-handoff", "場面と参照の索引"):
    if word in text:
        sys.exit("文に %s がある" % word)
if re.search(r"mention://|確認したコミット:|multica issue comment|squad-review-wait|--content-file|report|/note", text):
    sys.exit("返す先・1 行目・投稿のしかたを決める文がある")
' || fail '圧縮のあとの文が、字数・必須の語・禁じる語の確認に合わない'
[[ $(cat "$(start_file "$sid")") == 'task-1 7' ]] || fail 'compact は始めの長さを書き直さないはず'
run_session "$start_hook" "$(start_input "$other_sid" "$proj/$other_sid.jsonl" compact)"
[[ $hook_rc == 0 && ! -e $(start_file "$other_sid") ]] || fail 'compact は始めの長さのファイルを作らないはず'
for source in startup resume clear; do
	run_session "$start_hook" "$(start_input "$sid" "$transcript" "$source")"
	expect_silent_pass "圧縮以外の source $source"
done
run_session "$start_hook" '{"hook_event_name":"SessionStart","source":["compact"]}'
expect_silent_pass 'source が文字列でない'
run_session "$start_hook" '{"hook_event_name":"SessionEnd","source":"compact"}'
expect_silent_pass '別のフックの compact 入力'
task_id=
run_session "$start_hook" "$(start_input "$sid" "$transcript" compact)"
expect_silent_pass 'MULTICA_TASK_ID がない compact'
task_id=task-1
echo 'PASS SessionStart: compact のときだけ、設計の文書と同じ文（作業を続けさせ、スキルの呼び直しも報告の催促もしない）を出し、始めの長さを書き換えない'

# --- 7. SessionStart は、信頼できない入力では何も書かない ---

fresh
mkdir -p "$test_dir/outside"
: >"$test_dir/outside/$sid.jsonl"
ln -s "$test_dir/outside/$sid.jsonl" "$transcript"
for case in "UUID の形でない session_id|not-a-uuid|$proj/not-a-uuid.jsonl" \
	"置き場の外のファイル|$sid|$test_dir/outside/$sid.jsonl" \
	"名前が session_id と違う|$sid|$proj/$other_sid.jsonl" \
	"projects の下から外へのシンボリックリンク|$sid|$transcript" \
	"相対パス|$sid|projects/-work-repo/$sid.jsonl" \
	"空のパス|$sid|"; do
	IFS='|' read -r label case_sid case_path <<<"$case"
	rm -rf -- "${state:?}"
	run_session "$start_hook" "$(start_input "$case_sid" "$case_path")"
	expect_silent_pass "$label"
	if [[ -e $state ]]; then fail "$label: 何も書かないはず: $(find "$state" | head -3)"; fi
done
rm -f -- "${transcript:?}"
mkdir "$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass '通常のファイルでない'
if [[ -e $state ]]; then fail '通常のファイルでなければ、何も書かないはず'; fi
rmdir "$transcript"
run_session "$start_hook" "$(jq -cn --arg p "$transcript" '{hook_event_name: "SessionStart", session_id: 7, transcript_path: $p}')"
expect_silent_pass 'session_id が文字列でない'
run_session "$start_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass '別のフックの入力'
run_session "$start_hook" 'これは JSON ではない'
expect_silent_pass '壊れた入力'
task_id=
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'MULTICA_TASK_ID がない'
task_id=task-1
if [[ -e $state ]]; then fail '記録しない入力では、何も作らないはず'; fi
: >"$state"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass '置き場を作れない'
echo 'PASS SessionStart: UUID の形でない・置き場の外・名前の違い・シンボリックリンク・通常でないファイル・タスクなし・書けない置き場では、何も出さず何も書かずに 0 で終わる'

# --- 8. SessionStart は、7 日より古い始めの長さのファイルだけを消す ---

fresh
old_sid=$(printf '%08x-%04x-%04x-%04x-%012x' 21 22 23 24 25)
recent_sid=$(printf '%08x-%04x-%04x-%04x-%012x' 31 32 33 34 35)
link_sid=$(printf '%08x-%04x-%04x-%04x-%012x' 41 42 43 44 45)
set_start "$old_sid" 5
set_start "$recent_sid" 6
set_start not-a-uuid 7
: >"$test_dir/link-target"
ln -s "$test_dir/link-target" "$(start_file "$link_sid")"
python3 -I -c '
import os, sys, time
directory = sys.argv[1]
for name, days in zip(sys.argv[2:], (8, 6, 30)):
    t = time.time() - days * 86400
    os.utime(os.path.join(directory, name), (t, t))
t = time.time() - 30 * 86400
os.utime(os.path.join(directory, sys.argv[5]), (t, t), follow_symlinks=False)
' "$state/run-stops/start" "$old_sid" "$recent_sid" not-a-uuid "$link_sid"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass '古いファイルの片付け'
if [[ -e $(start_file "$old_sid") ]]; then fail '8 日前のファイルは消すはず'; fi
if [[ ! -e $(start_file "$recent_sid") || ! -e $(start_file "$sid") ]]; then fail '6 日前のファイルと今回のファイルは残すはず'; fi
if [[ ! -e $(start_file not-a-uuid) ]]; then fail 'UUID の形でない名前は消さないはず'; fi
if [[ ! -L $(start_file "$link_sid") || ! -e $test_dir/link-target ]]; then fail 'シンボリックリンクは、消さず、たどらないはず'; fi
echo 'PASS SessionStart: 7 日より古い始めの長さのファイルだけを消す'

# --- 9. SessionEnd は、今回の実行で足された上限の添付だけを max_turns で記録する ---

# 始めから動いた実行の後ろに、上限の添付と、uuid のない行が続く
fresh
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
{ line_user "$sid"; line_max "$sid" 5; line_admin "$sid"; } >"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '上限で終わった実行'
if [[ -e $(start_file "$sid") ]]; then fail 'SessionEnd は始めの長さのファイルを消すはず'; fi
expect_record_permissions

# 上限の添付が、始めの長さの位置から始まる
fresh
line_user "$sid" >"$transcript"
user_size=$(file_size "$transcript")
line_max "$sid" 5 >>"$transcript"
set_start "$sid" "$user_size"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '添付が始めの長さの位置から始まる'
# 1 バイト後ろから始まる長さなら、その行は前の実行のもの
fresh
line_user "$sid" >"$transcript"
line_max "$sid" 5 >>"$transcript"
set_start "$sid" "$((user_size + 1))"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '添付が始めの長さより前に始まる'

# 上限の添付のあとに user の行がある（再開して最後まで動いた）
fresh
line_max "$sid" 5 >"$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
line_user "$sid" >>"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '上限の添付のあとに user の行がある'
# 再開してすぐ終わり、新しい uuid の行がない
fresh
{ line_user "$sid"; line_max "$sid" 5; line_admin "$sid"; } >"$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
line_admin "$sid" >>"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '再開して新しい uuid の行がない'
if [[ -e $(start_file "$sid") ]]; then fail '記録しなくても、始めの長さのファイルは消すはず'; fi
# 別のセッションの添付、古い時刻、別の型の添付、添付でない行、欄のない行
for case in "別のセッションの添付|$(line_max "$other_sid" 5)" \
	"30 分前の添付|$(line_max "$sid" 1800)" \
	"型が違う添付|$(line_max "$sid" 5 environment)" \
	"添付でない行|$(line_max "$sid" 5 | jq -c '.type = "user"')" \
	"timestamp がない添付|$(line_max "$sid" 5 | jq -c 'del(.timestamp)')" \
	"uuid のない添付|$(line_max "$sid" 5 | jq -c 'del(.uuid)')"; do
	IFS='|' read -r label body <<<"$case"
	fresh
	run_session "$start_hook" "$(start_input "$sid" "$transcript")"
	{ line_user "$sid"; printf '%s\n' "$body"; } >"$transcript"
	run_session "$end_hook" "$(end_input "$sid" "$transcript")"
	expect_no_record "$label"
done
# 始めの長さがない、数として読めない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さがない'
for bad in abc -1 '' '1 2' 12345678901234567; do
	fresh
	{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
	set_start "$sid" "$bad"
	run_session "$end_hook" "$(end_input "$sid" "$transcript")"
	expect_no_record "始めの長さが '$bad'"
	if [[ -e $(start_file "$sid") ]]; then fail "始めの長さが '$bad' でも、ファイルは消すはず"; fi
done
echo 'PASS SessionEnd: 始めの長さ以降の最後の uuid の行が、今のセッションの上限の添付のときだけ max_turns を記録する'

# --- 10. SessionEnd は、末尾の 64 KiB の窓でも行の位置を正しく読む ---

fresh
filler=$(line_user "$sid")
for ((i = 0; i < 1500; i++)); do printf '%s\n' "$filler"; done >"$transcript"
if [[ $(file_size "$transcript") -le 98304 ]]; then fail '窓より大きい埋めのファイルのはず'; fi
set_start "$sid" "$(file_size "$transcript")"
line_max "$sid" 5 >>"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '64 KiB より大きい記録の末尾の添付'
# 添付のあとに、窓より長い uuid のある行が続くとき（最後の uuid の行は添付でなく、窓にも収まらない）
fresh
set_start "$sid" 0
{ line_max "$sid" 5; jq -cn --arg pad "$(head -c 80000 /dev/zero | tr '\0' x)" '{type: "user", uuid: "line-long", pad: $pad}'; } >"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '添付のあとに長い uuid の行がある'
# 1 行が窓より長いとき、完全な行がなく記録しない
fresh
set_start "$sid" 0
jq -cn --arg s "$sid" --arg t "$(stamp 5)" --arg pad "$(head -c 80000 /dev/zero | tr '\0' x)" \
	'{type: "attachment", attachment: {type: "max_turns_reached"}, uuid: "line-max", sessionId: $s, timestamp: $t, pad: $pad}' >"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '1 行が窓より長い'
# 終わりの改行がない書きかけの行
fresh
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
{ line_user "$sid"; line_max "$sid" 5; printf '{"type":"last-pro'; } >"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '終わりが書きかけの行'
echo 'PASS SessionEnd: 64 KiB より大きい記録でも末尾から読み、窓に収まらない行は記録しない'

# --- 11. SessionEnd は、置き場の外・名前の違い・シンボリックリンクの記録を読まず、記録しない場合は何も出さずに 0 で終わる ---

fresh
mkdir -p "$test_dir/outside"
good=$(printf '{"type":"x"}\n%s' "$(line_max "$sid" 5)")
printf '%s\n' "$good" >"$test_dir/outside/$sid.jsonl"
printf '%s\n' "$good" >"$proj/$other_sid.jsonl"
ln -s "$test_dir/outside/$sid.jsonl" "$transcript"
for case in "置き場の外のファイル|$sid|$test_dir/outside/$sid.jsonl" \
	"名前が session_id と違う|$sid|$proj/$other_sid.jsonl" \
	"projects の下から外へのシンボリックリンク|$sid|$transcript" \
	"相対パス|$sid|projects/-work-repo/$sid.jsonl" \
	"UUID の形でない session_id|not-a-uuid|$proj/not-a-uuid.jsonl"; do
	IFS='|' read -r label case_sid case_path <<<"$case"
	rm -rf -- "${state:?}"
	set_start "$case_sid" 0
	run_session "$end_hook" "$(end_input "$case_sid" "$case_path")"
	expect_no_record "$label"
done
rm -f -- "${transcript:?}"
mkdir "$transcript"
set_start "$sid" 0
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '通常のファイルでない'
rmdir "$transcript"
printf '%s\n' "$good" >"$transcript"
set_start "$sid" 0
run_session "$end_hook" "$(jq -cn --arg p "$transcript" '{hook_event_name: "SessionEnd", session_id: 7, transcript_path: $p}')"
expect_no_record 'session_id が文字列でない'
run_session "$end_hook" "$(jq -cn --arg s "$sid" '{hook_event_name: "SessionEnd", session_id: $s}')"
expect_no_record 'transcript_path がない'
run_session "$end_hook" "$(start_input "$sid" "$transcript")"
expect_no_record '別のフックの入力'
run_session "$end_hook" 'これは JSON ではない'
expect_no_record '壊れた入力'
run_session "$end_hook" ''
expect_no_record '空の入力'
set_start "$sid" 0
task_id=
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record 'MULTICA_TASK_ID がない'
task_id=task-1
if [[ ! -e $(start_file "$sid") ]]; then fail 'MULTICA_TASK_ID がなければ、何も消さないはず'; fi
# 同じ記録と始めの長さで、正しい入力なら記録する（上の入力が原因で記録しなかったことを確認する）
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '正しい入力'
# 理由の記録の置き場に書けない
rm -rf -- "${state:?}"
set_start "$sid" 0
chmod 500 "$state/run-stops"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
chmod 700 "$state/run-stops"
expect_silent_pass '理由の記録の置き場に書けない'
# 理由の記録のファイルの場所がシンボリックリンクなら、たどらない
rm -rf -- "${state:?}"
set_start "$sid" 0
: >"$test_dir/elsewhere"
while IFS= read -r path; do
	ln -s "$test_dir/elsewhere" "$path"
done < <(fixture_month_paths)
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass '理由の記録のファイルがシンボリックリンク'
if [[ -s $test_dir/elsewhere ]]; then fail 'シンボリックリンクの先に書いた'; fi
echo 'PASS SessionEnd: 置き場の外・名前の違い・シンボリックリンク・壊れた入力・書けない置き場では、何も出さずに 0 で終わる'

# --- 11b. 置き場と記録の種類・持ち主・権限、タスクの違い、窓の始めが行の始まりのとき ---

# SessionEnd: 始めの長さのファイルのタスクが違えば、使わず、記録しない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
set_start "$sid" 0 task-other
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さのファイルのタスクが違う'
set_start "$sid" 0
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '同じ記録で、タスクが合えば記録する'
# SessionEnd: 始めの長さの置き場かファイルの権限が 700・600 より広いなら、使わない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
set_start "$sid" 0
chmod 755 "$state/run-stops/start"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さの置き場の権限が広い'
chmod 700 "$state/run-stops/start"
chmod 644 "$(start_file "$sid")"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さのファイルの権限が広い'
# SessionEnd: 始めの長さの置き場やファイルがシンボリックリンクなら、たどらない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
mkdir -p -m 700 "$test_dir/real-start" "$state/run-stops"
(umask 077 && printf 'task-1 0\n' >"$test_dir/real-start/$sid")
ln -s "$test_dir/real-start" "$state/run-stops/start"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さの置き場がシンボリックリンク'
rm -f -- "$state/run-stops/start"
mkdir -m 700 "$state/run-stops/start"
ln -s "$test_dir/real-start/$sid" "$(start_file "$sid")"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '始めの長さのファイルがシンボリックリンク'
rm -rf -- "$test_dir/real-start"
# SessionEnd: 理由の記録の置き場がシンボリックリンクなら、たどらない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
mkdir -p "$test_dir/elsewhere-dir" "$state"
chmod 700 "$state" "$test_dir/elsewhere-dir"
ln -s "$test_dir/elsewhere-dir" "$state/run-stops"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass '理由の記録の置き場がシンボリックリンク'
if [[ -n $(ls -A "$test_dir/elsewhere-dir") ]]; then fail 'シンボリックリンクの先に書いた'; fi
rm -rf -- "$test_dir/elsewhere-dir"
# SessionEnd: 理由の記録の置き場やファイルの権限が広いなら、足さない
fresh
{ line_user "$sid"; line_max "$sid" 5; } >"$transcript"
set_start "$sid" 0
chmod 755 "$state/run-stops"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record '理由の記録の置き場の権限が広い'
chmod 700 "$state/run-stops"
while IFS= read -r path; do
	(umask 077 && : >"$path")
	chmod 644 "$path"
done < <(fixture_month_paths)
set_start "$sid" 0
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass '理由の記録のファイルの権限が広い'
expect_empty_month_files '権限が広い記録のファイルには足さないはず'
# StopFailure: 置き場とファイルの権限が広いなら足さない。置き場がシンボリックリンクならたどらない
rm -rf -- "${state:?}"
mkdir -p "$state/run-stops"
chmod 700 "$state"
chmod 755 "$state/run-stops"
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'StopFailure: 置き場の権限が広い'
if [[ -n $(record_paths) ]]; then fail 'StopFailure: 権限が広い置き場には書かないはず'; fi
chmod 700 "$state/run-stops"
while IFS= read -r path; do
	: >"$path"
	chmod 644 "$path"
done < <(fixture_month_paths)
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'StopFailure: ファイルの権限が広い'
expect_empty_month_files 'StopFailure: 権限が広いファイルには足さないはず'
rm -rf -- "${state:?}"
mkdir -p -m 700 "$state" "$test_dir/elsewhere-dir"
ln -s "$test_dir/elsewhere-dir" "$state/run-stops"
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'StopFailure: 置き場がシンボリックリンク'
if [[ -n $(ls -A "$test_dir/elsewhere-dir") ]]; then fail 'StopFailure: シンボリックリンクの先に書いた'; fi
rm -rf -- "$test_dir/elsewhere-dir"
# SessionStart: 始めの長さのファイルの場所がシンボリックリンクなら、たどらず残す
fresh
mkdir -p -m 700 "$state" "$state/run-stops" "$state/run-stops/start"
printf 'keep\n' >"$test_dir/link-target"
ln -s "$test_dir/link-target" "$(start_file "$sid")"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'SessionStart: ファイルの場所がシンボリックリンク'
if [[ $(cat "$test_dir/link-target") != keep ]]; then fail 'シンボリックリンクの先を書き換えた'; fi
if [[ ! -L $(start_file "$sid") ]]; then fail 'シンボリックリンクは残すはず'; fi
if [[ -n $(find "$state/run-stops/start" -name '.tmp-*') ]]; then fail '一時ファイルが残った'; fi
# SessionStart: 置き場がシンボリックリンク、権限が広いなら、書かない
fresh
mkdir -p -m 700 "$state" "$state/run-stops" "$test_dir/elsewhere-dir"
ln -s "$test_dir/elsewhere-dir" "$state/run-stops/start"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'SessionStart: 置き場がシンボリックリンク'
if [[ -n $(ls -A "$test_dir/elsewhere-dir") ]]; then fail 'SessionStart: シンボリックリンクの先に書いた'; fi
rm -rf -- "$test_dir/elsewhere-dir"
rm -f -- "$state/run-stops/start"
mkdir -m 755 "$state/run-stops/start"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'SessionStart: 置き場の権限が広い'
if [[ -e $(start_file "$sid") ]]; then fail 'SessionStart: 権限が広い置き場には書かないはず'; fi
# 窓の始めがちょうど行の始まりのとき、その行を捨てない
fresh
filler=$(line_user "$sid")
for ((i = 0; i < 1500; i++)); do printf '%s\n' "$filler"; done >"$transcript"
set_start "$sid" "$(file_size "$transcript")"
base_len=$(line_max "$sid" 5 | jq -c '. + {pad: ""}' | wc -c | tr -d ' ')
line_max "$sid" 5 | jq -c --arg pad "$(head -c "$((65536 - base_len))" /dev/zero | tr '\0' x)" '. + {pad: $pad}' >>"$transcript"
size=$(file_size "$transcript")
if [[ $(tail -c "$((65536 + 1))" "$transcript" | head -c 1 | od -An -tx1 | tr -d ' \n') != 0a ]]; then fail "窓の直前は改行のはず（${size}）"; fi
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '窓の始めが行の始まり'
echo 'PASS 置き場と記録の種類・持ち主・権限、タスクの違い、窓の始めが行の始まりのとき'

# --- 12. SessionStart から SessionEnd まで ---

fresh
line_user "$sid" >"$transcript"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
{ line_user "$sid"; line_max "$sid" 5; line_admin "$sid"; } >>"$transcript"
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_record '始めに記録があった実行'
if [[ -e $(start_file "$sid") ]]; then fail '終わりで始めの長さのファイルを消すはず'; fi
echo 'PASS SessionStart と SessionEnd: 始めに記録があった実行でも、足された上限の添付を記録する'

# 3 つのフックが、実行の環境のファイルから読んだ ID で記録する。
run_file_hook() {
	hook_rc=0
	env -i PATH="$PATH" HOME="$home" ${task_id:+MULTICA_TASK_ID="$task_id"} MULTICA_AGENT_ID="$agent_id" \
		MULTICA_TASK_ENV_FILE="$task_env_file" CLAUDE_CONFIG_DIR="$config" SQUAD_KIT_STATE_DIR="$state" \
		"$1" <<<"$2" >"$test_dir/out" 2>"$test_dir/err" || hook_rc=$?
}

fresh
task_env="$test_dir/task-env.json"
task_env_id=file-run
task_env_token='fake-run-stops-task-env-token'
(umask 077 && jq -nc --arg id "$task_env_id" --arg token "$task_env_token" \
	'{active:true,env:{MULTICA_TASK_ID:$id,MULTICA_TOKEN:$token}}' >"$task_env")
task_env_file=$task_env
task_id=
line_user "$sid" >"$transcript"
run_file_hook "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'ファイルの ID で始めの長さを記録する'
[[ $(cat "$(start_file "$sid")") == "$task_env_id $(file_size "$transcript")" ]]
if grep -rqF "$task_env_token" "$state"; then fail 'SessionStart がファイルのトークンを記録した'; fi
line_max "$sid" 5 >>"$transcript"
run_file_hook "$end_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass 'ファイルの ID で手数の上限を記録する'
record_lines | jq -es --arg task "$task_env_id" 'length == 1 and .[0].task == $task and .[0].reason == "max_turns"' >/dev/null
[[ ! -e $(start_file "$sid") ]]
if grep -rqF "$task_env_token" "$state"; then fail 'SessionEnd がファイルのトークンを記録した'; fi

fresh
run_file_hook "$hook" "$(input rate_limit "$sid")"
expect_silent_pass 'ファイルの ID で API の失敗を記録する'
record_lines | jq -e --arg task "$task_env_id" '.task == $task and .reason == "rate_limit"' >/dev/null
if grep -rqF "$task_env_token" "$state"; then fail 'StopFailure がファイルのトークンを記録した'; fi
echo 'PASS 記録のフック: 実行の環境のファイルから読んだ ID で記録する'

# ファイルや部品を読めないとき、環境変数に戻らず何も書かない。
bad_hooks="$test_dir/guard-without-task-env"
mkdir "$bad_hooks"
cp "$start_hook" "$end_hook" "$hook" "$bad_hooks/"
(
	umask 077
	jq -nc --arg token "$task_env_token" '{active:false,env:{MULTICA_TOKEN:$token}}' >"$test_dir/inactive"
	printf 'not json\n' >"$test_dir/invalid"
	printf '{"active":1}\n' >"$test_dir/wrong-shape"
	printf '{"active":true,"env":{"MULTICA_TASK_ID":"file-run","MULTICA_TOKEN":"%s"},"unused":NaN}\n' "$task_env_token" >"$test_dir/nonstandard-json"
)
ln -s "$task_env" "$test_dir/task-env-link"
mkfifo "$test_dir/task-env-fifo"
for mode in 620 602 000; do
	cp "$task_env" "$test_dir/task-env-$mode"
	chmod "$mode" "$test_dir/task-env-$mode"
done
bad_paths=("$test_dir/missing" "$test_dir/inactive" "$test_dir/invalid" "$test_dir/wrong-shape" "$test_dir/nonstandard-json"
	"$test_dir/task-env-link" "$test_dir/task-env-fifo" "$test_dir/task-env-620" "$test_dir/task-env-602")
if [[ $(id -u) != 0 ]]; then
	bad_paths+=("$test_dir/task-env-000" /etc/passwd)
fi

expect_no_hook_record() {
	local case_start=$1 case_end=$2 case_failure=$3
	fresh
	line_max "$sid" 5 >"$transcript"
	run_file_hook "$case_start" "$(start_input "$sid" "$transcript")"
	expect_silent_pass 'SessionStart は ID を確認できない'
	[[ ! -e $state ]]
	run_file_hook "$case_failure" "$(input rate_limit "$sid")"
	expect_silent_pass 'StopFailure は ID を確認できない'
	[[ ! -e $state ]]
	set_start "$sid" 0
	run_file_hook "$case_end" "$(end_input "$sid" "$transcript")"
	expect_no_record 'SessionEnd は ID を確認できない'
	[[ $(cat "$(start_file "$sid")") == 'task-1 0' ]]
}

task_id=task-1
for task_env_file in "${bad_paths[@]}"; do
	expect_no_hook_record "$start_hook" "$end_hook" "$hook"
done
task_env_file=$task_env
expect_no_hook_record "$bad_hooks/session-start" "$bad_hooks/session-end" "$bad_hooks/stop-failure"
task_env_file=
echo 'PASS 記録のフック: 実行の外か ID を確認できないときは何も記録しない'

# 状態の置き場そのものがリンクなら、3 つのフックともリンク先に触れない。
fresh
line_max "$sid" 5 >"$transcript"
set_start "$sid" 0
linked_state="$test_dir/linked-state"
mv "$state" "$linked_state"
ln -s "$linked_state" "$state"
state_path=$state
state="$state/"
run_session "$start_hook" "$(start_input "$sid" "$transcript")"
expect_silent_pass 'SessionStart: 状態の置き場がシンボリックリンク'
[[ $(cat "$(start_file "$sid")") == 'task-1 0' ]] || fail 'リンク先の始めの長さを書き換えた'
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_no_record 'SessionEnd: 状態の置き場がシンボリックリンク'
[[ -f $(start_file "$sid") ]] || fail 'リンク先の始めの長さを消した'
run_hook "$(input rate_limit "$uuid")"
expect_no_record 'StopFailure: 状態の置き場がシンボリックリンク'
state=$state_path
echo 'PASS 3 つのフックは、状態の置き場がシンボリックリンクならリンク先を変えない'

# 月のファイルがハードリンクなら、両方の記録処理が追記しない。
fresh
line_max "$sid" 5 >"$transcript"
set_start "$sid" 0
(umask 077 && printf 'keep\n' >"$test_dir/hardlink-target")
while IFS= read -r path; do
	ln "$test_dir/hardlink-target" "$path"
done < <(fixture_month_paths)
run_session "$end_hook" "$(end_input "$sid" "$transcript")"
expect_silent_pass 'SessionEnd: 月のファイルがハードリンク'
[[ $(cat "$test_dir/hardlink-target") == keep ]] || fail 'SessionEnd がハードリンクに追記した'
run_hook "$(input rate_limit "$uuid")"
expect_silent_pass 'StopFailure: 月のファイルがハードリンク'
[[ $(cat "$test_dir/hardlink-target") == keep ]] || fail 'StopFailure がハードリンクに追記した'
echo 'PASS SessionEnd と StopFailure は、月のファイルがハードリンクなら追記しない'

# フックを 10 個起動してから待つ。入出力のファイルは実行ごとに分ける。
run_concurrent() {
	local script=$1 phase=$2 i pid rc=0
	local pids=()
	for ((i = 1; i <= 10; i++)); do
		env -i PATH="$PATH" HOME="$home" MULTICA_TASK_ID="$task_id" MULTICA_AGENT_ID="$agent_id" \
			CLAUDE_CONFIG_DIR="$config" SQUAD_KIT_STATE_DIR="$state" "$script" \
			<"$test_dir/$phase-$i.json" >"$test_dir/$phase-$i.out" 2>"$test_dir/$phase-$i.err" &
		pids+=("$!")
	done
	for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
	[[ $rc == 0 ]] || fail "$phase: フックが 0 以外で終わった"
	for ((i = 1; i <= 10; i++)); do
		[[ ! -s $test_dir/$phase-$i.out && ! -s $test_dir/$phase-$i.err ]] || fail "$phase: フックから出力があった"
	done
}

fresh
for ((i = 1; i <= 10; i++)); do
	concurrent_id=$(printf '%08x-%04x-%04x-%04x-%012x' 61 62 63 64 "$i")
	concurrent_path="$proj/$concurrent_id.jsonl"
	start_input "$concurrent_id" "$concurrent_path" >"$test_dir/start-$i.json"
	end_input "$concurrent_id" "$concurrent_path" >"$test_dir/end-$i.json"
	input rate_limit "$concurrent_id" >"$test_dir/failure-$i.json"
done
run_concurrent "$start_hook" start
for ((i = 1; i <= 10; i++)); do
	concurrent_id=$(printf '%08x-%04x-%04x-%04x-%012x' 61 62 63 64 "$i")
	[[ -f $(start_file "$concurrent_id") && $(cat "$(start_file "$concurrent_id")") == 'task-1 0' ]] ||
		fail 'SessionStart: 始めの長さがないか合わない'
	line_max "$concurrent_id" 5 >"$proj/$concurrent_id.jsonl"
done
run_concurrent "$end_hook" end
jq -se 'length == 10 and (map(.session) | unique | length == 10) and all(.[]; .reason == "max_turns")' \
	"$state"/run-stops/*.jsonl >/dev/null || {
		record_lines | jq -sc '{
			lines: length,
			unique_sessions: (map(.session) | unique | length),
			reasons: (map(.reason) | group_by(.) | map({reason: .[0], count: length}))
		}' >&2 || :
		fail 'SessionEnd: 異なる実行の記録が 10 行必要'
	}

fresh
run_concurrent "$hook" failure
jq -se 'length == 10 and (map(.session) | unique | length == 10) and all(.[]; .reason == "rate_limit")' \
	"$state"/run-stops/*.jsonl >/dev/null || fail "StopFailure: 異なる実行の記録が 10 行必要: $(cat "$state"/run-stops/*.jsonl)"
echo 'PASS 同時実行: SessionStart の始めの長さ、SessionEnd と StopFailure の理由がそれぞれ 10 件残る'

echo 'PASS suite run-stops: 止まった理由を残すフックの確認'
