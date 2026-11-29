#!/usr/bin/env bash
# ZIP のルートから bash tests/project-create-test.sh で実行する。
# 新規プロジェクトの登録と、作成する役・許可・リポジトリの状態を確認する。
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
jq -es --arg g "$TEMPLATE_AGENT_HOME/guard" "$HOOK_ARGS_DEF$CLAUDE_ARGS_DEF"'
 all(.[]|select(.name|startswith("demo-"));
  .custom_args==(if (.model|startswith("claude-")) then claude_args else codex_args($g) end))' "$TEST_DB"/agents/*.json >/dev/null
jq -es 'all(.[]; .CLAUDE_CODE_ENABLE_TODO_TOOLS==null and
 .CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL==null and
 .CLAUDE_CODE_SUBAGENT_MODEL==null)' "$TEST_DB"/env/agent-demo-*-owner.json >/dev/null
echo 'PASS Claude settings: 追加の指示は Claude の役に付き、試しで外した変数は付かない'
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
