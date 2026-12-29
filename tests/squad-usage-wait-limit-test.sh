#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

reset
limit_roles='[{"id":"claude-principal","model":"claude-fable-5-2"},{"id":"orchestrator","model":"claude-fable-5-2"},{"id":"planner","model":"claude-opus-5-5"}]'
limit_run() {
	(cd "$test_dir" && bash -c 'source monitor/squad-usage-wait; limit_records "$@"' _ "$limit_roles" squad-test claude-fable-5-2 Fable "$now") >"$test_dir/limit.json" 2>"$test_dir/limit.err" \
		|| fail "limit_records が失敗した: $(<"$test_dir/limit.err")"
}
expect_limit() {
	[[ $(jq -c .records "$test_dir/limit.json") == "$1" && $(jq -c .notes "$test_dir/limit.json") == "$2" ]] \
		|| { printf '期待: %s / %s\n実際: %s\n' "$1" "$2" "$(<"$test_dir/limit.json")" >&2; exit 1; }
}
limit_pages() { count_lines_of "$test_dir/tasks-calls-$1"; }
count_lines_of() { [[ -f $1 ]] && wc -l <"$1" | tr -d ' ' || echo 0; }
hit_error="You've hit your Fable limit · resets 3pm (UTC). Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=fable_limit, to continue."
record_json() { printf '[{"agent":"claude-principal","run":"%s","f":%s,"reset":%s}]' "$1" "${3:-$f_at}" "${2:-null}"; }
reset_3pm=$((now + 54000))

reset
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r1)" '[]'
[[ $(limit_pages claude-principal) == 1 && $(limit_pages orchestrator) == 1 && $(limit_pages planner) == 0 ]]
reset
put_page orchestrator 1 "$(make_task r2 orchestrator "$f_at" "$hit_error")"
limit_run
expect_limit "[{\"agent\":\"orchestrator\",\"run\":\"r2\",\"f\":$f_at,\"reset\":$reset_3pm}]" '[]'
reset
put_page claude-principal 1 "$(make_task r3 claude-principal "$f_at" "  ${hit_error%%. Switch*}  ")"
limit_run
expect_limit "$(record_json r3 "$reset_3pm")" '[]'
reset
put_page claude-principal 1 "$(make_task r4 claude-principal "$f_at" "${reached_error/Fable/FABLE}")"
limit_run
expect_limit "$(record_json r4)" '[]'
echo 'PASS usage-wait: 上限のエラーの記録を、同じモデルのロールごとに読み、2 つの形の error から記録を見つける（再開の時刻は読めたものを使う）'

reset
limit_run
expect_limit '[]' '[]'
[[ $(limit_pages claude-principal) == 1 && $(<"$test_dir/tasks-calls-claude-principal") == '' ]]
echo 'PASS usage-wait: 記録がなければ、案内のない 1 ページだけ読んで、記録も注記もない'

page_guide() {
	local agent=$1 page=$2
	put_guide "$agent" "$page" "$(guide_for "$((now - 1000 * page))" "page-$page")"
}
reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 1000)))"
page_guide claude-principal 1
put_page claude-principal 2 "$(make_task r5 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r5)" '[]'
[[ $(limit_pages claude-principal) == 2 ]]
[[ $(sed -n 2p "$test_dir/tasks-calls-claude-principal") == "$(guide_for $((now - 1000)) page-1)" ]] || fail "案内の値をそのまま --before に渡していない: $(<"$test_dir/tasks-calls-claude-principal")"
reset
for page in 1 2 3 4 5 6 7 8 9 10; do
	put_page claude-principal "$page" "$(quiet_task "q$page" claude-principal $((now - 1000 * page)))"
	page_guide claude-principal "$page"
done
put_page claude-principal 11 "$(make_task r6 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r6)" '[]'
[[ $(limit_pages claude-principal) == 11 ]]
echo 'PASS usage-wait: 記録が 2 ページ目にあっても 11 ページ目にあっても、ページの数の上限なしに案内をたどって見つけ、注記はない'

reset
put_page claude-principal 1 "$(make_task r7 claude-principal "$f_at" "$reached_error")"
put_guide claude-principal 1 "$(guide_for $((now - 1000)) page-1)"
put_page claude-principal 2 "$(quiet_task q2 claude-principal $((now - 2000)))"
put_guide claude-principal 2 "$(guide_for $((now - 1000)) page-1)"
limit_run
expect_limit "$(record_json r7)" '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 2 ]]
reset
put_page claude-principal 1 "$(make_task r8 claude-principal "$f_at" "$reached_error")"
put_guide claude-principal 1 "$(guide_for $((now - 1000)) page-1)"
put_page claude-principal 2 "$(quiet_task q2 claude-principal $((now - 2000)))"
put_guide claude-principal 2 "$(guide_for $((now - 500)) page-2)"
limit_run
expect_limit "$(record_json r8)" '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 2 ]]
reset
for page in 1 2; do
	put_page claude-principal "$page" "$(quiet_task "q$page" claude-principal $((now - 1000 * page)))"
	page_guide claude-principal "$page"
done
: >"$test_dir/tasks-claude-principal-3.fail"
put_page claude-principal 4 "$(make_task r9 claude-principal "$f_at" "$reached_error")"
put_page orchestrator 1 "$(make_task r10 orchestrator "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"orchestrator","run":"r10","f":'"$f_at"',"reset":null}]' '["上限のエラーの記録を一部読めなかった"]'
[[ $(limit_pages claude-principal) == 3 ]]
echo 'PASS usage-wait: 案内が進まない、または途中のページが読めないときは、そこで止め、読めた分で決めて「一部読めなかった」を添える'

reset
: >"$test_dir/tasks-claude-principal-1.fail"
limit_run
expect_limit '[]' '["上限のエラーの記録を読めなかった"]'
[[ $(limit_pages claude-principal) == 1 ]]
echo 'PASS usage-wait: 1 ページ目が読めなければ記録なしとして「読めなかった」を添える'

reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 10 * 86400)))"
put_guide claude-principal 1 "$(guide_for $((now - 10 * 86400)) page-1)"
put_page claude-principal 2 "$(make_task r12 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit '[]' '[]'
[[ $(limit_pages claude-principal) == 1 ]]
reset
put_page claude-principal 1 "$(quiet_task q1 claude-principal $((now - 8 * 86400 - 3600)))"
put_guide claude-principal 1 "$(guide_for $((now - 8 * 86400 - 3600)) page-1)"
put_page claude-principal 2 "$(make_task r13 claude-principal "$f_at" "$reached_error")"
limit_run
expect_limit "$(record_json r13)" '[]'
[[ $(limit_pages claude-principal) == 2 ]]
echo 'PASS usage-wait: 9 日より古いページに着いたら、案内が続いていても読み終えとして止める'

source_case() {
	reset
	put_page claude-principal 1 "$(make_task r1 claude-principal "${3:-$f_at}" "${4:-$reached_error}" | jq -c "$2")"
	[[ -z ${5-} ]] || : >"$test_dir/$5"
	limit_run
	expect_limit "$6" "$7"
}
no_record='[]'
no_notes='[]'
source_note='["上限のエラーの出所を確認できなかった"]'
source_case '他のスクワッド' '.squad_id = "squad-other"' '' '' '' "$no_record" "$no_notes"
source_case 'スクワッドが null' '.squad_id = null' '' '' '' "$no_record" "$no_notes"
source_case 'スクワッドがない' 'del(.squad_id)' '' '' '' "$no_record" "$no_notes"
source_case 'Codex のランタイム' '.runtime_id = "rt-codex"' '' '' '' "$no_record" "$no_notes"
source_case '失敗でない実行' '.status = "completed"' '' '' '' "$no_record" "$no_notes"
echo 'PASS usage-wait: 他のスクワッド、スクワッドが null かない実行、Claude でないランタイム、失敗でない実行は、注記なしで記録に数えない'

source_case 'ランタイムの一覧が読めない' '.' '' '' runtimes-fail "$no_record" "$source_note"
source_case '一覧にないランタイム' '.runtime_id = "rt-missing"' '' '' '' "$no_record" "$source_note"
source_case '理由が agent_error でない' '.failure_reason = "timeout"' '' '' '' "$no_record" "$source_note"
source_case '理由が null' '.failure_reason = null' '' '' '' "$no_record" "$source_note"
source_case '理由がない' 'del(.failure_reason)' '' '' '' "$no_record" "$source_note"
source_case 'usage が空' '.usage = []' '' '' '' "$no_record" "$source_note"
source_case 'usage が null' '.usage = null' '' '' '' "$no_record" "$source_note"
source_case 'usage にロールのモデルがない' '.usage[0].model = "claude-haiku-5-5"' '' '' '' "$no_record" "$source_note"
source_case 'usage のプロバイダが違う' '.usage[0].provider = "codex"' '' '' '' "$no_record" "$source_note"
echo 'PASS usage-wait: ランタイムの一覧、失敗の理由、usage のどれかで出所を確認できなければ、記録に数えず「出所を確認できなかった」を添える'

source_case '理由が provider_quota_limit' '.failure_reason = "agent_error.provider_quota_limit"' '' '' '' "$(record_json r1)" "$no_notes"
source_case '理由が別の agent_error' '.failure_reason = "agent_error.other_kind"' '' '' '' "$(record_json r1)" "$no_notes"
source_case 'usage に 2 つのモデル' '.usage += [(.usage[0] + {model: "claude-haiku-5-5"})] | .usage |= reverse' '' '' '' "$(record_json r1)" "$no_notes"
echo 'PASS usage-wait: agent_error. で始まる理由はどれも数え、usage に別のモデルが混じっていてもロールのモデルがあれば数える'

source_case 'error の前に文がある' '.' '' "claude exited with error: $reached_error" '' "$no_record" "$no_notes"
source_case 'error の後ろに文がある' '.' '' "$reached_error See the log." '' "$no_record" "$no_notes"
source_case '別のモデルの上限' '.' '' "${reached_error/Fable/Opus}" '' "$no_record" "$no_notes"
source_case '時刻が読めない' '.' '' "You've hit your Fable limit · resets soon" '' "$no_record" "$no_notes"
source_case '上限と関係のない error' '.' '' 'API Error: 500' '' "$no_record" "$no_notes"
source_case '8 日より前の完了' '.' "$((now - 8 * 86400 - 10))" '' '' "$no_record" "$no_notes"
source_case 'これからの完了' '.' "$((now + 60))" '' '' "$no_record" "$no_notes"
source_case '曲がった引用符' '.' '' "You’ve reached your Fable limit. Switch to another model to continue." '' "$(record_json r1)" "$no_notes"
echo 'PASS usage-wait: error は全体が 2 つの形のどちらかのときだけ数える。前後に文がある、別のモデル、時刻が読めない、8 日より前、これから、は記録にしない'

reset
put_page claude-principal 1 "$(make_task r1 claude-principal "$f_at" "$reached_error" | jq -c '.status = "completed"')" "$(make_task r2 claude-principal "$f_at" "$reached_error" | jq -c '.runtime_id = "rt-missing"')"
put_page orchestrator 1 "$(make_task r3 orchestrator "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"orchestrator","run":"r3","f":'"$f_at"',"reset":null}]' "$source_note"
echo 'PASS usage-wait: 出所の注記は、ほかに記録が見つかっても添える'

reset
limit_roles_before=$limit_roles
limit_roles='[{"id":"claude-principal","model":"claude-fable-5-2"},{"id":"fable-next","model":"claude-fable-5-3"},{"id":"fable-prefix","model":"claude-fablex-1"},{"id":"planner","model":"claude-opus-5-5"}]'
put_page fable-next 1 "$(make_task r20 fable-next "$f_at" "$reached_error")"
put_page fable-prefix 1 "$(make_task r21 fable-prefix "$f_at" "$reached_error")"
limit_run
expect_limit '[{"agent":"fable-next","run":"r20","f":'"$f_at"',"reset":null}]' '[]'
[[ $(limit_pages claude-principal) == 1 && $(limit_pages fable-next) == 1 && $(limit_pages fable-prefix) == 0 && $(limit_pages planner) == 0 ]]
limit_roles=$limit_roles_before
echo 'PASS usage-wait: 読むロールは、選ぶロールと同じモデル名のものすべて（claude-fable-5-3 も含み、claude-fablex は含まない）。usage の照合は選ぶロールの model のまま'

source_case '12/15 に導入先で出た時刻つきの全文' '.' '' "You've hit your Fable limit · resets Dec 17 at 11am (Asia/Tokyo). Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=cc_cli_limit_message, to continue." '' \
	"$(record_json r1 "$(jq -nr '"2026-12-17T02:00:00Z" | fromdateiso8601')")" "$no_notes"
echo 'PASS usage-wait: 日付つきの時刻と ?from=cc_cli_limit_message のついた全文から、再開の時刻を読む'
