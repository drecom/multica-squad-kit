import copy
import json
import os
import runpy
import subprocess
import sys
from pathlib import Path

root = Path.cwd()
work = Path(sys.argv[1])
part = sys.argv[2]
assert part in ('multica', 'gh', 'check-runs'), part
library = root / 'common/monitor/squad-cli-lib'
capture = runpy.run_path('tests/capture-cli-fixtures.py')
helper = runpy.run_path('tests/cli-fixture-lib.py')
entries = capture['contracts']()
check_case = helper['assert_fixture_response']
matches = helper['matches']
fixtures = root / 'tests/fixtures/cli'
versions = (fixtures / 'VERSION').read_text().splitlines()
codex_version = json.loads((fixtures / 'USAGE-CAPTURE.json').read_text())['versions']['codex']
missing = object()
counts = {'responses': 0, 'deleted': 0, 'null': 0, 'minimal': 0, 'shapes': 0}

def get(value, path):
    for key in path:
        try:
            value = value[key]
        except (KeyError, IndexError, TypeError):
            return missing
    return value

def mutate(value, path, delete=False, replacement=None):
    parent = get(value, path[:-1])
    if delete:
        del parent[path[-1]]
    else:
        parent[path[-1]] = replacement

def scopes(response, entry):
    def walk(value, schema, prefix):
        yield prefix, value, schema.get('fields', [])
        mapping = schema.get('values')
        if mapping:
            path = mapping['path']
            values = get(value, path)
            if isinstance(values, dict):
                for key, item in values.items():
                    yield from walk(item, mapping, prefix + path + [key])
        child = schema.get('items')
        if child and (not child.get('when') or matches(value, child['when'])):
            path = child['path']
            values = get(value, path)
            if values is not missing:
                for index, item in enumerate(values):
                    yield from walk(item, child, prefix + path + [index])
    if entry['shape'] == 'array':
        return [scope for index, item in enumerate(response)
                for scope in walk(item, entry['items'], [index])]
    return list(walk(response, entry, []))

def active(value, field):
    return field['class'] == 'required' or (
        field['class'] == 'conditional' and matches(value, field['when']))

def version_for(name):
    return codex_version if entries[name]['command'][0] == 'codex' else versions[1 if entries[name]['command'][0] == 'gh' else 0]

def normalize(name, response, keep=False):
    version = version_for(name)
    return subprocess.run(['bash', '-c', 'source "$1"; squad_cli_normalize "$2" "$3"',
                           'bash', str(library), name, version], input=json.dumps(response),
                          capture_output=True, text=True, env=dict(os.environ, SQUAD_CLI_TEST_KEEP_FIELDS="1" if keep else "0"))

def success(name, response):
    result = normalize(name, response)
    assert result.returncode == 0, (name, result.stderr)
    return json.loads(result.stdout)

def failure(name, response, field):
    result = normalize(name, response)
    assert result.returncode == 1 and result.stdout == '', (name, field, result)
    assert name in result.stderr and field['path'] in result.stderr, result.stderr
    kept = normalize(name, response, keep=True)
    assert kept.returncode == 1 and kept.stdout == '' and field['path'] in kept.stderr
    assert version_for(name) in result.stderr
    if field['class'] == 'conditional':
        assert field['when'] in result.stderr, result.stderr

for name, entry in entries.items():
    owner = 'multica' if entry['command'][0] == 'multica' else 'check-runs' if name == 'gh-check-runs' else 'gh'
    if owner != part or entry.get('capture') == 'manual':
        continue
    responses = json.loads((fixtures / f'{name}.json').read_text())
    _, coverage, absent = capture['select_samples'](responses, entry)
    assert not absent, (name, absent)
    for record in coverage:
        counts['shapes'] += 1
        if 'unavailable' in record:
            print(f"見本なし: {name} の {record['name']}（{record['count']} 件）: {record['unavailable']}")
    grouped = {}
    for response in responses:
        for _, item, fields in scopes(response, entry):
            grouped.setdefault(id(fields), (fields, []))[1].append(item)
    groups = list(grouped.values())
    unavailable = [sample for sample in entry['samples'] if 'unavailable' in sample]
    for fields, values in groups:
        for field in fields:
            if field['class'] == 'optional':
                present = [get(value, field['path'].split('.')) is not missing for value in values]
                assert (any(present) or any(s['name'] == field['path'] + '-present' for s in unavailable)) and (not all(present) or any(s['name'] == field['path'] + '-absent' for s in unavailable)), (name, field, '省略の両方の形が必要です')
            elif field['class'] == 'conditional':
                present = [matches(value, field['when']) for value in values]
                condition = field['when']
                mapping = entry.get('values')
                if mapping and mapping['fields'] is fields:
                    condition = 'any(.' + '.'.join(mapping['path']) + '[]; ' + condition + ')'
                assert any(present) or any(sample['where'] == condition for sample in unavailable), (name, field)
                assert not all(present) or unavailable, (name, field, '非該当の形が必要です')
    for response in responses:
        normalized = success(name, response)
        kept = normalize(name, response, keep=True)
        assert kept.returncode == 0 and json.loads(kept.stdout) == response
        counts['responses'] += 1
        for prefix, item, fields in scopes(response, entry):
            normalized_item = get(normalized, prefix)
            tree = {}
            for field in fields:
                node = tree
                for key in field['path'].split('.'):
                    node = node.setdefault(key, {})
            def projected(value, tree):
                if isinstance(value, dict) and tree:
                    assert set(value) <= set(tree)
                    for key, child in value.items():
                        projected(child, tree[key])
            projected(normalized_item, tree)
            for field in fields:
                path = field['path'].split('.')
                actual = get(item, path)
                if active(item, field):
                    assert actual is not missing, (name, field)
                    changed = copy.deepcopy(response)
                    mutate(changed, prefix + path, delete=True)
                    check_case(response, changed, entry, allow_required_deletion=True)
                    failure(name, changed, field)
                    counts['deleted'] += 1
                    changed = copy.deepcopy(response)
                    mutate(changed, prefix + path, replacement=None)
                    if field['nullable']:
                        success(name, changed)
                    else:
                        failure(name, changed, field)
                    counts['null'] += 1
        minimal = copy.deepcopy(response)
        for prefix, item, fields in scopes(response, entry):
            for field in fields:
                path = field['path'].split('.')
                if not active(item, field) and get(minimal, prefix + path) is not missing:
                    mutate(minimal, prefix + path, delete=True)
        check_case(response, minimal, entry)
        normalized = success(name, minimal)
        for prefix, item, fields in scopes(minimal, entry):
            normalized_item = get(normalized, prefix)
            for field in fields:
                path = field['path'].split('.')
                if not active(item, field) and get(item, path) is missing:
                    parent = get(normalized_item, path[:-1])
                    if parent is not None and parent is not missing:
                        assert get(normalized_item, path) is missing, (name, field)
        counts['minimal'] += 1
    if entry['shape'] == 'array':
        assert success(name, []) == []

print('PASS contract:', json.dumps(counts))

if part == 'multica':
    agent = json.loads((fixtures / 'agent-get.json').read_text())[0]
    normalized_agent = success('agent-get', agent)
    for field in ('instructions', 'owner_id'):
        assert normalized_agent[field] == agent[field], field
    print('PASS contract: agent-get の instructions と owner_id は実物の見本と合う')

    entry = entries['issue-runs']
    original = json.loads((fixtures / 'issue-runs.json').read_text())[0]
    for addition in (True, False):
        changed = copy.deepcopy(original)
        if addition:
            changed[0]['invented_field'] = True
        else:
            del changed[0]['id']
        try:
            check_case(original, changed, entry)
        except AssertionError:
            pass
        else:
            raise AssertionError('テストのケースの鍵の違いを見落としました')

    changed = copy.deepcopy(original)
    del changed[0]['id']
    changed[1]['kind'] = None
    result = normalize('issue-runs', changed)
    assert result.returncode == 1 and result.stdout == ''
    lines = result.stderr.splitlines()
    assert len(lines) == 2 and 'id' in lines[0] and 'null' in lines[1], lines
    assert original[1]['id'] in lines[1]
    print('PASS contract: ケースの鍵、全要素の検証、複数の欠落の診断')

    bin_dir = work / 'bin'
    bin_dir.mkdir()
    stub = '''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
work=Path(os.environ['CLI_LIB_TEST_DIR'])
with (work/'calls.jsonl').open('a') as stream:
 stream.write(json.dumps(sys.argv[1:])+'\\n')
if sys.argv[1:]==['version']:
 if (work/'version-fail').exists():sys.exit(17)
 print('multica fixture-version\\nignored-version-line')
else:
 if (work/'command-fail').exists():sys.exit(19)
 print((work/'response.json').read_text())
'''
    (bin_dir / 'multica').write_text(stub)
    (bin_dir / 'multica').chmod(0o755)
    env = dict(os.environ, PATH=str(bin_dir) + os.pathsep + os.environ['PATH'], CLI_LIB_TEST_DIR=str(work))
    valid = json.loads((fixtures / 'issue-get.json').read_text())[0]
    (work / 'response.json').write_text(json.dumps(valid))

    def read(*args):
        return subprocess.run(['bash', '-c', 'source "$1"; shift; squad_cli_read "$@"',
                               'bash', str(library), *args], capture_output=True, text=True, env=env)

    result = read('issue-get', 'task with spaces; echo no', '--limit', '20')
    assert result.returncode == 0, result.stderr
    calls = [json.loads(line) for line in (work/'calls.jsonl').read_text().splitlines()]
    assert calls[0][2] == 'task with spaces; echo no' and calls[0][-2:] == ['--limit', '20'], calls
    assert ['version'] not in calls, calls
    before = len(calls)
    assert read('issue-get', 'task', '--compact').returncode == 1
    assert len((work/'calls.jsonl').read_text().splitlines()) == before
    invalid = copy.deepcopy(valid)
    del invalid['id']
    (work / 'response.json').write_text(json.dumps(invalid))
    result = read('issue-get', 'task')
    assert result.returncode == 1 and result.stdout == ''
    assert 'multica fixture-version' in result.stderr and 'ignored-version-line' not in result.stderr
    calls = [json.loads(line) for line in (work/'calls.jsonl').read_text().splitlines()]
    assert calls.count(['version']) == 1, calls
    (work / 'version-fail').touch()
    result = read('issue-get', 'task')
    assert result.returncode == 1 and 'id' in result.stderr and 'fixture-version' not in result.stderr
    (work / 'command-fail').touch()
    result = read('issue-get', 'task')
    assert result.returncode == 19 and result.stdout == ''
    assert read('unknown-reading').returncode == 1
    (work / 'command-fail').unlink(missing_ok=True)
    (work / 'response.json').write_text(json.dumps([{'id': 'c1', 'author_type': 'agent', 'author_id': 'a1', 'content': 'x', 'created_at': '2026-12-01T00:00:00Z', 'parent_id': None}]))
    by_name = read('issue-comments', 'task')
    by_old_name = read('issue-comments-for-notice', 'task')
    assert by_name.returncode == 0 and by_old_name.returncode == 0, (by_name.stderr, by_old_name.stderr)
    assert by_name.stdout == by_old_name.stdout and by_name.stdout != '', (by_name.stdout, by_old_name.stdout)
    print('PASS CLI: 引数・バージョン・正常な省略・JSON の出力指定・失敗の伝播')

    (work / 'command-fail').unlink(missing_ok=True)
    (work / 'version-fail').unlink()
    (work / 'response.json').write_text(json.dumps(json.loads((fixtures / 'issue-list.json').read_text())[0]))
    before = len((work/'calls.jsonl').read_text().splitlines())
    result = read('issue-list', 'usage_answer_squad=fixture-squad', '100')
    assert result.returncode == 0, result.stderr
    call = json.loads((work/'calls.jsonl').read_text().splitlines()[before])
    assert call == ['issue', 'list', '--metadata', 'usage_answer_squad=fixture-squad', '--limit', '100', '--offset', '100', '--sort', 'created_at', '--direction', 'asc', '--output', 'json'], call
    assert read('issue-list', 'usage_answer_squad=fixture-squad').returncode == 1
    print('PASS issue-list: マークと offset を位置引数で受け、約束の固定の引数で読む')

    all_response = json.loads((fixtures / 'issue-list-all.json').read_text())[0]
    (work / 'response.json').write_text(json.dumps(all_response))
    before = len((work/'calls.jsonl').read_text().splitlines())
    result = read('issue-list-all', '100')
    assert result.returncode == 0, result.stderr
    call = json.loads((work/'calls.jsonl').read_text().splitlines()[before])
    assert call == ['issue', 'list', '--limit', '100', '--offset', '100', '--sort', 'created_at', '--direction', 'asc', '--output', 'json'], call
    assert read('issue-list-all').returncode == 1
    without_activity = copy.deepcopy(all_response)
    del without_activity['issues'][0]['last_activity_at']
    (work / 'response.json').write_text(json.dumps(without_activity))
    result = read('issue-list-all', '0')
    assert result.returncode == 0 and 'last_activity_at' not in json.loads(result.stdout)['issues'][0], result
    for broken_name, broken in (('欠落', None), ('null', 'null')):
        no_total = copy.deepcopy(all_response)
        if broken is None:
            del no_total['total']
        else:
            no_total['total'] = None
        (work / 'response.json').write_text(json.dumps(no_total))
        assert read('issue-list-all', '0').returncode == 1, broken_name
    list_response_one = json.loads((fixtures / 'issue-list.json').read_text())[0]
    no_total = copy.deepcopy(list_response_one)
    del no_total['total']
    (work / 'response.json').write_text(json.dumps(no_total))
    assert read('issue-list', 'usage_answer_squad=fixture-squad', '0').returncode == 1
    print('PASS issue-list-all: offset だけを位置引数で受け、last_activity_at の欠落を許し、total の欠落と null を拒む')

    roster_bin = work / 'roster-bin'
    roster_bin.mkdir()
    (roster_bin / 'multica').write_text('''#!/bin/sh
case "$1 $2" in
"squad list") cat "$CLI_LIB_TEST_DIR/roster-squads.json" ;;
"squad member") cat "$CLI_LIB_TEST_DIR/roster-members.json" ;;
"agent get") cat "$CLI_LIB_TEST_DIR/roster-agent.json" ;;
*) exit 9 ;;
esac
''')
    (roster_bin / 'multica').chmod(0o755)
    roster_squad = json.loads((fixtures / 'squad-list.json').read_text())[0][0]
    roster_squad.update(id='fixture-squad', leader_id='fixture-leader', name='KEY-MEMBERA')
    roster_member = dict(json.loads((fixtures / 'squad-member-list.json').read_text())[0][0], member_type='agent', member_id='fixture-leader')
    roster_agent = dict(json.loads((fixtures / 'agent-get.json').read_text())[0], id='fixture-leader', name='key-orchestrator-membera', archived_at=None)
    (work / 'roster-squads.json').write_text(json.dumps([roster_squad]))
    (work / 'roster-members.json').write_text(json.dumps([roster_member]))
    (work / 'roster-agent.json').write_text(json.dumps(roster_agent))
    roster_env = dict(env, PATH=str(roster_bin) + os.pathsep + env['PATH'])
    roster = subprocess.run(['bash', '-c', 'source "$1"; squad_cli_read_roster "$2" "$3"', 'bash', str(library), 'fixture-issue', 'fixture-squad'],
                            capture_output=True, text=True, env=roster_env)
    assert roster.returncode == 0, roster.stderr
    assert json.loads(roster.stdout) == {'leader': 'fixture-leader', 'squad': 'fixture-squad',
                                         'roles': {'orchestrator': {'id': 'fixture-leader', 'model': roster_agent['model'], 'name': 'key-orchestrator-membera'}}}, roster.stdout
    caller = subprocess.run(['bash', '-c', 'source "$1"; squad_cli_read_roster_for_caller "$2"', 'bash', str(library), 'fixture-issue'],
                            capture_output=True, text=True, env=dict(roster_env, MULTICA_AGENT_ID='fixture-leader'))
    assert caller.returncode == 0, caller.stderr
    assert json.loads(caller.stdout)['squad'] == 'fixture-squad', caller.stdout
    print('PASS ロールの一覧: ロールの一覧を決めたスクワッドの ID を squad に持つ')
    def stream(name, pages):
        return subprocess.run(['bash','-c','source "$1"; squad_cli_normalize "$2" fixture-version',
                               'bash',str(library),name], input='\n'.join(json.dumps(p) for p in pages),
                              capture_output=True,text=True)
    for name in ('gh-dependabot-pulls','gh-check-runs'):
        response = json.loads((fixtures / f'{name}.json').read_text())[0]
        result = stream(name,[response,response])
        assert result.returncode == 0, result.stderr
        merged = json.loads(result.stdout)
        key = None if isinstance(response,list) else 'check_runs'
        assert len(merged if key is None else merged[key]) == 2*len(response if key is None else response[key])
        invalid = copy.deepcopy(response)
        if key is None: del invalid[0]['number']; field='number'
        else: del invalid[key][0]['app']['id']; field='app.id'
        result = stream(name,[response,invalid])
        assert result.returncode == 1 and result.stdout == '' and field in result.stderr
    print('PASS pagination: 全ページの配列と入れ子を検証し、後のページの欠落で部分的な成功を返さない')

if part == 'gh':
    entry = entries['gh-default-branch']
    branch = json.loads((fixtures / 'gh-default-branch.json').read_text())[0]
    for invalid in ('', False, 1, [], {}):
        changed = dict(branch, default_branch=invalid)
        check_case(branch, changed, entry)
        failure('gh-default-branch', changed, entry['fields'][0])
    for valid in ('main', 'develop', 'release/1.x'):
        assert success('gh-default-branch', dict(branch, default_branch=valid)) == {'default_branch': valid}
    for invalid in ([], 'main', None):
        result = normalize('gh-default-branch', invalid)
        assert result.returncode == 1 and result.stdout == '', result
    print('PASS gh-default-branch: 空文字・文字列以外・オブジェクト以外の応答を拒む')

    entry = entries['gh-pr-body']
    body = json.loads((fixtures / 'gh-pr-body.json').read_text())[0]
    assert entry['command'][-2:] == ['--json', 'body'] and entry['fields'][0]['path'] == 'body'
    assert success('gh-pr-body', body) == body
    assert success('gh-pr-body', {'body': ''}) == {'body': ''}
    missing_body = {key: value for key, value in body.items() if key != 'body'}
    failure('gh-pr-body', missing_body, entry['fields'][0])
    failure('gh-pr-body', dict(body, body=None), entry['fields'][0])
    print('PASS gh-pr-body: 見本が契約に合い、空の本文を受け付け、body がない応答は契約の誤りになる')

    (work / 'contracts.json').write_text(json.dumps({'entries': entries}))
    status = json.loads(subprocess.check_output(['python3', str(root / 'tests/gh-fixture.py'),
                                                str(work), 'base', 'gh-statuses'], text=True))
    success('gh-statuses', [status])
    for field in entries['gh-statuses']['items']['fields']:
        if active(status, field):
            changed = [copy.deepcopy(status)]
            mutate(changed, [0] + field['path'].split('.'), delete=True)
            failure('gh-statuses', changed, field)
    print('PASS unavailable Status: id・context・state を一つずつ消し、欄名・バージョンと終了1を確認する')

    gh_bin = work / 'gh-bin'
    gh_bin.mkdir()
    (gh_bin / 'gh').write_text('''#!/bin/sh
python3 -c 'import json, os, sys; from pathlib import Path; Path(os.environ["CLI_LIB_TEST_DIR"], "gh-call.json").write_text(json.dumps(sys.argv[1:]))' "$@"
if [ -f "$CLI_LIB_TEST_DIR/not-found" ]; then
  echo '{"message":"Not Found","status":"404"}'
  echo 'gh: Not Found (HTTP 404)' >&2
  exit 1
fi
cat "$CLI_LIB_TEST_DIR/response.json"
''')
    (gh_bin / 'gh').chmod(0o755)
    gh_env = dict(os.environ, PATH=str(gh_bin) + os.pathsep + os.environ['PATH'], CLI_LIB_TEST_DIR=str(work))

    def gh_read(*args):
        return subprocess.run(['bash', '-c', 'source "$1"; shift; squad_cli_read "$@"', 'bash', str(library), *args],
                              capture_output=True, text=True, env=gh_env)

    element = json.loads((fixtures / 'gh-file.json').read_text())[0]
    (work / 'response.json').write_text(json.dumps(branch))
    result = gh_read('gh-default-branch', 'repos/example/public')
    assert result.returncode == 0 and json.loads(result.stdout) == branch, result
    assert json.loads((work / 'gh-call.json').read_text()) == [
        'api', 'repos/example/public', '--jq', 'with_entries(select(.key == "default_branch"))']
    assert gh_read('gh-default-branch').returncode == 1
    print('PASS gh-default-branch: endpoint を位置引数で受け、約束の抽出式で読む')
    (work / 'response.json').write_text(json.dumps(element))
    result = gh_read('gh-file', 'repos/example/public/contents/.agents/review-paths?ref=main')
    assert result.returncode == 0, result.stderr
    assert sorted(json.loads(result.stdout)) == ['content', 'encoding', 'type'], result.stdout
    (work / 'not-found').touch()
    result = gh_read('gh-file', 'repos/example/public/contents/.agents/review-paths?ref=main')
    assert result.returncode == 1 and result.stdout == '' and 'HTTP 404' in result.stderr, (result.returncode, result.stderr)
    result = gh_read('gh-compare', 'repos/example/public/compare/aaa...bbb?per_page=1')
    assert result.returncode == 1 and 'HTTP 404' in result.stderr, result.stderr
    print('PASS gh-file・gh-compare: ファイルのない読み取りは終了 1 と標準エラーの HTTP 404 で見分けられる')
    (work / 'not-found').unlink()

    pr = json.loads((fixtures / 'gh-pr-branch-state.json').read_text())[0]
    (work / 'response.json').write_text(json.dumps(pr))
    pr_url = 'https://github.com/example/public/pull/1'
    result = gh_read('gh-pr-branch-state', pr_url)
    assert result.returncode == 0 and json.loads(result.stdout) == success('gh-pr-branch-state', pr), result
    assert json.loads((work / 'gh-call.json').read_text()) == [
        'pr', 'view', pr_url, '--json', 'state,author,headRefOid,baseRefOid,mergeStateStatus,mergeable,headRepository']
    print('PASS gh-pr-branch-state: PR の URL から状態と base・head の先端を読む')

    commits = json.loads((fixtures / 'gh-pr-commits.json').read_text())[0]
    (work / 'response.json').write_text(json.dumps(commits) + '\n' + json.dumps(commits) + '\n')
    endpoint = 'repos/example/public/pulls/1/commits?per_page=100'
    result = gh_read('gh-pr-commits', endpoint)
    expected_commits = [{'sha': item['sha'], 'parents': [{'sha': parent['sha']} for parent in item['parents']]} for item in commits]
    assert result.returncode == 0 and json.loads(result.stdout) == expected_commits * 2, result
    assert json.loads((work / 'gh-call.json').read_text()) == ['api', endpoint, '--paginate']
    print('PASS gh-pr-commits: ページを連結し、コミットと親の SHA を順番どおりに返す')

    position = json.loads((fixtures / 'gh-compare-position.json').read_text())[0]
    endpoint = 'repos/example/public/compare/aaa...bbb'
    (work / 'response.json').write_text(json.dumps(position))
    result = gh_read('gh-compare-position', endpoint)
    assert result.returncode == 0 and json.loads(result.stdout) == position, result
    position['files'] = [dict(position['files'][0], patch=42)]
    (work / 'response.json').write_text(json.dumps(position))
    assert gh_read('gh-compare-position', endpoint).returncode == 1
    print('PASS gh-compare-position: 分かれ目、コミット、ファイルの patch を検証する')

    endpoint = 'repos/example/public/compare/aaa...bbb'
    diff = ('diff --git a/example.txt b/example.txt\n'
            'index 1111111..2222222 100644\n'
            '--- a/example.txt\n+++ b/example.txt\n@@ -1,2 +1,2 @@ heading\n'
            ' context \n-old\n+new\n')
    (work / 'response.json').write_text(diff)
    result = gh_read('gh-compare-diff', endpoint)
    assert result.returncode == 0 and result.stdout == diff, result
    assert json.loads((work / 'gh-call.json').read_text()) == [
        'api', endpoint, '-H', 'Accept: application/vnd.github.diff']
    for invalid in ('', '{"message":"Unavailable"}\n'):
        (work / 'response.json').write_text(invalid)
        result = gh_read('gh-compare-diff', endpoint)
        assert result.returncode == 1 and result.stdout == '' and 'gh-compare-diff' in result.stderr, result
    print('PASS gh-compare-diff: 差分本文を保ち、空と差分以外の応答を拒む')

    edits_entry = entries['gh-pr-body-edits']
    edits = {'data': {'repository': {'pullRequest': {'userContentEdits': {
        'pageInfo': {'hasNextPage': True, 'endCursor': 'Y3Vyc29yOnYyOpHPAAAAAWeoqlg='},
        'nodes': [{'createdAt': '2026-12-28T05:27:55Z', 'diff': '## 設計\n\n本文\n'},
                  {'createdAt': '2026-12-28T05:21:45Z', 'diff': None}]}}}}}
    edits_path = ['data', 'repository', 'pullRequest', 'userContentEdits']
    edits_args = ('owner=example', 'name=public', 'number=1')
    (work / 'response.json').write_text(json.dumps(edits))
    result = gh_read('gh-pr-body-edits', *edits_args)
    assert result.returncode == 0 and json.loads(result.stdout) == edits, result
    call = json.loads((work / 'gh-call.json').read_text())
    assert call[:3] == ['api', 'graphql', '-f'] and call[3].startswith('query=query(') and 'userContentEdits(first:100,after:$after)' in call[3]
    assert call[4:] == ['-f', 'owner=example', '-f', 'name=public', '-F', 'number=1'], call
    result = gh_read('gh-pr-body-edits', *edits_args, '-f', 'after=cursor')
    assert result.returncode == 0 and json.loads((work / 'gh-call.json').read_text())[-2:] == ['-f', 'after=cursor']
    assert gh_read('gh-pr-body-edits', 'owner=example').returncode == 1
    for path in (edits_path + ['pageInfo', 'hasNextPage'], edits_path + ['pageInfo', 'endCursor'], edits_path + ['nodes']):
        changed = copy.deepcopy(edits)
        mutate(changed, path, delete=True)
        failure('gh-pr-body-edits', changed, next(f for f in edits_entry['fields'] if f['path'] == '.'.join(path)))
    for path, replacement in ((edits_path + ['pageInfo', 'hasNextPage'], 'true'), (edits_path + ['nodes'], 'x'), (edits_path + ['pageInfo', 'hasNextPage'], None)):
        changed = copy.deepcopy(edits)
        mutate(changed, path, replacement=replacement)
        assert normalize('gh-pr-body-edits', changed).returncode == 1
    changed = copy.deepcopy(edits)
    mutate(changed, edits_path + ['pageInfo', 'endCursor'], replacement=None)
    assert success('gh-pr-body-edits', changed) == changed
    for key in ('createdAt', 'diff'):
        changed = copy.deepcopy(edits)
        del changed['data']['repository']['pullRequest']['userContentEdits']['nodes'][0][key]
        assert normalize('gh-pr-body-edits', changed).returncode == 1
    changed = copy.deepcopy(edits)
    changed['data']['repository']['pullRequest']['userContentEdits']['nodes'][0]['createdAt'] = None
    assert normalize('gh-pr-body-edits', changed).returncode == 1
    changed = copy.deepcopy(edits)
    changed['data']['repository']['pullRequest'] = None
    assert normalize('gh-pr-body-edits', changed).returncode == 1
    print('PASS gh-pr-body-edits: 本文の編集の履歴の 1 ページを読み、ページ情報・編集の時刻と本文の欠落、PR のない応答を拒む（diff の null は受ける）')

    entry = entries['codex-rate-limits']
    codex = json.loads((fixtures / 'codex-rate-limits.json').read_text())[0]
    window = copy.deepcopy(codex['rateLimitsByLimitId']['codex']['primary'])
    codex['rateLimitsByLimitId']['codex']['secondary'] = window
    codex['rateLimitsByLimitId']['codex']['primary'] = None
    success('codex-rate-limits', codex)
    for field in entry['values']['fields']:
        value = codex['rateLimitsByLimitId']['codex']
        if active(value, field):
            changed = copy.deepcopy(codex)
            mutate(changed, ['rateLimitsByLimitId','codex'] + field['path'].split('.'), delete=True)
            failure('codex-rate-limits', changed, field)
    print('PASS Codex: secondary の条件付きの全欄と primary の null を検証する')
