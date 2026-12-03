#!/usr/bin/env bash
# PR の URL と作業先の照合、不正な入力での停止、正規形だけでの読み・通知を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export MULTICA_AGENT_ID=orchestrator
reset_fixture
python3 - "$test_dir" "$script" <<'PY'
import json, subprocess, sys
from pathlib import Path
work, script = Path(sys.argv[1]), sys.argv[2]
original = json.loads((work / 'task.json').read_text())
pr = 'https://github.com/example/repo/pull/67'

def task(url, repository='example/repo'):
    value = json.loads(json.dumps(original))
    value['metadata']['pr_url'] = url
    if repository is None:
        value['metadata'].pop('repository', None)
    else:
        value['metadata']['repository'] = repository
    (work / 'task.json').write_text(json.dumps(value))

def run(*args):
    return subprocess.run(['bash', script, *args], cwd=work, text=True, capture_output=True)

def forbidden_io():
    assert not (work / 'gh-calls.jsonl').read_text()
    assert not (work / 'posted.jsonl').read_text()
    assert not (work / 'wakeups.jsonl').read_text()

# 一覧よりも先に拒否し、元の入力を行やメンションとして出さない。
invalid = ['https://elsewhere.invalid/example/repo/pull/67',
           'https://github.com@example.invalid/example/repo/pull/67',
           'https://user:pass@github.com/example/repo/pull/67',
           'https://github.com:443/example/repo/pull/67',
           'https://github.com:/example/repo/pull/67',
           'https://github.com/example/../pull/67',
           'https://github.com/example/./pull/67',
           'https://github.com/example/repo/pull/0',
           'https://github.com/example/repo/pull/67suffix',
           'https://github.com/example/[bad]/pull/67', 42]
invalid += [pr + '#INJECTED' + chr(c) + 'mention://member/attacker' for c in (0, 9, 10, 31, 127, 133, 159)]
for url in invalid:
    task(url)
    (work / 'calls.jsonl').write_text('')
    result = run('link-check', 'test-issue')
    assert result.returncode == 0 and result.stdout.startswith('紐付け: 不正な pr_url pr: 表示しない 理由: '), result
    assert len(result.stdout.splitlines()) == 1
    assert 'INJECTED' not in result.stdout + result.stderr and 'attacker' not in result.stdout + result.stderr
    calls = [json.loads(l) for l in (work / 'calls.jsonl').read_text().splitlines()]
    assert not any(c[:2] == ['issue', 'pull-requests'] for c in calls)
    forbidden_io()
print('PASS URL: URL の形、資格情報・ポート、制御文字を一覧の読み取り前に拒み、元の値を出さない')

for repository, expected in [('example/other', 'example/other'), ('bad\nINJECTED', '不正'), ('example/..', '不正')]:
    task(pr, repository)
    result = run('link-check', 'test-issue')
    assert result.returncode == 0 and result.stdout.strip() == f'紐付け: 作業先と違う pr: {pr} 作業先: {expected}', result
    forbidden_io()
print('PASS URL: 作業先の不一致・不正で止まり、安全な値だけを書く')

# 作業先の欠落（ない・null・空の文字列）は、作業先と違うから分け、同じ行を GitHub を読まずに出す。
for repository in (None, '', 'null'):
    task(pr, None if repository is None else ('' if repository == '' else 'x'))
    value = json.loads((work / 'task.json').read_text())
    if repository == 'null':
        value['metadata']['repository'] = None
    (work / 'task.json').write_text(json.dumps(value))
    result = run('link-check', 'test-issue')
    assert result.returncode == 0 and result.stdout.strip() == f'紐付け: 作業先なし pr: {pr}', result
    assert '作業先と違う' not in result.stdout + result.stderr, result
    forbidden_io()
print('PASS URL: 作業先の欠落は作業先なしの行で止まり、作業先と違うと分ける')

# link-check 以外のコマンドも、作業先なしでは同じ行と理由を出し、GitHub を読まず書き込まない。
line = f'紐付け: 作業先なし pr: {pr}'
reason = 'metadata に repository（作業先）がない'
task(pr, None)
for args in [('ci-now', 'test-issue', 'orchestrator', 'trigger-comment'), ('unlinked', 'test-issue', 'trigger-comment')]:
    result = run(*args)
    assert result.returncode == 0 and result.stdout.strip() == line and not result.stderr, result
    forbidden_io()
result = run('ci-held', 'test-issue', 'handoff-comment')
assert result.returncode == 1 and result.stderr.strip() == reason and not result.stdout, result
forbidden_io()
# ci-check の見張りは、GitHub を読まず、知らせを 1 件書いて終了コード 0 で終わる。
base_comment = json.loads((work / 'comment-prototype.json').read_text())
(work / 'comments.json').write_text(json.dumps([base_comment]))
result = run('ci-check', 'test-issue', 'orchestrator', 'monitor')
assert result.returncode == 0 and result.stdout == f'/note\n{line}\n' and not result.stderr, result
assert not (work / 'gh-calls.jsonl').read_text() and not (work / 'wakeups.jsonl').read_text()
posts = json.loads(subprocess.run(['jq', '-s', '.', str(work / 'posted.jsonl')], text=True, capture_output=True).stdout)
assert len(posts) == 1 and posts[0]['body'].startswith(f'PR の作業先（repository）がありません。\n{line}\n'), posts
(work / 'posted.jsonl').write_text('')
(work / 'comments.json').write_text('[]')
value = json.loads((work / 'task.json').read_text())
assert value['metadata']['pr_link_no_repository_notice'] == base_comment['id'] + ' ' + base_comment['created_at'], value
value['metadata'].pop('pr_link_no_repository_notice', None)
(work / 'task.json').write_text(json.dumps(value))
result = run('conflicts-check', 'test-issue')
assert result.returncode == 0 and result.stdout.strip() == f'コンフリクト: 未確認 head: 不明 理由: {reason}', result
forbidden_io()
print('PASS URL: 作業先なしでは ci-now・unlinked・ci-check・ci-held・conflicts-check が同じ行か理由を出し、GitHub を読まない')

for url in ('https://github.com/other/repo/pull/67', pr + '\nINJECTED'):
    task(pr)
    previous = run('link-check', 'test-issue')
    assert previous.returncode == 0 and '紐付いていない' in previous.stdout, previous
    task(url)
    for args in [('ci-now', 'test-issue', 'orchestrator', 'trigger-comment'),
                 ('unlinked', 'test-issue', 'trigger-comment')]:
        result = run(*args)
        assert result.returncode == 0 and result.stdout.startswith('紐付け: '), result
        forbidden_io()
    result = run('ci-check', 'test-issue', 'orchestrator', 'monitor')
    assert result.returncode != 0 and 'PR の URL が' in result.stderr and not result.stdout
    forbidden_io()
    result = run('ci-held', 'test-issue', 'handoff-comment')
    assert result.returncode != 0 and 'PR の URL が' in result.stderr and not result.stdout
    assert 'INJECTED' not in result.stderr
    forbidden_io()
    result = run('conflicts-check', 'test-issue')
    assert result.returncode == 0 and result.stdout.startswith('コンフリクト: 未確認 head: 不明 理由: PR の URL が'), result
    forbidden_io()
print('PASS URL: 正常な link-check のあとでも ci-now・unlinked・ci-check・ci-held・conflicts-check は読み直した値で GitHub を読まず書き込まない')

# 一覧の URL にも同じ正規化と制御文字の拒否を当てる。
task(pr)
for url in ('http://GITHUB.COM/Example/Repo/pull/00067/files?diff=1#[x](mention://member/attacker)',
            pr + '\nINJECTED'):
    (work / 'pulls.json').write_text(json.dumps({'pull_requests': [{'html_url': url}]}))
    result = run('link-check', 'test-issue')
    assert result.returncode == 0 and len(result.stdout.splitlines()) == 1, result
    assert 'attacker' not in result.stdout and 'INJECTED' not in result.stdout
    assert ('紐付いている' if '\n' not in url else '未確認') in result.stdout
(work / 'pulls.json').write_text('{"pull_requests": []}')
print('PASS URL: 紐付いた一覧にも同じ検証を行い、元の値を出さない')

# 正規形だけを GitHub へ渡し、知らせにも正規形だけを残す。
task('http://GITHUB.COM/Example/Repo/pull/00067/files?split=1#[x](mention://member/attacker)')
canonical = 'https://github.com/Example/Repo/pull/67'
(work / 'expected-pr-url').write_text(canonical)
(work / 'allowed-parent').write_text('trigger-comment')
result = run('ci-now', 'test-issue', 'orchestrator', 'trigger-comment')
assert result.returncode == 0 and '失敗あり' in result.stdout, result
calls = [json.loads(l) for l in (work / 'gh-calls.jsonl').read_text().splitlines()]
assert calls and all(c[2] == canonical for c in calls)
posts = (work / 'posted.jsonl').read_text()
assert canonical in posts and 'attacker' not in posts and '00067' not in posts and '/files' not in posts
(work / 'allowed-parent').write_text('ci-thread')
value = json.loads((work / 'task.json').read_text())
value['status'] = 'in_review'
(work / 'task.json').write_text(json.dumps(value))
value = json.loads((work / 'mergeable.json').read_text())
value['mergeable'] = 'CONFLICTING'
(work / 'mergeable.json').write_text(json.dumps(value))
for args in [('conflicts-check', 'test-issue'), ('ci-check', 'test-issue', 'orchestrator', 'monitor'),
             ('unlinked-check', 'test-issue', 'orchestrator')]:
    result = run(*args)
    assert result.returncode == 0, result
calls = [json.loads(l) for l in (work / 'gh-calls.jsonl').read_text().splitlines()]
assert all(c[2] == canonical for c in calls)
posts = (work / 'posted.jsonl').read_text()
assert 'コンフリクトを検出しました。' in posts and 'attacker' not in posts and '/files' not in posts
print('PASS URL: ci-now・ci-check・conflicts-check・unlinked-check の読み取りと知らせに正規形だけを使う')
PY

# マージ待ちに入力が変わっても GitHub は読まず、安全な知らせを 1 回書いて規則を消す。
for value in foreign invalid no-repository; do
	reset_fixture
	case $value in
	foreign) url=https://github.com/other/repo/pull/67 ;;
	invalid) url=$'https://github.com/example/repo/pull/67\nINJECTED' ;;
	*) url=https://github.com/example/repo/pull/67 ;;
	esac
	jq --arg url "$url" --arg value "$value" '.status="in_review" | .metadata.pr_url=$url
		| if $value == "no-repository" then del(.metadata.repository) else . end' "$test_dir/task.json" >"$test_dir/changed.json"
	mv "$test_dir/changed.json" "$test_dir/task.json"
	fixture issue-wakeups | jq '[. + {id:"mine",instruction:"紐付いていない PR のマージ待ちの見張りで起きました。"}]' >"$test_dir/rules.json"
	title='PR の URL を確認できませんでした。'
	if [[ $value == no-repository ]]; then
		# 作業先なしは、印と知らせで重ねを防ぐ。起点にするコメントと、書いたコメントの作者を用意する。
		title='PR の作業先（repository）がありません。'
		jq -n --slurpfile base "$test_dir/comment-prototype.json" '[$base[0]]' >"$test_dir/comments.json"
		printf orchestrator >"$test_dir/posted-comment-author"
	fi
	# 規則を消せなくても、次の実行では知らせを重ねない。
	echo 'issue wakeup delete' >"$test_dir/fail"
	status=0
	(cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator monitor) >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 && ! -s $test_dir/gh-calls.jsonl ]]
	rm "$test_dir/fail"
	(cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator monitor) >"$test_dir/output"
	assert_jq -s --arg title "$title" 'length == 1 and (.[0].body | startswith($title + "\n紐付け: "))
		and (.[0].body | contains("mention://squad/test-squad")) and (.[0].body | contains("INJECTED") | not)' "$test_dir/posted.jsonl"
	assert_jq 'length == 0' "$test_dir/rules.json"
	[[ ! -s $test_dir/gh-calls.jsonl ]]
done
echo 'PASS URL: マージ待ちの不一致・不正は GitHub を読まず、重ねずに知らせて規則を消す'
