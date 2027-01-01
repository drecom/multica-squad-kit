#!/usr/bin/env bash
runtime_part=${runtime_part:-all}
unset BASH_ENV ZDOTDIR SQUAD_KIT_ALLOWED_REPOS
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/setup-runtimes.XXXXXX")
export GH_CONFIG_DIR="$test_dir/human-gh"
mkdir -p "$GH_CONFIG_DIR"
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
scenario_dir=$test_dir
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$scenario_dir/out" "$scenario_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/package" "$test_dir/tools"
cp "$root/setup.sh" "$root/VERSION" "$test_dir/package/"
cp -R "$root/lib" "$root/common" "$root/skeleton" "$test_dir/package/"
mkdir -p "$test_dir/package/tests/fixtures/cli"
cp "$root/tests/fixtures/cli/VERSION" "$test_dir/package/tests/fixtures/cli/"
python=$(command -v python3)
for tool in awk basename bash cat chmod cmp cp cut date dirname env find git grep head ln mkdir mktemp mv python3 readlink rm sed seq shasum sleep sort stat tail tr unzip zip; do
 ln -s "$(command -v "$tool")" "$test_dir/tools/$tool"
done
source "$root/tests/arg-limit-lib.sh"
install_arg_limit_jq "$test_dir/tools" "$test_dir/rejected-calls"
if [[ $runtime_part == main ]]; then
 echo 'PASS setup runtimes: jq の包みは、131,072 バイトの引数と環境変数で 126 を返し、それより小さい値を通す'
fi
(
 cd "$test_dir/package"
 manifest_files=()
 while IFS= read -r file; do manifest_files+=("$file"); done < <(find . -type f | LC_ALL=C sort)
 shasum -a 256 "${manifest_files[@]}"
) >"$test_dir/package-manifest"
cp "$test_dir/package-manifest" "$test_dir/package/MANIFEST"

for selected in $runtime_selections; do
 scenario_dir="$test_dir/$selected"
 mkdir -p "$scenario_dir/bin"
 : >"$scenario_dir/out"; : >"$scenario_dir/err"
 case $selected in claude) runtime_words=claude; choice=2 ;; codex) runtime_words=codex; choice=3 ;; both) runtime_words='claude codex'; choice=1 ;; esac
 "$python" - "$scenario_dir" "$runtime_words" <<'PY'
import json
import sys
from pathlib import Path
scenario, runtimes = Path(sys.argv[1]), sys.argv[2].split()
db = dict(runtimes=runtimes, running=False, projects=[], resources=[], labels=[],
          skills=[], agents=[], envs={}, squads=[], roster=[], autopilots=[],
          triggers={}, issues=[])
(scenario / 'db.json').write_text(json.dumps(db))
PY
 printf '#!/bin/bash\nexec %q %q %q "$@"\n' "$python" "$root/tests/setup-runtime-cli.py" "$scenario_dir" >"$scenario_dir/bin/multica"
 printf '#!/bin/bash\nexec /bin/cat %q\n' "$scenario_dir/process-env" >"$scenario_dir/bin/ps"
 printf '#!/bin/bash\necho Darwin\n' >"$scenario_dir/bin/uname"
 {
  printf '#!/bin/bash\n'
  printf 'scenario_dir=%q\nversion_file=%q\n' "$scenario_dir" "$test_dir/package/VERSION"
  cat <<'STUB'
if [[ $* == 'api repos/drecom/multica-squad-kit/releases/latest --jq .tag_name' ]]; then
 printf '%s\n' "${TEST_LATEST_TAG-$(cat "$version_file")}"
 exit 0
fi
if [[ ${1:-} == api && ${2:-} == repos/* ]]; then
 printf '%s\n' "$*" >>"$scenario_dir/gh-repos-calls"
 exit 1
fi
STUB
  printf 'exec /bin/bash %q "$@"\n' "$root/tests/guard-backend.sh"
 } >"$scenario_dir/bin/gh"
 for runtime in $runtime_words; do
  {
   printf '#!/bin/bash\nset -euo pipefail\nscenario_dir=%q\n' "$scenario_dir"
   printf 'fixture_root=%q\n' "$root"
   printf 'printf "%%s\\n" "%s $*" >>"$scenario_dir/runtime-calls"\n' "$runtime"
   if [[ $runtime == claude ]]; then
    cat <<'STUB'
case "$*" in
'--version') echo '2.1.354 (Claude Code)' ;;
'auth status') [[ $CLAUDE_CONFIG_DIR == "$scenario_dir/host/claude" ]]; echo '{"loggedIn":true}' ;;
'auth status --json') [[ $CLAUDE_CONFIG_DIR == "$scenario_dir/host/claude" ]]; echo '{"loggedIn":true}' ;;
'-p /usage --output-format stream-json --verbose')
 now=$(date '+%s')
 printf '{"slots":[{"kind":"weekly_all","percent":%s,"epoch":%s}]}\n' \
  "${TEST_USAGE_PERCENT:-0}" "$((now + 86400))" >"$scenario_dir/claude.json"
 python3 "$fixture_root/tests/usage-fixture.py" claude-usage "$scenario_dir/claude.json" ;;
*) echo 'Unexpected Claude invocation' >&2; exit 90 ;;
esac
STUB
   else
    cat <<'STUB'
case "$*" in
'app-server --listen stdio:// -c '*) exec python3 "$fixture_root/tests/codex-hooks-stub.py" "$scenario_dir" "$@" ;;
'app-server --strict-config --listen stdio://') [[ $CODEX_HOME == "$scenario_dir/host/codex" ]] ;;
'login status') [[ $CODEX_HOME == "$scenario_dir/host/codex" ]] ;;
'--version') jq -r '.versions.codex' "$fixture_root/tests/fixtures/cli/USAGE-CAPTURE.json" ;;
app-server)
 for _ in 1 2 3; do IFS= read -r request; done
 printf '{"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":%s,"resetsAt":0},"secondary":null}}}}\n' "${TEST_USAGE_PERCENT:-0}" >"$scenario_dir/codex.jsonl"
 python3 "$fixture_root/tests/usage-fixture.py" codex-rate-limits "$scenario_dir/codex.jsonl"
 cat >/dev/null ;;
*) echo 'Unexpected Codex invocation' >&2; exit 90 ;;
esac
STUB
   fi
  } >"$scenario_dir/bin/$runtime"
 done
 chmod +x "$scenario_dir/bin/"*
 export PATH="$scenario_dir/bin:$test_dir/tools"
 export TEMPLATE_STATE_ROOT="$scenario_dir/answers" TEMPLATE_AGENT_HOME="$scenario_dir/host" TEMPLATE_DAEMON_ID_FILE="$scenario_dir/daemon.id"
 unset MULTICA_SERVER_URL MULTICA_WORKSPACE_ID USAGE_CHECK_RUNTIMES
 printf '\n1\nRuntime test\ndemo\n1\nowner\n1\n%s\n\nyes\n' "$choice" >"$scenario_dir/input"
 if [[ $runtime_part == issues ]]; then
  printf '%s\n' 'スクワッドの動きを試す' >"$scenario_dir/fail-issue"
  if /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"; then exit 1; fi
  assert_no_rejected_calls
  grep -q '^✔ ' "$scenario_dir/out"
  grep -qF '  ✖ スクワッドの動きを試す  タスクを作れませんでした。' "$scenario_dir/out"
  jq -e '. as $db | .issues | length==3 and
   any(.[]; .metadata.squad_kit_task=="verify-draft" and .metadata.repository=="example/project" and
    .assignee_id==$db.squads[0].id and .status=="backlog")' "$scenario_dir/db.json" >/dev/null
  rm "$scenario_dir/fail-issue"
 else
 /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
 assert_no_rejected_calls
 grep -q '^✔ ' "$scenario_dir/out"
 "$python" - "$scenario_dir" <<'PY'
import json
import os
import re
import sys
from pathlib import Path

scenario = Path(sys.argv[1])
db = json.loads((scenario / 'db.json').read_text())
answers = json.loads((scenario / 'answers/ws-a/demo.json').read_text())
runtimes = db['runtimes']
assert answers['schema'] == 1 and answers['runtimes'] == runtimes
assert answers['excluded_roles'] == []
roles = set('orchestrator claude-planner codex-planner designer qa claude-implementer claude-fixer codex-implementer codex-fixer claude-principal codex-principal claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer ci-monitor usage-monitor dependabot-merger'.split())
for runtime in ('claude', 'codex'):
    if runtime not in runtimes:
        roles -= {runtime + '-planner', runtime + '-implementer', runtime + '-fixer', runtime + '-principal'} | {runtime + '-' + v + '-reviewer' for v in ('code', 'ux', 'security', 'performance')}
if len(runtimes) == 2:
    roles |= {'codex-designer', 'codex-qa'}
agents = {a['name'].removeprefix('demo-').removesuffix('-owner'): a for a in db['agents']}
assert set(agents) == roles
monitors = {'ci-monitor', 'usage-monitor', 'dependabot-merger'}
claude_roles = {'orchestrator', 'claude-planner', 'designer', 'qa', 'claude-implementer', 'claude-fixer', 'claude-principal', 'claude-code-reviewer', 'claude-ux-reviewer', 'claude-security-reviewer', 'claude-performance-reviewer'}
medium = {'qa', 'codex-qa', 'claude-ux-reviewer', 'codex-ux-reviewer', 'claude-performance-reviewer', 'codex-performance-reviewer'}
for role, agent in agents.items():
    provider = runtimes[0] if len(runtimes) == 1 else ('claude' if role in claude_roles else 'codex')
    model = 'gpt-6.2-sol'
    if provider == 'claude':
        model = 'claude-sonnet-5-6'
    if role.endswith('-planner') or role.endswith('-principal'):
        model = 'claude-fable-5-2' if provider == 'claude' else 'gpt-6.3-astra'
    if role == 'designer':
        model = 'claude-opus-5-6' if provider == 'claude' else 'gpt-6.2-sol'
    if role in {'ci-monitor', 'usage-monitor'}:
        model = 'claude-haiku-5-5' if provider == 'claude' else 'gpt-6-luna'
    assert agent['model'] == model and agent['runtime_id'] == 'runtime-' + provider, role
    claude_medium = provider == 'claude' and role in {'orchestrator', 'claude-fixer'}
    assert agent['thinking_level'] == ('low' if role in {'ci-monitor', 'usage-monitor'} else 'medium' if role in medium or claude_medium else 'xhigh' if role.endswith('-principal') else 'high'), role
    assert agent['max_concurrent_tasks'] == (1 if role in monitors else 6), role
    assert agent['permission_mode'] == 'public_to'
    assert agent['invocation_targets'] == [{'target_type': 'workspace'}]
    assert agent['instructions'] and '{{' not in agent['instructions'] and '<!-- IF' not in agent['instructions']
    env = db['envs'][agent['id']]
    assert env['SQUAD_KIT_ALLOWED_REPOS'] == str(scenario / 'host/allowed-repos.d/projects-1')
    guard = (scenario / 'host') / 'guard'
    assert env['GH_CONFIG_DIR'] == str(guard / 'gh-empty') and env['SQUAD_KIT_GH_CONFIG_DIR'] == os.environ['GH_CONFIG_DIR'], role
    assert env['GIT_CONFIG_COUNT'] == '6'
    assert [(env['GIT_CONFIG_KEY_%d' % n], env['GIT_CONFIG_VALUE_%d' % n]) for n in range(6)] == [
        ('core.hooksPath', str((scenario / 'host') / 'git-hooks')),
        ('credential.helper', ''),
        ('credential.https://github.com.helper', ''),
        ('credential.https://github.com.helper', '!' + "'" + str(guard / 'git-credential') + "'"),
        ('credential.https://github.com.useHttpPath', 'true'),
        ('core.sshCommand', "'" + str(guard / 'git-ssh') + "'")], role
    needs_claude = provider == 'claude' or (role == 'usage-monitor' and 'claude' in runtimes)
    assert ('CLAUDE_CONFIG_DIR' in env) == needs_claude, role
    assert ('CLAUDE_CODE_SHELL' in env) == (provider == 'claude'), role
    if provider == 'claude':
        assert env['CLAUDE_ENV_FILE'] == env['BASH_ENV'] == str(scenario / 'host/template/shell/projects-1/env.sh'), role
    else:
        assert 'CLAUDE_ENV_FILE' not in env, role
    assert ('SQUAD_KIT_GH_DEPENDABOT_MERGE' in env) == (role == 'dependabot-merger')
    assert bool(agent['skills']) == (role not in monitors), role
assert db['squads'][0]['leader_id'] == agents['orchestrator']['id']
assert {m['member_id'] for m in db['roster']} == {a['id'] for r, a in agents.items() if r not in monitors} | {'member-a'}
assert len(db['roster']) == len(roles) - 2
assert len(db['autopilots']) == 3
assert {a['assignee_id'] for a in db['autopilots']} == {agents[r]['id'] for r in ('codex-security-reviewer' if 'codex' in runtimes else 'claude-security-reviewer', 'usage-monitor', 'dependabot-merger')}
for pilot in db['autopilots']:
    kinds = sorted(t['kind'] for t in db['triggers'][pilot['id']])
    assert kinds == ['schedule']
assert not (scenario / 'gh-repos-calls').exists()
display = (scenario / 'out').read_text()
assert display.count('\n  ✔ ') == 6 + len(roles) + 1 + len(db['autopilots']) + len(runtimes)
assert '\n  ! ' not in display and '記録なし' not in display
assert display.index('\n  ✔ ') < display.index('\n  + ')
issues = {i['metadata']['squad_kit_task']: i for i in db['issues']}
assert set(issues) == {'repository-rules', 'verify-draft', 'project-instructions', 'squad-trial'}
for kind, issue in issues.items():
    squad_task = kind in ('repository-rules', 'verify-draft')
    assert issue['project_id'] == db['projects'][0]['id']
    assert issue['assignee_id'] == (db['squads'][0]['id'] if squad_task else 'member-a')
    assert issue['status'] == ('backlog' if squad_task else 'todo')
    assert issue['labels'] and '/manual.md#' in issue['description']
calls = [json.loads(line) for line in (scenario / 'calls.jsonl').read_text().splitlines()]
first_issue = next(n for n, call in enumerate(calls) if call[:2] == ['issue', 'create'])
last_registration = max(n for n, call in enumerate(calls) if call[:2] == ['agent', 'update'] or call[:2] == ['autopilot', 'trigger-add'])
assert first_issue > last_registration
assert (scenario / 'out').read_text().count('\n  + ') == 4
assert '✖' not in (scenario / 'out').read_text()
pilot = next(a for a in db['autopilots'] if a['assignee_id'] == agents['usage-monitor']['id'])
value = re.search(r'USAGE_CHECK_RUNTIMES に "([^"]+)"', pilot['description'])[1]
assert value == ' '.join(runtimes)
(scenario / 'usage-runtimes').write_text(value)
assert (scenario / 'host/codex/config.toml').exists() == ('codex' in runtimes)
assert (scenario / 'host/allowed-repos.d/projects-1').read_text() == 'example/project\n'
calls = (scenario / 'runtime-calls').read_text().splitlines()
hook_reads = [call for call in calls if call.startswith('codex app-server --listen stdio:// -c ')]
assert len(hook_reads) == (1 if 'codex' in runtimes else 0), calls
calls = [call for call in calls if call not in hook_reads]
version_reads = [call for call in calls if call == 'claude --version']
assert bool(version_reads) == ('claude' in runtimes), calls
calls = [call for call in calls if call != 'claude --version']
expected = [r + (' auth status' if r == 'claude' else ' login status') for r in runtimes] + (['codex app-server --strict-config --listen stdio://'] if 'codex' in runtimes else [])
assert calls == expected, calls
(scenario / 'first-db.json').write_text(json.dumps(db))
PY
 fi
 if [[ $selected == both && $runtime_part != issues ]]; then
  jq 'del(.runtimes)' "$TEMPLATE_STATE_ROOT/ws-a/demo.json" >"$scenario_dir/old-answer"
  mv "$scenario_dir/old-answer" "$TEMPLATE_STATE_ROOT/ws-a/demo.json"
 fi
 : >"$scenario_dir/calls.jsonl"
 printf '\n1\n1\ndemo\n1\nowner\n1\n\n\nyes\n' >"$scenario_dir/input"
 if [[ $runtime_part == host-order ]]; then
  check_setup_order
  continue
 fi
 if [[ $runtime_part == skill-denied ]]; then
  cp "$scenario_dir/input" "$scenario_dir/input-existing"
  printf '\n1\nRuntime test\ndemo\n1\nowner\n1\n%s\n\nyes\n' "$choice" >"$scenario_dir/input-new"
  jq -c .projects "$scenario_dir/db.json" >"$scenario_dir/projects.json"
  jq '.projects=[] | .issues=[] | .members=[{user_id:"member-a",name:"Owner",role:"member"},{user_id:"admin-b",name:"Admin",role:"admin"}]' "$scenario_dir/db.json" >"$scenario_dir/new"
  mv "$scenario_dir/new" "$scenario_dir/db.json"
  new_version=v99.0.0
  printf '%s\n' "$new_version" >"$test_dir/package/VERSION"
  (
   cd "$test_dir/package"
   rm MANIFEST
   manifest_files=()
   while IFS= read -r file; do manifest_files+=("$file"); done < <(find . -type f | LC_ALL=C sort)
   shasum -a 256 "${manifest_files[@]}" >"$test_dir/new-manifest"
  )
  cp "$test_dir/new-manifest" "$test_dir/package/MANIFEST"
  : >"$scenario_dir/deny-skill-create"
  snapshot_host() { (cd "$scenario_dir" && while IFS= read -r file; do shasum -a 256 "$file"; done < <(find host -type f | LC_ALL=C sort)); }
  snapshot_db() { jq -S 'del(.issues)' "$scenario_dir/db.json"; }
  snapshot_host >"$scenario_dir/host-before"
  snapshot_db >"$scenario_dir/db-before"
  : >"$scenario_dir/calls.jsonl"
  if /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input-new" >"$scenario_dir/out" 2>"$scenario_dir/err"; then exit 1; fi
  assert_no_rejected_calls
  snapshot_host | cmp - "$scenario_dir/host-before"
  snapshot_db | cmp - "$scenario_dir/db-before"
  grep -qF '共通スキルのバージョンを作る権限がありません' "$scenario_dir/err"
  grep -qF '何も変更していません' "$scenario_dir/err"
  grep -qF "共通スキルのバージョン $new_version を置く" "$scenario_dir/err"
  jq -es --arg v "$new_version" 'all(.[]; (.[0:3]!=["skill","files","upsert"]) and (.[0:2]!=["skill","update"]) and (.[0:3]!=["agent","skills","set"]) and (.[0:2]!=["project","create"]) and (.[0:2]!=["agent","create"]) and (.[0:2]!=["agent","update"])) and
   ([.[] | select(.[0:2]==["issue","create"])] | length==1 and all(.[]; index("--project")==null)) and
   ([.[] | select(.[0:2]==["issue","list"])] | length>=1 and all(.[]; index("--project")==null))' "$scenario_dir/calls.jsonl" >/dev/null
  jq -e '[.labels[] | select(.name=="運用")] | length==1' "$scenario_dir/db.json" >/dev/null
  jq -e --arg v "$new_version" '.issues | length==1 and .[0].metadata.squad_kit_task=="handoff-skill-place" and .[0].metadata.squad_skill_place==$v and
   .[0].project_id==null and .[0].assignee_id=="admin-b" and .[0].status=="todo" and (.[0].labels|length)==1 and
   (.[0].description|contains($v) and contains("--skill-only") and contains("releases/latest/download/install.sh"))' "$scenario_dir/db.json" >/dev/null
  jq --slurpfile projects "$scenario_dir/projects.json" '.projects=$projects[0]' "$scenario_dir/db.json" >"$scenario_dir/new"
  mv "$scenario_dir/new" "$scenario_dir/db.json"
  snapshot_db >"$scenario_dir/db-before"
  : >"$scenario_dir/calls.jsonl"
  if /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input-existing" >"$scenario_dir/out" 2>"$scenario_dir/err"; then exit 1; fi
  assert_no_rejected_calls
  snapshot_host | cmp - "$scenario_dir/host-before"
  snapshot_db | cmp - "$scenario_dir/db-before"
  jq -e '.issues|length==1' "$scenario_dir/db.json" >/dev/null
  if jq -es 'any(.[]; .[0:2]==["issue","create"] or .[0:2]==["project","create"] or .[0:2]==["skill","update"] or .[0:3]==["agent","skills","set"])' "$scenario_dir/calls.jsonl" >/dev/null; then exit 1; fi
  grep -qF '共通スキルのバージョン '"$new_version"' を置く' "$scenario_dir/err"
  jq '.issues=[]' "$scenario_dir/db.json" >"$scenario_dir/new"
  mv "$scenario_dir/new" "$scenario_dir/db.json"
  : >"$scenario_dir/calls.jsonl"
  if /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input-existing" >"$scenario_dir/out" 2>"$scenario_dir/err"; then exit 1; fi
  assert_no_rejected_calls
  jq -e '.issues | length==1 and .[0].project_id=="projects-1" and .[0].assignee_id=="admin-b"' "$scenario_dir/db.json" >/dev/null
  snapshot_host | cmp - "$scenario_dir/host-before"
  snapshot_db | cmp - "$scenario_dir/db-before"
  echo "PASS setup skill denied: $selected はスキルを作る権限がないと何も変えずに止まり、管理者へのタスクをバージョンごとに 1 件だけ作る"
  continue
 fi
 if [[ $runtime_part == skill-only ]]; then
  printf '1\n' >"$scenario_dir/input-skill-only"
  new_version=v99.0.0
  printf '%s\n' "$new_version" >"$test_dir/package/VERSION"
  (
   cd "$test_dir/package"
   rm MANIFEST
   manifest_files=()
   while IFS= read -r file; do manifest_files+=("$file"); done < <(find . -type f | LC_ALL=C sort)
   shasum -a 256 "${manifest_files[@]}" >"$test_dir/new-manifest"
  )
  cp "$test_dir/new-manifest" "$test_dir/package/MANIFEST"
  snapshot_host() { (cd "$scenario_dir" && while IFS= read -r file; do shasum -a 256 "$file"; done < <(find host -type f | LC_ALL=C sort)); }
  snapshot_db() { jq -S 'del(.skills)' "$scenario_dir/db.json"; }
  snapshot_host >"$scenario_dir/host-before"
  snapshot_db >"$scenario_dir/db-before"
  record_before=$(cat "$scenario_dir/host/bin/kit-version")
  : >"$scenario_dir/calls.jsonl"
  /bin/bash "$test_dir/package/setup.sh" --skill-only <"$scenario_dir/input-skill-only" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  snapshot_host >"$scenario_dir/host-after"
  snapshot_db >"$scenario_dir/db-after"
  cmp "$scenario_dir/host-before" "$scenario_dir/host-after"
  cmp "$scenario_dir/db-before" "$scenario_dir/db-after"
  [[ $(cat "$scenario_dir/host/bin/kit-version") == "$record_before" ]]
  jq -e 'any(.skills[]; .name=="squad-handoff-v99-0-0")' "$scenario_dir/db.json" >/dev/null
  jq -es 'any(.[]; .[0:2]==["skill","create"]) and all(.[]; (.[0:2]==["skill","create"] or .[0:2]==["skill","update"] or .[0:3]==["skill","files","upsert"]) or (.[0:2]|IN(["config","show"],["auth","status"],["workspace","list"],["skill","list"],["skill","get"])))' "$scenario_dir/calls.jsonl" >/dev/null
  grep -qF 'squad-handoff-v99-0-0' "$scenario_dir/err"
  grep -qF 'セットアップを再実行' "$scenario_dir/err"
  : >"$scenario_dir/calls.jsonl"
  /bin/bash "$test_dir/package/setup.sh" --skill-only <"$scenario_dir/input-skill-only" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  cmp "$scenario_dir/host-before" <(snapshot_host)
  jq -es 'all(.[]; .[0:2]!=["skill","create"])' "$scenario_dir/calls.jsonl" >/dev/null
  jq -e '[.skills[]|select(.name=="squad-handoff-v99-0-0")]|length==1' "$scenario_dir/db.json" >/dev/null
  : >"$scenario_dir/deny-skill-create"
  jq 'del(.skills[]|select(.name=="squad-handoff-v99-0-0"))' "$scenario_dir/db.json" >"$scenario_dir/new"
  mv "$scenario_dir/new" "$scenario_dir/db.json"
  snapshot_db >"$scenario_dir/db-before"
  jq -S .issues "$scenario_dir/db.json" >"$scenario_dir/issues-before"
  : >"$scenario_dir/calls.jsonl"
  if /bin/bash "$test_dir/package/setup.sh" --skill-only <"$scenario_dir/input-skill-only" >"$scenario_dir/out" 2>"$scenario_dir/err"; then exit 1; fi
  assert_no_rejected_calls
  grep -qF '権限がありません' "$scenario_dir/err"
  grep -qF 'ワークスペースのオーナーか管理者の権限で実行してください' "$scenario_dir/err"
  cmp "$scenario_dir/host-before" <(snapshot_host)
  snapshot_db >"$scenario_dir/db-after"
  cmp "$scenario_dir/db-before" "$scenario_dir/db-after"
  cmp "$scenario_dir/issues-before" <(jq -S .issues "$scenario_dir/db.json")
  jq -es 'all(.[]; .[0:2]!=["issue","create"])' "$scenario_dir/calls.jsonl" >/dev/null
  echo "PASS setup skill only: $selected はバージョンのスキルだけを作って照らし、ホスト・kit-version・エージェント・プロジェクトに書かず、権限がなければタスクも作らず止まる"
  continue
 fi
 if [[ $runtime_part == record-link ]]; then
  record_path=$scenario_dir/host/bin/kit-version
  cp "$record_path" "$scenario_dir/record-target"
  rm "$record_path"
  ln -s "$scenario_dir/record-target" "$record_path"
  cp "$scenario_dir/record-target" "$scenario_dir/record-before"
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  [[ -L $record_path && $(readlink "$record_path") == "$scenario_dir/record-target" ]]
  cmp -s "$scenario_dir/record-target" "$scenario_dir/record-before"
  grep -qxF '  ! ホストのバージョンの記録  セットアップが書いたものではないので置き換えていません' "$scenario_dir/out"
  grep -qxF '  › ガードのディレクトリの kit-version の中身を確認し、要らなければ別の名前に移してから再実行してください。それまで、このホストのロールは実行の始めで止まります。' "$scenario_dir/out"
  echo 'PASS setup record link: 記録がシンボリックリンクでも入口は 0 で終わり、リンクの先を変えず、完了の表示に記録の ! と › の行を出す'
  continue
 fi
 if [[ $runtime_part == webhook-answer ]]; then
  jq '.dependabot_webhook=false' "$TEMPLATE_STATE_ROOT/ws-a/demo.json" >"$scenario_dir/old-answer"
  mv "$scenario_dir/old-answer" "$TEMPLATE_STATE_ROOT/ws-a/demo.json"
  jq -c '[.autopilots[] | select(.title | startswith("Dependabot の PR の週次の確認 ")) | {id, triggers: [.id as $id | $ARGS.named.triggers[$id][] | {id, kind, cron_expression, timezone}]}]' --argjson triggers "$(jq -c .triggers "$scenario_dir/db.json")" "$scenario_dir/db.json" >"$scenario_dir/triggers-before"
  jq -e 'length==1 and all(.[]; .triggers|length==1 and .[0].kind=="schedule")' "$scenario_dir/triggers-before" >/dev/null
  jq -e 'all(.[].triggers[]; .id and .cron_expression and .timezone)' "$scenario_dir/triggers-before" >/dev/null
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  jq -se 'all(.[]; index("--show-secrets") == null)' "$scenario_dir/calls.jsonl" >/dev/null
  [[ ! -e $scenario_dir/gh-repos-calls ]]
  jq -e '.issues | all(.[]; (.metadata.squad_kit_task // "") | IN("dependabot-filter", "dependabot-webhook", "dependabot-webhook-removal") | not)' "$scenario_dir/db.json" >/dev/null
  jq -c '[.autopilots[] | select(.title | startswith("Dependabot の PR の週次の確認 ")) | {id, triggers: [.id as $id | $ARGS.named.triggers[$id][] | {id, kind, cron_expression, timezone}]}]' --argjson triggers "$(jq -c .triggers "$scenario_dir/db.json")" "$scenario_dir/db.json" >"$scenario_dir/triggers-after"
  cmp "$scenario_dir/triggers-before" "$scenario_dir/triggers-after"
  jq -e 'all(.[]; .triggers|length==1 and .[0].kind=="schedule")' "$scenario_dir/triggers-after" >/dev/null
  jq -e 'has("dependabot_webhook")==false or .dependabot_webhook==false' "$TEMPLATE_STATE_ROOT/ws-a/demo.json" >/dev/null
  echo 'PASS setup runtimes: 前の答えに dependabot_webhook が残っていても、再実行は Webhook を呼ばず、起票せず、週次のトリガーを変えない'
  continue
 fi
 if [[ $runtime_part != changes ]]; then
 if [[ $runtime_part != issues ]]; then
 /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
 assert_no_rejected_calls
 grep -q '^✔ [^+]*$' "$scenario_dir/out"
 "$python" - "$scenario_dir" <<'PY'
import json
import sys
from pathlib import Path
scenario = Path(sys.argv[1])
assert json.loads((scenario / 'first-db.json').read_text()) == json.loads((scenario / 'db.json').read_text())
assert (scenario / 'out').read_text().count('\n  · ') == 4
PY
 ! jq -es 'any(.[]; .[1]=="create" or .[1]=="update" or .[1]=="import" or .[1]=="trigger-add" or .[0:3]==["agent","env","set"] or .[0:3]==["agent","skills","set"] or .[0:3]==["squad","member","add"])' "$scenario_dir/calls.jsonl" >/dev/null
 jq -e --arg words "$runtime_words" '.runtimes==($words|split(" ")) and .excluded_roles==[]' "$TEMPLATE_STATE_ROOT/ws-a/demo.json" >/dev/null
 fi
 if [[ $selected == both && $runtime_part != main ]]; then
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  [[ $(grep -c '^  + ' "$scenario_dir/out") == 1 && $(grep -c '^  · ' "$scenario_dir/out") == 3 ]]
  jq -e '.issues|length==4' "$scenario_dir/db.json" >/dev/null
 fi
 if [[ $runtime_part != issues ]]; then
 if [[ $selected == codex ]]; then unset CLAUDE_CONFIG_DIR; else export CLAUDE_CONFIG_DIR="$scenario_dir/host/claude"; fi
 USAGE_CHECK_RUNTIMES=$(cat "$scenario_dir/usage-runtimes") USAGE_CHECK_ASSIGNEE=Owner USAGE_CHECK_PROJECT=projects-1 USAGE_CHECK_MEMBER=owner USAGE_CHECK_STATE_ROOT="$scenario_dir/usage-state" TEST_USAGE_PERCENT=80 CODEX_HOME="$scenario_dir/host/codex" "$scenario_dir/host/bin/squad-usage-check" >"$scenario_dir/out" 2>"$scenario_dir/err"
 "$python" - "$scenario_dir" <<'PY'
import json
import sys
from pathlib import Path
scenario = Path(sys.argv[1])
db = json.loads((scenario / 'db.json').read_text())
usage_issues = [i for i in db['issues'] if not i['metadata'].get('squad_kit_task')]
assert len(usage_issues) == len(db['runtimes'])
assert all(i['project_id'] == 'projects-1' and i['assignee'] == 'Owner' and i['label_id'] for i in usage_issues)
state = json.loads((scenario / 'usage-state/projects-1/owner.state').read_text())
runtimes = set(db['runtimes'])
assert {key.split(':', 1)[0] for key in state if not key.startswith('login:')} == runtimes
login_rows = {key: value for key, value in state.items() if key.startswith('login:')}
assert login_rows == {f'login:{runtime}': {'level': 'ok'} for runtime in runtimes}
PY
 fi
 fi
 if [[ $selected == both && $runtime_part != main && $runtime_part != issues ]]; then
  jq '.members=[{user_id:"member-a",name:"Owner",role:"member"},{user_id:"creator",name:"Creator",role:"member"}] |
   .skills |= map(if .name=="demo-verify" then .content += "\n## `example/removed`\n前からある検証手順\n" else . end) |
   .skills += [{id:"skills-old-handoff",name:"squad-handoff",description:"old",content:"older content",created_by:"creator",config:{},files:[]}]' "$scenario_dir/db.json" >"$scenario_dir/new"
  mv "$scenario_dir/new" "$scenario_dir/db.json"
  "$python" - "$scenario_dir" <<'PY'
import json
import sys
from copy import deepcopy
from pathlib import Path
scenario = Path(sys.argv[1])
db = json.loads((scenario / 'db.json').read_text())
prefix = '週 1 回の依存ライブラリの脆弱性チェック '
current = next(a for a in db['autopilots'] if a['title'].startswith(prefix) and a['title'].endswith(' example/project'))
removed = {**deepcopy(current), 'id': 'autopilots-removed', 'title': current['title'].removesuffix('example/project') + 'example/removed', 'status': 'active'}
db['autopilots'].append(removed)
db['triggers'][removed['id']] = deepcopy(db['triggers'][current['id']])
db['issues'].append(dict(id='issues-large', identifier='TEST-large', title='example/removed の増減を説明と検証スキルに反映する',
                         description='前からある下書き\n' + 'x' * 140000, project_id=db['projects'][0]['id'], assignee='Owner',
                         assignee_id='member-a', status='backlog', metadata={}, labels=[]))
(scenario / 'db.json').write_text(json.dumps(db))
PY
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  ! grep -qF '更新を飛ばしました' "$scenario_dir/err"
  ! grep -qF '更新できる人でないので' "$scenario_dir/out"
  jq -e 'any(.issues[]; .metadata.squad_kit_task=="repository-change" and .metadata.squad_kit_targets=="[\"removed:example/removed\"]") and
   any(.skills[]; .name=="demo-verify" and (.content|contains("前からある検証手順")))' "$scenario_dir/db.json" >/dev/null
  jq -e '([.skills[] | select(.name|test("^squad-handoff-v[0-9]+-[0-9]+-[0-9]+$")) | .id]) as $ids |
   (.skills[] | select(.name=="squad-handoff")) == {id:"skills-old-handoff",name:"squad-handoff",description:"old",content:"older content",created_by:"creator",config:{},files:[]} and
   ($ids|length)==1 and
   all(.agents[]; (.skills|map(.id)|index("skills-old-handoff"))==null) and
   any(.agents[]; (.skills|map(.id)|index($ids[0]))!=null)' "$scenario_dir/db.json" >/dev/null
  jq -e -s 'all(.[]; (index("skills-old-handoff")==null) and (. as $call | ($call[0:2]!=["skill","create"]) or ($call|index("squad-handoff")==null)))' "$scenario_dir/calls.jsonl" >/dev/null
  large_issue_check='[.issues[] | select(.title=="example/removed の増減を説明と検証スキルに反映する")] |
   length==1 and .[0].id=="issues-large" and (.[0].description|length)>140000 and .[0].metadata.squad_kit_task=="repository-change" and
   .[0].metadata.repository=="example/removed" and .[0].metadata.squad_kit_targets=="[\"removed:example/removed\"]" and .[0].status=="todo" and (.[0].labels|length)>0'
  jq -e "$large_issue_check" "$scenario_dir/db.json" >/dev/null
  jq -e '[.autopilots[] | select(.id=="autopilots-removed")] | length==1 and .[0].status=="paused"' "$scenario_dir/db.json" >/dev/null
  before_issues=$(jq '.issues|length' "$scenario_dir/db.json")
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  [[ $(jq '.issues|length' "$scenario_dir/db.json") == "$before_issues" ]]
  jq -e "$large_issue_check" "$scenario_dir/db.json" >/dev/null
  jq -e '[.autopilots[] | select(.id=="autopilots-removed")] | length==1 and .[0].status=="paused"' "$scenario_dir/db.json" >/dev/null
  echo 'PASS setup changes: 古い squad-handoff に触れず作成者へも頼まず、既存の検証スキルとの差を入口から確認し、再実行で重ねない'
  "$python" - "$scenario_dir" <<'PY'
import json
import sys
from copy import deepcopy
from pathlib import Path
scenario = Path(sys.argv[1])
db = json.loads((scenario / 'db.json').read_text())
current = next(a for a in db['agents'] if a['name'] == 'demo-claude-planner-owner')
entry = next(m for m in db['roster'] if m['member_id'] == current['id'])
db['agents'].append({**deepcopy(current), 'id': 'agents-old-planner', 'name': 'demo-planner-owner'})
db['roster'].append({**deepcopy(entry), 'member_id': 'agents-old-planner'})
for viewpoint in ('code', 'ux', 'security', 'performance'):
    current = next(a for a in db['agents'] if a['name'] == 'demo-codex-' + viewpoint + '-reviewer-owner')
    entry = next(m for m in db['roster'] if m['member_id'] == current['id'])
    db['agents'].append({**deepcopy(current), 'id': 'agents-old-' + viewpoint, 'name': 'demo-' + viewpoint + '-reviewer-owner'})
    db['roster'].append({**deepcopy(entry), 'member_id': 'agents-old-' + viewpoint})
(scenario / 'db.json').write_text(json.dumps(db))
(scenario / 'agents-before').write_text(json.dumps([[a['id'], a['name']] for a in db['agents']]))
PY
  : >"$scenario_dir/calls.jsonl"
  /bin/bash "$test_dir/package/setup.sh" <"$scenario_dir/input" >"$scenario_dir/out" 2>"$scenario_dir/err"
  assert_no_rejected_calls
  cat "$scenario_dir/out" "$scenario_dir/err" | grep -F 'エージェントは残しています（削除は人間が判断）: demo-planner-owner' >/dev/null
  for viewpoint in code ux security performance; do
   cat "$scenario_dir/out" "$scenario_dir/err" | grep -F "エージェントは残しています（削除は人間が判断）: demo-$viewpoint-reviewer-owner" >/dev/null
  done
  jq -e --slurpfile before "$scenario_dir/agents-before" '([.agents[]|[.id,.name]]==$before[0]) and
   all(.roster[]; .member_id!="agents-old-planner" and (.member_id|startswith("agents-old-")|not)) and
   any(.issues[]; .metadata.squad_kit_task=="removed-roles" and (.metadata.squad_kit_targets|contains("demo-planner-owner")) and
    (.metadata.squad_kit_targets as $targets | all(["code","ux","security","performance"][]; ("demo-"+.+"-reviewer-owner") as $name | $targets|contains($name))))' "$scenario_dir/db.json" >/dev/null
  if jq -es 'any(.[]; .[0:2]==["agent","create"] or (.[0:2]==["agent","update"] and index("--name")!=null))' "$scenario_dir/calls.jsonl" >/dev/null; then exit 1; fi
  echo 'PASS setup changes: 新旧の planner とレビューが両方あるときは改名せず、古い方をスクワッドから外して削除の確認の対象にする'
 fi
 if [[ $runtime_part != changes && $runtime_part != issues ]]; then
  echo "PASS setup runtimes: $selected の入口・ホスト・登録・再実行・配置した監視スクリプトが通り、使わない側を求めない"
 fi
 if [[ $runtime_part == issues ]]; then
  echo 'PASS setup issues: 最後の起票の失敗でも登録済みの完了を表示し、再実行で残りの一件を復旧する'
 fi
done
