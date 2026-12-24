#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest

python3 - "$root" "$test_dir/py" <<'PY'
import importlib.util
import json
import sys
from pathlib import Path

kit, work = map(Path, sys.argv[1:])
work.mkdir()
spec = importlib.util.spec_from_file_location('extensions', kit / 'lib/extensions.py')
module = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(module)

PREFIX = 'autopilot-targets.json: '
COMMON = '週 1 回の依存ライブラリの脆弱性チェック'
MEMBER = '使用上限の監視'
VALUE_ERROR = '1 文字以上 200 文字以下の 1 行の文字列にし、制御文字・バッククォート・{{・}} を含めないでください'
SCAN = '## Scan {{project_key}} {{repository}}\n\n- 範囲: `repository`\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\nScan {{target.url}} and {{target.path}}.\n```\n'
counter = 0


def attempt(config=None, autopilots=None, raw=None):
    global counter
    counter += 1
    ext = work / f'ext{counter}'
    ext.mkdir()
    (ext / 'kit-version').write_text((kit / 'VERSION').read_text())
    if config is not None:
        (ext / 'autopilot-targets.json').write_text(json.dumps(config, ensure_ascii=False))
    if raw is not None:
        (ext / 'autopilot-targets.json').write_text(raw)
    if autopilots is not None:
        (ext / 'autopilots.md').write_text(autopilots)
    out = work / f'out{counter}'
    try:
        module.materialize(kit, ext, out)
    except module.TargetsError as error:
        return error.lines
    return json.loads((out / 'extension-autopilot-targets.json').read_text())


def lines(*messages):
    return [PREFIX + message for message in messages]


assert attempt() == {}
assert attempt(autopilots=SCAN.replace('{{target.url}}', 'x').replace('{{target.path}}', 'y')) == {}
print('PASS autopilot-targets: 設定がなければ、空の設定を渡す')

config = {
    '未定義の名前': {'example/one': {'a': 'x'}},
    MEMBER: {'example/one': {'a': 'x'}},
    'Scan': {'bad': {'url': 'u'}, 'example/one': {'url': 'u'}, 'Example/One': {'url': 'u', 'path': 'p'}, 'example/two': {'Bad': 'x', 'url': 'a`b', 'path': ''}, 'example/three': []},
    COMMON: 'x',
}
assert attempt(config, SCAN) == lines(
    '未定義の名前: 定義にない名前です',
    f'{MEMBER}: 範囲が repository の定義ではありません',
    'Scan bad: OWNER/REPO の形にしてください',
    'Scan example/one: 値 path がありません',
    'Scan Example/One: example/one と同じリポジトリです',
    'Scan example/two: 値の名前 Bad は英小文字で始め、英小文字・数字・ハイフンだけにしてください',
    f'Scan example/two: 値 url は {VALUE_ERROR}',
    f'Scan example/two: 値 path は {VALUE_ERROR}',
    'Scan example/three: 値はオブジェクトにしてください',
    f'{COMMON}: 対象のリポジトリを 1 つ以上、キーにしたオブジェクトで書いてください。どこにも作らないときは {{}} と書いてください',
)
print('PASS autopilot-targets: 誤りを 1 行ずつ全部返す')

assert attempt(raw='{') == lines('JSON として読めません')
assert attempt(raw='') == lines('JSON として読めません')
assert attempt([COMMON]) == lines('定義の名前をキーにしたオブジェクトにしてください')
assert attempt(raw='{"Scan": {"example/one": {"url": "u", "path": "p"}}, "Scan": {"example/one": {"url": "u", "path": "p"}}}', autopilots=SCAN) == lines('Scan: キーが重なっています')
for bad in ([], None, 'example/one'):
    assert attempt({COMMON: bad}) == lines(f'{COMMON}: 対象のリポジトリを 1 つ以上、キーにしたオブジェクトで書いてください。どこにも作らないときは {{}} と書いてください'), bad
for repo in ('one', 'example/', '/one', 'a/b/c', 'example/..', 'example/.', 'https://github.com/example/one', 'example/one\n'):
    assert attempt({COMMON: {repo: {}}}) == lines(f'{COMMON} {repo}: OWNER/REPO の形にしてください'), repo
print('PASS autopilot-targets: JSON の形・キーの重なり・リポジトリの書き方の誤りを返す')

for label in ('Url', '1a', 'a_b', 'a.b', '', '-a'):
    assert attempt({'Scan': {'example/one': {label: 'x', 'url': 'u', 'path': 'p'}}}, SCAN) == lines(f'Scan example/one: 値の名前 {label} は英小文字で始め、英小文字・数字・ハイフンだけにしてください'), label
for value in ('', 'a' * 201, 'a\nb', 'a\rb', 'a\tb', 'a\x00b', 'a b', 'a`b', 'a{{b', 'a}}b', 1, None, ['a'], {'a': 'b'}):
    assert attempt({'Scan': {'example/one': {'url': value, 'path': 'p'}}}, SCAN) == lines(f'Scan example/one: 値 url は {VALUE_ERROR}'), repr(value)
ok = {'url': 'a' * 200, 'path': '日本語 の値 {x} $y "z"'}
assert attempt({'Scan': {'example/one': ok}}, SCAN) == {'Scan': {'example/one': {'target.url': ok['url'], 'target.path': ok['path']}}}
assert attempt({'Scan': {'example/one': {'url': 'u', 'path': 'p', 'a-1': 'x'}}}, SCAN) == {'Scan': {'example/one': {'target.url': 'u', 'target.path': 'p', 'target.a-1': 'x'}}}
print('PASS autopilot-targets: 値の名前と値の書き方の誤りを返し、使える値は通す')

valid = {'Scan': {'example/one': {'url': 'u', 'path': 'p'}}}
heading = SCAN.replace('## Scan {{project_key}}', '## Scan {{target.url}} {{project_key}}')
assert attempt(valid, heading) == lines('Scan: target.url は指示の中にだけ書けます')
schedule = SCAN.replace('`0 0 * * 1`', '`{{target.url}}`')
assert attempt(valid, schedule) == lines('Scan: target.url は指示の中にだけ書けます')
scope = SCAN.replace('- 範囲: `repository`', '- 範囲: `repository`\n- 補足: {{target.path}}')
assert attempt(valid, scope) == lines('Scan: target.path は指示の中にだけ書けます')
before = SCAN.replace('\n```text', '\n{{target.url}}\n\n```text')
assert attempt(valid, before) == lines('Scan: target.url は指示の中にだけ書けます')
after = SCAN + '\n補足は {{target.path}}\n'
assert attempt(valid, after) == lines('Scan: target.path は指示の中にだけ書けます')
assert attempt(autopilots=heading) == lines('Scan: target.url は指示の中にだけ書けます', 'Scan: target.url を使うので、対象のリポジトリと値を書いてください', 'Scan: target.path を使うので、対象のリポジトリと値を書いてください')
member = SCAN.replace('`repository`', '`member`')
assert attempt(autopilots=member) == lines('Scan: 範囲が repository の定義だけが target.url を使えます', 'Scan: 範囲が repository の定義だけが target.path を使えます')
assert attempt({'Scan': {'example/one': {'url': 'u', 'path': 'p'}}}, member) == lines('Scan: 範囲が repository の定義ではありません')
assert attempt(valid, SCAN) == {'Scan': {'example/one': {'target.url': 'u', 'target.path': 'p'}}}
print('PASS autopilot-targets: target.* を見出し・スケジュール・範囲・指示の外に書くと誤りにする')

bad_refs = ('{{target.}}', '{{target.branch }}', '{{target./branch}}', '{{target.*}}', '{{target.branch}', '{{target.branch')
placements = {
    '見出し': lambda ref: SCAN.replace('## Scan {{project_key}}', '## Scan ' + ref + ' {{project_key}}'),
    'スケジュール': lambda ref: SCAN.replace('`0 0 * * 1`', '`' + ref + '`'),
    '指示の前': lambda ref: SCAN.replace('\n```text', '\n' + ref + '\n\n```text'),
    '指示の中': lambda ref: SCAN.replace('Scan {{target.url}}', 'Scan ' + ref + ' {{target.url}}'),
    '指示の後': lambda ref: SCAN + '\n補足は ' + ref + '\n',
}
for place, build in placements.items():
    for ref in bad_refs:
        result = attempt(valid, build(ref))
        assert isinstance(result, list) and any(line.startswith(PREFIX + 'Scan: ' + ref.rstrip('}')) and '{{target.<値の名前>}} の形で書いてください' in line for line in result), (place, ref, result)
assert attempt(autopilots=SCAN.replace('{{target.url}}', '{{target.}}').replace('{{target.path}}', 'y')) == lines('Scan: {{target.}} は {{target.<値の名前>}} の形で書いてください')
assert attempt(valid, SCAN) == {'Scan': {'example/one': {'target.url': 'u', 'target.path': 'p'}}}
print('PASS autopilot-targets: 書式の崩れた {{target.…}} を、どこに書いても登録の前に止める')

guard = '## ' + MEMBER + ' {{project_key}} {{repository}}\n\n- 範囲: `repository`\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\nx\n```\n'
assert attempt({MEMBER: {'example/app': {}}}, guard) == lines(f'{MEMBER}: 同じ名前の定義が 2 つ以上あります')
assert attempt({MEMBER: {'example/app': {}}}) == lines(f'{MEMBER}: 範囲が repository の定義ではありません')
print('PASS autopilot-targets: 原本の member の定義と同名の repository の定義を設定に書くと止める')

assert attempt({COMMON: {}}) == {COMMON: {}}
assert attempt({COMMON: {}, 'Dependabot の PR の週次の確認': {'example/one': {}}}) == {COMMON: {}, 'Dependabot の PR の週次の確認': {'example/one': {}}}
assert attempt({MEMBER: {}}) == lines(f'{MEMBER}: 範囲が repository の定義ではありません')
assert attempt({'未定義': {}}) == lines('未定義: 定義にない名前です')
assert attempt({'Scan': {}}, SCAN) == {'Scan': {}}
assert attempt({'Scan': {}}, SCAN + '\n' + SCAN.replace('{{repository}}', '{{member_key}}')) == lines('Scan: 同じ名前の定義が 2 つ以上あります')
print('PASS autopilot-targets: 空の対象 {} は repository の定義だけで通し、どこにも作らないマークとして残す')

assert attempt({COMMON: {'Example/One': {}}}) == {COMMON: {'example/one': {}}}
for name in (COMMON + ' ', COMMON.replace(' ', ''), COMMON.replace(' 1 ', ' １ '), COMMON.replace('週 1 回の', '')):
    assert attempt({name: {'example/one': {}}}) == lines(f'{name}: 定義にない名前です'), name
spaced = '## Scan with  spaces {{project_key}}\n\n- 範囲: `repository`\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\nScan {{target.url}}.\n```\n'
assert attempt({'Scan with  spaces': {'example/one': {'url': 'u'}}}, spaced) == {'Scan with  spaces': {'example/one': {'target.url': 'u'}}}
assert attempt({'Scan with spaces': {'example/one': {'url': 'u'}}}, spaced) == lines('Scan with spaces: 定義にない名前です', 'Scan with  spaces: target.url を使うので、対象のリポジトリと値を書いてください')
twice = SCAN + '\n' + SCAN.replace('{{repository}}', '{{member_key}}')
assert attempt({'Scan': {'example/one': {'url': 'u', 'path': 'p'}}}, twice) == lines('Scan: 同じ名前の定義が 2 つ以上あります')
assert attempt(autopilots=twice) == lines(*['Scan: target.%s を使うので、対象のリポジトリと値を書いてください' % label for label in ('url', 'path')] * 2)
print('PASS autopilot-targets: 名前は見出しの最初の {{ の前までを空白ごと読み、同じ名前の定義が 2 つあると誤りにする')

mixed = {'Scan': {'Example/One': {'url': 'U', 'path': 'p'}, 'EXAMPLE/two': {'url': 'u', 'path': 'p'}}}
assert attempt(mixed, SCAN) == {'Scan': {'example/one': {'target.url': 'U', 'target.path': 'p'}, 'example/two': {'target.url': 'u', 'target.path': 'p'}}}
print('PASS autopilot-targets: リポジトリを小文字にそろえて、target.<値の名前> のキーで渡す')

roles = '## Scan {{project_key}}\n\n- 範囲: `repository`\n<!-- IF claude -->\n- 実行: `run_only`\n<!-- ELSE -->\n- 実行: `run_only`\n<!-- ENDIF -->\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\n<!-- IF claude -->\nScan {{target.url}}.\n<!-- ELSE -->\nScan {{target.url}}.\n<!-- ENDIF -->\n```\n'
assert attempt({'Scan': {'example/one': {'url': 'u'}}}, roles) == {'Scan': {'example/one': {'target.url': 'u'}}}
print('PASS autopilot-targets: ロールのマークを挟んだ定義も読める')
PY

run_extension() { (cd "$test_dir" && /bin/bash "$test_dir/package/setup.sh" --extension "$1" <"$test_dir/input" >"$test_dir/out" 2>"$test_dir/err"); }
ext="$test_dir/ext"
mkdir -p "$ext"
cp "$root/VERSION" "$ext/kit-version"
base_input yes
no_registration() {
 [[ ! -e $test_dir/state ]]
 ! grep -vE '\|(config show|auth status|user profile get --output json|(squad|agent|skill|autopilot|workspace|project|repo) list --output json|workspace member list --output json|project resource list .*)$' "$TEST_CALLS"
 [[ -z $(find "$test_dir/package/tmp" -mindepth 1 -print) ]]
}
deny_targets() {
 : >"$TEST_CALLS"
 if run_extension "$ext"; then cat "$test_dir/out" "$test_dir/err"; exit 1; fi
 grep -qF '何も登録していません' "$test_dir/err"
 no_registration
}

printf '{"未定義": {"example/one": {}}, "Dependabot の PR の週次の確認": {"example/one": {"a": ""}}}\n' >"$ext/autopilot-targets.json"
deny_targets
grep -qxF 'autopilot-targets.json: 未定義: 定義にない名前です' "$test_dir/err"
grep -q '^autopilot-targets.json: Dependabot の PR の週次の確認 example/one: 値 a は 1 文字以上' "$test_dir/err"
! grep -qF '? ワークスペース' "$test_dir/err"
printf '{' >"$ext/autopilot-targets.json"
deny_targets
grep -qxF 'autopilot-targets.json: JSON として読めません' "$test_dir/err"
echo 'PASS setup: 設定の誤りは全部表示し、質問・保存・登録の前に止まる'

definition='## %s {{project_key}} {{repository}}\n\n- 範囲: `repository`\n- 実行: `run_only`\n- スケジュール: `0 0 * * 1`（Asia/Tokyo）\n\n```text\n%s\n```\n'
for ref in '{{target.}}' '{{target.branch }}' '{{target./branch}}' '{{target.*}}'; do
 printf "$definition" Scan "Scan $ref." >"$ext/autopilots.md"
 printf '{"Scan": {"example/one": {"branch": "main"}}}\n' >"$ext/autopilot-targets.json"
 deny_targets
 grep -qxF "autopilot-targets.json: Scan: ${ref} は {{target.<値の名前>}} の形で書いてください" "$test_dir/err"
done
printf "$definition" '使用上限の監視' x >"$ext/autopilots.md"
printf '{"使用上限の監視": {"example/one": {}}}\n' >"$ext/autopilot-targets.json"
deny_targets
grep -qxF 'autopilot-targets.json: 使用上限の監視: 同じ名前の定義が 2 つ以上あります' "$test_dir/err"
rm -f "$ext/autopilots.md" "$ext/autopilot-targets.json"
echo 'PASS setup: 書式の崩れた target の参照と、原本の member の定義と同名の定義は、保存・登録の前に止まる'

export TEST_REPOS_FILE="$test_dir/repos.json"
printf '%s\n' '[{"url":"https://github.com/example/one"},{"url":"https://github.com/example/two"},{"url":"https://github.com/example/three"},{"url":"https://github.com/example/four"}]' >"$TEST_REPOS_FILE"
printf '{"%s": {"Example/Two": {}}, "Dependabot の PR の週次の確認": {"example/two": {}}}\n' '週 1 回の依存ライブラリの脆弱性チェック' >"$ext/autopilot-targets.json"
: >"$TEST_CALLS"
TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$ext"
jq -e '.project_key=="demo"' "$test_dir/ext-state/ws-a/demo.json" >/dev/null
echo 'PASS setup: 選んだリポジトリだけを設定に書くと、通常どおり保存する'
rm -rf "$test_dir/ext-state"
printf '{"%s": {"example/two": {}, "Example/Three": {}}, "Dependabot の PR の週次の確認": {"example/four": {}}}\n' '週 1 回の依存ライブラリの脆弱性チェック' >"$ext/autopilot-targets.json"
deny_targets
grep -qxF 'autopilot-targets.json: 週 1 回の依存ライブラリの脆弱性チェック example/three: セットアップで選んでいないリポジトリです' "$test_dir/err"
grep -qxF 'autopilot-targets.json: Dependabot の PR の週次の確認 example/four: セットアップで選んでいないリポジトリです' "$test_dir/err"
! grep -qF 'example/two: セットアップで選んでいない' "$test_dir/err"
echo 'PASS setup: 選んでいないリポジトリを設定に書くと、全部表示して保存・登録の前に止まる'

printf '["example/three"]\n' >"$ext/link-repositories.json"
printf '{"%s": {"example/three": {}}}\n' '週 1 回の依存ライブラリの脆弱性チェック' >"$ext/autopilot-targets.json"
deny_targets
grep -qxF 'autopilot-targets.json: 週 1 回の依存ライブラリの脆弱性チェック example/three: セットアップで選んでいないリポジトリです' "$test_dir/err"
echo 'PASS setup: 紐付けだけのリポジトリを設定に書くと、選んでいないものとして止まる'

rm -f "$ext/autopilot-targets.json" "$ext/link-repositories.json"
TEMPLATE_STATE_ROOT="$test_dir/ext-state" run_extension "$ext"
jq -e '.project_key=="demo"' "$test_dir/ext-state/ws-a/demo.json" >/dev/null
echo 'PASS setup: 設定がなければ、今までどおり保存する'

(
kit=$root
source "$kit/lib/render.sh"
source "$kit/lib/autopilots.sh"
source "$kit/lib/questions.sh"
source "$kit/lib/answers.sh"
source "$kit/lib/project.sh"
die() { echo "$*" >&2; exit 1; }
mc() {
  [[ $* == 'project resource list project-a --output json' ]] || return 1
  printf '%s\n' '[{"resource_type":"github_repo","resource_ref":{"url":"https://github.com/Example/wiki.git"}},{"resource_type":"github_repo","resource_ref":{"url":"https://github.com/Example/app.git"}}]'
}
project_id=project-a
workspace_id=workspace-a
project_work=$test_dir/expansion
mkdir -p "$project_work"
enabled='codex-security-reviewer dependabot-merger usage-monitor'
selected_repositories='[{"repository":"example/wiki","url":"https://github.com/example/wiki"},{"repository":"example/app","url":"https://github.com/example/app"}]'
project_resources
records=$(jq -n --arg roles "$template_roles" 'reduce ($roles|split(" ")[]) as $role ({}; .[$role]={id:("id-"+$role),name:("demo-"+$role+"-owner")})')
jq -n --argjson records "$records" '{project_id:"project-a",project_key:"demo",member_key:"owner",squad_id:"squad-a"} | reduce ($records|to_entries[]) as $r (.; .["agent."+$r.key+".name"]=$r.value.name | .["agent."+$r.key+".id"]=$r.value.id)' >"$project_work/values.json"

legacy_expansion() {
 local repo first=yes
 template_filter "$enabled" "$root/common/autopilots.md" | autopilot_schedule_mark >"$project_work/legacy.filtered"
 printf '[]\n' >"$project_work/legacy.json"
 while IFS= read -r repo; do
  jq --arg repo "$repo" --arg url "https://github.com/Example/${repo#*/}.git" '.+{repository:$repo,repository_url:$url}' "$project_work/values.json" >"$project_work/legacy.values"
  template_apply "$project_work/legacy.values" "$project_work/legacy.filtered" >"$project_work/legacy.rendered"
  autopilot_sections "$project_work/legacy.rendered" >"$project_work/legacy.sections"
  jq --arg repo "$repo" --arg first "$first" --slurpfile sections "$project_work/legacy.sections" '.+[$sections[0][] | select(.scope=="repository" or $first=="yes") | .+{repository:(if .scope=="repository" then $repo else null end)}]' "$project_work/legacy.json" >"$project_work/legacy.new"
  mv "$project_work/legacy.new" "$project_work/legacy.json"
  first=no
 done < <(jq -r '.[].repository' <<<"$selected_repositories")
 autopilot_schedule_minutes "$project_work/legacy.json"
}
legacy_expansion
prepare_autopilots
jq 'map(del(.shared_title))' "$project_work/autopilots.json" >"$project_work/without-shared.json"
cmp "$project_work/legacy.json" "$project_work/without-shared.json"
jq -e '
  [.[] | select(.title | endswith(" example/app"))] |
  length == 2 and all(.[]; .instructions | contains("multica repo checkout https://github.com/Example/app.git "))
' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 拡張がなければ、名前・指示・スケジュールが変更前の展開と一致する'
jq -e 'all(.[]; has("shared_title")) and ([.[]|select(.scope=="repository")|.shared_title]|all) and ([.[]|select(.scope=="member")|.shared_title]|any|not)' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 範囲が repository の原本の定義はタイトルが共通、member の定義は共通でない'

expected=$(python3 -I -c 'import hashlib, sys; print(int(hashlib.sha256((sys.argv[1] + "\n" + sys.argv[2]).encode()).hexdigest()[:8], 16) % 59 + 1)' workspace-a '使用上限の監視 demo-owner')
[[ $(autopilot_schedule_minute workspace-a '使用上限の監視 demo-owner') == "$expected" ]]
jq -e --arg cron "$expected * * * *" 'any(.[]; .title=="使用上限の監視 demo-owner" and .cron==$cron)' "$project_work/autopilots.json" >/dev/null
for title in a b c d e f g h i j k l m n o p q r s t; do
 minute=$(autopilot_schedule_minute workspace-a "$title")
 ((minute >= 1 && minute <= 59))
done
[[ $(autopilot_schedule_minute workspace-a '使用上限の監視 demo-owner') != $(autopilot_schedule_minute workspace-b '使用上限の監視 demo-owner') ]]
jq -e 'all(.[]; .cron | test("^[0-9]+ ") and (test("\\{|\\}|SCHEDULE_MINUTE") | not))' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: スケジュールの分は、ワークスペースと名前の SHA-256 から決まる 1〜59 の値で、ワークスペースが違えば変わる'

minute_root=$test_dir/minute-root
mkdir -p "$minute_root/common"
cat >"$minute_root/common/autopilots.md" <<'DEFINITION'
## Minute check {{project_key}}-{{member_key}}

- 範囲: `member`
- 担当: {{agent.usage-monitor.name}}
- 実行: `run_only`
- スケジュール: `{{schedule_minute}} 9 * * *`（Asia/Tokyo）

指示:

```text
- スケジュール: `{{schedule_minute}}` は指示の中では使えない。
```
DEFINITION
if (root=$minute_root; autopilots_known_source=$minute_root/common/autopilots.md; prepare_autopilots) >/dev/null 2>"$test_dir/minute-err"; then exit 1; fi
grep -qF 'オートパイロットを展開できませんでした。' "$test_dir/minute-err"
sed -i.bak 's/^- スケジュール: `{{schedule_minute}}` は指示の中では使えない。$/分は決まっている。/' "$minute_root/common/autopilots.md"
(root=$minute_root; autopilots_known_source=$minute_root/common/autopilots.md; prepare_autopilots)
jq -e --arg cron "$(autopilot_schedule_minute workspace-a 'Minute check demo-owner') 9 * * *" 'length==1 and .[0].cron==$cron and .[0].instructions=="分は決まっている。\n"' "$project_work/autopilots.json" >/dev/null
if (root=$minute_root; autopilots_known_source=$minute_root/common/autopilots.md; workspace_id=''; prepare_autopilots) >/dev/null 2>"$test_dir/minute-err"; then exit 1; fi
grep -qF 'オートパイロットのスケジュールの分を決めるワークスペースがありません。' "$test_dir/minute-err"
echo 'PASS autopilot-targets: {{schedule_minute}} はスケジュールの行だけで置き換え、指示の中やワークスペースのないときは登録の前に止まる'

exp_ext=$test_dir/exp-extension
mkdir -p "$exp_ext"
cp "$kit/VERSION" "$exp_ext/kit-version"
cat >"$exp_ext/autopilots.md" <<'DEFINITION'
## Extra check {{project_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.codex-security-reviewer.name}}
- 実行: `run_only`
- スケジュール: `0 9 * * 3`（Asia/Tokyo）

指示:

```text
{{repository}} の追加の確認。
## 指示の中の見出し
```
DEFINITION
python3 "$kit/lib/extensions.py" "$kit" "$exp_ext" "$test_dir/no-targets"
root=$test_dir/no-targets
legacy_expansion
prepare_autopilots
jq 'map(del(.shared_title))' "$project_work/autopilots.json" >"$project_work/without-shared.json"
cmp "$project_work/legacy.json" "$project_work/without-shared.json"
jq -e 'length==7 and ([.[]|select(.scope=="member")]|length)==1' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 設定のない拡張も、追加の定義を含めて変更前の展開と一致する'

python3 - "$exp_ext" <<'CONFIG'
import json
import sys
from pathlib import Path
ext = Path(sys.argv[1])
scan = """## DAST の結果の確認 {{project_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.codex-security-reviewer.name}}
- 実行: `run_only`
- スケジュール: `0 9 * * 4`（Asia/Tokyo）

指示:

```text
{{repository}} の {{target.branch}} と {{target.artifact}} を確認する。
## 指示の見出し {{target.branch}}
```
"""
with (ext / 'autopilots.md').open('a') as f:
    f.write('\n' + scan + '\n' + scan.replace('DAST の結果の確認', '別の DAST の確認'))
(ext / 'autopilot-targets.json').write_text(json.dumps({
    'DAST の結果の確認': {'Example/App': {'branch': 'develop', 'artifact': 'zap-report'}},
    '別の DAST の確認': {'example/app': {'branch': 'release/$name "v" {one}', 'artifact': 'other-report'}},
    '週 1 回の依存ライブラリの脆弱性チェック': {'example/app': {}},
    'Dependabot の PR の週次の確認': {'example/app': {}},
}))
CONFIG
python3 "$kit/lib/extensions.py" "$kit" "$exp_ext" "$test_dir/with-targets"
root=$test_dir/with-targets
prepare_autopilots
jq -e 'length==7 and ([.[]|select(.title|startswith("DAST の結果の確認 "))] | length==1 and .[0].repository=="example/app" and .[0].instructions=="example/app の develop と zap-report を確認する。\n## 指示の見出し develop\n" and .[0].cron=="0 9 * * 4" and .[0].timezone=="Asia/Tokyo")' "$project_work/autopilots.json" >/dev/null
jq -e '[.[]|select(.title|startswith("別の DAST の確認 "))] | length==1 and (.[0].instructions|contains("release/$name \"v\" {one} と other-report"))' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: app だけの拡張の定期確認に、定義ごとのブランチと成果物を差し込む'
jq -e '([.[]|select(.title|startswith("週 1 回の依存ライブラリの脆弱性チェック "))]|length)==1 and ([.[]|select(.title|startswith("Dependabot の PR の週次の確認 "))]|length)==1 and all(.[]|select(.title|startswith("週 1 回の依存ライブラリの脆弱性チェック ") or startswith("Dependabot の PR の週次の確認 ")); .repository=="example/app")' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 原本の 2 つを app に絞ると、Wiki の定期確認がない'
jq -e '([.[]|select(.title|startswith("Extra check "))]|length)==2 and ([.[]|select(.scope=="member")]|length)==1' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 設定にない定義は全リポジトリに展開し、member の定義は 1 回だけ展開する'
cp "$root/extension-autopilot-targets.json" "$project_work/targets.keep"
jq '. + {"使用上限の監視": {"example/app": {"branch": "x"}}}' "$project_work/targets.keep" >"$root/extension-autopilot-targets.json"
prepare_autopilots
jq -e '([.[]|select(.scope=="member")]|length)==1 and ([.[]|select(.title|startswith("使用上限の監視"))]|length)==1' "$project_work/autopilots.json" >/dev/null
cp "$project_work/targets.keep" "$root/extension-autopilot-targets.json"
echo 'PASS autopilot-targets: 設定に member の定義の名前があっても、member の定義は絞らない'

python3 - "$root/common/autopilots.md" <<'MEMBER'
import sys
from pathlib import Path
path = Path(sys.argv[1])
path.write_text('{{missing}}\n' + path.read_text() + """
## Member check {{member_key}}

- 範囲: `member`
- 担当: {{agent.usage-monitor.name}}
- 実行: `run_only`
- スケジュール: `0 1 * * 1`（Asia/Tokyo）

```text
{{repository}}
```
""")
MEMBER
prepare_autopilots
jq -e '[.[]|select(.title=="Member check owner")]|length==1 and .[0].repository==null and .[0].instructions=="example/wiki\n"' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 見出し前の文は展開せず、member の指示には最初のリポジトリを使う'

cat >>"$root/common/autopilots.md" <<'SHARED'

## Per member {{member_key}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.usage-monitor.name}}
- 実行: `run_only`
- スケジュール: `0 2 * * 1`（Asia/Tokyo）

```text
{{repository}}
```

## Per project {{project_name}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.usage-monitor.name}}
- 実行: `run_only`
- スケジュール: `0 3 * * 1`（Asia/Tokyo）

```text
{{repository}}
```
SHARED
jq '. + {project_name:"Demo"}' "$project_work/values.json" >"$project_work/values.new" && mv "$project_work/values.new" "$project_work/values.json"
prepare_autopilots
jq -e '([.[]|select(.title|startswith("Per member owner "))]|length==2 and all(.[]; .shared_title==false)) and ([.[]|select(.title|startswith("Per project Demo "))]|length==2 and all(.[]; .shared_title==true))' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 見出しに member_key を入れた repository の定義はタイトルが共通でなく、project_name だけなら共通'

cat >>"$root/common/autopilots.md" <<'BRACED'

## Braced {{{project_name}}} {{repository}}

- 範囲: `repository`
- 担当: {{agent.usage-monitor.name}}
- 実行: `run_only`
- スケジュール: `0 4 * * 1`（Asia/Tokyo）

```text
{{repository}}
```
BRACED
prepare_autopilots
jq -e '([.[]|select(.title|startswith("Braced {Demo} "))]|length==2 and all(.[]; .shared_title==true)) and ([.[]|select(.title|startswith("Per member owner "))]|length==2 and all(.[]; .shared_title==false))' "$project_work/autopilots.json" >/dev/null
echo 'PASS autopilot-targets: 波括弧付きの共通のタイトルは共通、同じ回のメンバーごとのタイトルは共通でない'

old_role_stop() {
 local key=$1 nk=$project_work/nk-work
 shift
 (
  unset autopilots_known_source
  root=$project_work/no-known
  mkdir -p "$nk"
  jq --arg k "$key" '.["agent."+$k+".name"]="Old "+$k | .["agent."+$k+".id"]="old-"+$k' "$project_work/values.json" >"$nk/values.json"
  project_work=$nk
  records=$(jq -c --arg k "$key" '.+{($k):{name:("Old "+$k),id:("old-"+$k)}}' <<<"$records")
  "$@"
 )
}
for old_key in security-reviewer code-reviewer ux-reviewer performance-reviewer planner; do
 cp "$root/common/autopilots.md" "$project_work/known.base"
 {
  cat "$project_work/known.base"
  printf '\n## Old %s check {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.%s.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\nold\n```\n' "$old_key" "$old_key"
 } >"$project_work/known.with-old"
 (autopilots_known_source=$project_work/known.with-old; prepare_autopilots) 2>"$test_dir/old-key-err"
 grep -qF "$old_key" "$test_dir/old-key-err"
 grep -qF "Old $old_key check" "$test_dir/old-key-err"
 grep -qF '登録済みの同じ名前のものは更新も一時停止もされません' "$test_dir/old-key-err"
 jq -e --arg key "$old_key" 'all(.[]; (.title|contains("Old " + $key))|not)' "$project_work/autopilots.json" >/dev/null
 mkdir -p "$project_work/no-known/common"
 cp "$project_work/known.with-old" "$project_work/no-known/common/autopilots.md"
 [[ ! -f $root/extension-autopilot-targets.json ]] || cp "$root/extension-autopilot-targets.json" "$project_work/no-known/"
 if old_role_stop "$old_key" prepare_autopilots >/dev/null 2>"$test_dir/no-known-err"; then exit 1; fi
 [[ $(<"$test_dir/no-known-err") == *'未知のロールがオートパイロットの担当です。'* ]]
done
echo 'PASS autopilot-targets: 以前の拡張の記録に古いキーの担当があっても、オートパイロットの準備は止まらず通知する。記録がなければ未知のロールで止まる'
for old_key in security-reviewer code-reviewer ux-reviewer performance-reviewer planner; do
 cp "$root/common/autopilots.md" "$project_work/known.base"
 {
  cat "$project_work/known.base"
  printf '\n<!-- IF %s -->\n## Marked %s check {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.usage-monitor.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\nold\n```\n<!-- ENDIF -->\n' "$old_key" "$old_key"
 } >"$project_work/known.with-mark"
 (autopilots_known_source=$project_work/known.with-mark; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/old-mark-err"
 grep -qF "Marked $old_key check" "$test_dir/old-mark-err"
 grep -qF '登録済みの同じ名前のものは更新も一時停止もされません' "$test_dir/old-mark-err"
 grep -qF "$test_dir/record.json" "$test_dir/old-mark-err"
 [[ $(grep -c "^[^+].*Marked $old_key check" "$test_dir/old-mark-err") == 1 ]]
 jq -e --arg key "$old_key" 'all(.[]; (.title|contains("Marked " + $key))|not)' "$project_work/autopilots.json" >/dev/null
 jq -e --arg key "$old_key" 'all(.[]; (.title|contains("Marked " + $key))|not)' "$project_work/autopilots.known" >/dev/null
 mkdir -p "$project_work/no-known/common"
 cp "$project_work/known.with-mark" "$project_work/no-known/common/autopilots.md"
 [[ ! -f $root/extension-autopilot-targets.json ]] || cp "$root/extension-autopilot-targets.json" "$project_work/no-known/"
 cp "$root/common/autopilots.md" "$project_work/autopilots.backup"
 printf '\n' >>"$root/common/autopilots.md"
 sed -n '/^## Marked /,/^<!-- ENDIF -->$/p' "$project_work/known.with-mark" | sed '$d' >>"$root/common/autopilots.md"
 { cat "$root/common/autopilots.md"; tail -c "+$(($(wc -c <"$project_work/known.base")+1))" "$project_work/known.with-mark"; } >"$project_work/known.with-mark-same"
 (autopilots_known_source=$project_work/known.with-mark-same; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/same-name-err"
 cp "$project_work/autopilots.backup" "$root/common/autopilots.md"
 [[ ! -s $test_dir/same-name-err ]]
 sed "s/^<!-- IF $old_key -->\$/<!-- IF $old_key qa -->/" "$project_work/known.with-mark" >"$project_work/known.multi"
 (autopilots_known_source=$project_work/known.multi; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/multi-key-err"
 [[ ! -s $test_dir/multi-key-err ]]
 jq -e --arg key "$old_key" 'any(.[]; .title|contains("Marked " + $key))' "$project_work/autopilots.known" >/dev/null
 (autopilots_known_source=$project_work/known.with-mark; extension_inventory=$test_dir/record.json; project_id=project-1; question_actor_id=owner-1; plan_paused_autopilots 'Per owner' '[]' '[]') 2>"$test_dir/old-mark-plan-err"
 [[ ! -s $test_dir/old-mark-plan-err ]]
 if (unset autopilots_known_source; root=$project_work/no-known; project_id=project-1; question_actor_id=owner-1; plan_paused_autopilots 'Per owner' '[]' '[]') >/dev/null 2>"$test_dir/no-known-err"; then exit 1; fi
 [[ $(<"$test_dir/no-known-err") == *'未知のロール'*'のマークが不正です。'* ]]
 if (unset autopilots_known_source; root=$project_work/no-known; prepare_autopilots) >/dev/null 2>"$test_dir/no-known-err"; then exit 1; fi
 [[ $(<"$test_dir/no-known-err") == *'未知のロール'*'のマークが不正です。'* ]]
done
echo 'PASS autopilot-targets: 以前の拡張の記録の条件のマークに古いキーがあっても、準備は止まらず記録の場所を通知する。記録がなければ未知のロールで止まる'
for old_key in security-reviewer planner; do
 cp "$root/common/autopilots.md" "$project_work/known.base"
 {
  cat "$project_work/known.base"
  printf '\n<!-- IF %s -->\n## Both %s check {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.%s.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\nold\n```\n<!-- ENDIF -->\n' "$old_key" "$old_key" "$old_key"
 } >"$project_work/known.both"
 (autopilots_known_source=$project_work/known.both; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/both-err"
 [[ $(grep -c "Both ${old_key} check" "$test_dir/both-err") == 1 ]]
 grep -qF '登録済みの同じ名前のものは更新も一時停止もされません' "$test_dir/both-err"
 jq -e --arg key "$old_key" 'all(.[]; (.title|contains("Both " + $key))|not)' "$project_work/autopilots.json" >/dev/null
 {
  cat "$project_work/known.base"
  printf '\n<!-- IF %s -->\n## Interp {{member_key}} {{agent.%s.name}}\n\n- 範囲: `member`\n- 担当: {{agent.usage-monitor.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\nold\n```\n<!-- ENDIF -->\n' "$old_key" "$old_key"
 } >"$project_work/known.interp"
 (autopilots_known_source=$project_work/known.interp; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/interp-err"
 grep -qF "Interp" "$test_dir/interp-err"
 grep -qF '登録済みの同じ名前のものは更新も一時停止もされません' "$test_dir/interp-err"
 cp "$root/common/autopilots.md" "$project_work/autopilots.backup"
 printf '\n## Both %s check {{member_key}}\n\n- 範囲: `member`\n- 担当: {{agent.usage-monitor.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\nnew\n```\n' "$old_key" >>"$root/common/autopilots.md"
 { cat "$root/common/autopilots.md"; tail -c "+$(($(wc -c <"$project_work/known.base")+1))" "$project_work/known.both"; } >"$project_work/known.both-same"
 (autopilots_known_source=$project_work/known.both-same; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/both-same-err"
 cp "$project_work/autopilots.backup" "$root/common/autopilots.md"
 [[ ! -s $test_dir/both-same-err ]]
done
echo 'PASS autopilot-targets: マークも担当も古い定義と、名前に古いロールの差し込みがある定義は、止まらず名前つきで通知し、同じ名前の定義が今あれば通知しない'
ui_notice() { return 1; }
sec() { printf '## %s\n\n- 範囲: `%s`\n- 担当: {{agent.%s.name}}\n- 実行: `run_only`\n- スケジュール: `0 5 * * 1`（Asia/Tokyo）\n\n```text\n%s\n```\n\n' "$1" "$2" "$3" "${4:-x}"; }
mark() { printf '<!-- IF %s -->\n' "$1"; }
endmark() { printf '<!-- ENDIF -->\n'; }
otherwise() { printf '<!-- ELSE -->\n'; }
old=security-reviewer
cp "$root/common/autopilots.md" "$project_work/table.base"
{
 cat "$project_work/table.base"
 printf '\n'
 sec 'Rs4 Long {{repository}}' repository usage-monitor
 sec 'Rw Long {{member_key}}' member usage-monitor
 sec 'Rs2 Long {{member_key}}' member usage-monitor
 sec 'Rs3 Long {{repository}}' repository usage-monitor
 sec 'Rs1 {{member_key}}' member usage-monitor
 sec 'Rs5 {{member_key}}' member usage-monitor
 mark qa; sec 'Rs6 {{member_key}}' member usage-monitor; endmark
 sec 'Rt owner' member usage-monitor
 sec 'Rt3 owner' member usage-monitor
 sec 'Rv1 demo {{repository}}' repository usage-monitor
 sec 'Rt2 owner' member usage-monitor
 sec 'Rv2 demo {{repository}}' repository usage-monitor
} >"$project_work/table.common"
{
 sec 'Ra {{member_key}}' member usage-monitor
 sec 'Rb {{repository}}' repository usage-monitor
 sec 'Ra2 {{member_key}}' member qa
 mark usage-monitor; sec 'Rq {{member_key}}' member usage-monitor; endmark
 mark qa; sec 'Rq2 {{member_key}}' member qa; endmark
 mark "$old usage-monitor"; sec 'Rp {{member_key}}' member usage-monitor; endmark
 sec 'Rr {{member_key}}' member usage-monitor "{{agent.$old.name}}"
 mark "$old"; sec 'Rn1 {{member_key}}' member usage-monitor; otherwise; sec 'Rn2 {{member_key}}' member usage-monitor; endmark
 mark "$old"; sec 'Rc {{member_key}}' member usage-monitor; endmark
 mark "$old"; sec 'Rd {{repository}}' repository usage-monitor; endmark
 mark usage-monitor; mark "$old"; sec 'Ro {{member_key}}' member usage-monitor; endmark; endmark
 mark "$old"; mark usage-monitor; sec 'Ro2 {{member_key}}' member usage-monitor; endmark; endmark
 mark "$old planner"; sec 'Rpp {{member_key}}' member usage-monitor; endmark
 sec 'Re {{member_key}}' member "$old"
 sec 'Rf {{repository}}' repository "$old"
 mark "$old"; sec 'Rg {{member_key}}' member "$old"; endmark
 mark "$old"; sec 'Rh {{repository}}' repository "$old"; endmark
 mark "$old"; sec "Rk {{member_key}} {{agent.$old.name}}" member usage-monitor; endmark
 sec "Rl {{member_key}} {{agent.$old.name}}" member "$old"
 sec 'Rs4 {{repository}}' repository "$old"
 sec 'Rw {{repository}}' repository "$old"
 sec "Ri {{member_key}} {{agent.$old.name}}" member usage-monitor
 sec "Rj {{agent.$old.name}} {{repository}}" repository usage-monitor
 sec 'Rm {{member_key}} {{no_such_key}}' member usage-monitor
 mark "$old"; sec 'Rs2 {{repository}}' repository usage-monitor; endmark
 mark "$old"; sec 'Rs3 {{repository}}' repository usage-monitor; endmark
 mark "$old"; sec 'Rs1 {{member_key}}' member usage-monitor; endmark
 sec 'Rs5 {{member_key}}' member "$old"
 mark "$old"; sec 'Rs6 {{member_key}}' member usage-monitor; endmark
 mark "$old"; sec 'Rt {{member_key}}' member usage-monitor; endmark
 mark "$old"; sec 'Rt3 {{member_key}}' member "$old"; endmark
 mark "$old"; sec 'Rv1 {{project_key}} {{repository}}' repository usage-monitor; endmark
 sec 'Rt2 {{member_key}}' member "$old"
 sec 'Rv2 {{project_key}} {{repository}}' repository "$old"
} >"$project_work/table.record"
{ cat "$project_work/table.common"; cat "$project_work/table.record"; } >"$project_work/table.source"
cp "$root/common/autopilots.md" "$project_work/autopilots.backup"
cp "$project_work/table.common" "$root/common/autopilots.md"
(autopilots_known_source=$project_work/table.source; extension_inventory=$test_dir/record.json; prepare_autopilots) 2>"$test_dir/table-err"
cp "$project_work/autopilots.backup" "$root/common/autopilots.md"
notice_line() {
 local text
 case $1 in
  mark) text='以前の拡張の記録の条件のマークに今は無いロールのキーがあるため対象から外しました' ;;
  agent) text="以前の拡張の記録のロール ${old} は今は無いため対象から外しました" ;;
  *) text='以前の拡張の記録の名前を展開できないため対象から外しました' ;;
 esac
 printf '%s。オートパイロット「%s」の登録済みの同じ名前のものは更新も一時停止もされません。不要なら手で止めてください（%s）\n' "$text" "$2" "$test_dir/record.json"
}
{
 for name in 'Rn1 owner' 'Rc owner' Rd 'Ro owner' 'Ro2 owner' 'Rpp owner' 'Rg owner' Rh "Rk {{member_key}} {{agent.$old.name}}" Rs2 Rs3; do notice_line mark "$name"; done
 for name in 'Re owner' Rf "Rl {{member_key}} {{agent.$old.name}}" Rs4 Rw; do notice_line agent "$name"; done
 for name in "Ri {{member_key}} {{agent.$old.name}}" "Rj {{agent.$old.name}} {{repository}}" 'Rm {{member_key}} {{no_such_key}}'; do notice_line name "$name"; done
} | sort >"$test_dir/table-expected"
sort "$test_dir/table-err" >"$test_dir/table-actual"
cmp "$test_dir/table-expected" "$test_dir/table-actual"
[[ $(wc -l <"$test_dir/table-err") -eq 19 ]]
jq -e '[.[]|select(.current|not)|.title]|sort == (["Ra owner","Rb ","Ra2 owner","Rq owner","Rq2 owner","Rp owner","Rr owner","Rn2 owner"]|sort)' "$project_work/autopilots.known" >/dev/null
jq -e 'all(.[]; .title|contains("{{")|not)' "$project_work/autopilots.known" >/dev/null
echo 'PASS autopilot-targets: 古いキーが残る以前の拡張の記録の 35 種類のセクションを 1 つの記録に並べて 1 回準備すると、対象 8・通知 19・引き継ぎ 8 になり、標準エラーは名前つきの通知 19 行だけで、known に差し込みの残る名前がない'

mkdir -p "$project_work/stop-root/common"
[[ ! -f $root/extension-autopilot-targets.json ]] || cp "$root/extension-autopilot-targets.json" "$project_work/stop-root/"
{
 cat "$project_work/table.base"
 printf '\n'
 mark qa; sec "Ru {{agent.$old.name}}" member usage-monitor; endmark
} >"$project_work/stop-root/common/autopilots.md"
if (unset autopilots_known_source; root=$project_work/stop-root; prepare_autopilots) >/dev/null 2>"$test_dir/stop-plain-err"; then exit 1; fi
{ cat "$project_work/stop-root/common/autopilots.md"; sec 'Rx {{member_key}}' member usage-monitor; } >"$project_work/stop-root.source"
if (autopilots_known_source=$project_work/stop-root.source; root=$project_work/stop-root; extension_inventory=$test_dir/record.json; prepare_autopilots) >/dev/null 2>"$test_dir/stop-record-err"; then exit 1; fi
grep -qF 'オートパイロットの名前を展開できませんでした。' "$test_dir/stop-plain-err"
grep -qF 'オートパイロットの名前を展開できませんでした。' "$test_dir/stop-record-err"
[[ $(wc -l <"$test_dir/stop-plain-err") -eq 1 && $(wc -l <"$test_dir/stop-record-err") -eq 1 ]]
echo 'PASS autopilot-targets: 今の定義の名前を展開できないときは、記録があってもなくても同じ文で止まり、jq の行は出ない'
)
