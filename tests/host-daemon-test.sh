#!/usr/bin/env bash
# デーモンの入口とセットアップ済みのホストの扱いを確認する。
set -euo pipefail
source "$(dirname "$0")/host-daemon-fixture.sh"

reset_host
deny unexpected
grep -q '使い方:' "$test_dir/err"
echo 'PASS host-daemon: 引数を渡すと使い方を出して 1 で終わる'
mkdir -p "$test_dir/tools"
for missing in multica jq; do
 rm -f "$test_dir/tools/multica" "$test_dir/tools/jq"
 if [[ $missing == jq ]]; then
  ln -s "$test_dir/bin/multica" "$test_dir/tools/multica"
 else
  ln -s "$(command -v jq)" "$test_dir/tools/jq"
 fi
 saved_path=$PATH
 export PATH=$test_dir/tools
 result=0
 run || result=$?
 export PATH=$saved_path
 [[ $result == 1 && ! -s $test_dir/calls ]]
 grep -q "$missing がありません" "$test_dir/err"
done
echo 'PASS host-daemon: multica と jq がなければ導入を案内し、起動しない'

for absent in template/version bin/gh template/answers; do
 reset_host
 rm -rf -- "$TEMPLATE_AGENT_HOME/$absent"
 deny
 grep -q 'セットアップが済んでいません' "$test_dir/err"
done
echo 'PASS host-daemon: セットアップが済んでいない記録・ガード・答えの各場面で起動しない'

for state in running stopped; do
 reset_host
 if [[ $state == stopped ]]; then echo '{"status":"stopped","pid":null}' >"$test_dir/status.json"; fi
 chmod 644 "$TEMPLATE_AGENT_HOME/bin/gh"
 deny
 grep -q 'セットアップが済んでいません' "$test_dir/err"
done
echo 'PASS host-daemon: ガードに実行権限がなければ CLI を呼ばず、停止も起動もせずセットアップを案内する'

reset_host
snapshot >"$test_dir/before"
run
jq -e '.server=="https://example.test" and ([.requirements[]|{workspace_id,runtimes}]==[{workspace_id:"workspace-a",runtimes:["claude"]}])' "$test_dir/resolved.json" >/dev/null
[[ ! -s $test_dir/err ]]
grep -qx 'daemon autostart status --output json' "$test_dir/calls"
snapshot >"$test_dir/after"
cmp "$test_dir/before" "$test_dir/after"
echo 'PASS host-daemon: gh を呼ばず、原本の外の入口だけで答えを読み、書き換えない'

answer workspace-a old https://old.test '["codex"]'
touch -t 202501010001 "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/old.json"
run
jq -e '.server=="https://example.test" and .requirements[0].runtimes==["claude"]' "$test_dir/resolved.json" >/dev/null
grep -q 'old.json' "$test_dir/err"
echo 'PASS host-daemon: 最新の答えの接続先を使い、別の接続先の答えは名前を出して除く'
touch -r "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a.json" "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/old.json"
deny
grep -q '最後に流したセットアップの接続先を決められません' "$test_dir/err"
echo 'PASS host-daemon: 接続先を決められない同時刻の答えでは起動せず、直し方を出す'

reset_host
for value in https://other.test ''; do
 export MULTICA_SERVER_URL=$value
 deny
 grep -q '環境変数 MULTICA_SERVER_URL' "$test_dir/err"
done
export MULTICA_SERVER_URL=https://example.test
run
unset MULTICA_SERVER_URL
echo 'PASS host-daemon: 環境変数の接続先が違えば止まり、同じなら続ける'

answer workspace-a codex https://example.test '["codex"]'
answer workspace-b project-b https://example.test '["codex"]'
answer workspace-c legacy https://example.test '["claude"]'
jq 'del(.runtimes)' "$TEMPLATE_AGENT_HOME/template/answers/workspace-c/legacy.json" >"$test_dir/legacy"
mv "$test_dir/legacy" "$TEMPLATE_AGENT_HOME/template/answers/workspace-c/legacy.json"
run
jq -e '[.requirements[]|{workspace_id,runtimes}]==[{workspace_id:"workspace-a",runtimes:["claude","codex"]},{workspace_id:"workspace-b",runtimes:["codex"]},{workspace_id:"workspace-c",runtimes:["claude","codex"]}]' "$test_dir/resolved.json" >/dev/null
echo 'PASS host-daemon: ランタイムを合わせる対象をワークスペースごとに集め、古い答えは両方にする'

# 使わない答えが最新でも、正しい答えの接続先と対象を使い、原因に合う警告だけをファイル名付きで 1 件出す。
unreadable_notice='答えのファイルを読めないので、使いません'
shape_notice='答えのファイルの形が合わないので、使いません。不要なら消し、使うなら消してからセットアップを流し直してください'
# 警告の種類（unreadable か shape）と、bad.json に書く中身を受け取り、どちらの警告が出るかを確認する。
bad_case() {
 local kind=$1 content=$2
 reset_host
 printf '%s\n' "$content" >"$TEMPLATE_AGENT_HOME/template/answers/workspace-a/bad.json"
 snapshot >"$test_dir/before"
 run
 jq -e '.server=="https://example.test" and .requirements[0].runtimes==["claude"]' "$test_dir/resolved.json" >/dev/null
 if [[ $kind == unreadable ]]; then
  grep -q "^注意: $unreadable_notice: .*/bad.json\$" "$test_dir/err"
  ! grep -q '形が合わない' "$test_dir/err"
 else
  grep -q "^注意: $shape_notice: .*/bad.json\$" "$test_dir/err"
  ! grep -q '読めない' "$test_dir/err"
 fi
 [[ $(grep -c '^注意:' "$test_dir/err") -eq 1 ]]
 snapshot >"$test_dir/after"
 cmp "$test_dir/before" "$test_dir/after"
}
# 読めない群: 壊れた JSON、値が 2 つ、空のファイル、開けないファイル。
bad_case unreadable 'broken json'
bad_case unreadable $'{}\n{}'
bad_case unreadable ''
reset_host
: >"$TEMPLATE_AGENT_HOME/template/answers/workspace-a/bad.json"
run
grep -q "^注意: $unreadable_notice: .*/bad.json\$" "$test_dir/err"
if [[ $(id -u) != 0 ]]; then
 reset_host
 cp "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a.json" "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/bad.json"
 chmod 000 "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/bad.json"
 snapshot >"$test_dir/before"
 result=0
 run || result=$?
 snapshot >"$test_dir/after"
 chmod 644 "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/bad.json"
 [[ $result == 0 ]]
 cmp "$test_dir/before" "$test_dir/after"
 jq -e '.server=="https://example.test"' "$test_dir/resolved.json" >/dev/null
 grep -q "^注意: $unreadable_notice: .*/bad.json\$" "$test_dir/err"
 ! grep -q '形が合わない' "$test_dir/err"
else
 echo 'SKIP host-daemon: root では開けないファイルの場面を確認できない'
fi
# 形が合わない群: オブジェクトでない、schema が違う、値が不正。
for invalid in 'null' '[]' '{"schema":2}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"http://example.test"}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://user@example.test"}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://example.test?query"}' \
 '{"schema":1,"workspace_id":"wrong","server_url":"https://example.test"}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://other.test","runtimes":[]}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://other.test","runtimes":["codex","codex"]}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://other.test","runtimes":["other"]}' \
 '{"schema":1,"workspace_id":"workspace-a","server_url":"https://other.test","runtimes":null}' \
 ; do
 bad_case shape "$invalid"
done
rm -f "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a.json"
deny
grep -q 'セットアップが済んでいません' "$test_dir/err"
echo 'PASS host-daemon: 読めない答えは「読めないので」、形の合わない答えは「形が合わないので」と直し方を、名前付きで出して除き、正しい答えがなければセットアップを案内する'

# 拡張の記録は答えとして読まず、警告も出さない。最新の時刻でも、接続先と対象は変わらない。
reset_host
printf '%s\n' '{"roles":{},"autopilots":{}}' >"$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a-membera.extensions.json"
snapshot >"$test_dir/before"
run
jq -e '.server=="https://example.test" and ([.requirements[]|{workspace_id,runtimes}]==[{workspace_id:"workspace-a",runtimes:["claude"]}])' "$test_dir/resolved.json" >/dev/null
[[ ! -s $test_dir/err ]]
snapshot >"$test_dir/after"
cmp "$test_dir/before" "$test_dir/after"
echo 'PASS host-daemon: 正しい答えと並ぶ最新の拡張の記録に警告を出さず、接続先と対象を変えない'
for content in 'broken json' '{"schema":2}'; do
 reset_host
 printf '%s\n' "$content" >"$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a-membera.extensions.json"
 run
 [[ ! -s $test_dir/err ]]
done
echo 'PASS host-daemon: 拡張の記録は中身を見ず、壊れていても警告を出さない'
reset_host
rm -f "$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a.json"
printf '%s\n' '{"roles":{},"autopilots":{}}' >"$TEMPLATE_AGENT_HOME/template/answers/workspace-a/project-a-membera.extensions.json"
snapshot >"$test_dir/before"
deny
grep -q 'セットアップが済んでいません' "$test_dir/err"
! grep -q 'extensions.json' "$test_dir/err"
snapshot >"$test_dir/after"
cmp "$test_dir/before" "$test_dir/after"
echo 'PASS host-daemon: 拡張の記録だけがあるときはセットアップを案内して止まる'

reset_host
for mode in enabled disabled failed invalid missing string null multiple; do
 export TEST_AUTOSTART=$mode
 snapshot >"$test_dir/before"
 run
 [[ $(wc -l <"$test_dir/calls") -eq 4 ]]
 grep -qx 'daemon autostart status --output json' "$test_dir/calls"
 case $mode in
  enabled)
   grep -q '^注意: CLI の自動起動が有効です' "$test_dir/err"
   grep -q 'multica daemon autostart disable' "$test_dir/err" ;;
  disabled) [[ ! -s $test_dir/err ]] ;;
  *) grep -q '^注意: CLI の自動起動の状態を読めませんでした' "$test_dir/err" ;;
 esac
 snapshot >"$test_dir/after"
 cmp "$test_dir/before" "$test_dir/after"
 echo "PASS host-daemon: 自動起動 $mode の案内どおりに続け、設定を変えない"
done


export TEST_AUTOSTART=disabled
reset_host
run
! grep -Eq '^daemon (stop|start)$' "$test_dir/calls"
[[ ! -s $test_dir/sleeps ]]
grep -qx '接続先: https://example.test' "$test_dir/out"
echo 'PASS host-daemon: そろっているときは停止も起動も待機もしない'

reset_host
stopped
run
[[ $(grep -cx 'daemon start' "$test_dir/calls") -eq 1 ]]
! grep -qx 'daemon stop' "$test_dir/calls"
jq -e --arg home "$HOME" --arg agent "$TEMPLATE_AGENT_HOME" --arg path "$PATH" '
 .home==$home and .shell=="/bin/zsh" and .path==($agent+"/bin:"+$path) and
 .codex==($agent+"/codex") and .server=="https://example.test" and
 .ide=="" and .workspace=="" and .test==""' "$test_dir/started-env.json" >/dev/null
grep -qx 'ランタイム: workspace-a の claude' "$test_dir/out"
echo 'PASS host-daemon: 止まっているときに一度起動し、起動の環境にガード・CODEX_HOME・接続先をそろえ、シェルの変数を渡さない'

: >"$test_dir/calls"
MULTICA_WORKSPACE_ID=workspace-a MULTICA_SERVER_URL=https://example.test /bin/bash -c '
set -euo pipefail
source "$1/lib/check.sh"
source "$1/lib/host.sh"
die() { printf "%s\n" "$*" >&2; exit 1; }
mc() { multica "$@"; }
server_url=https://example.test
runtimes='"'"'["claude"]'"'"'
host_paths
prepare_daemon
' -- "$root" >"$test_dir/out" 2>"$test_dir/err"
! grep -Eq '^daemon (stop|start)$' "$test_dir/calls"
echo 'PASS host-daemon: 入口の起動後にセットアップに通すと、停止も起動もしない'

reset_host
printf 'PATH=/usr/bin\n' >"$test_dir/process-env"
run
[[ $(grep -E '^daemon (stop|start)$' "$test_dir/calls") == $'daemon stop\ndaemon start' ]]
echo 'PASS host-daemon: 環境がそろわずタスク数 0 なら、止めて起動し直す'

for counts in '{"active_task_count":0,"running_task_count":1,"resource_wait_task_count":2}' \
 '{}' '{"active_task_count":"0"}'; do
 reset_host
 printf 'PATH=/usr/bin\n' >"$test_dir/process-env"
 jq --argjson counts "$counts" 'del(.active_task_count)+$counts' "$test_dir/status.json" >"$test_dir/new-status"
 mv "$test_dir/new-status" "$test_dir/status.json"
 no_daemon_change
 if [[ $counts == *resource_wait* ]]; then
  grep -q 'タスクが動いています（2 件）' "$test_dir/err"
  grep -q 'タスクが終わってから' "$test_dir/err"
 else
  grep -q 'タスクの数を読めません' "$test_dir/err"
 fi
done
echo 'PASS host-daemon: タスクがあるときは最大値を読み、不明なときも停止しない'

reset_host
printf 'PATH=/usr/bin\n' >"$test_dir/process-env"
jq '.active_task_count=1' "$test_dir/status.json" >"$test_dir/next-status.json"
no_daemon_change
[[ $(cat "$test_dir/status-count") -eq 2 ]]
echo 'PASS host-daemon: 止める直前に状態を読み直し、新しいタスクがあれば止めない'

for when in initial reread; do
 reset_host
 if [[ $when == initial ]]; then destination=$test_dir/new-status; else
  destination=$test_dir/next-status.json
  printf 'PATH=/usr/bin\n' >"$test_dir/process-env"
 fi
 jq '.server_url="https://other.test"' "$test_dir/status.json" >"$destination"
 if [[ $when == initial ]]; then mv "$destination" "$test_dir/status.json"; fi
 no_daemon_change
 grep -q '別の接続先（https://other.test）' "$test_dir/err"
done
echo 'PASS host-daemon: 別の接続先なら、初回も停止直前も止めも起動もしない'

reset_host
stopped
echo '[{"id":"desktop","owner_id":"member-a","daemon_id":"daemon-a","provider":"codex","status":"online"}]' >"$test_dir/runtimes-workspace-a.json"
no_daemon_change
grep -q 'CLI 以外のデーモン' "$test_dir/err"
grep -q 'アプリを終了' "$test_dir/err"
grep -q '1 分ほど待って' "$test_dir/err"
echo 'PASS host-daemon: CLI 以外のデーモンが動いていれば、停止も起動もせず案内する'

reset_host
stopped
touch "$test_dir/status-nonzero"
run
grep -qx 'daemon start' "$test_dir/calls"
reset_host
jq 'del(.daemon_id)' "$test_dir/status.json" >"$test_dir/new-status"
mv "$test_dir/new-status" "$test_dir/status.json"
run
! grep -Eq '^daemon (stop|start)$' "$test_dir/calls"
echo 'PASS host-daemon: 止まっている状態の非 0 応答と、ファイルのデーモン ID を読める'

reset_host
stopped
answer workspace-a codex https://example.test '["codex"]'
printf 'workspace-a\n' >"$test_dir/delay-workspace"
run
[[ $(wc -l <"$test_dir/sleeps") -eq 1 ]]
[[ $(grep -c '^workspace-a' "$test_dir/runtime-queries") -eq 3 ]]
grep -qx 'ランタイム: workspace-a の claude、codex' "$test_dir/out"
echo 'PASS host-daemon: Claude だけと Codex だけのプロジェクトでは、片方だけがオンラインでも待つ'

reset_host
stopped
answer workspace-a codex https://example.test '["codex"]'
answer workspace-b project-b https://example.test '["codex"]'
printf 'workspace-b\n' >"$test_dir/delay-workspace"
run
[[ $(wc -l <"$test_dir/sleeps") -eq 1 ]]
[[ $(grep -c '^workspace-b' "$test_dir/runtime-queries") -eq 3 ]]
grep -qx 'ランタイム: workspace-a の claude、codex' "$test_dir/out"
grep -qx 'ランタイム: workspace-b の codex' "$test_dir/out"
awk -F '\t' '$2!="https://example.test" {exit 1}' "$test_dir/runtime-queries"
echo 'PASS host-daemon: ランタイムを合わせる対象すべてが各ワークスペースでオンラインになるまで待つ'


reset_host
stopped
echo '[{"id":"other-member","owner_id":"member-b","daemon_id":"daemon-a","provider":"claude","status":"online"},{"id":"other-host","owner_id":"member-a","daemon_id":"daemon-b","provider":"claude","status":"online"},{"id":"offline","owner_id":"member-a","daemon_id":"daemon-a","provider":"claude","status":"offline"}]' >"$test_dir/runtimes-workspace-a.json"
fail_run
grep -qx 'daemon start' "$test_dir/calls"
! grep -q 'CLI 以外のデーモン' "$test_dir/err"
grep -q 'workspace-a の claude' "$test_dir/err"
echo 'PASS host-daemon: 別の人・別のホスト・オフラインのランタイムを数えない'

reset_host
echo workspace-a >"$test_dir/unreadable-workspace"
no_daemon_change
grep -q 'ワークスペース（workspace-a）' "$test_dir/err"
grep -q 'template/answers' "$test_dir/err"
echo 'PASS host-daemon: ワークスペースを読めなければ、その ID と答えのディレクトリを案内して止まる'

for bad_status in 'broken json' '{"status":"unknown"}' '{"status":"running","pid":"4242"}'; do
 reset_host
 printf '%s\n' "$bad_status" >"$test_dir/status.json"
 no_daemon_change
done
reset_host
echo '{}' >"$test_dir/runtimes-workspace-a.json"
no_daemon_change
echo 'PASS host-daemon: 状態やランタイムの応答が不正なら、停止も起動もしない'

for failure in 'user profile get --output json' 'daemon status --output json' 'daemon stop' 'daemon start'; do
 reset_host
 if [[ $failure == 'daemon stop' ]]; then printf 'PATH=/usr/bin\n' >"$test_dir/process-env"; fi
 if [[ $failure == 'daemon start' ]]; then stopped; fi
 printf '%s\n' "$failure" >"$test_dir/fail"
 fail_run
done
echo 'PASS host-daemon: CLI の読み取り・停止・起動の失敗を成功にしない'

# 起動する端末にトークンの変数があると、gh が認証されるので、デーモンを起動せずに止まる。
for token in GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; do
 reset_host
 export "$token=secret-test-value"
 deny
 unset "$token"
 grep -q "この端末に ${token} があります" "$test_dir/err"
 grep -q 'デーモンを起動しません' "$test_dir/err"
 grep -q '新しい端末' "$test_dir/err"
 # 値は出さない。起動も停止もしていない（deny が呼び出しなしと、置き場の変化なしを確認する）。
 ! grep -q 'secret-test-value' "$test_dir/err" "$test_dir/out"
done
reset_host
export GH_TOKEN=secret-a GITHUB_ENTERPRISE_TOKEN=secret-b
deny
unset GH_TOKEN GITHUB_ENTERPRISE_TOKEN
grep -q 'この端末に GH_TOKEN、GITHUB_ENTERPRISE_TOKEN があります' "$test_dir/err"
# 空の値は、gh も設定ありとして扱わないので、止めない。
reset_host
GH_TOKEN= run
jq -e '.server=="https://example.test"' "$test_dir/resolved.json" >/dev/null
echo 'PASS host-daemon: 起動する端末にトークンの変数があると、変数の名前と直し方を出し、デーモンを起動せず何も変えずに止まる'

# 通常の置き場も使える。テスト用の置き場に依存しない。
reset_host
mv "$TEMPLATE_AGENT_HOME" "$HOME/.multica-agent"
unset TEMPLATE_AGENT_HOME
run
jq -e '.server=="https://example.test"' "$test_dir/resolved.json" >/dev/null
echo 'PASS host-daemon: 置き場を指定しなければ HOME の導入を読む'
