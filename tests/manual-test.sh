#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/setup-fixture.sh"
manifest
export TEST_REPOS_FILE="$test_dir/repos.json"
printf '%s\n' '[{"url":"https://github.com/example/one"},{"url":"https://github.com/example/two"},{"url":"https://github.com/example/three"}]' >"$TEST_REPOS_FILE"
printf 'https://example.test\n1\n1\nshop\n1 3\nmember1\n1 2\n1\nno\n' >"$test_dir/input"
TEST_SERVER='(not set)' deny
no_state
check_manual() {
 jq -nr --rawfile screen "$test_dir/err" --rawfile document "$1" '
  ($screen|split("\n")) as $lines |
  [range(0;$lines|length) as $i | select($lines[$i]|test("^\\? .+  [●○]{7}$")) |
   {title:($lines[$i]|sub("^\\? ";"")|sub("  [●○]{7}$";"")),description:($lines[$i+1]|ltrimstr("  ")),example:($lines[$i+2]|ltrimstr("  "))}] as $questions |
  if ($questions|length)!=8 then error("8問の画面を取得できませんでした") else . end |
  ($document|gsub("`";"")) as $doc |
  [$questions[] | . as $q |
   (($doc|split("#### "+$q.title+"\n"))[1] // "" | split("\n#### ")[0] | split("\n### ")[0]) as $section |
   (if ($q.description|length)==0 or ($section|contains($q.description)|not) then "説明がない: "+$q.title else empty end),
   (if ($q.example|length)==0 or ($section|contains($q.example)|not) then "例がない: "+$q.title else empty end)] as $missing |
  if ($missing|length)>0 then error($missing|join("、")) else . end |
  "8問の説明・例が手順書にある"'
}
check_manual "$root/manual.md" >"$test_dir/checked"
echo 'PASS manual: CLIを差し替えた実際の8問の画面と、手で書いた各質問のセクションの説明・例が一致する'
sed '/^> このホストのデーモン/d' "$root/manual.md" >"$test_dir/no-description.md"
if check_manual "$test_dir/no-description.md" >"$test_dir/out" 2>"$test_dir/check-error"; then exit 1; fi
grep -q '説明がない: サーバーの URL' "$test_dir/check-error"
sed '/multica.example.test/d' "$root/manual.md" >"$test_dir/no-example.md"
if check_manual "$test_dir/no-example.md" >"$test_dir/out" 2>"$test_dir/check-error"; then exit 1; fi
grep -q '例がない: サーバーの URL' "$test_dir/check-error"
echo 'PASS manual: 説明か例を欠いた手順書では検査が失敗する'

python3 - "$root" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
readme = (root / 'README.md').read_text()
section = (root / 'manual.md').read_text().split('## 導入済みの配布物を入れ直す\n')[1].split('\n## ')[0]
for document in (readme, section):
    assert '保存済み回答' in document
    assert '~/.multica-agent/template/answers/<workspace-id>/<project-key>.json' in document
assert '別のワークスペースやプロジェクトの回答は消さない' in section
PY
base_input yes
mkdir -p "$TEMPLATE_STATE_ROOT/ws-a"
printf '%s\n' '{"schema":0}' >"$TEMPLATE_STATE_ROOT/ws-a/demo.json"
printf '%s\n' '{"schema":0}' >"$TEMPLATE_STATE_ROOT/ws-a/other.json"
cp "$TEMPLATE_STATE_ROOT/ws-a/other.json" "$test_dir/other-answer"
deny
grep -qF '保存済みの答えが不正です。内容を確認してください。' "$test_dir/err"
! grep -q 'TEST-project-prepared' "$test_dir/out"
rm "$TEMPLATE_STATE_ROOT/ws-a/demo.json"
run
grep -q 'TEST-project-prepared' "$test_dir/out"
jq -e '.schema==1 and .workspace_id=="ws-a" and .project_key=="demo"' "$TEMPLATE_STATE_ROOT/ws-a/demo.json" >/dev/null
cmp "$TEMPLATE_STATE_ROOT/ws-a/other.json" "$test_dir/other-answer"
echo 'PASS manual: 入れ直しで対象の保存済み回答を片付けると設定が成功し、別プロジェクトの回答を保つ'

python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
manual = (root / 'manual.md').read_text()
changelog = (root / 'CHANGELOG.md').read_text()

def section(text, heading):
    level = heading.split(' ')[0]
    body = text.split('\n' + heading + '\n')[1]
    return re.split(r'\n#{1,%d} ' % len(level), body)[0]

update = section(manual, '## 更新と、途中で止まったあとの再実行')
stopped = section(manual, '### 止まったときに見ること')
rollback = section(manual, '### 監視スクリプトと共通スキルのバージョンを戻す')
admin = section(manual, '### 共通スキルのバージョンを管理者が置く')

for needle in (
    'squad-handoff-v<主>-<副>-<修正>',
    'squad-handoff-v1-10-0',
    'ホストの準備より前に行う',
    'ほかのプロジェクトのロールも含む',
    '名前にバージョンのない `squad-handoff` は、セットアップが書き換えない',
    '自分で閉じる',
    '`yes` と答えたときだけ消す',
):
    assert needle in update, needle
assert 'GITHUB_TOKEN' not in update
assert '共通スキルは、実行した配布物のバージョンのタグの URL から更新する' not in update

for needle in ('--skill-only', 'curl -fsSL', '共通スキルのバージョン X を置く', '実行した人のホストのバージョンは上がらない'):
    assert needle in admin, needle
assert re.search(r'install\.sh \| bash -s -- v\d+\.\d+\.\d+ --skill-only', admin)

for needle in ('共通スキルを作る権限がありません', '付け替えられなかったロール', '複数のバージョンが付いている'):
    assert needle in stopped, needle
assert '共通スキルの更新を飛ばした' not in stopped

for needle in ('戻し先のバージョンのスキル', 'ほかのプロジェクトのロールも付け替わる', '共通スキルを直す作業は要らない'):
    assert needle in rollback, needle

assert '共通スキル squad-handoff を更新する' not in manual
assert '| 共通スキルのバージョン X を置く |' in manual

top = changelog.split('\n## ')[1]
assert top.split('\n', 1)[0] in ('次のバージョン', (root / 'VERSION').read_text().strip())
for needle in ('squad-handoff-v<主>-<副>-<修正>', '再実行だけである', '書き直さない', '自作のスクリプトや手順は', '--skill-only'):
    assert needle in top, needle
PY
echo 'PASS manual: 更新・止まったとき・バージョンを戻すのセクションと管理者の手順、CHANGELOG が、バージョンごとの共通スキルの動きと合う'
