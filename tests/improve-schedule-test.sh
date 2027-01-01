#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/improve-schedule-test.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin"

cat >"$test_dir/bin/launchctl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ ${TEST_LAUNCHD:-yes} == yes ]] || exit 1
printf 'launchctl %s\n' "$*" >>"$TEST_CASE/calls"
case $1 in
print) [[ $2 != */com.* ]] || [[ -f $TEST_CASE/loaded/${2##*/} ]] ;;
bootstrap)
	[[ ${TEST_BOOTSTRAP_FAIL:-no} != yes ]] || exit 5
	label=$(python3 -I -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["Label"])' "$3")
	: >"$TEST_CASE/loaded/$label"
	;;
bootout) rm "$TEST_CASE/loaded/${2##*/}" ;;
*) exit 90 ;;
esac
STUB
cat >"$test_dir/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ ${TEST_SYSTEMD:-yes} == yes ]] || exit 1
[[ $1 == --user ]] || exit 90
shift
printf 'systemctl %s\n' "$*" >>"$TEST_CASE/calls"
case $1 in
show-environment|daemon-reload) ;;
enable) : >"$TEST_CASE/loaded/enabled-$2" ;;
start|restart) : >"$TEST_CASE/loaded/active-$2" ;;
is-enabled) [[ -f $TEST_CASE/loaded/enabled-$2 ]] ;;
is-active) [[ -f $TEST_CASE/loaded/active-$2 ]] ;;
disable) rm -f "$TEST_CASE/loaded/enabled-$3" "$TEST_CASE/loaded/active-$3" ;;
*) exit 90 ;;
esac
STUB
cat >"$test_dir/bin/multica" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
'auth status') printf 'Server:  https://example.test\nUser:    Owner (Name) (owner@example.test)\nToken:   mul_test\n' >&2 ;;
'workspace member list --output json') cat "$TEST_CASE/members.json" ;;
*) exit 90 ;;
esac
STUB
printf '#!/usr/bin/env bash\n' >"$test_dir/bin/sleep"
chmod +x "$test_dir/bin/launchctl" "$test_dir/bin/systemctl" "$test_dir/bin/multica" "$test_dir/bin/sleep"

cat >"$test_dir/driver" <<'DRIVER'
set -euo pipefail
root=$1
die() { ui_error "$*"; exit 1; }
source "$root/lib/ui.sh"
source "$root/lib/check.sh"
source "$root/lib/answers.sh"
source "$root/lib/questions.sh"
source "$root/lib/render.sh"
source "$root/lib/host.sh"
source "$root/lib/saved-answers.sh"
source "$root/lib/installation.sh"
ui_init
server_url=https://example.test; workspace_id=workspace-a; project_id=project-a; squad_id=squad-a
improve_store_id=store-a
selected_repositories='[{"repository":"example/one"},{"repository":"drecom/multica-squad-kit"}]'
repositories=$selected_repositories
agent_home="$TEST_CASE/agent home"; project_work=$TEST_CASE/work
enabled='orchestrator claude-planner codex-planner'
records='{"claude-planner":{"id":"agent-claude-planner"},"codex-planner":{"id":"agent-codex-planner"}}'
improve_loop=local
eval "$2"
DRIVER

new_case() {
	TEST_CASE="$test_dir/$1"
	mkdir -p "$TEST_CASE/home" "$TEST_CASE/work" "$TEST_CASE/loaded"
	: >"$TEST_CASE/calls"
	echo '[{"user_id":"user-a","email":"Owner@example.test"},{"user_id":"user-b","email":"other@example.test"}]' >"$TEST_CASE/members.json"
	plist=$TEST_CASE/home/Library/LaunchAgents/com.multica-squad-kit.improve-watch.project-a.plist
	service=$TEST_CASE/home/.config/systemd/user/multica-squad-improve-watch-project-a.service
	timer=${service%.service}.timer
}
run() {
	env -i PATH="$test_dir/bin:$PATH" HOME="$TEST_CASE/home" TERM=dumb LANG=C.UTF-8 TEST_CASE="$TEST_CASE" \
		TEST_LAUNCHD="${TEST_LAUNCHD:-yes}" TEST_SYSTEMD="${TEST_SYSTEMD:-yes}" TEST_BOOTSTRAP_FAIL="${TEST_BOOTSTRAP_FAIL:-no}" \
		/bin/bash "$test_dir/driver" "$root" "$1" >"$test_dir/out" 2>"$test_dir/err"
}
said() { grep -qF -- "$1" "$test_dir/err"; }
plist_json() { python3 -I -c 'import json,plistlib,sys; print(json.dumps(plistlib.load(open(sys.argv[1],"rb"))))' "$plist"; }
writes() { grep -Ec '^(launchctl (bootstrap|bootout)|systemctl (daemon-reload|enable|start|restart|disable))' "$TEST_CASE/calls" || :; }

new_case launchd
run sync_improve_schedule
said '改善のループの監視: 定期実行に登録しました（10 分ごと）'
plist_json | jq -e --arg home "$TEST_CASE/agent home" --arg log "$TEST_CASE/agent home/improve/project-a.log" '
	.Label=="com.multica-squad-kit.improve-watch.project-a" and .StartInterval==600 and .RunAtLoad==true and
	.StandardOutPath==$log and .StandardErrorPath==$log and
	(.ProgramArguments[0]|endswith("python3")) and
	.ProgramArguments[1:]==[$home+"/bin/squad-improve","watch","--project","project-a","--squad","squad-a","--state",$home+"/improve/project-a","--watcher","user-a","--store","store-a","--sweep-agent","agent-claude-planner","--usage-read",$home+"/bin/squad-usage-read","--repo","example/one","--repo","drecom/multica-squad-kit"] and
	.EnvironmentVariables.MULTICA_SERVER_URL=="https://example.test" and .EnvironmentVariables.MULTICA_WORKSPACE_ID=="workspace-a" and
	.EnvironmentVariables.CLAUDE_CONFIG_DIR==$home+"/claude" and .EnvironmentVariables.CODEX_HOME==$home+"/codex" and
	(.EnvironmentVariables.GH_CONFIG_DIR|endswith("/home/.config/gh")) and
	(.EnvironmentVariables.PATH|split(":")|all(startswith("/")) and (index($home+"/bin")|not))
' >/dev/null
[[ -f $TEST_CASE/loaded/com.multica-squad-kit.improve-watch.project-a && ! -e $service && ! -e $timer ]]
echo 'PASS schedule: launchd に、監視の引数をすべて埋めた 10 分ごとの定期実行を登録する'

: >"$TEST_CASE/calls"
run sync_improve_schedule
said '定期実行は登録済みです'
[[ $(writes) == 0 ]]
rm "$TEST_CASE/loaded/com.multica-squad-kit.improve-watch.project-a"
run sync_improve_schedule
said '定期実行を登録し直しました'
[[ -f $TEST_CASE/loaded/com.multica-squad-kit.improve-watch.project-a ]]
run 'improve_state_dir="$TEST_CASE/kept state"; enabled="orchestrator codex-planner"; sync_improve_schedule'
said '定期実行を登録し直しました'
plist_json | jq -e --arg state "$TEST_CASE/kept state" '.ProgramArguments as $a | $a[($a|index("--state"))+1]==$state and $a[($a|index("--sweep-agent"))+1]=="agent-codex-planner"' >/dev/null
echo 'PASS schedule: 再実行は変わらなければ触らず、止まった登録と引き継ぐ状態の置き場は登録し直す'

run 'setup_installation_rows="[]"; installation_schedule; printf "%s\n" "$setup_installation_rows"'
jq -e '.==[{name:"定期実行 改善のループの監視",status:"一致",reason:""}]' "$test_dir/out" >/dev/null
rm "$TEST_CASE/loaded/com.multica-squad-kit.improve-watch.project-a"
run 'setup_installation_rows="[]"; installation_schedule; printf "%s\n" "$setup_installation_rows"'
jq -e '.[0].status=="要確認"' "$test_dir/out" >/dev/null
run 'improve_loop=off; setup_installation_rows="[]"; installation_schedule; printf "%s\n" "$setup_installation_rows"'
jq -e '.[0].status=="要確認" and (.[0].reason|contains("残っています"))' "$test_dir/out" >/dev/null
echo 'PASS schedule: 導入の確認は、動いている登録を一致、止まった登録と外し残しを要確認にする'

mkdir -p "$TEST_CASE/agent home/improve/project-a"
echo keep >"$TEST_CASE/agent home/improve/project-a/state"
run sync_improve_schedule
run 'improve_loop=remote; confirmation_show "$(plan_rows="[]"; plan_improve_schedule; printf "%s" "$plan_rows")"'
said '外す登録'
said 'このホストの定期実行を外す（記録と状態は残す）'
[[ -f $plist ]]
run 'improve_loop=remote; sync_improve_schedule'
said '定期実行を外しました（記録と状態は残します）'
[[ ! -e $plist && ! -e $TEST_CASE/loaded/com.multica-squad-kit.improve-watch.project-a ]]
[[ $(cat "$TEST_CASE/agent home/improve/project-a/state") == keep ]]
: >"$TEST_CASE/calls"
run 'improve_loop=off; sync_improve_schedule; setup_installation_rows="[]"; installation_schedule; printf "%s\n" "$setup_installation_rows"'
[[ $(writes) == 0 && ! -s $test_dir/err && $(cat "$test_dir/out") == '[]' ]]
run 'confirmation_show "$(plan_rows="[]"; plan_improve_schedule; printf "%s" "$plan_rows")"'
said '足す登録'
said '定期実行（10 分ごと）'
echo 'PASS schedule: 監視をやめると確認の画面の外す登録に出て、このホストの定期実行だけを消し、状態は残す'

TEST_BOOTSTRAP_FAIL=yes run sync_improve_schedule
said '定期実行に登録できませんでした'
echo 'PASS schedule: 登録に失敗したら、監視が動かないことを知らせて止まらない'

new_case systemd
export TEST_LAUNCHD=no
run 'improve_state_dir="$TEST_CASE/a%b\$c"; sync_improve_schedule'
said '定期実行に登録しました'
[[ ! -e $plist ]]
grep -qx '# multica-squad-kit-managed' "$service"
grep -qx 'Type=oneshot' "$service"
grep -qxF "StandardOutput=append:$TEST_CASE/agent home/improve/project-a.log" "$service"
grep -qxF "StandardError=append:$TEST_CASE/agent home/improve/project-a.log" "$service"
grep -qF "\"$TEST_CASE/agent home/bin/squad-improve\" \"watch\" \"--project\" \"project-a\"" "$service"
grep -qF "\"--state\" \"$TEST_CASE/a%%b\$\$c\" \"--watcher\" \"user-a\"" "$service"
grep -qF 'Environment="MULTICA_WORKSPACE_ID=workspace-a"' "$service"
grep -qx 'OnUnitActiveSec=10min' "$timer"
grep -qx 'WantedBy=timers.target' "$timer"
[[ -f $TEST_CASE/loaded/enabled-multica-squad-improve-watch-project-a.timer && -f $TEST_CASE/loaded/active-multica-squad-improve-watch-project-a.timer ]]
: >"$TEST_CASE/calls"
run 'improve_state_dir="$TEST_CASE/a%b\$c"; sync_improve_schedule'
said '定期実行は登録済みです'
[[ $(grep -c '^systemctl restart' "$TEST_CASE/calls") == 0 ]]
run sync_improve_schedule
said '定期実行を登録し直しました'
grep -q '^systemctl restart' "$TEST_CASE/calls"
run 'improve_loop=off; sync_improve_schedule'
said '定期実行を外しました'
[[ ! -e $service && ! -e $timer && -z $(ls "$TEST_CASE/loaded") ]]
unset TEST_LAUNCHD
echo 'PASS schedule: launchd がなければ systemd --user の timer を登録して外す'

new_case unavailable
export TEST_LAUNCHD=no TEST_SYSTEMD=no
reason='このホストでは launchd も systemd --user も使えないため、このホストでは監視できません。'
run 'pick_improve_loop "{}" <<<$'\''2\n3'\''; printf "%s\n" "$improve_loop"'
[[ $(tail -n 1 "$test_dir/out") == remote ]]
said "$reason"
run 'pick_improve_loop "{\"improve_loop\":\"local\"}" <<<$'\''\n1'\''; printf "%s\n" "$improve_loop"'
[[ $(tail -n 1 "$test_dir/out") == off ]]
if run 'saved_answers_verify 改善のループ'; then exit 1; fi
said "$reason"
run sync_improve_schedule
said '定期実行に登録していません'
[[ ! -e $plist && ! -e $service && ! -e $timer ]]
unset TEST_LAUNCHD TEST_SYSTEMD
echo 'PASS schedule: 定期実行を使えないホストでは理由を出して使うを選べず、保存済みの答えでは止まる'

new_case watcher
for members in '[]' '[{"user_id":"user-a","email":"owner@example.test"},{"user_id":"user-c","email":"owner@example.test"}]'; do
	echo "$members" >"$TEST_CASE/members.json"
	run sync_improve_schedule
	said '監視のアカウントを 1 人に決められない'
	[[ ! -e $plist && $(writes) == 0 ]]
done
echo 'PASS schedule: 監視のアカウントがちょうど 1 人に合わなければ登録しない'

new_case state-dir
ask='{ question_titles=改善のループ; pick_improve_state_dir "{}"; compose_answers; jq -c . <<<"$answers"; }'
ids='workspace_name=W; project_name=P; project_key=p; member_key=m; member_ids="[]"; runtimes="[]"; '
run "$ids$ask <<<\$'relative\n/srv/state/'"
said '状態のディレクトリは絶対パスで入力してください。'
[[ $(tail -n 1 "$test_dir/out" | jq -r .improve_state_dir) == /srv/state ]]
run "$ids$ask <<<'~/state'"
[[ $(tail -n 1 "$test_dir/out" | jq -r .improve_state_dir) == "$TEST_CASE/home/state" ]]
run "$ids$ask <<<''"
[[ $(tail -n 1 "$test_dir/out" | jq -c .improve_state_dir) == '""' ]]
run "${ids}repositories='[{\"repository\":\"example/one\"}]'; $ask </dev/null"
[[ $(cat "$test_dir/err") != *'監視の状態の置き場'* ]]
[[ $(tail -n 1 "$test_dir/out" | jq 'has("improve_state_dir")') == false ]]
run "$ids"'question_titles=改善のループ; pick_improve_state_dir "{\"improve_state_dir\":\"/srv/saved\"}" <<<""; printf "%s\n" "$improve_state_dir"'
[[ $(tail -n 1 "$test_dir/out") == /srv/saved ]]
echo 'PASS schedule: 状態の置き場は原本の監視だけで聞き、保存した答えを引き継ぐ'

(
	source "$root/tests/project-test-lib.sh"
	unset improve_loop
	reset_db
	run
	jq -es 'all(.[] | select(.name|startswith("demo-")); .instructions | contains("squad-lessons") | not)' "$TEST_DB"/agents/*.json >/dev/null
	jq -S . "$TEST_DB"/agents/*.json >"$test_dir/before"
	: >"$TEST_DB/calls"
	improve_loop=off run
	jq -S . "$TEST_DB"/agents/*.json | diff "$test_dir/before" -
	jq -es 'all(.[]; .[0] != "issue" and (.[0:2] as $call | [["agent","create"],["agent","update"]] | index([$call]) == null))' "$TEST_DB/calls" >/dev/null
)
echo 'PASS schedule: 項目のない古い答えと使わないの再実行は、ロールの指示に差を出さない'
