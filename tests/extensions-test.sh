#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/extensions.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
python3 - "$root" "$test_dir" <<'PY'
import importlib.util
import json
import sys
from pathlib import Path

kit, work = map(Path, sys.argv[1:])
spec = importlib.util.spec_from_file_location('extensions', kit / 'lib/extensions.py')
module = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(module)
ext = work / 'extension'
ext.mkdir()
(ext / 'kit-version').write_text((kit / 'VERSION').read_text())
(ext / 'instructions').mkdir()
(ext / 'instructions/qa.md').write_text('## Project checks\n\nRead the project test manual.\n')
patch = {'qa': {'skills': ['browser-check'], 'max_concurrent_tasks': 2, 'mcp_config': {'mcpServers': {'browser': {'command': 'browser-tool'}}}, 'instructions_file': 'instructions/qa.md'}}
(ext / 'additions.json').write_text(json.dumps(patch))
(ext / 'agents').mkdir()
(ext / 'agents/helper.md').write_text('---\nname: "{{project_key}}-helper-{{member_key}}"\ndescription: Extra helper\nmodel: gpt-6.2-sol\nthinking_level: high\nskills: squad-handoff\n---\n\nHelp the project.\n')
(ext / 'monitor').mkdir()
(ext / 'monitor/squad-custom-check').write_text('#!/bin/bash\n# multica-squad-kit-managed\necho check\n')
(ext / 'skills/browser-check').mkdir(parents=True)
(ext / 'skills/browser-check/SKILL.md').write_text('---\nname: browser-check\ndescription: Project browser checks\n---\n\nRun project checks.\n')
(ext / 'autopilots.md').write_text('## Extra {{project_key}} {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.helper.name}}\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\nRun checks.\n```\n')
module.materialize(kit, ext, work / 'combined')
qa = (work / 'combined/common/agents/qa.md').read_text()
assert 'skills: squad-handoff, verify, browser-check' in qa
assert 'max_concurrent_tasks: 2' in qa
assert qa.endswith('Read the project test manual.\n\n')
assert (kit / 'common/agents/qa.md').read_text() in qa.replace('skills: squad-handoff, verify, browser-check', 'skills: squad-handoff, verify').replace('\nmax_concurrent_tasks: 2', '')
assert (work / 'combined/extension-roles').read_text() == 'helper'
assert json.loads((work / 'combined/extension-mcp.json').read_text())['qa'] == patch['qa']['mcp_config']
assert (work / 'combined/skeleton/.agents/skills/browser-check/SKILL.md').exists()
assert (work / 'combined/common/monitor/squad-custom-check').exists()
print('PASS extensions: 原本を変えず、指示・スキル・MCP・上限・ロール・監視スクリプト・オートパイロットを足す')
assert json.loads((work / 'combined/extension-link-repositories.json').read_text()) == []
(ext / 'link-repositories.json').write_text(json.dumps(['Example/Tools', 'example/tools']))
module.materialize(kit, ext, work / 'with-links')
assert json.loads((work / 'with-links/extension-link-repositories.json').read_text()) == ['example/tools']
assert (work / 'with-links/common/autopilots.md').read_text() == (work / 'combined/common/autopilots.md').read_text()
print('PASS extensions: 紐付け先を正規化し、共通の定義を置き換えずに渡す')

def deny(name):
    try:
        module.materialize(kit, ext, work / name)
    except ValueError:
        return
    raise AssertionError('extension was accepted: ' + name)

for i, invalid in enumerate(({}, 'example/tools', [False], ['https://github.com/example/tools'], ['example/..'], ['example/tools\n'])):
    (ext / 'link-repositories.json').write_text(json.dumps(invalid))
    deny('bad-links-' + str(i))
    assert not (work / ('bad-links-' + str(i))).exists()
(ext / 'link-repositories.json').write_text('{')
deny('bad-links-json')
(ext / 'link-repositories.json').unlink()
print('PASS extensions: 不正な紐付け先は結合ファイルを作る前に拒否する')

(ext / 'kit-version').write_text('v0.0.0\n')
deny('wrong-version')
assert not (work / 'wrong-version').exists()
(ext / 'kit-version').write_text((kit / 'VERSION').read_text())
(ext / 'additions.json').write_text(json.dumps({'qa': {'instructions': 'replace'}}))
deny('replace-instructions')
(ext / 'additions.json').write_text('{}')
(ext / 'agents/qa.md').write_text('replace')
deny('replace-agent')
(ext / 'agents/qa.md').unlink()
for reserved in ('claude-principal', 'codex-principal'):
    (ext / 'agents' / (reserved + '.md')).write_text('replace')
    deny('replace-' + reserved)
    (ext / 'agents' / (reserved + '.md')).unlink()
(ext / 'monitor/squad-pr-watch').write_text('replace')
deny('replace-monitor')
(ext / 'monitor/squad-pr-watch').unlink()
print('PASS extensions: バージョンの違いは配置前に止め、指示・ロール・監視スクリプトの置き換えを拒否する')

comment_roles = ('claude-implementer', 'codex-implementer', 'claude-fixer', 'codex-fixer', 'claude-code-reviewer', 'codex-code-reviewer')
comment_ext = work / 'comment-extension'
(comment_ext / 'instructions').mkdir(parents=True)
(comment_ext / 'kit-version').write_text((kit / 'VERSION').read_text())
comment_types = '## 残すコメントの型\n\n- `# pylint: disable=<コード>`: 導入先の lint が読む\n'
(comment_ext / 'instructions/comments.md').write_text(comment_types)
(comment_ext / 'additions.json').write_text(json.dumps({role: {'instructions_file': 'instructions/comments.md'} for role in comment_roles}))
module.materialize(kit, comment_ext, work / 'comment-types')
agents = Path('common/agents')
for role in comment_roles:
    original = (kit / agents / (role + '.md')).read_text()
    added = (work / 'comment-types' / agents / (role + '.md')).read_text()
    rule = (kit / 'common/skills/squad-handoff/references/' / ('role-code-reviewer.md' if role.endswith('code-reviewer') else 'work-check.md')).read_text()
    assert '`## 残すコメントの型` のセクションの形' in rule or '拡張の指示の `## 残すコメントの型` のセクションにある形' in rule, role
    assert '\n## 残すコメントの型\n' not in original, role
    assert added == original + '\n' + comment_types + '\n', role
for original in sorted((kit / agents).glob('*.md')):
    if original.stem not in comment_roles:
        assert (work / 'comment-types' / agents / original.name).read_bytes() == original.read_bytes(), original.name
print('PASS extensions: 残すコメントの型は、実装・修正・コードレビューの 6 つのロールの指示の末尾に足され、ほかのロールは変わらない')

index_ext = work / 'index-extension'
(index_ext / 'instructions').mkdir(parents=True)
(index_ext / 'kit-version').write_text((kit / 'VERSION').read_text())
index_note = '## 導入先の確認\n\n- 導入先のテストを実行する\n'
(index_ext / 'instructions/index.md').write_text(index_note)
(index_ext / 'additions.json').write_text(json.dumps({'claude-implementer': {'instructions_file': 'instructions/index.md'}}))
index_original = (kit / agents / 'claude-implementer.md').read_text()
assert '\n## 場面と読む所\n' in index_original
for run in ('first', 'second'):
    module.materialize(kit, index_ext, work / ('index-' + run))
index_added = (work / 'index-first' / agents / 'claude-implementer.md').read_text()
assert (work / 'index-second' / agents / 'claude-implementer.md').read_text() == index_added
assert index_added == index_original + '\n' + index_note + '\n'
assert index_added.count(index_note) == 1
assert index_added.index('## このプロジェクトの値') < index_added.index(index_note)
print('PASS extensions: 索引の形のロールに instructions_file を足し、2 回実行しても足した文は指示の末尾に 1 回だけ入る')

stale_ext = work / 'stale-extension'
for directory in ('agents', 'instructions/nested', 'skills/verify/scripts', 'skills/browser-check', 'monitor'):
    (stale_ext / directory).mkdir(parents=True)
(stale_ext / 'kit-version').write_text((kit / 'VERSION').read_text())
helper = '---\nname: "{{project_key}}-helper-{{member_key}}"\ndescription: planner helper\nmodel: gpt-6.2-sol\nthinking_level: high\nskills: squad-handoff\n---\n\n<!-- IF claude-planner planner -->\nAsk {{agent.planner.name}}.\n<!-- ENDIF -->\n'
(stale_ext / 'agents/helper.md').write_text(helper)
(stale_ext / 'agents/planner.md').write_text('Plan.\n')
(stale_ext / 'instructions/nested/note.md').write_text('planner\n<!-- IF planner -->\nNote.\n<!-- ENDIF -->\n')
(stale_ext / 'instructions/.DS_Store').write_bytes(b'\x00\xff\xfe')
(stale_ext / 'autopilots.md').write_text('## Stale {{project_key}} {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.planner.name}}\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\nRun checks.\n```\n')
verify_skill = '---\nname: verify\ndescription: Project verification\n---\n\n<!-- IF planner -->\nAsk {{agent.planner.name}}.\n'
(stale_ext / 'skills/verify/SKILL.md').write_text(verify_skill)
(stale_ext / 'skills/verify/scripts/check.sh').write_text('echo {{agent.planner.name}}\n')
(stale_ext / 'skills/browser-check/SKILL.md').write_text('---\nname: browser-check\ndescription: Project browser checks\n---\n\nAsk {{agent.planner.name}}.\n')
(stale_ext / 'monitor/squad-custom-check').write_text('#!/bin/bash\n# multica-squad-kit-managed\necho {{agent.planner.name}}\n')
(stale_ext / 'additions.json').write_text('{\n  "qa": {},\n  "planner": {}\n}\n')

def stale_lines(name):
    try:
        module.materialize(kit, stale_ext, work / name)
    except module.LinesError as error:
        assert not (work / name).exists()
        return error.lines
    raise AssertionError('extension was accepted: ' + name)

def old_key(*places):
    return [f'拡張: {place}: 古いロールのキー planner は使えません。claude-planner か codex-planner に直してください。' for place in places]

assert stale_lines('stale') == old_key('agents/helper.md:9', 'agents/helper.md:10', 'instructions/nested/note.md:2', 'autopilots.md:4', 'skills/verify/SKILL.md:7', 'additions.json:3', 'agents/planner.md:1')
(stale_ext / 'additions.json').write_text('{\n  "qa": {},\n  "plann\\u0065r": {}\n}\n')
assert stale_lines('stale-escaped')[-2:] == old_key('additions.json:1', 'agents/planner.md:1')
print('PASS extensions: 古いロールのキー planner は、ファイルと行をすべて示して、原本を写す前に止める')

reviewer_ext = work / 'stale-reviewer-extension'
for directory in ('agents', 'instructions'):
    (reviewer_ext / directory).mkdir(parents=True)
(reviewer_ext / 'kit-version').write_text((kit / 'VERSION').read_text())
old_reviewers = ('code-reviewer', 'ux-reviewer', 'security-reviewer', 'performance-reviewer')

def reviewer_lines(name):
    try:
        module.materialize(kit, reviewer_ext, work / name)
    except module.LinesError as error:
        assert not (work / name).exists()
        return error.lines
    raise AssertionError('extension was accepted: ' + name)

def old_reviewer_key(old, *places):
    return [f'拡張: {place}: 古いロールのキー {old} は使えません。claude-{old} か codex-{old} に直してください。' for place in places]

for old in old_reviewers:
    (reviewer_ext / 'instructions/note.md').write_text(f'Ask {{{{agent.{old}.name}}}}.\n<!-- IF {old} -->\nNote.\n<!-- ENDIF -->\n')
    (reviewer_ext / 'agents' / (old + '.md')).write_text('Review.\n')
    (reviewer_ext / 'additions.json').write_text('{\n  "qa": {},\n  "%s": {}\n}\n' % old)
    assert reviewer_lines('stale-' + old) == old_reviewer_key(old, 'instructions/note.md:1', 'instructions/note.md:2', 'additions.json:3', f'agents/{old}.md:1')
    (reviewer_ext / 'agents' / (old + '.md')).unlink()
(reviewer_ext / 'instructions/note.md').write_text('Ask {{agent.code-reviewer.name}} and {{agent.ux-reviewer.name}}.\n')
(reviewer_ext / 'additions.json').write_text('{}')
assert reviewer_lines('stale-both') == old_reviewer_key('code-reviewer', 'instructions/note.md:1') + old_reviewer_key('ux-reviewer', 'instructions/note.md:1')
print('PASS extensions: 古いレビューのキー 4 つも、ファイルと行を示して、原本を写す前に止める')

(reviewer_ext / 'instructions/note.md').write_text('<!-- IF claude-code-reviewer codex-code-reviewer -->\nAsk {{agent.claude-code-reviewer.name}}.\n<!-- ENDIF -->\n')
(reviewer_ext / 'additions.json').write_text('{"claude-ux-reviewer": {"instructions_file": "instructions/note.md"}}')
module.materialize(kit, reviewer_ext, work / 'reviewer-fixed')
for role in ('claude', 'codex'):
    for viewpoint in ('code', 'ux', 'security', 'performance'):
        key = f'{role}-{viewpoint}-reviewer'
        (reviewer_ext / 'agents' / (key + '.md')).write_text('Review.\n')
        try:
            module.materialize(kit, reviewer_ext, work / ('replace-' + key))
        except module.LinesError as error:
            raise AssertionError('new key must stop as replacement, not as old key: ' + key) from error
        except Exception as error:
            assert '原本のロールは置き換えられません' in str(error), str(error)
        else:
            raise AssertionError('replacement was accepted: ' + key)
        (reviewer_ext / 'agents' / (key + '.md')).unlink()
print('PASS extensions: 新しい 8 つのキーに直すと通り、新しいキーのロールは原本の置き換えとして止める')

(stale_ext / 'agents/planner.md').unlink()
(stale_ext / 'agents/helper.md').write_text(helper.replace('claude-planner planner', 'claude-planner codex-planner').replace('agent.planner.', 'agent.claude-planner.'))
(stale_ext / 'instructions/nested/note.md').write_text('planner\n<!-- IF codex-planner -->\nNote.\n<!-- ENDIF -->\n')
(stale_ext / 'autopilots.md').write_text((stale_ext / 'autopilots.md').read_text().replace('agent.planner.', 'agent.codex-planner.'))
(stale_ext / 'skills/verify/SKILL.md').write_text(verify_skill.replace('agent.planner.', 'agent.claude-planner.'))
(stale_ext / 'additions.json').write_text('{"claude-planner": {"max_concurrent_tasks": 2}, "codex-planner": {}}')
module.materialize(kit, stale_ext, work / 'fixed')
assert (work / 'fixed/skeleton/.agents/skills/browser-check/SKILL.md').read_text() == (stale_ext / 'skills/browser-check/SKILL.md').read_text()
assert (work / 'fixed/skeleton/.agents/skills/verify/scripts/check.sh').exists()
print('PASS extensions: 新しいキーに直すと通り、写すだけのスキルと監視スクリプトの planner は止めない')
PY
/bin/bash -s -- "$root" "$test_dir" <<'SH'
set -euo pipefail
die() { printf '%s\n' "$*" >&2; exit 1; }
root=$1; test_dir=$2
source "$root/lib/ui.sh"
source "$root/lib/questions.sh"
source "$root/lib/render.sh"
source "$root/lib/extensions.sh"
mkdir "$test_dir/fresh-clone"
cp -R "$root/common" "$root/skeleton" "$root/VERSION" "$test_dir/fresh-clone/"
root=$test_dir/fresh-clone
[[ ! -e $root/tmp ]]
choose_extension <<<''
[[ ! -e $kit_root/tmp ]]
state_root=$test_dir/state
workspace_id=ws-a; project_key=demo; member_key=membera
mkdir -p "$state_root/$workspace_id"
printf '%s\n' '{"roles":["helper"],"autopilots":"## Old demo membera\n"}' >"$state_root/ws-a/demo-membera.extensions.json"
load_extension_inventory
[[ -d $extension_work && $root == "$extension_work" && $root != "$kit_root" ]]
cmp "$kit_root/common/autopilots.md" "$root/common/autopilots.md"
[[ " $template_roles " == *' helper '* && " $extension_disabled_roles " == *' helper '* ]]
grep -q '^## Old demo membera' "$autopilots_known_source"
save_extension_inventory
jq -e '.roles==[] and .autopilots==""' "$extension_inventory" >/dev/null
SH
echo 'PASS extensions: tmp のない原本で拡張なしを選んでも、消したロールとオートパイロットを停止・切り離しの管理対象に残す'

for stale in claude-principal codex-principal; do
	stale_out=$test_dir/stale-${stale}.out
	if /bin/bash -s -- "$root" "$test_dir" "$stale" >"$stale_out" 2>&1 <<'SH'
set -euo pipefail
die() { printf '%s\n' "$*" >&2; exit 1; }
root=$1; test_dir=$2; stale=$3
source "$root/lib/render.sh"
source "$root/lib/extensions.sh"
kit_root=$root
state_root=$test_dir/state-stale
workspace_id=ws-a; project_key=demo; member_key=membera
mkdir -p "$state_root/$workspace_id"
printf '{"roles":["%s"],"autopilots":""}\n' "$stale" >"$state_root/ws-a/demo-membera.extensions.json"
load_extension_inventory
printf '%s\n' "登録対象から外れたロール: ${extension_disabled_roles:-}"
SH
	then
		cat "$stale_out" >&2
		echo "FAIL extensions: 以前の拡張の ${stale} が原本のロールと衝突しても止まらない" >&2
		exit 1
	fi
	grep -q "以前の拡張のロールのキー「${stale}」が原本のロールと同じです" "$stale_out"
	! grep -q '登録対象から外れたロール' "$stale_out"
done
/bin/bash -s -- "$root" "$test_dir" <<'SH'
set -euo pipefail
die() { printf '%s\n' "$*" >&2; exit 1; }
root=$1; test_dir=$2
source "$root/lib/render.sh"
source "$root/lib/extensions.sh"
kit_root=$root
state_root=$test_dir/state-stale-ok
workspace_id=ws-a; project_key=demo; member_key=membera
mkdir -p "$state_root/$workspace_id"
printf '%s\n' '{"roles":["helper"],"autopilots":""}' >"$state_root/ws-a/demo-membera.extensions.json"
load_extension_inventory
[[ " $extension_disabled_roles " == *' helper '* && " $extension_disabled_roles " != *' claude-principal '* && " $extension_disabled_roles " != *' codex-principal '* ]]
for principal in claude-principal codex-principal; do [[ " $template_roles " == *" $principal "* ]]; done
SH
echo 'PASS extensions: 以前の拡張のキーが原本の最上位のロールと同名なら、登録の前に止め、衝突しないキーは外れたロールとして扱う'

source "$root/lib/autopilots.sh"
cat >"$test_dir/webhook.md" <<'WEBHOOK'
## Issue events {{project_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.orchestrator.name}}
- 実行: `run_only`
- トリガー: `webhook`

```text
Handle issue events.
```
WEBHOOK
autopilot_sections "$test_dir/webhook.md" >"$test_dir/sections.json"
jq -e 'length==1 and .[0].trigger=="webhook" and (.[0]|has("cron")|not)' "$test_dir/sections.json" >/dev/null
for variant in missing unknown mixed; do
 case $variant in
 missing) sed '/^- トリガー:/d' "$test_dir/webhook.md" >"$test_dir/bad.md" ;;
 unknown) sed 's/`webhook`/`other`/' "$test_dir/webhook.md" >"$test_dir/bad.md" ;;
 mixed) sed '/^- トリガー:/a\
- スケジュール: `0 0 * * *`（Asia/Tokyo）
' "$test_dir/webhook.md" >"$test_dir/bad.md" ;;
 esac
 if autopilot_sections "$test_dir/bad.md" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
 [[ -s $test_dir/err ]]
done
echo 'PASS extensions: Webhook の明示を受け取り、指定漏れ・未知の種類・スケジュールの混在を拒否する'

autopilot_sections "$root/common/autopilots.md" >"$test_dir/common.json"
jq -e 'length==3' "$test_dir/common.json" >/dev/null
for variant in no-backticks trailing-space; do
 case $variant in
 no-backticks) sed 's/`webhook`/webhook/' "$test_dir/webhook.md" >"$test_dir/bad.md" ;;
 trailing-space) sed 's/`webhook`$/`webhook` /' "$test_dir/webhook.md" >"$test_dir/bad.md" ;;
 esac
 for position in end middle; do
  cat "$root/common/autopilots.md" "$test_dir/bad.md" >"$test_dir/combined.md"
  if [[ $position == middle ]]; then cat "$test_dir/webhook.md" >>"$test_dir/combined.md"; fi
  if autopilot_sections "$test_dir/combined.md" >"$test_dir/out" 2>"$test_dir/err"; then
   echo "不正なトリガー行を受け付けました: $variant ($position)" >&2
   exit 1
  fi
  grep -q 'オートパイロットの定義が不正' "$test_dir/err"
 done
done
echo 'PASS extensions: 正常な共通定義の後・途中にあるバッククォート欠落と行末空白はエラーで止まる'
