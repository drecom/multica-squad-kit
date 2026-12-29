#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

export TEST_COMPLETE=yes TEST_ROLE_COUNT=14
export TEST_REPOSITORIES='[{"url":"https://github.com/example/project","repository":"example/project"}]'
for selected in claude codex; do
 export TEST_RUNTIMES="[\"$selected\"]"
 reset_db
 run
 python3 - "$TEST_DB" "$TEMPLATE_AGENT_HOME" "$test_dir/out" "$selected" <<'PY'
import json
import os
import sys
from pathlib import Path

db, home, output = map(Path, sys.argv[1:4])
selected = sys.argv[4]
agents = {p.stem.removeprefix('agent-demo-').removesuffix('-owner'): json.loads(p.read_text())
          for p in (db / 'agents').glob('agent-demo-*.json')}
roles = set('orchestrator designer qa ci-monitor usage-monitor dependabot-merger'.split())
roles |= {selected + suffix for suffix in ('-planner', '-implementer', '-fixer', '-principal', '-code-reviewer', '-ux-reviewer', '-security-reviewer', '-performance-reviewer')}
assert set(agents) == roles
monitors = {'ci-monitor', 'usage-monitor', 'dependabot-merger'}
medium = {'qa', selected + '-ux-reviewer', selected + '-performance-reviewer'}
for role, agent in agents.items():
    model = 'gpt-6.2-sol'
    if selected == 'claude':
        model = 'claude-sonnet-5-6'
    if role.endswith('-planner') or role.endswith('-principal'):
        model = 'claude-fable-5-2' if selected == 'claude' else 'gpt-6.3-astra'
    if role == 'designer':
        model = 'claude-opus-5-6' if selected == 'claude' else 'gpt-6.2-sol'
    if role in {'ci-monitor', 'usage-monitor'}:
        model = 'claude-haiku-5-5' if selected == 'claude' else 'gpt-6-luna'
    assert agent['model'] == model and agent['runtime_id'] == 'runtime-' + selected, role
    claude_medium = selected == 'claude' and role in {'orchestrator', 'claude-fixer'}
    assert agent['thinking_level'] == ('low' if role in {'ci-monitor', 'usage-monitor'} else 'medium' if role in medium or claude_medium else 'xhigh' if role.endswith('-principal') else 'high'), role
    assert agent['max_concurrent_tasks'] == (1 if role in monitors else 6), role
    assert agent['permission_mode'] == 'public_to'
    assert agent['invocation_targets'] == [{'target_type': 'workspace'}]
    assert agent['instructions'] and '{{' not in agent['instructions'] and '<!-- IF' not in agent['instructions']
    env = json.loads((db / 'env' / (agent['id'] + '.json')).read_text())
    assert env['SQUAD_KIT_ALLOWED_REPOS'] == str(home / 'allowed-repos.d/project-a')
    guard = home / 'guard'
    assert env['GH_CONFIG_DIR'] == str(guard / 'gh-empty') and env['SQUAD_KIT_GH_CONFIG_DIR'] == os.environ['GH_CONFIG_DIR'], role
    assert env['GIT_CONFIG_COUNT'] == '6'
    assert [(env['GIT_CONFIG_KEY_%d' % n], env['GIT_CONFIG_VALUE_%d' % n]) for n in range(6)] == [
        ('core.hooksPath', str(home / 'git-hooks')),
        ('credential.helper', ''),
        ('credential.https://github.com.helper', ''),
        ('credential.https://github.com.helper', '!' + "'" + str(guard / 'git-credential') + "'"),
        ('credential.https://github.com.useHttpPath', 'true'),
        ('core.sshCommand', "'" + str(guard / 'git-ssh') + "'")], role
    hook_args = [a for a in agent['custom_args'] if a.startswith('hooks.')]
    if selected == 'codex':
        assert hook_args == [
            'hooks.PreToolUse=[{matcher="^(Bash|shell|exec_command|local_shell)$",hooks=[{type="command",command=' + json.dumps("'" + str(guard / 'pre-tool-use') + "'") + '}]}]',
            'hooks.Stop=[{hooks=[{type="command",command=' + json.dumps("'" + str(guard / 'stop') + "'") + '}]}]'], role
    else:
        args = agent['custom_args']
        assert args[0] == '--append-subagent-system-prompt' and args[1], role
        assert len(args) == 2 and hook_args == [], role
    assert agent['mcp_config'] == ({} if selected == 'claude' else None), role
    claude_env = {key: value for key, value in env.items() if key.startswith('CLAUDE_')}
    if selected == 'claude':
        expected_env = {'CLAUDE_CONFIG_DIR': str(home / 'claude'),
                        'CLAUDE_CODE_SHELL': '/bin/zsh',
                        'CLAUDE_CODE_AUTO_COMPACT_WINDOW': '150000',
                        'CLAUDE_ENV_FILE': str(home / 'template/shell/project-a/env.sh'),
                        'CLAUDE_CODE_DISABLE_BACKGROUND_TASKS': '1',
                        'CLAUDE_CODE_DISABLE_CRON': '1',
                        'CLAUDE_CODE_MAX_TURNS': '300' if role in ('ci-monitor', 'usage-monitor', 'dependabot-merger') else '2500'}
        assert claude_env == expected_env, role
        assert env['DISABLE_AUTOUPDATER'] == '1', role
        assert env['BASH_DEFAULT_TIMEOUT_MS'] == '600000', role
        assert env['ENABLE_CLAUDEAI_MCP_SERVERS'] == 'false'
        assert env['CLAUDE_ENV_FILE'] == env['BASH_ENV']
    else:
        assert claude_env == {} and 'ENABLE_CLAUDEAI_MCP_SERVERS' not in env and 'DISABLE_AUTOUPDATER' not in env and 'BASH_DEFAULT_TIMEOUT_MS' not in env, role
    assert ('SQUAD_KIT_GH_DEPENDABOT_MERGE' in env) == (role == 'dependabot-merger')
    assert bool(agent['skills']) == (role not in monitors), role
print(f'PASS project runtimes first: {selected} だけのロールの組・モデル・runtime_id・環境を初回登録する')

squad = json.loads((db / 'squad.json').read_text())
roster = json.loads((db / 'roster.json').read_text())
assert squad['leader_id'] == agents['orchestrator']['id']
assert {m['member_id'] for m in roster} == {a['id'] for r, a in agents.items() if r not in monitors} | {'actor'}
assert len(roster) == len(roles) - 2
planner_roles = [m['role'] for m in roster if m['member_id'] == agents[selected + '-planner']['id']]
assert planner_roles == ['要件定義とタスク分割。新しい要望は最初にここへ回す']
assert not {'demo-planner-owner', 'demo-' + ('codex' if selected == 'claude' else 'claude') + '-planner-owner'} & {a['name'] for a in agents.values()}
pilots = json.loads((db / 'autopilots.json').read_text())
assert len(pilots) == 3
assert {p['assignee_id'] for p in pilots} == {agents[r]['id'] for r in (selected + '-security-reviewer', 'usage-monitor', 'dependabot-merger')}
for pilot in pilots:
    triggers = json.loads((db / ('triggers-' + pilot['id'] + '.json')).read_text())
    assert len(triggers) == 1 and triggers[0]['kind'] == 'schedule'
print(f'PASS project runtimes first: {selected} だけのロールの一覧の組と数・オートパイロットの組を登録する')

display = output.read_text()
assert display.count('\n  ✔ ') == 6 + len(roles) + 1 + len(pilots) + 1
assert '\n  ! ' not in display and '記録なし' not in display
assert '+14 エージェント  +1 スクワッド  +3 オートパイロット' in display
assert ('CLAUDE_CONFIG_DIR=' in display) == (selected == 'claude')
assert ('CODEX_HOME=' in display) == (selected == 'codex')
print(f'PASS project runtimes first: {selected} だけの完了の ✔ の行数とログインの案内を表示する')
PY
done
unset TEST_RUNTIMES
export TEST_ROLE_COUNT=24
reset_db
run
python3 - "$TEST_DB" "$test_dir/out" <<'PY'
import json
import sys
from pathlib import Path

db, output = map(Path, sys.argv[1:3])
agents = {p.stem.removeprefix('agent-demo-').removesuffix('-owner'): json.loads(p.read_text())
          for p in (db / 'agents').glob('agent-demo-*.json')}
assert len(agents) == 24
for role, model, thinking, runtime in (('codex-designer', 'gpt-6.2-sol', 'high', 'codex'),
                                       ('codex-qa', 'gpt-6.2-sol', 'medium', 'codex'),
                                       ('designer', 'claude-opus-5-6', 'high', 'claude'),
                                       ('qa', 'claude-sonnet-5-6', 'medium', 'claude')):
    agent = agents[role]
    assert agent['name'] == 'demo-' + role + '-owner', role
    assert (agent['model'], agent['thinking_level'], agent['runtime_id'], agent['max_concurrent_tasks']) == (model, thinking, 'runtime-' + runtime, 6), role
    assert agent['skills'], role
roster = {m['member_id'] for m in json.loads((db / 'roster.json').read_text())}
assert {agents[r]['id'] for r in ('designer', 'codex-designer', 'qa', 'codex-qa')} <= roster
assert '+24 エージェント  +1 スクワッド  +3 オートパイロット' in output.read_text()
print('PASS project runtimes first: 両方の初回登録は codex-designer と codex-qa を決まったモデルで登録し、designer と qa は Claude の側になる')
PY
