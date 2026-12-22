#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-recover-common.sh"

name_a=demo-code-reviewer-test
guide='返事の待ち: 集計できない結果の再報告を頼む'
retry='返事の待ち: 失敗か取り消しのロールを 1 回だけ頼み直す'
unanswered='返事の待ち: 再報告でも正式な結果が届いていません'
waiting=$'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
claimed=$'/note\n返事の待ち: 次へ回し済みなので何もしない'
record=$'/note\n返事の待ち: 次の依頼を決めます'

request_of() {
	jq -r --arg text "レビュー結果の再報告: round $1" '[.[] | select(.content | contains($text))][0].id // empty' "$test_dir/comments.json"
}

request_count() { comment_count "レビュー結果の再報告: round $1"; }

status_is() {
	status_now "$@"
	status_output=$(without_reply_list "$status_output") || fail 'status の一覧の形が違う'
}

expect_status() {
	status_is
	[[ $status_output == "$1" ]] || fail "status: $status_output"
}

expect_returned() {
	local expected=$1 actual
	actual=$(state_now | jq --arg role "$a" '.returned | index($role) != null')
	[[ $actual == "$expected" ]] || fail "返ったと数える: $actual"
}

expect_refusal() {
	local before
	before=$(request_count "$a")
	recover_now
	[[ $recover_output == *"再報告を頼まない: ${name_a}$1"* ]] || fail "recover の理由の行: $recover_output"
	[[ $(request_count "$a") == "$before" ]] || fail '再報告を頼んだ'
}

expect_request() {
	recover_now
	[[ $recover_output == '再報告の依頼: '* && $(request_count "$a") == 1 ]] || fail "再報告を頼まない: $recover_output"
}

post_as() {
	printf '%s\n' "$3" >"$test_dir/direct.md"
	in_dir env MULTICA_AGENT_ID="$1" multica issue comment add test-issue --parent "$2" \
		--content-file "$test_dir/direct.md" --output json >/dev/null
}

post_readable() {
	post_as "$1" round "$(printf '/note\n%s\n\n返事の回: round' "$(<"$test_dir/readable.md")")"
	end_run "$1" completed
}

epoch_line_count() { comment_count "世代: $1"; }

for state in queued running; do
	new_round
	end_run "$a" "$state"
	label="状態 実行待ち・実行中 (${state}) / 返ったと数える"
	expect_returned false
	label="状態 実行待ち・実行中 (${state}) / recover"
	expect_refusal ' の実行が終わっていない'
	label="状態 実行待ち・実行中 (${state}) / status"
	expect_status "$waiting"
done

for state in failed cancelled; do
	new_round
	end_run "$a" "$state"
	label="状態 実行が失敗・取り消し (${state}) / 返ったと数える"
	expect_returned false
	label="状態 実行が失敗・取り消し (${state}) / recover"
	expect_refusal ' の実行が失敗か取り消しで終わっている'
	label="状態 実行が失敗・取り消し (${state}) / status"
	status_is
	[[ $status_output == "$retry"* && $status_output != *"$guide"* ]] || fail "status: $status_output"
done

new_round
return_role "$a" N
label='状態 終了・結果なし / 返ったと数える'
expect_returned false
label='状態 終了・結果なし / status'
status_is
[[ $status_output == "$guide"* ]] || fail "status: $status_output"
label='状態 終了・結果なし / 上限に達したランタイムでは recover が頼まずに待つ'
for code in 3 4; do
	echo "$code" >"$test_dir/usage-status"
	printf '使用率の待ち: review を 2026-12-23T00:00:00Z まで待つ。待ち始め: 2026-12-22T00:00:00Z。上限に達した枠: Codex は利用不可（週 60%%）（頼むロール: code-reviewer）\n' >"$test_dir/usage-out"
	usage_status=0
	usage_output=$(in_dir env MULTICA_AGENT_ID=orchestrator bash "$script" recover test-issue trigger-comment 2>"$test_dir/leader-error") || usage_status=$?
	[[ $usage_status == "$code" ]] || fail "recover の終了コード: $usage_status $(<"$test_dir/leader-error")"
	[[ $usage_output == $'再報告を頼まない: 頼むロールのランタイムが上限に達している\n使用率の待ち: review を '* ]] || fail "recover: $usage_output"
	[[ $(request_count "$a") == 0 ]] || fail '上限に達しているのに再報告を頼んだ'
	[[ $(tail -n 1 "$test_dir/usage-calls") == "pick test-issue review $a --via recover" ]] || fail "使用率の確認の引数: $(<"$test_dir/usage-calls")"
done
rm -f "$test_dir/usage-status" "$test_dir/usage-out"
label='状態 終了・結果なし / recover'
expect_request
[[ $(comment_count '欠けた行:') == 0 ]] || fail '結果がないロールに欠けた行を付けた'
end_run "$a" completed
expect_refusal ' は依頼済み（依頼 '

new_round
report_as "$a" round U >"$test_dir/report-output" 2>&1 || fail "report: $(<"$test_dir/report-output")"
label='状態 読めない・未依頼で実行中 / recover'
expect_refusal ' の実行が終わっていない'
end_run "$a" completed
label='状態 読めない・未依頼で実行が終わった / recover'
expect_request

new_round
return_role "$a" U
return_role "$b" R
label='状態 読めない・未依頼 / 返ったと数える'
expect_returned true
[[ $(state_now | jq --arg role "$a" '.unreadable[$role] != null') == true ]] || fail 'unreadable にない'
[[ $(decides) == 1 && $(comment_count '返事がそろいました') == 1 ]] || fail "止まりの decide が $(decides) 回"
label='状態 読めない・未依頼 / status'
status_is
[[ $status_output == "$guide"* ]] || fail "status: $status_output"
label='出来事 proceed / 今の世代の知らせがある'
proceed_now
[[ $proceed_output == '返事の待ち: 次に進む' ]] || fail "proceed: $proceed_output"
label='状態 読めない・未依頼 / status、次へ回した記録がある'
status_is
[[ $status_output == "$guide"* ]] || fail "status: $status_output"
label='5-1 proceed のあとの recover'
expect_request
jq -e --arg text "レビュー結果の再報告: round $a" 'any(.[]; (.content | contains($text)) and (.content | contains("欠けた行: ")))' \
	"$test_dir/comments.json" >/dev/null || fail '依頼に欠けた行がない'
end_run "$a" running
label='5-1 2 回目の recover'
expect_refusal ' は依頼済み（依頼 '

request=$(request_of "$a")
label='状態 再報告を頼み、待っている / 返ったと数える'
expect_returned false
label='状態 再報告を頼み、待っている / status'
expect_status "$waiting"
label='状態 再報告を頼み、待っている / recover'
expect_refusal " は依頼済み（依頼 ${request}）"

label='5-2 読める再報告'
return_role "$a" R
[[ $(decides) == 2 && $(decides_of "$request") == 1 ]] || fail "decide が $(decides) 回"
[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼がない'
jq -e --arg record "$record" --arg epoch "$request" 'any(.[]; .content == $record + "\n世代: " + $epoch + "\n")' \
	"$test_dir/comments.json" >/dev/null || fail '決める記録に世代の行がない'
label='状態 読める結果、再報告のあと / 返ったと数える'
expect_returned true
label='5-2 同じ report をもう一度'
report_as "$a" "$request" R >"$test_dir/report-output" 2>&1 || fail "report: $(<"$test_dir/report-output")"
[[ $(<"$test_dir/report-output") == *'この回の結果は保存済みです'* && $(decides) == 2 ]] || fail "もう一度流れた: $(<"$test_dir/report-output")"

new_round
return_role "$a" U
return_role "$b" U
recover_now
request=$(request_of "$b")
return_role "$a" R
label='状態 再報告も読めない / 返ったと数える'
return_role "$b" U
[[ $(state_now | jq --arg role "$b" '.returned | index($role) != null') == true ]] || fail '返ったと数えない'
label='5-2 読めない再報告がそろった知らせ'
[[ $(decides_of "$request") == 1 ]] || fail "decide が $(decides_of "$request") 回"
jq -e --arg epoch "$request" 'any(.[]; (.content | contains("返事がそろいました")) and (.content | contains("返事の一覧:"))
	and (.content | endswith("\n\n世代: " + $epoch + "\n")))' "$test_dir/comments.json" >/dev/null ||
	fail '一覧と世代の行のある知らせがない'
label='状態 再報告も読めない / recover'
recover_now
[[ $recover_output == *"再報告を頼まない: demo-qa-test は依頼済み（依頼 ${request}）"* && $(request_count "$b") == 1 ]] ||
	fail "recover: $recover_output"
label='状態 再報告も読めない / status'
export REVIEW_WAIT_TEST_NOW=$((round_ts + 3600))
expect_status '返事の待ち: 返事がそろっていて、まだ次へ回していない'

for state in failed completed; do
	new_round
	return_role "$a" N
	recover_now
	end_run "$a" "$state"
	label="状態 再報告の実行が失敗か結果なしで終わった (${state}) / 返ったと数える"
	expect_returned false
	label="状態 再報告の実行が失敗か結果なしで終わった (${state}) / recover"
	expect_refusal " は依頼済み（依頼 $(request_of "$a")）"
	label="状態 再報告の実行が失敗か結果なしで終わった (${state}) / status"
	status_is
	[[ $status_output == "$unanswered"*"- ${name_a}（"*"${state}"* && $status_output != *"$guide"* && $status_output != *"$retry"* ]] ||
		fail "status: $status_output"
done

new_round
return_role "$a" R
label='状態 読める結果 / 返ったと数える'
expect_returned true
label='状態 読める結果 / recover'
recover_now
[[ $recover_output == '再報告を頼まない: demo-qa-test の実行が終わっていない' ]] || fail "recover: $recover_output"
label='状態 読める結果 / status'
expect_status "$waiting"

new_round
return_role "$a" U
recover_now
request=$(request_of "$a")
report_as "$a" "$request" U >"$test_dir/report-output" 2>&1 || fail "report: $(<"$test_dir/report-output")"
label='5-4 読めない結果しかないロールの report'
before=$(comment_count '返事の回: round')
report_as "$a" "$request" R >"$test_dir/report-output" 2>&1 || fail "report: $(<"$test_dir/report-output")"
[[ $(<"$test_dir/report-output") != *'保存済み'* && $(comment_count '返事の回: round') == $((before + 1)) ]] ||
	fail "投稿しない: $(<"$test_dir/report-output")"
label='5-4 読める結果があるロールの report'
report_as "$a" "$request" R >"$test_dir/report-output" 2>&1 || fail "report: $(<"$test_dir/report-output")"
[[ $(<"$test_dir/report-output") == *'この回の結果は保存済みです'* && $(comment_count '返事の回: round') == $((before + 1)) ]] ||
	fail "もう一度投稿した: $(<"$test_dir/report-output")"

new_round
label='出来事 settle / 返っていないロールがいる'
return_role "$b" R
[[ $(decides) == 0 && $(comment_count "$record") == 0 ]] || fail '記録か decide がある'
label='出来事 proceed / 返っていないロールがいる'
proceed_now
[[ $proceed_output == $'/note\n返事の待ち: 返っていないロールがいるので何もしない' ]] || fail "proceed: $proceed_output"
[[ $(comment_count '返事の待ち: この回を次へ回します') == 0 && $(deleted_rules) == 0 ]] || fail '記録を書いたか監視を消した'
echo stop >"$test_dir/decide-mode"
label='出来事 settle / 全員が返り、今の世代の記録がない'
return_role "$a" R
[[ $(decides) == 1 && $(comment_count "$record") == 1 ]] || fail "decide が $(decides) 回"
label='出来事 settle / 今の世代の記録がある'
return_role "$a" R
[[ $(decides) == 1 && $(comment_count "$record") == 1 ]] || fail "decide が $(decides) 回"
label='5-12 再報告を頼んでいない回の記録と知らせ'
[[ $(comment_count '返事がそろいました') == 1 && $(comment_count '世代:') == 0 ]] || fail '世代の行がある'
label='5-12 世代の行のない記録がある回の proceed'
proceed_now
[[ $proceed_output == '返事の待ち: 次に進む' && $(comment_count '世代:') == 0 ]] || fail "proceed: $proceed_output"
label='出来事 proceed / 次へ回した記録がある'
proceed_now
[[ $proceed_output == $'/note\n返事の待ち: 回ごと済み' ]] || fail "proceed: $proceed_output"
[[ $(comment_count '返事の待ち: この回を次へ回します') == 1 ]] || fail '次へ回す記録が 2 つある'
label='出来事 settle / 次へ回した記録がある'
return_role "$b" R
[[ $(decides) == 1 && $(comment_count "$record") == 1 ]] || fail "decide が $(decides) 回"
label='状態 読める結果 / status、次へ回した記録がある'
expect_status "$claimed"

new_round
post_readable "$a"
post_readable "$b"
label='出来事 proceed / 全員が返り、今の世代の記録がない'
proceed_now
[[ $proceed_output == '返事の待ち: 次に進む' ]] || fail "proceed: $proceed_output"
[[ $(comment_count '返事がそろいました') == 1 && $(comment_count '返事の待ち: この回を次へ回します') == 1 ]] || fail '知らせか記録がない'

new_round
post_readable "$a"
post_readable "$b"
post_as "$a" round "$record"
label='出来事 proceed / decide の記録だけで決めているあいだ'
proceed_now
[[ $proceed_output == $'/note\n返事の待ち: スクリプトが次の依頼を決めている' ]] || fail "proceed: $proceed_output"
[[ $(comment_count '返事の待ち: この回を次へ回します') == 0 ]] || fail '記録を書いた'
label='出来事 proceed / decide の記録だけで時間を過ぎた'
export REVIEW_WAIT_TEST_NOW=$((round_ts + 3600))
proceed_now
[[ $proceed_output == '返事の待ち: 次に進む' ]] || fail "proceed: $proceed_output"

new_round
return_role "$a" R
return_role "$b" R
[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼がない'
label='次の依頼を書き済み / settle'
return_role "$a" R
[[ $(decides) == 1 && $(comment_count "$record") == 1 ]] || fail "decide が $(decides) 回"
label='次の依頼を書き済み / proceed'
proceed_now
[[ $proceed_output == $'/note\n返事の待ち: 回ごと済み' ]] || fail "proceed: $proceed_output"
[[ $(comment_count '返事の待ち: この回を次へ回します') == 0 ]] || fail '記録を書いた'
label='次の依頼を書き済み / recover'
recover_now
[[ $recover_output == '再報告を頼まない: 次の依頼を書き済み' ]] || fail "recover: $recover_output"

for other in U N; do
	new_round
	return_role "$a" F
	return_role "$b" "$other"
	label="5-11 失敗のロールと $other のロール"
	status_is
	[[ $status_output == "$guide"*"$retry"* ]] || fail "status: $status_output"
done
