#!/usr/bin/env bash
# ZIP のルートから bash tests/project-create-test.sh で実行する。
# プロジェクトの新規登録と、既存のエージェント・スクワッドの再実行・修復
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

reset_db
run
grep -qx "followup after agents" "$test_dir/out"
for index in $(seq 0 17); do grep -qF "エージェント $index/17（ID の準備" "$test_dir/err"; done
for phase in 設定 公開; do
 for index in $(seq 0 17); do grep -qF "エージェントの$phase $index/17" "$test_dir/err"; done
done
[[ $(grep -c '^エージェント [0-9]*/17（ID の準備' "$test_dir/err") == 18 ]]
echo 'PASS progress: 17役のID準備・指示設定・公開を0から順に表示し、未公開のID準備を全体完了と表示しない'

grep -qE "^✔ .*  \+17 エージェント  \+1 スクワッド\$" "$test_dir/out"
[[ $(jq -s 'length' "$TEST_DB"/agents/*.json) == 18 ]]
jq -es 'all(.[]|select(.name|startswith("demo-")); .permission_mode=="public_to" and (.instructions|contains("squad-a")) and (.instructions|contains("agent-demo-orchestrator-owner")) and (.instructions|contains("{{")|not))' "$TEST_DB"/agents/*.json >/dev/null
jq -e 'keys==["squad-explorer","squad-researcher"] and
 (.["squad-explorer"] | .model=="haiku" and .tools==["Read","Grep","Glob"] and .maxTurns==30 and (.description|length>0) and (.prompt|length>0))' "$root/common/subagents.json" >/dev/null
jq -e '.["squad-researcher"] | .model=="sonnet" and .tools==["Read","Grep","Glob","WebFetch","WebSearch"] and .maxTurns==30 and (.description|length>0) and (.prompt|length>0)' "$root/common/subagents.json" >/dev/null
jq -es --slurpfile definitions "$root/common/subagents.json" --arg g "$TEMPLATE_AGENT_HOME/guard" "$HOOK_ARGS_DEF$CLAUDE_ARGS_DEF"'
 all(.[]|select(.name|startswith("demo-"));
  (.name|ltrimstr("demo-")|rtrimstr("-owner")) as $role |
  .custom_args==(if (.model|startswith("claude-")) then claude_args($role; $definitions[0]) else codex_args($g) end))' "$TEST_DB"/agents/*.json >/dev/null
for envfile in "$TEST_DB"/env/agent-demo-*-owner.json; do
 role=${envfile##*/agent-demo-}; role=${role%-owner.json}
 todo=null advisor=null
 case $role in designer|claude-implementer|claude-fixer|claude-principal) todo='"1"' ;; esac
 case $role in claude-implementer|claude-fixer) advisor='"1"' ;; esac
 jq -e --argjson todo "$todo" --argjson advisor "$advisor" '
  .CLAUDE_CODE_ENABLE_TODO_TOOLS==$todo and .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==$advisor and
  .CLAUDE_CODE_SUBAGENT_MODEL==null' "$envfile" >/dev/null
done
echo 'PASS Claude settings: 定義と追加の指示は Claude の役に付き、TODO とアドバイザーは対象の役だけに付く'
printf 'example/project\nexample/second\nexample/third\n' >"$test_dir/expected-repos"
cmp "$test_dir/expected-repos" "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a"
jq -e 'length==3 and .[1].resource_ref.url=="git@github.com:EXAMPLE/SECOND.git" and .[2].resource_ref.url=="https://github.com/example/third"' "$TEST_DB/resources.json" >/dev/null
[[ $(jq -s '[.[]|select(.[0:3]==["project","resource","add"])]|length' "$TEST_DB/calls") == 2 ]]
jq -e '.model=="gpt-6.2-sol" and .max_concurrent_tasks==1' "$TEST_DB/agents/agent-demo-usage-monitor-owner.json" >/dev/null
jq -e '.CLAUDE_CONFIG_DIR!=null and .CLAUDE_CODE_SHELL==null and .CLAUDE_ENV_FILE==null and .DISABLE_AUTOUPDATER=="1" and .CLAUDE_CODE_DISABLE_BACKGROUND_TASKS==null and .CLAUDE_CODE_DISABLE_CRON==null' "$TEST_DB/env/agent-demo-usage-monitor-owner.json" >/dev/null
jq -e --arg env "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh" '.CLAUDE_CODE_SHELL=="/bin/zsh" and .ENABLE_CLAUDEAI_MCP_SERVERS=="false" and .CLAUDE_ENV_FILE==$env and .CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=="1" and .CLAUDE_CODE_DISABLE_CRON=="1" and .DISABLE_AUTOUPDATER=="1"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.CLAUDE_CODE_DISABLE_BACKGROUND_TASKS==null and .CLAUDE_CODE_DISABLE_CRON==null and .DISABLE_AUTOUPDATER==null' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.SQUAD_KIT_GH_DEPENDABOT_MERGE=="1"' "$TEST_DB/env/agent-demo-dependabot-merger-owner.json" >/dev/null
# 手数の上限とコマンドの時間切れの既定は、Claude のモデルの役にだけ付く。両方の構成では、決まった手順の 3 役は Codex なので付かない（300 の値は project-runtimes-test.sh で見る）。
jq -e '.CLAUDE_CODE_MAX_TURNS=="2500" and .BASH_DEFAULT_TIMEOUT_MS=="600000"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
for role in ci-monitor usage-monitor dependabot-merger codex-implementer; do
 jq -e '.CLAUDE_CODE_MAX_TURNS==null and .BASH_DEFAULT_TIMEOUT_MS==null' "$TEST_DB/env/agent-demo-$role-owner.json" >/dev/null
done
echo 'PASS env limits: 手数の上限とコマンドの時間切れの既定は Claude のモデルの役にだけ付き、Codex の役には付かない'
jq -e '.SQUAD_KIT_GH_DEPENDABOT_MERGE==null' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '[.skills[].id]|sort==["handoff-a","verify-a"]' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
for role in security-reviewer performance-reviewer; do
 jq -e '[.skills[].id]|sort==["handoff-a","verify-a"]' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
done
echo 'PASS completion: 成功したエージェント17件とスクワッド1件だけを作成件数に出す'
echo 'PASS project: 初回はホスト準備後に private と停止指示と環境を作り、全 ID と指示検証後に割り当て、最後に公開する'
! jq -es 'any(.[]; .[0:2]==["squad","update"] or .[0:2]==["squad","member"] or .[0]=="autopilot")' "$TEST_DB/calls" >/dev/null
echo 'PASS project: プロジェクトの登録でスクワッドの器を作り、設定の反映を最後に行う'
echo 'PASS project: 新規プロジェクトでは選んだ全件をエージェント作成前の許可ファイルと紐付けに反映する'

jq -es 'all(.[]|select(.name|startswith("demo-")); (.instructions|contains("`example/project`、`example/second`、`example/third`")))' "$TEST_DB"/agents/*.json >/dev/null
for repo in example/project example/second example/third; do
 jq -e --arg repo "$repo" '.description|contains("| `"+$repo+"` | [記入:")' "$TEST_DB/projects/project-a.json" >/dev/null
 jq -e --arg repo "$repo" '.content|split("\n")|index("## `"+$repo+"`")!=null' "$TEST_DB/skills/verify.json" >/dev/null
done
jq -e '.content|split("\n")|map(select(startswith("## `")))|length==3' "$TEST_DB/skills/verify.json" >/dev/null
jq -e '.description|contains("{{")|not' "$TEST_DB/projects/project-a.json" >/dev/null
jq -e '.description|split("\n")|index("## 重要の基準")!=null and any(.[]; startswith("[記入: このプロジェクトで重要なタスクとみなす条件"))' "$TEST_DB/projects/project-a.json" >/dev/null
jq -e '.content|contains("{{")|not' "$TEST_DB/skills/verify.json" >/dev/null
jq -e '.content|contains("[記入: 実際に使うコマンドと実行順]")' "$TEST_DB/skills/verify.json" >/dev/null
for repo in example/project example/second example/third; do
 jq -e --arg repo "$repo" '.content|contains("### コンフリクトを解消したときの検証（"+$repo+"）")' "$TEST_DB/skills/verify.json" >/dev/null
done
jq -e '.content|split("\n")|map(select(startswith("### コンフリクトを解消したときの検証（")))|length==3' "$TEST_DB/skills/verify.json" >/dev/null
jq -e '.content|contains("[記入: 衝突したファイルと PR が変えたファイルから、関わるテストを選ぶ方法とコマンド。")' "$TEST_DB/skills/verify.json" >/dev/null
echo 'PASS project: 全役へ全リポジトリを渡し、説明は各役割の行、検証スキルは各リポジトリの節へ展開する'
# 環境の修復試験の準備には、ここで本体から作った全17役の状態を使う。
mkdir -p "$test_dir/completed"
cp -R "$TEST_DB" "$test_dir/completed/db"
cp -R "$TEMPLATE_AGENT_HOME" "$test_dir/completed/host"

# 現在の ID と育てた説明・スキルを守り、同じ内容は再更新しない。
cp "$TEST_DB/projects/project-a.json" "$test_dir/original-project"
jq '.description="Edited project"' "$TEST_DB/projects/project-a.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/projects/project-a.json"
jq '.content="Edited skill"' "$TEST_DB/skills/verify.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/skills/verify.json"
jq '.+{EXTRA:"keep"}' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"
jq '.[0].resource_ref={url:"git@github.com:EXAMPLE/PROJECT.git",ref:"preserve-branch"} | .[1].resource_ref.url="https://github.com/Example/SECOND.git/" | .+[{id:"directory-a",resource_type:"local_directory",resource_ref:{local_path:"/preserve/path"}}]' "$TEST_DB/resources.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/resources.json"
cp "$TEST_DB/resources.json" "$test_dir/resources-before"
: >"$TEST_DB/calls"
run
! jq -es 'any(.[]; .[1]=="create" or .[1]=="update" or .[0:3]==["agent","env","set"] or .[0:3]==["agent","skills","set"] or .[0:2]==["skill","import"] or .[0:3]==["project","resource","add"])' "$TEST_DB/calls" >/dev/null
jq -e '.description=="Edited project"' "$TEST_DB/projects/project-a.json" >/dev/null
jq -e '.content=="Edited skill"' "$TEST_DB/skills/verify.json" >/dev/null
jq -e '.EXTRA=="keep"' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.instructions=="keep"' "$TEST_DB/agents/other.json" >/dev/null
cmp "$test_dir/resources-before" "$TEST_DB/resources.json"
grep -q "^✔ [^+]*\$" "$test_dir/out"
echo 'PASS project: 再実行は実 ID・説明・プロジェクトのスキル・追加の環境と別人の設定を保ち、同じ内容は書かない'

# 検証スキルの割り当てがない登録済みの状態を流し直すと、2 つの役にだけ割り当て、既存の検証スキルの本文は変えない。
for role in security-reviewer performance-reviewer; do
 jq '.skills=[{id:"handoff-a"}]' "$TEST_DB/agents/agent-demo-$role-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-$role-owner.json"
done
: >"$TEST_DB/calls"
run
for role in security-reviewer performance-reviewer; do
 jq -e '[.skills[].id]|sort==["handoff-a","verify-a"]' "$TEST_DB/agents/agent-demo-$role-owner.json" >/dev/null
done
jq -e '.content=="Edited skill"' "$TEST_DB/skills/verify.json" >/dev/null
jq -es '[.[]|select(.[0:3]==["agent","skills","set"])|.[3]]|sort==["agent-demo-performance-reviewer-owner","agent-demo-security-reviewer-owner"]' "$TEST_DB/calls" >/dev/null
! jq -es 'any(.[]; .[0:2]==["skill","import"] or .[0:2]==["skill","update"])' "$TEST_DB/calls" >/dev/null
echo 'PASS project: 検証スキルの割り当てがない登録の流し直しで、security-reviewer と performance-reviewer にだけ割り当て、既存の検証スキルの本文は変えない'
echo 'PASS custom args: 作成時にモデルと役に合う引数を渡し、同じ内容の再実行では設定を書かない'
echo 'PASS project: HTTPS・SSH・大小文字・末尾の違いは重ねて紐付けず、既存の ref と別種のリソースも保つ'

jq '.custom_args=["--keep","value","--agents={\"personal\":{}}","--enable","shell_snapshot","--enable=shell_snapshot","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","allow_login_shell=true","--config","features.shell_snapshot=true","--config=allow_login_shell=true","--config=features.shell_snapshot=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes=1","--config","project_doc_max_bytes=2","--config=project_doc_max_bytes=3","-c","project_doc_max_bytes_extra=1","-c","hooks.PreToolUse=[]","--config=hooks.Stop=[]","-c","hooks_extra=1"]' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.custom_args=["--claude-extra","--enable=shell_snapshot","--enable","shell_snapshot","-c","features.shell_snapshot=false","--config","allow_login_shell=false","--config=features.shell_snapshot=false","--config=allow_login_shell=false","--other","value","-c","allow_login_shell_other=true",
 "--agents","{\"squad-old\":{}}","--agents={\"squad-other\":{}}","--append-subagent-system-prompt","古い指示","--append-subagent-system-prompt=前の指示","--advisor","old","--advisor=older"]' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_ENABLE_TODO_TOOLS:"1",CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL:"1"}' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
jq '.+{CLAUDE_CODE_DISABLE_ADVISOR_TOOL:"1",CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL:"0"}' "$TEST_DB/env/agent-demo-claude-fixer-owner.json" >"$TEST_DB/new"
mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-claude-fixer-owner.json"
: >"$TEST_DB/calls"
run
jq -e --arg g "$TEMPLATE_AGENT_HOME/guard" "$HOOK_ARGS_DEF"'.custom_args==(["--keep","value","--agents={\"personal\":{}}","--enable","shell_tool","--enable=unified_exec","-c","other=true","-c","features.shell_snapshot_extra=true","-c","project_doc_max_bytes_extra=1","-c","hooks_extra=1"]+codex_args($g))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e --slurpfile definitions "$root/common/subagents.json" "$CLAUDE_ARGS_DEF"'
 .custom_args==(["--claude-extra","--other","value","-c","allow_login_shell_other=true"]+claude_args("orchestrator"; $definitions[0]))' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.CLAUDE_CODE_ENABLE_TODO_TOOLS==null and .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==null' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.CLAUDE_CODE_DISABLE_ADVISOR_TOOL=="1" and .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL=="1"' "$TEST_DB/env/agent-demo-claude-fixer-owner.json" >/dev/null
[[ $(jq -s '[.[]|select(.[0:2]==["agent","update"])]|length' "$TEST_DB/calls") == 2 ]]
jq -e '.mcp_config=={}' "$TEST_DB/agents/agent-demo-orchestrator-owner.json" >/dev/null
jq -e '.mcp_config==null' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
echo 'PASS mcp: Claude の役の MCP の設定は拡張がなければ {} になり、Codex の役は空のまま'
echo 'PASS custom args: 引数だけの不一致でも更新し、両形式の上書きと重複を除き、ほかの引数の順を保つ'
echo 'PASS custom args: shell_snapshot の両形式の --enable を除き、ほかの機能の有効化は順も保つ'
echo 'PASS custom args: Codex のままの役では人の --agents で止まらず、その値を保つ'
echo 'PASS Claude settings: 古いキットの両形式の引数と対象外の役の変数を除き、人の引数とアドバイザーを止める変数は保つ'

agent_file=$TEST_DB/agents/agent-demo-designer-owner.json
cp "$agent_file" "$test_dir/agent-before"
jq '.custom_args=["--keep","value","--agents","{\"squad-old\":{},\"personal\":{}}"]' "$test_dir/agent-before" >"$agent_file"
cp "$agent_file" "$test_dir/agent-with-human-args"
: >"$TEST_DB/calls"
deny
grep -Fq -- '--agents に人の定義があります。' "$test_dir/err"
grep -Fq -- '追加の引数を確認できませんでした: demo-designer-owner' "$test_dir/err"
cmp "$agent_file" "$test_dir/agent-with-human-args"
jq -es 'all(.[]; .[0:2]!=["agent","create"] and .[0:2]!=["agent","update"] and .[0:3]!=["agent","env","set"])' "$TEST_DB/calls" >/dev/null
cp "$test_dir/agent-before" "$agent_file"
echo 'PASS custom args: 人の --agents がある場合は、役の引数と環境を書く前に止まる'
(
 source "$root/lib/project.sh"
 agent_home=$TEMPLATE_AGENT_HOME
 for human_args in '["--agents=[]"]' '["--agents=./private-agents.json"]' '["--agents"]'; do
  if project_desired_args designer claude-opus-5-5 <<<"$human_args" >"$test_dir/args" 2>"$test_dir/args-err"; then
   echo "人の --agents を受け付けました: $human_args" >&2
   exit 1
  fi
  grep -Fq -- '--agents に人の定義があります。' "$test_dir/args-err"
  [[ ! -s $test_dir/args ]]
 done
 if project_desired_args designer gpt-6.2-sol claude-opus-5-5 <<<'["--agents","{\"personal\":{}}"]' >"$test_dir/args" 2>"$test_dir/args-err"; then
  echo 'Claude から Codex への切り替えで人の --agents を受け付けました' >&2
  exit 1
 fi
 grep -Fq -- '--agents に人の定義があります。' "$test_dir/args-err"
)
echo 'PASS custom args: オブジェクト以外、JSON でない値、値なしの --agents を拒み、Claude からの切り替えでも人の定義を検出する'

jq '.model="old" | .instructions="old"' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/agents/agent-demo-codex-implementer-owner.json"
jq '.ZDOTDIR="old" | .CLAUDE_ENV_FILE="old"' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-codex-implementer-owner.json"
jq '.CLAUDE_ENV_FILE="old" | .EXTRA="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"; mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
run
jq -e '.model=="gpt-6.2-sol" and (.instructions|contains("このプロジェクトの値"))' "$TEST_DB/agents/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e '.EXTRA=="keep" and (.ZDOTDIR|endswith("/project-a")) and .CLAUDE_ENV_FILE==null' "$TEST_DB/env/agent-demo-codex-implementer-owner.json" >/dev/null
jq -e --arg env "$TEMPLATE_AGENT_HOME/template/shell/project-a/env.sh" '.EXTRA=="keep" and .CLAUDE_ENV_FILE==$env' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
echo 'PASS project: 既存のエージェントの本指示・モデル・環境を ID を変えずに合わせる'
echo 'PASS Claude env: 古い CLAUDE_ENV_FILE を Claude では修復し、Codex では除き、追加の環境を保つ'

# 流し直す前の値が、キットの値より大きい正の整数なら残す。小さい値、0、数でない値、空はキットの値にする。
for case in 3000:700000 2500:600000 100:10 0:abc 1.5:-5 0010:'' ' 3000':'3000 '; do
 turns=${case%%:*} timeout=${case#*:}
 jq --arg turns "$turns" --arg timeout "$timeout" '.CLAUDE_CODE_MAX_TURNS=$turns | .BASH_DEFAULT_TIMEOUT_MS=$timeout | .EXTRA="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
 mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
 run
 want_turns=2500 want_timeout=600000
 if [[ $turns =~ ^[0-9]+$ ]] && ((10#$turns > 2500)); then want_turns=$turns; fi
 if [[ $timeout =~ ^[0-9]+$ ]] && ((10#$timeout > 600000)); then want_timeout=$timeout; fi
 jq -e --arg turns "$want_turns" --arg timeout "$want_timeout" '.EXTRA=="keep" and .CLAUDE_CODE_MAX_TURNS==$turns and .BASH_DEFAULT_TIMEOUT_MS==$timeout' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
done
echo 'PASS env limits: 流し直す前の値がキットの値より大きい正の整数なら残し、小さい値・数でない値はキットの値にする'

TEST_REPOSITORIES='[{"url":"https://github.com/example/project","repository":"example/project"}]' run
[[ $(cat "$TEMPLATE_AGENT_HOME/allowed-repos.d/project-a") == example/project ]]
grep -qx '許すリポジトリから外しました: example/second' "$test_dir/err"
grep -qx '許すリポジトリから外しました: example/third' "$test_dir/err"
cmp "$test_dir/resources-before" "$TEST_DB/resources.json"
! jq -es 'any(.[]; .[0:3]==["project","resource","remove"])' "$TEST_DB/calls" >/dev/null
echo 'PASS project: 選択を一つに減らすと外した全件を許可から消して表示し、過去の紐付けは消さない'
