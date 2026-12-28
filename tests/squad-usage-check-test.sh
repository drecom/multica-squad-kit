#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/squad-usage-check-fixture.sh"

assert_fetch() {
	"fetch_$1" >"$test_dir/actual" 2>"$test_dir/err"
	diff -u "$test_dir/expected" "$test_dir/actual"
	test ! -s "$test_dir/err"
}

assert_fetch_error() {
	if "fetch_$1" >"$test_dir/actual" 2>"$test_dir/err"; then
		echo "FAIL $1: 読み取りが失敗していない" >&2
		exit 1
	fi
	test ! -s "$test_dir/actual"
	diff -u "$test_dir/expected" "$test_dir/err"
}

cat >"$test_dir/claude.json" <<'MOCK'
{"slots":[{"kind":"session","percent":79,"epoch":4102448400},{"kind":"weekly_all","percent":80,"epoch":4102963200},{"kind":"weekly_scoped","percent":100,"epoch":4102966800,"model":"Fable"}]}
MOCK
cat >"$test_dir/expected" <<'EXPECTED'
claude:Current session	ok	Claude の Current session	79%（01/01 01:00 にリセット）
claude:Current week (all models)	warn	Claude の Current week (all models)	80%（01/07 00:00 にリセット）
claude:Current week (Fable)	limited	Claude の Current week (Fable)	100%（01/07 01:00 にリセット）
EXPECTED
echo '設定の警告' >"$test_dir/claude.err"
assert_fetch claude
echo 'PASS Claude: 枠のキー・表示と 79/80/100% の判定、stderr の分離'

echo 1 >"$test_dir/claude.status"
echo '失敗' >"$test_dir/claude.json"
echo 'claude -p /usage が失敗した（終了 1）' >"$test_dir/expected"
assert_fetch_error claude
echo 0 >"$test_dir/claude.status"
: >"$test_dir/claude.err"
echo '{"is_error":true,"result":"ログインが必要"}' >"$test_dir/claude.json"
echo 'claude -p /usage がエラーを返した' >"$test_dir/expected"
assert_fetch_error claude
echo '{"is_error":false,"result":"使用率の表示がない"}' >"$test_dir/claude.json"
echo '/usage の表示から使用率を読めなかった' >"$test_dir/expected"
assert_fetch_error claude
echo 'PASS Claude: コマンド失敗・エラー応答・使用率なしの理由と終了コード'

claude_spec() {
	jq -cn --argjson slots "$1" --arg display "$2" '{slots: $slots} + (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
}
claude_row() {
	printf 'claude:%s\t%s\tClaude の %s\t%s\n' "$1" "$2" "$1" "$3"
}
session_at='01/01 01:00'
week_at='01/07 00:00'
scoped_at='01/07 01:00'
{
	claude_row 'Current session' ok "10%（$session_at にリセット）"
	claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
	claude_row 'Current week (Fable)' ok "30%（$scoped_at にリセット）"
} >"$test_dir/expected"
for display in structure old new; do
	claude_spec '[{"kind":"session","percent":10,"epoch":4102448400},{"kind":"weekly_all","percent":20,"epoch":4102963200},{"kind":"weekly_scoped","percent":30,"epoch":4102966800,"model":"Fable"}]' "$display"
	assert_fetch claude
done
echo 'PASS Claude 全枠 80% 未満: 構造・旧表示・新表示のどれでも、すべての枠が ok の行で出る'

for display in structure old new; do
	claude_spec '[{"kind":"weekly_all","percent":20,"epoch":4102963200},{"kind":"weekly_scoped","percent":30,"epoch":4102966800,"model":"Fable"}]' "$display"
	{
		claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
		claude_row 'Current week (Fable)' ok "30%（$scoped_at にリセット）"
	} >"$test_dir/expected"
	assert_fetch claude
done
echo 'PASS Claude 5 時間の枠なし: 5 時間の行を出さず、エラーにもしない'

for display in structure old new; do
	for pair in 0:ok 79:ok 80:warn 99:warn 100:limited; do
		percent=${pair%%:*}
		level=${pair#*:}
		claude_spec "[{\"kind\":\"session\",\"percent\":10,\"epoch\":4102448400},{\"kind\":\"weekly_all\",\"percent\":$percent,\"epoch\":4102963200}]" "$display"
		{
			claude_row 'Current session' ok "10%（$session_at にリセット）"
			claude_row 'Current week (all models)' "$level" "$percent%（$week_at にリセット）"
		} >"$test_dir/expected"
		assert_fetch claude
		claude_spec "[{\"kind\":\"session\",\"percent\":$percent,\"epoch\":4102448400},{\"kind\":\"weekly_all\",\"percent\":10,\"epoch\":4102963200}]" "$display"
		{
			claude_row 'Current session' "$level" "$percent%（$session_at にリセット）"
			claude_row 'Current week (all models)' ok "10%（$week_at にリセット）"
		} >"$test_dir/expected"
		assert_fetch claude
	done
done
echo 'PASS Claude 判定: 週と 5 時間の枠が 80% で warn、100% で limited、79% 以下で ok。構造・旧表示・新表示で同じ'

for display in structure old new; do
	claude_spec '[{"kind":"session","percent":0},{"kind":"weekly_all","percent":20,"epoch":4102963200}]' "$display"
	{
		claude_row 'Current session' ok '0%'
		claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
	} >"$test_dir/expected"
	assert_fetch claude
done
echo 'PASS Claude 5 時間 0%: リセット時刻がなくても ok で、時刻なしの行になる'

done_now=1793102400
clock_text() { LC_ALL=C usage_epoch_format "$1" '%I:%M%p' | sed -e 's/^0//' -e 's/AM$/am/' -e 's/PM$/pm/'; }
done_slots() {
	local form=$1 percent=$2 offset=$3 session
	if [[ $form == dateless ]]; then
		session=$(jq -cn --argjson percent "$percent" --arg text "$(clock_text $((done_now + offset))) (UTC)" '{kind: "session", percent: $percent, text: $text}')
	else
		session=$(jq -cn --argjson percent "$percent" --argjson epoch $((done_now + offset)) '{kind: "session", percent: $percent, epoch: $epoch}')
	fi
	printf '[%s,{"kind":"weekly_all","percent":20,"epoch":4102963200}]\n' "$session"
}
done_display() { if [[ $1 == structure ]]; then echo structure; else echo old; fi; }
(
	date() { if [[ $* == '+%s' ]]; then echo "$done_now"; else command date "$@"; fi; }
	for form in structure dated dateless; do
		for offset in -300 0; do
			claude_spec "$(done_slots "$form" 95 "$offset")" "$(done_display "$form")"
			{
				claude_row 'Current session' ok '0%'
				claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
			} >"$test_dir/expected"
			assert_fetch claude
		done
	done
	claude_spec "$(done_slots structure 95 -599)" structure
	{
		claude_row 'Current session' ok '0%'
		claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
	} >"$test_dir/expected"
	assert_fetch claude
	claude_spec "$(done_slots dateless 95 -900)" old
	{
		claude_row 'Current session' warn '95%（10/28 11:45 にリセット）'
		claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
	} >"$test_dir/expected"
	assert_fetch claude
	claude_spec "$(done_slots structure 50 -900)" structure
	{
		claude_row 'Current session' ok '50%'
		claude_row 'Current week (all models)' ok "20%（$week_at にリセット）"
	} >"$test_dir/expected"
	assert_fetch claude
	echo '/usage の応答に、使えるリセット時刻のない 80% 以上の枠がある' >"$test_dir/expected"
	for form in structure dated; do
		for offset in -600 -3600; do
			claude_spec "$(done_slots "$form" 95 "$offset")" "$(done_display "$form")"
			assert_fetch_error claude
		done
	done
)
echo 'PASS Claude リセット済み: 95% でもリセット時刻の過ぎた 5 時間の枠は 0% の時刻なしで出し、取得の失敗にしない。600 秒より前の 80% 以上は失敗'

claude_fail() {
	printf '%s\n' "$1" >"$test_dir/expected"
	printf '%s\n' "$2" >"$test_dir/claude.json"
	assert_fetch_error claude
}
shape_failure='/usage の応答の形を読めなかった'
for variant in no_limits limits_object element_not_object kind_not_string percent_string percent_bool percent_negative \
	resets_unreadable resets_naive null_report non_object non_assistant two_reports null_and_valid same_key_twice; do
	claude_fail "$shape_failure" "$(jq -cn --arg variant "$variant" '{slots: [{kind: "weekly_all", percent: 27, epoch: 4102963200}], break: $variant}')"
done
echo 'PASS Claude 構造の失敗: 欠けた・データ型の違う・二重の構造は、表示の週の行が読めても取得の失敗として固定の文を返す'

no_week='/usage の応答に全モデルの週の枠がない'
no_time='/usage の応答に、使えるリセット時刻のない 80% 以上の枠がある'
duplicate='/usage の応答に同じ枠が 2 つある'
claude_fail "$no_week" '{"slots":[{"kind":"session","percent":10,"epoch":4102448400}]}'
claude_fail "$no_week" '{"slots":[{"kind":"session","percent":10,"epoch":4102448400},{"kind":"weekly_scoped","percent":10,"epoch":4102963200,"model":"Fable"}]}'
claude_fail "$no_week" '{"slots":[]}'
claude_fail "$no_week" '{"slots":[{"kind":"session","percent":10,"epoch":4102448400}],"display":"old"}'
echo 'PASS Claude 全モデルの週の枠なし: 5 時間の枠や特定モデルの枠だけの応答は、取得の失敗として固定の文を返す'

for display in structure old new; do
	week='{"kind":"weekly_all","percent":20,"epoch":4102963200}'
	for slot in '{"kind":"session","percent":80}' '{"kind":"session","percent":100}' '{"kind":"weekly_scoped","percent":85,"model":"Fable"}'; do
		jq -cn --argjson week "$week" --argjson slot "$slot" --arg display "$display" '{slots: [$week, $slot]} + (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
		printf '%s\n' "$no_time" >"$test_dir/expected"
		assert_fetch_error claude
	done
	jq -cn --arg display "$display" '{slots: [{kind: "weekly_all", percent: 85}, {kind: "weekly_all", percent: 90, epoch: 4102963200}]}
		+ (if $display == "structure" then {} else {display: $display} end)' >"$test_dir/claude.json"
	printf '%s\n' "$duplicate" >"$test_dir/expected"
	assert_fetch_error claude
done
claude_fail "$duplicate" '{"slots":[{"kind":"weekly_all","percent":85,"epoch":4102963200},{"kind":"weekly_all","percent":90,"epoch":4102963200}]}'
claude_fail "$duplicate" '{"slots":[{"kind":"weekly_all","percent":10,"epoch":4102963200},{"kind":"weekly_scoped","percent":20,"epoch":4102966800,"model":"Fable"},{"kind":"weekly_scoped","percent":30,"epoch":4102966800,"model":"Fable"}]}'
echo 'PASS Claude 時刻のない枠: 80% 以上でリセット時刻のない枠と、同じ週の枠が 2 つある応答は、取得の失敗として固定の文を返す'

cat >"$test_dir/codex.jsonl" <<'MOCK'
{"id":1,"result":{}}
{"method":"account/rateLimits/updated","params":{}}
{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":80.9,"resetsAt":604800},"secondary":{"windowDurationMins":300,"usedPercent":79.9,"resetsAt":0}},"extra":{"primary":{"windowDurationMins":60,"usedPercent":100,"resetsAt":0},"secondary":null}}}}
MOCK
cat >"$test_dir/expected" <<'EXPECTED'
codex:codex:10080	warn	Codex の codex の週の枠	80%（01/08 00:00 にリセット）
codex:codex:300	ok	Codex の codex の5 時間の枠	79%（01/01 00:00 にリセット）
codex:extra:60	limited	Codex の extra の60 分の枠	100%（01/01 00:00 にリセット）
codex:allowed	ok	Codex を使えるか	使える
EXPECTED
assert_fetch codex
jq -se 'length == 3 and .[0].method == "initialize"
	and .[0].params.clientInfo == {name: "squad-usage-check", version: "1.0.0"}
	and .[1].method == "initialized"
	and .[2] == {jsonrpc: "2.0", id: 2, method: "account/rateLimits/read"}' \
	"$test_dir/requests.jsonl" >/dev/null
echo 'PASS Codex: 枠のキー・表示・切り捨て・null 枠と問い合わせ'

for reason in credit_limit unknown; do
	jq -cn --arg reason "$reason" '{id: 2, result: {ordinaryUsageAllowed: false,
		rateLimitsByLimitId: {}, rateLimits: (if $reason == "unknown" then {} else {rateLimitReachedType: $reason} end)}}' \
		>"$test_dir/codex.jsonl"
	if [[ "$reason" == unknown ]]; then reason='理由は不明'; fi
	printf 'codex:allowed\tlimited\tCodex を使えるか\t使えない（%s）\n' "$reason" >"$test_dir/expected"
	assert_fetch codex
done
echo 'PASS Codex: 利用不可の理由と理由なしの表示'

echo '{"id":2,"error":{"message":"ログインが必要"}}' >"$test_dir/codex.jsonl"
echo 'codex app-server がエラーを返した: ログインが必要' >"$test_dir/expected"
assert_fetch_error codex
(
	sleep() { :; }
	: >"$test_dir/codex.jsonl"
	echo 'codex app-server から使用量の応答がなかった' >"$test_dir/expected"
	assert_fetch_error codex
)
echo 'PASS Codex: エラー応答・応答なしの理由と終了コード'

for level in warn limited error; do
	state='{}'
	: >"$test_dir/calls.jsonl"
	apply claude:test-key "$level" 'テスト枠' '詳細'
	jq -se --arg project "$USAGE_CHECK_PROJECT" --arg assignee "$USAGE_CHECK_ASSIGNEE" '
		def value($flag): . as $args | index($flag) as $i | $args[$i + 1];
		[.[] | select(.[0:2] == ["issue", "create"])] as $creates
		| ($creates | length) == 1
		and ($creates[0] | value("--project") == $project and value("--assignee") == $assignee)
		and ([.[] | select(.[0:3] == ["issue", "label", "add"])] | length) == 1
	' "$test_dir/calls.jsonl" >/dev/null
	jq -e --arg level "$level" '."claude:test-key" == {level: $level, issue: env.TEST_ISSUE_ID, labeled: true}' "$STATE_FILE" >/dev/null
	echo "PASS $level: タスクの作成時にプロジェクトと担当を渡し、状態を保存"
done

claude_slots 80 >"$test_dir/claude.json"
echo '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":80,"resetsAt":604800},"secondary":null}}}}' >"$test_dir/codex.jsonl"
: >"$test_dir/calls.jsonl"
(
	export -f multica
	export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER
	export USAGE_CHECK_STATE_ROOT="$test_dir/states"
	state_file=$(usage_check_state_path)
	export USAGE_WARN_PERCENT
	cd "$test_dir"
	bash "$script"
	jq -e '. == {"claude:Current session": {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true},
		"codex:codex:10080": {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true},
		"login:claude": {level: "ok"},
		"login:codex": {level: "ok"}}' "$state_file" >/dev/null
	jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 2' "$test_dir/calls.jsonl" >/dev/null
	: >"$test_dir/calls.jsonl"
	USAGE_CHECK_RUNTIMES='claude codex' bash "$script"
	test ! -s "$test_dir/calls.jsonl"
)
(
	export -f multica
	export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER
	export USAGE_CHECK_STATE_ROOT="$test_dir/states"
	export USAGE_WARN_PERCENT
	for pair in test-project:member-b other-project:member-a; do
		export USAGE_CHECK_PROJECT=${pair%:*} USAGE_CHECK_MEMBER=${pair#*:}
		: >"$test_dir/calls.jsonl"
		(cd "$test_dir" && bash "$script")
		jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 2' "$test_dir/calls.jsonl" >/dev/null
		[[ -s $(usage_check_state_path) ]]
	done
	export USAGE_CHECK_PROJECT=test-project USAGE_CHECK_MEMBER=member-a
	: >"$test_dir/calls.jsonl"
	(cd "$test_dir" && bash "$script")
	[[ ! -s $test_dir/calls.jsonl ]]
	[[ -s $USAGE_CHECK_STATE_ROOT/test-project/member-a.state
		&& -s $USAGE_CHECK_STATE_ROOT/test-project/member-b.state
		&& -s $USAGE_CHECK_STATE_ROOT/other-project/member-a.state ]]
	unset USAGE_CHECK_STATE_ROOT
	[[ $(usage_check_state_path) == "$HOME/.multica-agent/template/usage-check/test-project/member-a.state" ]]
)
echo 'PASS 記録の分離: プロジェクト・メンバーごとに通知し、元の組み合わせへ戻しても重複しない'

(
	export -f multica
	export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER
	export USAGE_CHECK_STATE_ROOT="$test_dir/states"
	state_file=$(usage_check_state_path)
	: >"$test_dir/comments.jsonl"
	claude_slots 100 >"$test_dir/claude.json"
	echo '[使用上限] Claude の Current session（claude:Current session）' >"$test_dir/get-title"
	touch "$test_dir/fail-comment"
	if (cd "$test_dir" && bash "$script") >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	grep -q 'mock comment failure' "$test_dir/err"
	jq -e '."claude:Current session" | .level == "warn"' "$state_file" >/dev/null
	[[ ! -s $test_dir/comments.jsonl ]]
	rm "$test_dir/fail-comment"
	(cd "$test_dir" && bash "$script")
	(cd "$test_dir" && bash "$script")
	jq -se 'length == 1 and (.[0].body | contains("使用上限に達した"))' "$test_dir/comments.jsonl" >/dev/null
	jq -e '."claude:Current session".level == "limited"' "$state_file" >/dev/null
	claude_slots 0 >"$test_dir/claude.json"
	(cd "$test_dir" && bash "$script")
	jq -e '."claude:Current session" == {level:"ok"}' "$state_file" >/dev/null
	for other in "$USAGE_CHECK_STATE_ROOT/test-project/member-b.state" "$USAGE_CHECK_STATE_ROOT/other-project/member-a.state"; do
		jq -e '."claude:Current session".level == "warn"' "$other" >/dev/null
	done
)
echo 'PASS 通知の失敗と復旧: 状態を進めず、再実行で一度通知し、ほかの組み合わせの記録を保つ'

echo 'PASS 本体: 別の作業ディレクトリから共通関数を読み、80% で警告し、同じ状態ではタスクを増やさない'

for selected in claude codex; do
 (
	export -f multica
	export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER
	export USAGE_CHECK_RUNTIMES=$selected USAGE_CHECK_STATE_ROOT="$test_dir/$selected-states"
	selected_bin="$test_dir/$selected-bin"
	mkdir "$selected_bin"
	for tool in bash dirname mkdir mktemp jq python3 cat rm mv head seq grep cut date sleep; do
		ln -s "$(command -v "$tool")" "$selected_bin/$tool"
	done
	ln -s "$test_dir/bin/multica" "$selected_bin/multica"
	ln -s "$test_dir/bin/$selected" "$selected_bin/$selected"
	if [[ $selected == claude ]]; then disabled_key='codex:allowed'; else disabled_key='claude:Current session'; fi
	state_file=$(usage_check_state_path)
	mkdir -p "${state_file%/*}"
	jq -n --arg key "$disabled_key" '{($key):{level:"warn",issue: env.TEST_DISABLED_ID, labeled: true}}' >"$state_file"
	claude_slots 80 >"$test_dir/claude.json"
	echo '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":80,"resetsAt":604800},"secondary":null}}}}' >"$test_dir/codex.jsonl"
	: >"$test_dir/calls.jsonl"; : >"$test_dir/runtime-calls"; : >"$test_dir/login-calls"
	if [[ $selected == claude ]]; then
		echo '[使用上限] Claude の Current session（claude:Current session）' >"$test_dir/get-title"
	else
		echo '[使用上限] Codex の codex の週の枠（codex:codex:10080）' >"$test_dir/get-title"
	fi
	cd "$test_dir"
	PATH="$selected_bin" /bin/bash "$script"
	grep -qx "$selected" "$test_dir/runtime-calls"
	[[ $(jq -Rsc 'split("\n")|map(select(length>0))|unique|length' "$test_dir/runtime-calls") == 1 ]]
	jq -se '[.[]|select(.[0:2]==["issue","create"])]|length==1' "$test_dir/calls.jsonl" >/dev/null
	jq -e --arg key "$disabled_key" '.[$key]=={level:"warn",issue: env.TEST_DISABLED_ID, labeled: true}' "$state_file" >/dev/null
	: >"$test_dir/calls.jsonl"
	PATH="$selected_bin" /bin/bash "$script"
	[[ ! -s $test_dir/calls.jsonl ]]
	claude_slots 0 >"$test_dir/claude.json"
	echo '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{}}}' >"$test_dir/codex.jsonl"
	: >"$test_dir/comments.jsonl"
	PATH="$selected_bin" /bin/bash "$script"
	jq -e --arg key "$disabled_key" '.[$key]=={level:"warn",issue: env.TEST_DISABLED_ID, labeled: true} and all(to_entries[]|select(.key!=$key); .value.level=="ok" and (.value | has("issue") | not))' "$state_file" >/dev/null
	jq -se '[.[]|select(.[0:2]==["issue","status"])]==[["issue","status",env.TEST_ISSUE_ID,"done","--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
	if [[ $selected == claude ]]; then
		grep -qx claude-auth "$test_dir/login-calls"
		! grep -q '^codex-' "$test_dir/login-calls" || exit 1
	else
		grep -qx codex-login "$test_dir/login-calls"
		! grep -q '^claude-' "$test_dir/login-calls" || exit 1
	fi

	rm "$selected_bin/$selected"
	: >"$test_dir/calls.jsonl"; : >"$test_dir/runtime-calls"
	state_before=$(cat "$state_file")
	if PATH="$selected_bin" /bin/bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	grep -qF "$selected が見つからない" "$test_dir/err"
	[[ ! -s $test_dir/calls.jsonl && ! -s $test_dir/runtime-calls && $(cat "$state_file") == "$state_before" ]]
 )
 echo "PASS ランタイムの選択: $selected だけのコマンドで警告・復旧し、使わない側の状態を保ち、選んだ側の不足は事前に拒否する"
done

for invalid in '' other 'claude claude' 'claude codex other'; do
	: >"$test_dir/calls.jsonl"; : >"$test_dir/runtime-calls"
	if USAGE_CHECK_ASSIGNEE="$USAGE_CHECK_ASSIGNEE" USAGE_CHECK_PROJECT="$USAGE_CHECK_PROJECT" USAGE_CHECK_MEMBER="$USAGE_CHECK_MEMBER" USAGE_CHECK_RUNTIMES="$invalid" bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	grep -q 'USAGE_CHECK_RUNTIMES は' "$test_dir/err"
	[[ ! -s $test_dir/calls.jsonl && ! -s $test_dir/runtime-calls ]]
done
echo 'PASS ランタイムの指定: 空・未知・重複した指定では、使用量とCLIを呼ぶ前に止まる'

for project in unset empty; do
	if [[ $project == unset ]]; then
		if env -u USAGE_CHECK_PROJECT USAGE_CHECK_ASSIGNEE="$USAGE_CHECK_ASSIGNEE" bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	else
		if USAGE_CHECK_PROJECT='' USAGE_CHECK_ASSIGNEE="$USAGE_CHECK_ASSIGNEE" bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	fi
	grep -q 'USAGE_CHECK_PROJECT に、作るタスクを入れるプロジェクトの ID を渡す' "$test_dir/err"
	echo "PASS $project: プロジェクトがなければ実行前にエラー"
done

for member in unset empty; do
	if [[ $member == unset ]]; then
		if env -u USAGE_CHECK_MEMBER USAGE_CHECK_ASSIGNEE="$USAGE_CHECK_ASSIGNEE" USAGE_CHECK_PROJECT=test-project bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	else
		if USAGE_CHECK_MEMBER='' USAGE_CHECK_ASSIGNEE="$USAGE_CHECK_ASSIGNEE" USAGE_CHECK_PROJECT=test-project bash "$script" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	fi
	grep -q 'USAGE_CHECK_MEMBER に、メンバーの区別を渡す' "$test_dir/err"
done
echo 'PASS メンバー: 未指定・空では記録や CLI の呼び出し前に止まる'

for field in id identifier; do
	state='{}'
	: >"$test_dir/calls.jsonl"
	python3 "$root/tests/multica-fixture.py" "$test_dir" base issue-create |
		jq --arg field "$field" 'del(.[$field])' >"$test_dir/create-response.json"
	if apply claude:test-key warn 'テスト枠' '詳細' >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	grep -qF "issue-create の $field" "$test_dir/err"
	[[ $state == '{}' ]]
	jq -se 'length==1 and .[0][0:2]==["issue","create"]' "$test_dir/calls.jsonl" >/dev/null
done
state='{}'
: >"$test_dir/calls.jsonl"
python3 "$root/tests/multica-fixture.py" "$test_dir" base issue-create | jq '.id = "not-a-uuid"' >"$test_dir/create-response.json"
if apply claude:test-key warn 'テスト枠' '詳細' >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -qF '起票したタスクの ID を確認できなかった' "$test_dir/err"
[[ $state == '{}' ]]
jq -se 'length==1 and .[0][0:2]==["issue","create"]' "$test_dir/calls.jsonl" >/dev/null
rm "$test_dir/create-response.json"
echo 'PASS 起票応答: id の欠落と UUID の形でない id は、行を変えず、起票の試行は一度だけ'

for field in id name resource_type; do
	state='{}'; task_failed=false
	: >"$test_dir/calls.jsonl"
	python3 "$root/tests/multica-fixture.py" "$test_dir" base label-list |
		jq --arg field "$field" '[del(.[$field])]' >"$test_dir/label-response.json"
	apply claude:test-key warn 'テスト枠' '詳細' >"$test_dir/out" 2>"$test_dir/err"
	grep -qF "label-list の $field" "$test_dir/err"
	[[ $task_failed == true ]]
	jq -se '[.[]|select(.[0:3]==["issue","label","add"])]|length==0' "$test_dir/calls.jsonl" >/dev/null
done
rm "$test_dir/label-response.json"
echo 'PASS ラベル応答: 必須欄の欠落は欄名で失敗し、ラベルを付けず、起票した行は labeled: false で保存する'

task_failed=false
for case_ in 'claude:test-key|テスト枠|[使用上限] テスト枠（claude:test-key）' \
	'claude:fetch|Claude の使用量を取れない|[使用上限] Claude の使用量を取れない（claude:fetch）' \
	'codex:codex:300|Codex の codex の5 時間の枠|[使用上限] Codex の codex の5 時間の枠（codex:codex:300）' \
	'login:claude|Claude Code のログイン|[ログイン] Claude Code のログイン（login:claude）'; do
	IFS='|' read -r key title expected <<<"$case_"
	state='{}'
	: >"$test_dir/calls.jsonl"
	apply "$key" error "$title" '詳細'
	[[ $(created_title) == "$expected" ]]
	jq -e --arg k "$key" '.[$k] == {level: "error", issue: env.TEST_ISSUE_ID, labeled: true}' "$STATE_FILE" >/dev/null
done
echo 'PASS タイトルのキー: 作るタスクのタイトルが、キーの種類の始めで始まり、全角の括弧で囲んだキーで終わる'

reset_server
echo '[使用上限] テスト枠（claude:test-key）' >"$test_dir/get-title"
state=$(jq -nc '{"claude:test-key":{"level":"warn","issue":env.TEST_ISSUE_ID}}')
apply claude:test-key ok 'テスト枠' '詳細' 2>"$test_dir/err"
[[ $task_failed == false && $(comment_count) == 1 && ! -s $test_dir/err ]]
jq -se '[.[] | select(.[0:2] == ["issue", "get"])] == [["issue","get",env.TEST_ISSUE_ID,"--output","json"]]
	and [.[] | select(.[0:2] == ["issue", "status"])] == [["issue","status",env.TEST_ISSUE_ID,"done","--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS 更新の前の確認: 合うタスクは、サーバーのタスクを読んだうえでコメントし done にする'

mismatch_case() {
	local name=$1 key=$2 title=$3 override=$4 level=$5 closable=${6-no}
	reset_server
	echo "$title" >"$test_dir/get-title"
	echo "$override" >"$test_dir/get-override.json"
	state=$(jq -n --arg k "$key" '{($k): {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true}, other: {level: "warn", issue: env.TEST_OTHER_ID, labeled: true}}')
	apply "$key" "$level" '枠' '詳細' 2>"$test_dir/err"
	if [[ $task_failed != true || $(comment_count) != 0 ]]; then echo "FAIL $name: 更新したか、失敗にしていない" >&2; exit 1; fi
	jq -se '[.[] | select(.[0:2] == ["issue", "status"] or .[0:2] == ["issue", "comment"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
	jq -e --arg k "$key" 'has($k) | not' <<<"$state" >/dev/null
	jq -e '.other == {level: "warn", issue: env.TEST_OTHER_ID, labeled: true}' <<<"$state" >/dev/null
	jq -e --arg k "$key" 'has($k) | not' "$STATE_FILE" >/dev/null
	grep -qF "状態から外した" "$test_dir/err"
	if [[ $closable == yes ]]; then
		grep -qxF "閉じてよいタスク: $TEST_ISSUE_ID" "$test_dir/err"
	else
		! grep -q "閉じてよいタスク" "$test_dir/err"
	fi
	echo "PASS 更新の前の確認: $name は更新せず、状態から外して失敗にする"
}
for level in limited ok; do
	t='[使用上限] 枠（claude:test-key）'
	mismatch_case "別のプロジェクト（${level}）" claude:test-key "$t" '{"project_id":"other-project"}' "$level"
	mismatch_case "人の作者（${level}）" claude:test-key "$t" '{"creator_type":"member"}' "$level"
	mismatch_case "別のエージェントの作者（${level}）" claude:test-key "$t" '{"creator_id":"other-agent"}' "$level"
	mismatch_case "タイトルの始めが違う（${level}）" claude:test-key '人が書き換えたタイトル（claude:test-key）' '{}' "$level"
	mismatch_case "タイトルの始めの空白がない（${level}）" claude:test-key '[使用上限]枠（claude:test-key）' '{}' "$level"
	mismatch_case "タイトルが空（${level}）" claude:test-key '' '{"title":null}' "$level"
	mismatch_case "キーがタイトルの終わりにない（${level}）" claude:test-key '[使用上限] 枠（claude:test-key）メモ' '{}' "$level" yes
	mismatch_case "キーの括弧が半角（${level}）" claude:test-key '[使用上限] 枠(claude:test-key)' '{}' "$level" yes
	mismatch_case "キーが fetch と枠で違う（${level}）" claude:fetch '[使用上限] Claude の Current session（claude:Current session）' '{}' "$level"
	mismatch_case "キーが枠と fetch で違う（${level}）" 'claude:Current session' '[使用上限] Claude の使用量を取れない（claude:fetch）' '{}' "$level"
	mismatch_case "キーが枠どうしで違う（${level}）" 'codex:codex:300' '[使用上限] Codex の codex の週の枠（codex:codex:10080）' '{}' "$level"
	mismatch_case "login:claude に login:codex のタスク（${level}）" login:claude '[ログイン] Codex のログイン（login:codex）' '{}' "$level"
	mismatch_case "login:codex に login:claude のタスク（${level}）" login:codex '[ログイン] Claude Code のログイン（login:claude）' '{}' "$level"
	mismatch_case "ログインのキーに使用上限のタイトル（${level}）" login:claude '[使用上限] 枠（login:claude）' '{}' "$level"
	mismatch_case "使用上限のキーにログインのタイトル（${level}）" claude:test-key '[ログイン] 枠（claude:test-key）' '{}' "$level"
done
(
	unset MULTICA_AGENT_ID
	reset_server
	echo '[使用上限] 枠（claude:test-key）' >"$test_dir/get-title"
	echo '{"creator_id":""}' >"$test_dir/get-override.json"
	state=$(jq -nc '{"claude:test-key":{"level":"warn","issue":env.TEST_ISSUE_ID}}')
	apply claude:test-key limited '枠' '詳細' 2>"$test_dir/err"
	[[ $task_failed == true && $(comment_count) == 0 ]]
)
echo 'PASS 更新の前の確認: MULTICA_AGENT_ID がなければ作者が合わず、更新しない'

reset_server
touch "$test_dir/fail-get"
state=$(jq -nc '{"claude:test-key":{"level":"warn","issue":env.TEST_ISSUE_ID}}')
state_before=$state
apply claude:test-key limited '枠' '詳細' >"$test_dir/out" 2>"$test_dir/err"
rm "$test_dir/fail-get"
grep -qF 'サーバーから読めなかった' "$test_dir/err"
[[ $state == "$state_before" && $task_failed == true && $(comment_count) == 0 ]]
echo 'PASS 更新の前の確認: タスクを読めないときは、状態を変えず更新もせず、失敗にして次の行へ進む'

transition_case() {
	local key=$1 title=$2 prev=$3 level=$4 sentence=$5
	reset_server
	echo "$title" >"$test_dir/get-title"
	state=$(jq -n --arg k "$key" --arg l "$prev" '{($k): {level: $l, issue: env.TEST_ISSUE_ID, labeled: true}}')
	apply "$key" "$level" '枠' '詳細の文' 2>"$test_dir/err"
	[[ $task_failed == false && ! -s $test_dir/err ]]
	jq -se --arg t "$(title_prefix "$key") 枠（${key}）" --arg s "$sentence" \
		'length == 1 and .[0].title == $t and (.[0].description | startswith($s + "\n\n詳細の文\n"))' "$test_dir/updates.jsonl" >/dev/null
	jq -se --arg s "$sentence" 'length == 1 and (.[0].body | startswith($s + "。\n\n") and contains("詳細の文"))' "$test_dir/comments.jsonl" >/dev/null
	jq -se '[.[] | select(.[0:2] == ["issue", "status"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
	jq -e --arg k "$key" --arg l "$level" '.[$k] == {level: $l, issue: env.TEST_ISSUE_ID, labeled: true}' <<<"$state" >/dev/null
	echo "PASS 状態の変化: $key の $prev から $level で、新しい状態の文をコメントする"
}
t='[使用上限] 枠（claude:test-key）'
transition_case claude:test-key "$t" warn error '使用量を取れなくなり、監視できていない。ログインや表示の形が変わっていないか確認する'
transition_case claude:test-key "$t" error warn '使用上限が近い。重い作業の割り振りを控えるか、エージェントを別のランタイムのモデルに寄せる'
l='[ログイン] 枠（login:claude）'
transition_case login:claude "$l" warn error 'ログインしていない。このツールのロールはすべて失敗する'
transition_case login:claude "$l" error unverified 'ログインを確認できない。バージョンとログインを確認する'
transition_case login:claude "$l" unverified error 'ログインしていない。このツールのロールはすべて失敗する'
transition_case login:claude "$l" warn unverified 'ログインを確認できない。バージョンとログインを確認する'

(
	export -f multica
	export test_dir USAGE_CHECK_ASSIGNEE USAGE_CHECK_PROJECT USAGE_CHECK_MEMBER MULTICA_AGENT_ID
	export USAGE_CHECK_STATE_ROOT="$test_dir/verify-states" USAGE_CHECK_RUNTIMES=claude USAGE_WARN_PERCENT
	state_file=$(usage_check_state_path)
	mkdir -p "${state_file%/*}"
	reset_server
	echo '[使用上限] Claude の Current session（claude:Current session）' >"$test_dir/get-title"
	echo '{"project_id":"other-project"}' >"$test_dir/get-override.json"
	jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true}}' >"$state_file"
	claude_slots 100 >"$test_dir/claude.json"
	if (cd "$test_dir" && bash "$script") >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	grep -qF '状態から外した' "$test_dir/err"
	[[ $(comment_count) == 0 ]]
	jq -e 'has("claude:Current session") | not' "$state_file" >/dev/null
	jq -se '[.[] | select(.[0:2] == ["issue", "status"] or .[0:2] == ["issue", "comment"] or .[0:2] == ["issue", "create"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
	: >"$test_dir/calls.jsonl"
	rm "$test_dir/get-override.json"
	(cd "$test_dir" && bash "$script")
	[[ $(created_title) == '[使用上限] Claude の Current session（claude:Current session）' ]]
	jq -e '."claude:Current session".level == "limited"' "$state_file" >/dev/null
)
echo 'PASS 本体: 合わないタスクを更新せず、状態から外して 1 で終える。同じ実行では書き戻さず、次の実行でタイトルにキーを付けて作り直す'

login_title='[ログイン] Claude Code のログイン（login:claude）'
codex_login_title='[ログイン] Codex のログイン（login:codex）'
assert_initial_login_ok() {
	jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
	jq -e --arg key "login:$1" '.[$key] == {level: "ok"}' "$(login_state_file)" >/dev/null
}

sentence_warn='期限が近い。期限の前に、manual.md の手順でログインし直す'
sentence_error='ログインしていない。このツールのロールはすべて失敗する'
sentence_unverified='ログインを確認できない。バージョンとログインを確認する'

login_state_case() {
	local name=$1 version=$2 code=$3 json=$4 level=$5 title=${6-} sentence=${7-} detail=${8-}
	login_reset
	echo "$version" >"$test_dir/claude-version"
	claude_auth "$code" "$json"
	login_run
	if [[ $level == ok ]]; then
		assert_initial_login_ok claude
	else
		[[ $(created_title) == "[ログイン] ${title}（login:claude）" ]]
		jq -e --arg l "$level" '."login:claude" == {level: $l, issue: env.TEST_ISSUE_ID, labeled: true}' "$(login_state_file)" >/dev/null
		[[ $(head -n 1 "$test_dir/description.md") == "$sentence" ]]
		[[ -z $detail ]] || grep -qE -- "$detail" "$test_dir/description.md"
	fi
	assert_no_leak
	echo "PASS ログインの状態: ${name}は ${level}"
}
logged_in='{"loggedIn":true,"authMethod":"claude.ai","email":"fake.person@example.invalid","orgName":"Fake Org Inc"}'
login_state_case '期限がない' '2.1.354 (Claude Code)' 0 "$logged_in" ok ''
login_state_case '期限まで 30 日' '2.1.354 (Claude Code)' 0 "$(expiry_json 30)" ok ''
login_state_case '期限まで 11 日' '2.1.354 (Claude Code)' 0 "$(expiry_json 11)" ok ''
login_state_case '期限まで 9 日' '2.1.354 (Claude Code)' 0 "$(expiry_json 9)" warn 'Claude Code のログインの期限' "$sentence_warn" '期限は [0-9]{4}-[0-9]{2}-[0-9]{2}、残り 8 日'
login_state_case '期限まで 1 日（ミリ秒の数）' '2.1.354 (Claude Code)' 0 "$(expiry_json 1.5 ms)" warn 'Claude Code のログインの期限' "$sentence_warn" '残り 1 日'
login_state_case '期限を過ぎた' '2.1.354 (Claude Code)' 0 "$(expiry_json -1)" error 'Claude Code のログイン' "$sentence_error" '期限を過ぎた'
login_state_case '終了コード 1 で loggedIn が false' '2.1.354 (Claude Code)' 1 '{"loggedIn":false,"email":"fake.person@example.invalid"}' error 'Claude Code のログイン' "$sentence_error" '終了コード 1'
login_state_case '最低より古いバージョン' '2.1.353 (Claude Code)' 0 "$logged_in" unverified 'Claude Code のログインを確認できない' "$sentence_unverified" '2\.1\.353 は、最低のバージョン 2\.1\.354 より古い'
login_state_case '新しいバージョン' '2.2.0 (Claude Code)' 0 "$logged_in" ok ''
login_state_case 'バージョンを読めない' 'Claude Code' 0 "$logged_in" unverified 'Claude Code のログインを確認できない' "$sentence_unverified" 'バージョンを読めない'
login_state_case '終了コード 2' '2.1.354' 2 "$logged_in" unverified 'Claude Code のログインを確認できない' "$sentence_unverified" '終了コード 2'
login_state_case '終了コード 1 で loggedIn がない' '2.1.354' 1 '{"email":"fake.person@example.invalid"}' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" '終了コード 1'
login_state_case '終了コード 1 で JSON でない' '2.1.354' 1 'fake.person@example.invalid' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" '終了コード 1'
login_state_case '終了コード 0 で JSON でない' '2.1.354' 0 'fake.person@example.invalid' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" 'JSON として読めない'
login_state_case '終了コード 0 で JSON が配列' '2.1.354' 0 '[1]' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" 'JSON として読めない'
login_state_case '終了コード 0 で loggedIn が false' '2.1.354' 0 '{"loggedIn":false}' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" 'loggedIn が true でない'
login_state_case '終了コード 0 で期限を読めない' '2.1.354' 0 '{"loggedIn":true,"loginExpiresAt":"来週"}' unverified 'Claude Code のログインを確認できない' "$sentence_unverified" '期限を日時として読めない'

login_reset
claude_auth 0 "$(expiry_json 15)"
login_run claude USAGE_LOGIN_WARN_DAYS=20
jq -e '."login:claude".level == "warn"' "$(login_state_file)" >/dev/null
login_reset
claude_auth 0 "$(expiry_json 15)"
login_run claude
assert_initial_login_ok claude
login_reset
if login_run claude USAGE_LOGIN_WARN_DAYS=abc; then exit 1; fi
grep -q 'USAGE_LOGIN_WARN_DAYS には' "$test_dir/err"
[[ ! -s $test_dir/login-calls && ! -s $test_dir/calls.jsonl ]]
echo 'PASS ログインの警告の日数: USAGE_LOGIN_WARN_DAYS で変わり、数でない値は止まる'

login_reset
claude_auth 1 '{"loggedIn":false}'
login_run codex
[[ $(cat "$test_dir/login-calls") == codex-login ]]
assert_initial_login_ok codex
jq -e 'has("login:claude") | not' "$(login_state_file)" >/dev/null
login_run 'claude codex'
[[ $(created_title) == "$login_title" ]]
jq -e '."login:claude".level == "error"' "$(login_state_file)" >/dev/null
assert_no_leak
echo 'PASS ログインの行: 監視しないランタイムには行もタスクもできない'

login_prev_state() {
	jq -n --arg l "$1" '{"login:claude": {level: $l, issue: env.TEST_LOGIN_ID, labeled: true}}' >"$(login_state_file)"
	echo "$login_title" >"$test_dir/get-title"
}
for prev in warn error unverified; do
	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	login_prev_state "$prev"
	login_run
	jq -se 'length == 1 and (.[0].body | startswith("ログインし直された。\n\n"))' "$test_dir/comments.jsonl" >/dev/null
	jq -se '[.[] | select(.[0:2] == ["issue", "status"])] == [["issue","status",env.TEST_LOGIN_ID,"done","--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
	jq -e '."login:claude" == {level: "ok"}' "$(login_state_file)" >/dev/null
	grep -qx claude "$test_dir/runtime-calls"
	assert_no_leak

	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	login_prev_state "$prev"
	echo 1 >"$test_dir/claude.status"; echo 'ログイン済みでも使えない' >"$test_dir/claude.json"
	login_run
	jq -e --arg l "$prev" '."login:claude" == {level: $l, issue: env.TEST_LOGIN_ID, labeled: true}' "$(login_state_file)" >/dev/null
	[[ $(comment_count) == 0 ]]
	jq -se '[.[] | select(.[0:2] == ["issue", "status"] or .[0:2] == ["issue", "comment"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
	grep -qx claude "$test_dir/runtime-calls"
	assert_no_leak
	echo "PASS ログインの戻り: ${prev} から、使用量を読めたときだけ ok に戻し、読めなければ前回のまま"
done

login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"login:claude": {level: "error", issue: env.TEST_LOGIN_ID, labeled: true}, "claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
echo "$login_title" >"$test_dir/get-title"
claude_auth 1 '{"loggedIn":false,"email":"fake.person@example.invalid"}'
login_run
[[ ! -s $test_dir/runtime-calls ]]
jq -e '. == {"login:claude": {level: "error", issue: env.TEST_LOGIN_ID, labeled: true}, "claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' "$(login_state_file)" >/dev/null
[[ $(comment_count) == 0 ]]
jq -se '[.[] | select(.[0:2] == ["issue", "status"] or .[0:2] == ["issue", "comment"] or .[0:2] == ["issue", "create"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
assert_no_leak
login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
echo '[使用上限] Claude の Current session（claude:Current session）' >"$test_dir/get-title"
claude_auth 2 "$logged_in"
login_run
grep -qx claude "$test_dir/runtime-calls"
jq -e '."claude:Current session" == {level: "ok"} and ."login:claude".level == "unverified"' "$(login_state_file)" >/dev/null
jq -se 'length == 1 and (.[0].body | startswith("リセットされた"))' "$test_dir/comments.jsonl" >/dev/null
assert_no_leak
echo 'PASS ログインの行: error のツールは使用率を読まず、使用上限の行を前回のままにする。確認失敗のツールは読む'

codex_login_case() {
	local code=$1 output=$2 level=$3 title=$4 sentence=$5
	login_reset
	codex_login "$code" "$output"
	login_run codex
	[[ $(cat "$test_dir/login-calls") == codex-login ]]
	[[ $(created_title) == "$title" ]]
	jq -e --arg level "$level" '."login:codex" == {level: $level, issue: env.TEST_ISSUE_ID, labeled: true}' "$(login_state_file)" >/dev/null
	[[ $(head -n 1 "$test_dir/description.md") == "$sentence" ]]
	grep -q "終了コード $code" "$test_dir/description.md"
	assert_no_leak
}
codex_unverified_title='[ログイン] Codex のログインを確認できない（login:codex）'
codex_login_case 1 'Not logged in' error "$codex_login_title" "$sentence_error"
[[ ! -s $test_dir/runtime-calls ]]
codex_login_case 1 'Not logged in: fake.person@example.invalid' unverified "$codex_unverified_title" "$sentence_unverified"
[[ $(cat "$test_dir/runtime-calls") == codex ]]
codex_login_case 2 'Not logged in' unverified "$codex_unverified_title" "$sentence_unverified"
echo 'PASS Codex のログイン: 終了コード 1 と定型文で error になり、確認失敗では使用量を読む'

for prev in error unverified; do
	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	jq -n --arg level "$prev" '{"login:codex": {level: $level, issue: env.TEST_LOGIN_ID, labeled: true}, "codex:allowed": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
	echo "$codex_login_title" >"$test_dir/get-title"
	if [[ $prev == error ]]; then
		codex_login 1 'Not logged in'
		login_run codex
		[[ ! -s $test_dir/runtime-calls && ! -s $test_dir/calls.jsonl ]]
		jq -e '."codex:allowed" == {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}' "$(login_state_file)" >/dev/null
	fi
	jq -n --arg level "$prev" '{"login:codex": {level: $level, issue: env.TEST_LOGIN_ID, labeled: true}}' >"$(login_state_file)"
	codex_login 0 'fake.person@example.invalid'
	cp "$test_dir/codex.jsonl" "$test_dir/codex-ok.jsonl"
	echo '{"id":2,"error":{"message":"ログインが必要"}}' >"$test_dir/codex.jsonl"
	login_run 'claude codex'
	[[ $(cat "$test_dir/runtime-calls") == $'claude\ncodex' ]]
	jq -e --arg level "$prev" '."login:codex" == {level: $level, issue: env.TEST_LOGIN_ID, labeled: true} and ."codex:fetch".level == "error"' "$(login_state_file)" >/dev/null
	jq -se 'all(.[]; .[0:2] != ["issue", "comment"] and .[0:2] != ["issue", "status"])' "$test_dir/calls.jsonl" >/dev/null
	assert_no_leak
	reset_server
	mv "$test_dir/codex-ok.jsonl" "$test_dir/codex.jsonl"
	jq -n --arg level "$prev" '{"login:codex": {level: $level, issue: env.TEST_LOGIN_ID, labeled: true}}' >"$(login_state_file)"
	echo "$codex_login_title" >"$test_dir/get-title"
	login_run codex
	jq -e '."login:codex" == {level: "ok"}' "$(login_state_file)" >/dev/null
	jq -se 'length == 1 and (.[0].body | startswith("ログインし直された。\n\n"))' "$test_dir/comments.jsonl" >/dev/null
	jq -se '[.[] | select(.[0:2] == ["issue", "status"])] == [["issue","status",env.TEST_LOGIN_ID,"done","--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
	assert_no_leak
	echo "PASS Codex のログインの戻り: ${prev} から、同じ実行で Codex の使用量を読めたときだけ ok に戻す"
done

login_reset
echo 3 >"$test_dir/claude-version.status"
login_run
[[ $(created_title) == '[ログイン] Claude Code のログインを確認できない（login:claude）' ]]
grep -qx 'claude --version が終了コード 3 で終わった' "$test_dir/description.md"
! grep -q Traceback "$test_dir/err"
assert_no_leak
login_reset
claude_auth 0 '{"loggedIn":true,"authMethod":"claude.ai","email":"fake.person@example.invalid","loginExpiresAt":1e80}'
login_run
[[ $(created_title) == '[ログイン] Claude Code のログインを確認できない（login:claude）' ]]
grep -q '期限を日時として読めない' "$test_dir/description.md"
! grep -q Traceback "$test_dir/err"
assert_no_leak
echo 'PASS ログインの状態: claude --version の失敗と期限の大きな値は確認失敗で、トレースバックを出さない'


reset_server
echo '[使用上限] 枠（claude:test-key）' >"$test_dir/get-title"
state=$(jq -nc '{"claude:test-key":{"level":"limited","issue":env.TEST_ISSUE_ID,"labeled":true}}')
apply claude:test-key warn '枠' '詳細の文' 2>"$test_dir/err"
jq -se '.[0].title == "[使用上限] 枠（claude:test-key）" and (.[0].description | startswith("使用上限が近い。"))' "$test_dir/updates.jsonl" >/dev/null
jq -se 'length == 1 and (.[0].body | startswith("戻った。"))' "$test_dir/comments.jsonl" >/dev/null
jq -e '."claude:test-key" == {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true}' <<<"$state" >/dev/null
echo 'PASS タイトルと本文の書き換え: limited から warn でも書き換え、「戻った」をコメントする'

reset_server
echo '[使用上限] 枠（claude:test-key）' >"$test_dir/get-title"
touch "$test_dir/fail-update"
state=$(jq -nc '{"claude:test-key":{"level":"warn","issue":env.TEST_ISSUE_ID,"labeled":true}}')
state_before=$state
apply claude:test-key error '枠' '詳細の文' 2>"$test_dir/err"
grep -qF '書き換えられなかった' "$test_dir/err"
[[ $task_failed == true && $(comment_count) == 0 && $state == "$state_before" ]]
rm "$test_dir/fail-update"
task_failed=false
apply claude:test-key error '枠' '詳細の文' 2>"$test_dir/err"
[[ $task_failed == false && $(comment_count) == 1 ]]
jq -se 'length == 1 and (.[0].description | startswith("使用量を取れなくなり"))' "$test_dir/updates.jsonl" >/dev/null
jq -e '."claude:test-key" == {level: "error", issue: env.TEST_ISSUE_ID, labeled: true}' <<<"$state" >/dev/null
reset_server
echo 'PASS タイトルと本文の書き換え: 失敗したら行を変えず、次の実行で書き換えからやり直す'

reset_server
state='{}'
apply claude:test-key ok '枠' '詳細'
[[ $state == '{}' && ! -s $test_dir/calls.jsonl ]]
apply login:claude ok 'ログイン' '詳細'
jq -e '. == {"login:claude": {level: "ok"}}' <<<"$state" >/dev/null
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS タスクのない行: ok の観測は、ログインの行だけ記録し、呼び出しをしない'

eval "real_$(declare -f save_state)"
save_fail_once=
save_state() {
	if [[ -n $save_fail_once ]] && jq -e --arg k "$save_fail_once" 'has($k)' <<<"$1" >/dev/null 2>&1; then
		save_fail_once=
		return 1
	fi
	real_save_state "$@"
}
reset_server
state='{}'
rm -f "$STATE_FILE"
save_fail_once=claude:test-key
if apply claude:test-key warn '枠' '詳細' >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -qxF "起票したタスク ${TEST_ISSUE_ID} を状態に保存できなかった。閉じてよいタスク: ${TEST_ISSUE_ID}" "$test_dir/err"
[[ $state == '{}' && ! -e $STATE_FILE ]]
jq -se '[.[] | select(.[0:3] == ["issue", "label", "add"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS 起票の保存: ID を保存できなければ、閉じてよいタスクとして書き、ラベルを付けず失敗にする'

observe_login() {
	case $1 in
	ok) claude_auth 0 "$logged_in" ;;
	warn) claude_auth 0 "$(expiry_json 3)" ;;
	error) claude_auth 1 '{"loggedIn":false}' ;;
	unverified) claude_auth 2 "$logged_in" ;;
	esac
}

assert_verified_writes() {
	jq -se --arg project "$USAGE_CHECK_PROJECT" --arg agent "$MULTICA_AGENT_ID" --slurpfile responses "$test_dir/responses.jsonl" '
		def target:
			if .[0:3] == ["issue", "label", "add"] or .[0:3] == ["issue", "comment", "add"] then .[3]
			elif .[0:2] == ["issue", "update"] or .[0:2] == ["issue", "status"] then .[2]
			else empty end;
		. as $calls | all(to_entries[] | . as $call | ($call.value | target) | {index: $call.key, id: .};
			. as $write | any($responses[];
				.call <= $write.index and .task.id == $write.id
				and (.task.title | startswith("[ログイン] ") and endswith("（login:claude）"))
				and (.kind == "create" or (.task.project_id == $project and .task.creator_type == "agent"
					and .task.creator_id == $agent and $calls[.call - 1][2] == $write.id))))' \
		"$test_dir/calls.jsonl" >/dev/null
}

while IFS='|' read -r operation first next expected; do
	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	touch "$test_dir/check-pairs"
	case $operation in
	create) echo '[ログイン] Claude Code のログイン' >"$test_dir/fail-create-prefix" ;;
	label | label-list) touch "$test_dir/fail-$operation" "$test_dir/check-saved-id" ;;
	done) login_prev_state warn; touch "$test_dir/fail-done" ;;
	*) login_prev_state warn; touch "$test_dir/fail-$operation" ;;
	esac
	observe_login "$first"
	rc=0
	login_run 'claude codex' || rc=$?
	[[ $rc == 1 ]]
	[[ $operation != label || -f $test_dir/saved-id-checked ]]
	first_creates=$(jq -s '[.[] | select(.kind == "create")] | length' "$test_dir/responses.jsonl")
	case $operation in
	create)
		[[ $(comment_count) == 0 ]]
		jq -e 'has("login:claude") | not' "$(login_state_file)" >/dev/null ;;
	label | label-list)
		[[ $(comment_count) == 0 && $first_creates == 1 ]]
		jq -e --arg level "$first" '."login:claude" == {level: $level, issue: env.TEST_ISSUE_ID, labeled: false}' "$(login_state_file)" >/dev/null ;;
	update)
		[[ $(comment_count) == 0 ]]
		jq -e '."login:claude" == {level: "warn", issue: env.TEST_LOGIN_ID, labeled: true}' "$(login_state_file)" >/dev/null ;;
	comment)
		[[ $(comment_count) == 0 ]]
		jq -e '."login:claude" == {level: "warn", issue: env.TEST_LOGIN_ID, labeled: true}' "$(login_state_file)" >/dev/null ;;
	done)
		[[ $(comment_count) == 1 ]]
		jq -e '."login:claude" == {level: "ok", issue: env.TEST_LOGIN_ID, labeled: true}' "$(login_state_file)" >/dev/null ;;
	esac
	jq -e '."login:codex" == {level: "ok"}' "$(login_state_file)" >/dev/null
	assert_verified_writes

	reset_server
	touch "$test_dir/check-pairs"
	echo "$login_title" >"$test_dir/get-title"
	observe_login "$next"
	login_run 'claude codex'
	actual=$(jq -rs '[.[] | select(.[0] == "issue" and .[1] != "get") | .[1]] | join(",")' "$test_dir/calls.jsonl")
	[[ $actual == "$expected" ]]
	case ,$expected, in
	*,comment,*) [[ $(comment_count) == 1 ]] ;;
	*) [[ $(comment_count) == 0 ]] ;;
	esac
	case ,$expected, in
	*,create,*) [[ $(jq -s '[.[] | select(.kind == "create")] | length' "$test_dir/responses.jsonl") == 1 && $first_creates == 0 ]] ;;
	esac
	assert_verified_writes
	id=$TEST_LOGIN_ID
	case $operation in create | label | label-list) id=$TEST_ISSUE_ID ;; esac
	case ,$expected, in
	*,update,*)
		case $next in warn) title='Claude Code のログインの期限'; sentence=$sentence_warn ;; error) title='Claude Code のログイン'; sentence=$sentence_error ;; unverified) title='Claude Code のログインを確認できない'; sentence=$sentence_unverified ;; esac
		jq -se --arg id "$id" --arg title "[ログイン] ${title}（login:claude）" --arg sentence "$sentence" \
			'length == 1 and (.[0] | .id == $id and .title == $title and (.description | startswith($sentence + "\n")))' "$test_dir/updates.jsonl" >/dev/null
		;;
	esac
	converged=false
	for _ in 1 2 3; do
		: >"$test_dir/calls.jsonl"
		login_run 'claude codex'
		if [[ ! -s $test_dir/calls.jsonl ]]; then converged=true; break; fi
	done
	[[ $converged == true ]]
	if [[ $next == ok ]]; then
		jq -e '."login:claude" == {level: "ok"}' "$(login_state_file)" >/dev/null
	else
		jq -e --arg level "$next" --arg id "$id" \
			'."login:claude" == {level: $level, issue: $id, labeled: true}' "$(login_state_file)" >/dev/null
	fi
	echo "PASS 失敗した操作のやり直し: $operation の失敗、$first から $next の観測"
done <<'CASES'
create|error|error|create,label
create|error|ok|
create|error|warn|create,label
label|error|error|label
label|error|ok|comment,status
label|error|warn|update,comment
label-list|error|error|label
label-list|error|ok|comment,status
label-list|error|warn|update,comment
update|error|error|update,comment
update|error|warn|
update|error|unverified|update,comment
comment|error|error|update,comment
comment|error|warn|
comment|ok|ok|comment,status
comment|ok|warn|
done|ok|ok|status
done|ok|warn|update,comment
done|ok|error|update,comment
CASES

unconfirmed_login() {
	case $1 in
	fetch-fail) echo 1 >"$test_dir/claude.status"; echo 'ログイン済みでも使えない' >"$test_dir/claude.json" ;;
	login-error) claude_auth 1 '{"loggedIn":false}' ;;
	esac
}
usage_title='[使用上限] Claude の Current session（claude:Current session）'
for how in fetch-fail login-error; do
	for shape in labeled legacy; do
		login_reset
		mkdir -p "$(dirname "$(login_state_file)")"
		jq -n --arg shape "$shape" '{"claude:Current session": ({level: "ok", issue: env.TEST_USAGE_ID} + (if $shape == "labeled" then {labeled: true} else {} end))}' >"$(login_state_file)"
		echo "$usage_title" >"$test_dir/get-title"
		unconfirmed_login "$how"
		login_run || true
		jq -se '[.[] | select(.[0:2] == ["issue", "status"])] == [["issue","status",env.TEST_USAGE_ID,"done","--no-start"]]
			and ([.[] | select(.[0:3] == ["issue", "label", "add"] and .[3] == env.TEST_USAGE_ID)] | length == 0)' "$test_dir/calls.jsonl" >/dev/null
		[[ $(comment_count) == 0 ]]
		jq -e '."claude:Current session" == {level: "ok"}' "$(login_state_file)" >/dev/null
		assert_no_leak
	done
	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	jq -n '{"claude:Current session": {level: "ok", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
	echo "$usage_title" >"$test_dir/get-title"
	unconfirmed_login "$how"
	touch "$test_dir/fail-done"
	if login_run; then exit 1; fi
	jq -e '."claude:Current session" == {level: "ok", issue: env.TEST_USAGE_ID, labeled: true}' "$(login_state_file)" >/dev/null
	echo "PASS 観測が確定しない実行: $how でも、残った done をやり直し、ok へ戻す書き換えはしない"

	for shape in labeled legacy; do
		login_reset
		mkdir -p "$(dirname "$(login_state_file)")"
		if [[ $shape == labeled ]]; then
			jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: false}}' >"$(login_state_file)"
		else
			jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID}}' >"$(login_state_file)"
		fi
		echo "$usage_title" >"$test_dir/get-title"
		unconfirmed_login "$how"
		login_run || true
		if [[ $shape == labeled ]]; then
			jq -se '[.[] | select(.[0:2] == ["issue", "get"])] == [["issue","get",env.TEST_USAGE_ID,"--output","json"]]
				and ([.[] | select(.[0:3] == ["issue", "label", "add"] and .[3] == env.TEST_USAGE_ID)] | length == 1)' "$test_dir/calls.jsonl" >/dev/null
			jq -e '."claude:Current session" == {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}' "$(login_state_file)" >/dev/null
		else
			jq -se '[.[] | select(index(env.TEST_USAGE_ID))] | length == 0' "$test_dir/calls.jsonl" >/dev/null
			jq -e '."claude:Current session" == {level: "warn", issue: env.TEST_USAGE_ID}' "$(login_state_file)" >/dev/null
		fi
		[[ $(comment_count) == 0 ]]
		jq -se '[.[] | select(.[0:2] == ["issue", "status"] or .[0:2] == ["issue", "update"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
		assert_no_leak
	done
	echo "PASS 観測が確定しない実行: $how でも、ラベルが残る行だけ付け直し、付け終えた行には何もしない"
done

login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
echo "$usage_title" >"$test_dir/get-title"
claude_slots 100 >"$test_dir/claude.json"
claude_auth 0 "$(expiry_json 3)"
touch "$test_dir/fail-comment"
if login_run; then exit 1; fi
[[ $(created_title) == '[ログイン] Claude Code のログインの期限（login:claude）' ]]
jq -e '."claude:Current session" == {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}
	and ."login:claude" == {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true}' "$(login_state_file)" >/dev/null
assert_no_leak
login_reset
echo 'PASS 更新の失敗: 使用上限のタスクを更新できなくても、ログインの行を処理してから失敗にする'

login_reset
echo '[使用上限] Claude の Current session' >"$test_dir/fail-create-prefix"
claude_slots 100 >"$test_dir/claude.json"
claude_auth 0 "$(expiry_json 3)"
echo '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":80,"resetsAt":604800},"secondary":null}}}}' >"$test_dir/codex.jsonl"
rc=0
login_run 'claude codex' || rc=$?
[[ $rc == 1 ]]
grep -qF 'mock create failure' "$test_dir/err"
jq -e '(has("claude:Current session") | not)
	and ."login:claude".level == "warn" and ."codex:codex:10080".level == "warn"
	and ."login:codex".level == "ok"' "$(login_state_file)" >/dev/null
jq -se '[.[] | select(.[0:2] == ["issue", "create"]) | .[3]] ==
	["[使用上限] Claude の Current session（claude:Current session）",
	 "[ログイン] Claude Code のログインの期限（login:claude）",
	 "[使用上限] Codex の codex の週の枠（codex:codex:10080）"]' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS 起票の失敗: 失敗した行は作らず、ログインと後続ランタイムを更新する'

legacy_state() {
	mkdir -p "$(dirname "$(login_state_file)")"
	jq -n --arg k "$1" '{($k): {level: "warn", issue: env.TEST_LEGACY_ID}}' >"$(login_state_file)"
	printf '%s 再実行する前のタスク\n' "$(title_prefix "$1")" >"$test_dir/get-title"
}

login_reset
legacy_state login:claude
observe_login error
rc=0
login_run 'claude codex' || rc=$?
[[ $rc == 1 ]]
grep -qxF "閉じてよいタスク: $TEST_LEGACY_ID" "$test_dir/err"
grep -qF '状態から外した' "$test_dir/err"
jq -se '[.[] | select(.[0:2] == ["issue", "get"])] == [["issue","get",env.TEST_LEGACY_ID,"--output","json"]]
	and ([.[] | select(.[0:2] == ["issue", "create"] or .[0:2] == ["issue", "update"] or .[0:2] == ["issue", "comment"] or .[0:2] == ["issue", "status"])] | length == 0)' "$test_dir/calls.jsonl" >/dev/null
jq -e 'has("login:claude") | not' "$(login_state_file)" >/dev/null
: >"$test_dir/calls.jsonl"
login_run 'claude codex'
[[ $(created_title) == '[ログイン] Claude Code のログイン（login:claude）' ]]
jq -e '."login:claude" == {level: "error", issue: env.TEST_ISSUE_ID, labeled: true}' "$(login_state_file)" >/dev/null
echo 'PASS 前のバージョンのタスク: 観測が変わると外して閉じてよい ID を書き、次の実行で作り直す'

login_reset
legacy_state login:claude
observe_login warn
login_run 'claude codex'
jq -se '[.[] | select(index(env.TEST_LEGACY_ID))] | length == 0' "$test_dir/calls.jsonl" >/dev/null
[[ $(comment_count) == 0 ]]
jq -e '."login:claude" == {level: "warn", issue: env.TEST_LEGACY_ID}' "$(login_state_file)" >/dev/null
echo 'PASS 前のバージョンの行: 観測が同じなら、タスクを読まず、書き込まない'

login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_LEGACY_ID}}' >"$(login_state_file)"
echo "$usage_title" >"$test_dir/get-title"
claude_slots 100 >"$test_dir/claude.json"
login_run
jq -se '[.[] | select(.[0:2] == ["issue", "get"])] == [["issue","get",env.TEST_LEGACY_ID,"--output","json"]]' "$test_dir/calls.jsonl" >/dev/null
[[ $(comment_count) == 1 ]]
jq -e '."claude:Current session" == {level: "limited", issue: env.TEST_LEGACY_ID}' "$(login_state_file)" >/dev/null
: >"$test_dir/calls.jsonl"
echo "$usage_zero" >"$test_dir/claude.json"
login_run
jq -se '([.[] | select(.[0:3] == ["issue", "label", "add"])] | length == 0)
	and ([.[] | select(.[0:2] == ["issue", "status"])] == [["issue","status",env.TEST_LEGACY_ID,"done","--no-start"]])' "$test_dir/calls.jsonl" >/dev/null
jq -e '."claude:Current session" == {level: "ok"}' "$(login_state_file)" >/dev/null
echo 'PASS 前のバージョンの行: キーのあるタスクは一度読んで更新し、ラベルを付け終えたものとして ok に戻す'

login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"login:claude": {level: "warn", issue: env.TEST_LOGIN_ID, labeled: true},
	("codex:改行" + "\n"): {level: "warn", issue: env.TEST_OTHER_ID},
	"foo:未知の始まり": {level: "warn", issue: env.TEST_OTHER_ID},
	"claude:ID が UUID でない": {level: "warn", issue: "invalid"},
	"claude:ID に改行": {level: "warn", issue: (env.TEST_OTHER_ID + "\n")},
	"claude:状態が未知": {level: "bogus", issue: env.TEST_OTHER_ID},
	"claude:labeled が真偽でない": {level: "warn", issue: env.TEST_OTHER_ID, labeled: "yes"},
	"claude:余分な欄": {level: "warn", issue: env.TEST_OTHER_ID, pending: {op: "comment"}},
	"claude:行が文字列": "warn"}' >"$(login_state_file)"
observe_login warn
rc=0
login_run 'claude codex' || rc=$?
[[ $rc == 1 ]]
[[ $(grep -c '形が合わない。状態から外した' "$test_dir/err") == 8 ]]
jq -e 'keys == ["login:claude", "login:codex"] and ."login:claude" == {level: "warn", issue: env.TEST_LOGIN_ID, labeled: true}' "$(login_state_file)" >/dev/null
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS 行の形: 形の合わない行は起動時に外して失敗にし、タスクには書き込まず、形の合う行は使う'

jq_count_file=$test_dir/jq-count
count_unconfirmed_jq() {
	local rows=$1
	: >"$jq_count_file"
	jq -nc --argjson n "$rows" '[range($n) | {key: "claude:枠 \(.)", value: {level: "warn", issue: env.TEST_ISSUE_ID, labeled: true}}] | from_entries' >"$test_dir/startup-state.json"
	state=$(cat "$test_dir/startup-state.json")
	jq() { echo x >>"$jq_count_file"; command jq "$@"; }
	continue_tool_rows claude
	unset -f jq
	wc -l <"$jq_count_file" | tr -d ' '
}
one=$(count_unconfirmed_jq 1)
many=$(count_unconfirmed_jq 500)
[[ $one == "$many" && $one == 1 ]]
echo 'PASS 観測が確定しない実行: 処理済みの行が 1 行でも 500 行でも、jq の起動は同じ数（1 回）'
[[ -n $(sed -n 's/^claude_min_version=//p' "$root/lib/check.sh") && $(sed -n 's/^claude_min_version=//p' "$root/lib/check.sh") == "$(sed -n 's/^claude_min_version=//p' "$script")" ]]
echo 'PASS 最低のバージョン: 使用率の確認と lib/check.sh の Claude Code の最低のバージョンが同じ値'

secret=mock-private-token-DO-NOT-PRINT
secret_system='[{"type":"system","subtype":"init","cwd":"'$secret'","skills":["'$secret'"],"hook_output":"'$secret'"}]'
for variant in exit error shape display; do
	login_reset
	echo "ログイン警告 $secret" >"$test_dir/claude.err"
	case $variant in
		exit) echo 1 >"$test_dir/claude.status"; echo "$secret" >"$test_dir/claude.json"; sentence='claude -p /usage が失敗した（終了 1）' ;;
		error) printf '{"slots":[],"system":%s,"result":{"is_error":true,"result":"%s"}}\n' "$secret_system" "$secret" >"$test_dir/claude.json"; sentence='claude -p /usage がエラーを返した' ;;
		shape) printf '{"slots":[{"kind":"weekly_all","percent":1}],"break":"no_limits","system":%s,"result":{"result":"%s"}}\n' "$secret_system" "$secret" >"$test_dir/claude.json"; sentence='/usage の応答の形を読めなかった' ;;
		display) printf '{"slots":[],"display":"new","system":%s,"result":{"result":"%s"}}\n' "$secret_system" "$secret" >"$test_dir/claude.json"; sentence='/usage の表示から使用率を読めなかった' ;;
	esac
	login_run claude
	[[ $(created_title) == '[使用上限] Claude の使用量を取れない（claude:fetch）' ]]
	grep -qxF "$sentence" "$test_dir/description.md"
	for file in out err description.md comments.jsonl calls.jsonl; do
		[[ ! -f $test_dir/$file ]] || ! grep -qF "$secret" "$test_dir/$file"
	done
	[[ ! -f $(login_state_file) ]] || ! grep -qF "$secret" "$(login_state_file)"
	echo "PASS 取得の失敗の秘密: ${variant} の応答の秘密の文字列が、タスクのタイトル・本文・コメントと出力に出ない"
done

(
	date() { if [[ $* == '+%s' ]]; then echo "$done_now"; else command date "$@"; fi; }
	export -f date
	export done_now
	for form in structure dated dateless; do
		login_reset
		mkdir -p "$(dirname "$(login_state_file)")"
		jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
		echo "$usage_title" >"$test_dir/get-title"
		claude_spec "$(done_slots "$form" 95 -300)" "$(done_display "$form")"
		login_run claude
		jq -e '."claude:Current session" == {level: "ok"} and (has("claude:fetch") | not)' "$(login_state_file)" >/dev/null
		jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
		jq -se '[.[] | select(.[0:2] == ["issue", "status"])] == [["issue", "status", env.TEST_USAGE_ID, "done", "--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
		jq -se 'length == 1 and (.[0].body | startswith("リセットされた"))' "$test_dir/comments.jsonl" >/dev/null
		! grep -qF '使用量を取れない' "$test_dir/out" "$test_dir/err" || exit 1
	done
)
echo 'PASS Claude リセット済みの回復: 前回が警告の 5 時間の枠は、リセット時刻が過ぎていれば 0% の ok になって回復の知らせが 1 回出て、使用量を取れないとは知らせない'

for variant in no_week no_time duplicate shape; do
	login_reset
	mkdir -p "$(dirname "$(login_state_file)")"
	jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
	echo "$usage_title" >"$test_dir/get-title"
	case $variant in
		no_week) spec='{"slots":[{"kind":"session","percent":10,"epoch":4102448400}]}'; sentence=$no_week ;;
		no_time) spec='{"slots":[{"kind":"session","percent":90},{"kind":"weekly_all","percent":20,"epoch":4102963200}]}'; sentence=$no_time ;;
		duplicate) spec='{"slots":[{"kind":"weekly_all","percent":85},{"kind":"weekly_all","percent":90,"epoch":4102963200}]}'; sentence=$duplicate ;;
		shape) spec='{"slots":[{"kind":"weekly_all","percent":27,"epoch":4102963200}],"break":"limits_object"}'; sentence=$shape_failure ;;
	esac
	echo "$spec" >"$test_dir/claude.json"
	login_run claude
	[[ $(created_title) == '[使用上限] Claude の使用量を取れない（claude:fetch）' ]]
	grep -qxF "$sentence" "$test_dir/description.md"
	jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 1' "$test_dir/calls.jsonl" >/dev/null
	jq -e '."claude:fetch".level == "error" and ."claude:Current session" == {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}' "$(login_state_file)" >/dev/null
	[[ $(comment_count) == 0 ]]
	assert_no_leak
done
echo 'PASS Claude 取得の失敗: 全モデルの週の枠なし・時刻のない枠・同じ枠が 2 つ・構造の崩れは、固定の文の使用量を取れないタスク 1 件にし、前回の枠の状態は動かさない'

login_reset
mkdir -p "$(dirname "$(login_state_file)")"
jq -n '{"claude:Current session": {level: "warn", issue: env.TEST_USAGE_ID, labeled: true}}' >"$(login_state_file)"
echo "$usage_title" >"$test_dir/get-title"
claude_spec '[{"kind":"weekly_all","percent":20,"epoch":4102963200}]' structure
login_run claude
jq -e '."claude:Current session" == {level: "ok"} and (has("claude:fetch") | not)' "$(login_state_file)" >/dev/null
jq -se '[.[] | select(.[0:2] == ["issue", "create"])] | length == 0' "$test_dir/calls.jsonl" >/dev/null
jq -se '[.[] | select(.[0:2] == ["issue", "status"])] == [["issue", "status", env.TEST_USAGE_ID, "done", "--no-start"]]' "$test_dir/calls.jsonl" >/dev/null
jq -se 'length == 1 and (.[0].body | startswith("リセットされた") and contains("表示から消えた"))' "$test_dir/comments.jsonl" >/dev/null
echo 'PASS Claude 5 時間の枠の消失: 前回が警告の 5 時間の行は、応答から 5 時間の枠がなくなると表示から消えた扱いで ok になり、回復の知らせが 1 回出る'
