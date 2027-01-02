#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/improve.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
improve=$root/common/monitor/squad-improve
fixtures=$root/tests/fixtures/improve
cutoff=2026-11-30T12:24:37Z
mkdir -p "$test_dir/pylib"
ln -s "$improve" "$test_dir/pylib/improve.py"
export PYTHONPATH=$test_dir/pylib

fail() {
	echo "失敗: $*" >&2
	exit 1
}

expect_error() {
	local label=$1 expected=$2
	shift 2
	local status=0
	"$@" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ $status -eq 1 ]] || fail "$label: 終了コードが 1 ではありません（${status}）"
	[[ ! -s $test_dir/out ]] || fail "$label: 標準出力に出ています"
	grep -qF -- "$expected" "$test_dir/err" || fail "$label: 「${expected}」がありません: $(cat "$test_dir/err")"
	grep -q '^エラー: ' "$test_dir/err" || fail "$label: エラー: で始まっていません"
}

echo "== 類のキー"
key=$(python3 "$improve" key '同じ誤り')
[[ $key == c9d81a2180e ]] || fail "類のキーが決まった値と違います: $key"
[[ $(python3 "$improve" key '  同じ誤り  ') == "$key" ]] || fail "前後の空白でキーが変わります"
nfd=$(python3 -c "import unicodedata; print(unicodedata.normalize('NFD', 'がぎぐ'))")
nfc=$(python3 -c "import unicodedata; print(unicodedata.normalize('NFC', 'がぎぐ'))")
[[ $nfd != "$nfc" ]] || fail "NFD と NFC の見本が同じです"
[[ $(python3 "$improve" key "$nfd") == "$(python3 "$improve" key "$nfc")" ]] || fail "正規化の違いでキーが変わります"
[[ $(python3 "$improve" key '別の誤り') != "$key" ]] || fail "違う名前が同じキーです"
[[ $(python3 "$improve" key '検証の手順を、コードの変更に合わせて直さなかった') == cd73e361375 ]] || fail "掃除の類のキーが決まった値と違います"
expect_error "空の名前" "類の名前" python3 "$improve" key '   '
expect_error "タブ入りの名前" "類の名前" python3 "$improve" key $'a\tb'
expect_error "改行入りの名前" "類の名前" python3 "$improve" key $'a\nb'

echo "== 判断の記録"
cd "$test_dir"
python3 - "$root" "$fixtures" "$test_dir" <<'PY'
import sys
from pathlib import Path

import improve

fixtures, work = Path(sys.argv[2]), Path(sys.argv[3])
text = (fixtures / "records-valid.tsv").read_text(encoding="utf-8")
rows = improve.parse_log(text)
assert [kind for kind, _ in rows] == [
    "範囲", "読んだ", "出来事", "出来事", "未分類", "数えない", "ずれ", "判定", "判定",
    "見送り", "作った", "作りかけ", "類の判定", "結果", "結果"], rows
assert set(improve.RECORD_KINDS) == {kind for kind, _ in rows}
assert "".join(improve.format_row(kind, fields) + "\n" for kind, fields in rows) == text

for line in text.splitlines():
    assert len(improve.parse_log(line + "\n")) == 1

assert improve.parse_log("") == []
assert improve.parse_log(text, allowed={kind for kind, _ in rows}) == rows
try:
    improve.parse_log(text, allowed={"範囲"})
except ValueError as error:
    assert "2 行目" in str(error) and "読んだ" in str(error), error
else:
    raise AssertionError("許していない行の種類が読めました")


def bad(label, content, expected):
    try:
        improve.parse_log(content)
    except ValueError as error:
        assert expected in str(error), (label, str(error))
    else:
        raise AssertionError(f"読めてはいけない記録が読めました: {label}")


good = {kind: fields for kind, fields in rows}
line = lambda kind, **change: "\t".join((kind, *change.get("fields", good[kind]))) + "\n"


def replaced(kind, index, value):
    fields = list(good[kind])
    fields[index] = value
    return line(kind, fields=fields)


bad("最後の改行がない", text.rstrip("\n"), "改行で終わっていません")
bad("復帰文字", "読んだ\t1\tSQUA-1\t2026-12-02T03:04:05Z\r\n", "復帰文字")
bad("空の行", text + "\n", f"{len(rows) + 1} 行目")
bad("知らない種類", "ほか\t1\n", "ほか")
bad("欄が足りない", "読んだ\t1\tSQUA-1\n", "2 個ありました")
bad("欄が多い", "読んだ\t1\tSQUA-1\t2026-12-02T03:04:05Z\tx\n", "4 個ありました")
bad("パスが 0", replaced("読んだ", 0, "0"), "読んだ の パス")
bad("パスが数でない", replaced("読んだ", 0, "a"), "読んだ の パス")
bad("時刻の形", replaced("読んだ", 2, "2026-12-02 03:04:05"), "読んだ の 基準時刻")
bad("ありえない日付", replaced("読んだ", 2, "2026-13-02T03:04:05Z"), "読んだ の 基準時刻")
bad("空の欄", replaced("読んだ", 1, ""), "読んだ の タスク")
bad("書き手が違う", replaced("出来事", 0, "人間"), "出来事 の 書いたもの")
bad("類のキーの形", replaced("出来事", 1, "c123"), "出来事 の 類のキー")
bad("類のキーが名前と違う", replaced("出来事", 1, "c0123456789"), "名前から決まるキー")
bad("数えない理由", replaced("数えない", 1, "気分"), "数えない の 理由")
bad("判定の結論", replaced("判定", 3, "作らない"), "判定 の 結論")
bad("判定の結論の理由が空白", replaced("判定", 3, "作らない: x"), "判定 の 結論")
bad("使用率が範囲外", replaced("見送り", 3, "100.5"), "見送り の Claude の使用率")
bad("使用率の書き方", replaced("見送り", 4, "050"), "見送り の Codex の使用率")
bad("類の判定", replaced("類の判定", 3, "たぶん"), "類の判定 の 判定")
bad("率が範囲外", replaced("結果", 3, "1.5"), "結果 の 前の率")
bad("率の書き方", replaced("結果", 5, "00.25"), "結果 の 後の率")
bad("分母", replaced("結果", 4, "-1"), "結果 の 前の分母")
bad("結果の判定", replaced("結果", 7, "良い"), "結果 の 判定")

for kind, fields in [("範囲", ("1", "2026-12-01T00:00:00Z")), ("ほか", ("a",))]:
    try:
        improve.format_row(kind, fields)
    except ValueError:
        pass
    else:
        raise AssertionError("書いてはいけない行が書けました")
try:
    improve.format_row("読んだ", ("1", "SQUA\t1", "2026-12-02T03:04:05Z"))
except ValueError as error:
    assert "タブと改行" in str(error), error
else:
    raise AssertionError("欄のタブが書けました")
try:
    improve.format_row("読んだ", ("1", "SQUA\n1", "2026-12-02T03:04:05Z"))
except ValueError as error:
    assert "タブと改行" in str(error), error
else:
    raise AssertionError("欄の改行が書けました")

unicode_line = "読んだ\t1\tSQUA 1\t2026-12-02T03:04:05Z\n"
assert improve.parse_log(unicode_line) == [("読んだ", ("1", "SQUA 1", "2026-12-02T03:04:05Z"))]

log = work / "log.tsv"
improve.append_rows(log, rows[:3])
improve.append_rows(log, rows[3:])
assert log.read_text(encoding="utf-8") == text
assert improve.read_log(log) == rows
assert (log.stat().st_mode & 0o777) == 0o600
size = log.stat().st_size
improve.append_rows(log, [])
assert log.stat().st_size == size

try:
    improve.append_rows(log, [rows[1], ("範囲", ("1",))])
except ValueError:
    pass
else:
    raise AssertionError("書いてはいけない行が足せました")
assert log.stat().st_size == size, "途中の失敗で一部が足されました"

torn = work / "torn.tsv"
torn.write_bytes("読んだ\t1\tSQUA-1\t2026-12-02T03:04:05Z".encode("utf-8"))
try:
    improve.append_rows(torn, [rows[1]])
except ValueError as error:
    assert "改行で終わっていません" in str(error), error
else:
    raise AssertionError("途中で切れた記録に足せました")
assert torn.read_bytes() == "読んだ\t1\tSQUA-1\t2026-12-02T03:04:05Z".encode("utf-8")

binary = work / "binary.tsv"
binary.write_bytes(b"\xff\xfe\n")
try:
    improve.read_log(binary)
except ValueError as error:
    assert "UTF-8" in str(error), error
else:
    raise AssertionError("UTF-8 でない記録が読めました")
PY

echo "== ハーネスの量"
repo=$test_dir/repo
mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" config user.name test
git -C "$repo" config user.email test@example.com
git -C "$repo" config commit.gpgsign false
mkdir -p "$repo/common/agents/sub" "$repo/common/skills/a/references" "$repo/common/skills/日本語" \
	"$repo/common/monitor/lib" "$repo/common/guard" "$repo/scripts"
printf 'a\nb\nc\n' >"$repo/common/agents/orchestrator.md"
printf 'a\nb' >"$repo/common/agents/planner.md"
printf '1\n2\n3\n4\n5\n' >"$repo/common/agents/FORMAT"
printf '1\n2\n3\n' >"$repo/common/agents/sub/x.md"
printf '1\n2\n' >"$repo/common/squad.md"
printf '1\n2\n3\n4\n' >"$repo/common/autopilots.md"
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n' >"$repo/common/other.md"
printf '1\n2\n' >"$repo/common/skills/a/SKILL.md"
printf '1\n2\n3\n' >"$repo/common/skills/a/references/r.md"
printf '1\n' >"$repo/common/skills/日本語/SKILL.md"
printf '1\n2\n3\n4\n5\n' >"$repo/common/monitor/m.sh"
chmod +x "$repo/common/monitor/m.sh"
printf '1\n' >"$repo/common/monitor/lib/n.sh"
printf '1\n2\n' >"$repo/common/guard/g.sh"
ln -s g.sh "$repo/common/guard/link"
printf '1\n2\n3\n' >"$repo/scripts/outside.sh"
git -C "$repo" add -A
git -C "$repo" commit -q -m fixture
sha=$(git -C "$repo" rev-parse HEAD)
printf 'x\n' >>"$repo/common/agents/orchestrator.md"
git -C "$repo" commit -q -am later
later=$(git -C "$repo" rev-parse HEAD)
printf 'y\n' >>"$repo/common/agents/orchestrator.md"

targets=(--roles ロールの指示=common/agents --group ロールの指示=common/squad.md --group ロールの指示=common/autopilots.md
	--group 共通スキル=common/skills/ --group 監視=common/monitor/ --group ガード=common/guard/)
python3 "$improve" harness --repository "$repo" --commit "$sha" "${targets[@]}" >"$test_dir/harness.json"
python3 - "$test_dir/harness.json" "$fixtures/harness-expected.json" "$sha" <<'PY'
import json
import sys

got = json.load(open(sys.argv[1]))
want = json.load(open(sys.argv[2]))
assert got.pop("commit") == sys.argv[3], got
assert got == want, (got, want)
PY
python3 "$improve" harness --repository "$repo" --commit "$sha" "${targets[@]}" | cmp -s - "$test_dir/harness.json" || fail "同じコミットの出力が毎回同じではありません"
(cd "$repo" && python3 "$improve" harness --commit HEAD~1 "${targets[@]}" | cmp -s - "$test_dir/harness.json") || fail "--repository を省いた現在の場所で数えられません"
python3 "$improve" harness --repository "$repo" --commit "$later" "${targets[@]}" >"$test_dir/later.json"
python3 - "$test_dir/later.json" "$later" <<'PY'
import json
import sys

got = json.load(open(sys.argv[1]))
assert got["commit"] == sys.argv[2]
assert got["groups"]["ロールの指示"] == {"files": 4, "lines": 11}, got
assert got["total"] == {"files": 10, "lines": 25}, got
PY
expect_error "ないコミット" "git rev-parse" python3 "$improve" harness --repository "$repo" --commit 0000000000000000000000000000000000000000 "${targets[@]}"
expect_error "オプションに見えるコミット" "git rev-parse" python3 "$improve" harness --repository "$repo" --commit=--version "${targets[@]}"
empty=$test_dir/empty
mkdir -p "$empty"
git -C "$empty" init -q
git -C "$empty" config user.name test
git -C "$empty" config user.email test@example.com
git -C "$empty" config commit.gpgsign false
git -C "$empty" commit -q --allow-empty -m empty
expect_error "数える対象がない" "--roles か --group" python3 "$improve" harness --repository "$repo" --commit "$sha"
status=0
python3 "$improve" harness --repository "$repo" --commit "$sha" --group common/guard/ >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]] || fail "名前=パス の形でない対象を断っていません（${status}）"
python3 "$improve" harness --repository "$empty" --commit HEAD "${targets[@]}" | python3 -c '
import json, sys
got = json.load(sys.stdin)
assert got["total"] == {"files": 0, "lines": 0} and got["roles"] == 0, got
assert all(group == {"files": 0, "lines": 0} for group in got["groups"].values()), got
'

write_checksums() {
	python3 - "$1" "$2" <<'PY'
import hashlib
import sys
from pathlib import Path

folder = Path(sys.argv[1])
names = ("pdca-baseline-result.md", "pdca-baseline-task-index.tsv", "rule-mechanism-map.md")
Path(sys.argv[2]).write_text("".join(
    f"{hashlib.sha256((folder / name).read_bytes()).hexdigest()}  {name}\n" for name in names), encoding="utf-8")
PY
}

echo "== 基準値（seed）"
seed_dir=$test_dir/seed
mkdir -p "$seed_dir"
cp "$fixtures"/baseline/* "$seed_dir/"
write_checksums "$seed_dir" "$test_dir/checksums.txt"
python3 "$improve" seed --source "$seed_dir" --log "$test_dir/seed.tsv" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff" >"$test_dir/seed.json"
python3 - "$root" "$test_dir/seed.json" "$test_dir/seed.tsv" <<'PY'
import json
import sys
from pathlib import Path

import improve

got = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
rows = improve.read_log(sys.argv[3])
cutoff = "2026-11-30T12:24:37Z"
events = [fields for kind, fields in rows if kind == "出来事"]
assert [kind for kind, _ in rows] == ["読んだ"] * 3 + ["出来事"] * 7, rows
assert [fields for kind, fields in rows if kind == "読んだ"] == [
    ("1", "DEMO-1", cutoff), ("1", "DEMO-2", cutoff), ("1", "DEMO-3", cutoff)]
assert [fields[6] for fields in events] == [
    "DEMO-1 の 1 #11", "DEMO-1 の 2 #11", "DEMO-2 の 1", "DEMO-3 の 1 #12",
    "DEMO-3 の 2a #12", "DEMO-3 の 2b #12", "解決できない:R09-1"], events
assert [fields[7] for fields in events] == [
    "DEMO-1", "DEMO-1", "DEMO-2", "DEMO-3", "DEMO-3", "DEMO-3", "解決できない:R09"], events
assert all(fields[0] == "seed" and fields[8] == cutoff for fields in events)
name = "設計の変更の一覧に、変えるファイルと箇所を漏れなく書かなかった"
assert events[0][1] == events[2][1] == improve.class_key(name) and events[0][2] == name
assert len({fields[1] for fields in events}) == 4
assert got == {"events": 7, "read": 3, "unresolved": [improve.format_row("出来事", events[-1])]}, got
PY
before=$(cat "$test_dir/seed.tsv")
expect_error "seed の二度の実行" "済んでいます" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/seed.tsv" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff"
[[ $(cat "$test_dir/seed.tsv") == "$before" ]] || fail "二度目の seed が記録を変えました"
printf '範囲\t1\t2026-11-01T00:00:00Z\t2026-11-30T12:24:37Z\t0\t0\n' >"$test_dir/prior.tsv"
python3 "$improve" seed --source "$seed_dir" --log "$test_dir/prior.tsv" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff" >/dev/null
[[ $(head -n 1 "$test_dir/prior.tsv" | cut -f1) == 範囲 && $(wc -l <"$test_dir/prior.tsv") -eq 11 ]] || fail "既にある行の後ろに足していません"

for name in pdca-baseline-result.md pdca-baseline-task-index.tsv rule-mechanism-map.md; do
	bad=$test_dir/bad-$name
	mkdir -p "$bad"
	cp "$seed_dir"/* "$bad/"
	printf '\n' >>"$bad/$name"
	expect_error "SHA-256 の不一致: $name" "${name}（SHA-256 が合いません）" python3 "$improve" seed --source "$bad" --log "$bad.tsv" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff"
	[[ ! -e $bad.tsv ]] || fail "SHA-256 が合わないのに記録を作りました: $name"
done
for omitted in "--checksums $test_dir/checksums.txt" "--cutoff $cutoff"; do
	status=0
	python3 "$improve" seed --source "$seed_dir" --log "$test_dir/omitted.tsv" "${omitted%% *}" "${omitted#* }" >/dev/null 2>&1 || status=$?
	[[ $status -eq 2 && ! -e $test_dir/omitted.tsv ]] || fail "基準値の引数を省いた seed を断っていません: ${omitted%% *} だけ（${status}）"
done
missing=$test_dir/missing
mkdir -p "$missing"
cp "$seed_dir"/* "$missing/"
rm "$missing/rule-mechanism-map.md"
expect_error "ファイルがない" "rule-mechanism-map.md（ファイルがありません）" python3 "$improve" seed --source "$missing" --log "$missing.tsv" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff"
head -n 2 "$test_dir/checksums.txt" >"$test_dir/short-checksums.txt"
expect_error "SHA-256 の一覧に足りない" "3 つのファイルと合いません" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/x.tsv" --checksums "$test_dir/short-checksums.txt" --cutoff "$cutoff"
expect_error "SHA-256 の一覧の形" "SHA-256 の一覧は" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/x.tsv" --checksums "$fixtures/baseline/rule-mechanism-map.md" --cutoff "$cutoff"

broken_case() {
	local label=$1 expected=$2 file=$3 old=$4 new=$5
	local folder=$test_dir/broken-$label
	mkdir -p "$folder"
	cp "$seed_dir"/* "$folder/"
	python3 - "$folder/$file" "$old" "$new" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
assert sys.argv[2] in text
path.write_text(text.replace(sys.argv[2], sys.argv[3], 1), encoding="utf-8")
PY
	write_checksums "$folder" "$folder.sums"
	expect_error "$label" "$expected" python3 "$improve" seed --source "$folder" --log "$folder.tsv" --checksums "$folder.sums" --cutoff "$cutoff"
	[[ ! -e $folder.tsv ]] || fail "$label: 途中までの記録が残っています"
}
broken_case 番号の重複 "同じ番号" pdca-baseline-result.md '| R01-2 |' '| R01-1 |'
broken_case 出どころの形 "出どころは" pdca-baseline-result.md '| #12 |' '| PR12 |'
broken_case 類が空 "類の名前" pdca-baseline-result.md '| 使用上限に達して実行が止まった |' '|  |'
broken_case 一覧のセクションがない "のセクションがありません" pdca-baseline-result.md '## 起きたことの一覧' '## 別のセクション'
broken_case 対応の一覧の重複 "対応の一覧" pdca-baseline-task-index.tsv 'R02	DEMO-2' 'R01	DEMO-2'
broken_case 対応の一覧の識別子 "対応の一覧" pdca-baseline-task-index.tsv 'DEMO-2' 'demo'

echo "== 写しを集める（logs）"
logs_dir=$test_dir/logs
mkdir -p "$logs_dir/bin" "$logs_dir/issues"
cat >"$logs_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
dir=$IMPROVE_TEST_DIR
stub_args=("$@")
stub() { python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$dir" multica calls.jsonl "$@" -- "${stub_args[@]}"; }
case "$1 $2" in
	"issue get")
		[[ $# -eq 5 && $4 == --output && $5 == json ]]
		stub emit-json "$dir/issues/$3.json" issue-get ;;
	"issue list")
		[[ $3 == --project && $5 == --status && $7 == --limit && $8 == 100 && $9 == --offset && ${11} == --output && ${12} == json ]]
		page=$dir/copy-list-$6-${10}.json
		[[ -f $page ]] || page=$dir/issue-list-empty.json
		stub emit-json "$page" issue-list ;;
	*) echo "想定していない multica の呼び出し: $*" >&2; exit 2 ;;
esac
MOCK
chmod +x "$logs_dir/bin/multica"
sed "s/$(printf '\t')seed$(printf '\t')/$(printf '\t')監視$(printf '\t')/" "$fixtures/records-valid.tsv" >"$logs_dir/valid.tsv"
python3 - "$logs_dir" "$logs_dir/valid.tsv" <<'PY'
import json
import sys
from pathlib import Path

work, valid = Path(sys.argv[1]), Path(sys.argv[2])
lines = valid.read_text(encoding="utf-8").splitlines(keepends=True)
sweep = [line for line in lines if line.split("\t")[0] in ("出来事", "数えない", "ずれ", "類の判定", "結果")]
judgment = next(line for line in lines if line.startswith("判定\t"))
uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, store, watcher, sweeper, stranger, other = (uid(n) for n in (1, 2, 3, 4, 5, 6))


def save(path, body):
    (work / path).write_text(json.dumps(body, ensure_ascii=False), encoding="utf-8")


copied, listed, recorded = {}, {}, {}


def copy_task(number, first, content, status="done", claimed=None, **changed):
    ident = uid(0x100 + number)
    last = first + (claimed or len(content)) - 1
    body = {"id": ident, "identifier": f"COPY-{number}", "title": f"改善のループの記録の写し {first}〜{last} 行目",
            "status": status, "project_id": project, "creator_id": watcher, "creator_type": "member",
            "created_at": f"2026-12-01T01:00:{number:02d}Z", "description_revision": 0, "metadata": {},
            "description": fenced("写し", project, "".join(content))}
    listed.setdefault(status, []).append(
        {name: body[name] for name in ("id", "identifier", "title", "project_id", "created_at", "metadata")})
    body.update(changed)
    save(f"issues/{ident}.json", body)
    copied[number] = ident


def fenced(kind, owner, content, mark=None):
    mark = (" 基準値なし" if kind == "写し" else "") if mark is None else mark
    return f"改善のループ: {kind} {owner}{mark}\n\n```\n{content}```"


copy_task(1, 1, lines[:8])
copy_task(2, 9, lines[8:] + lines[:1], status="cancelled")
copy_task(3, 1, lines[1:9])
copy_task(4, 17, lines[:1], creator_id=stranger)
copy_task(5, 18, lines[:1], description_revision=1)
copy_task(6, 19, lines[:1], description=fenced("写し", other, lines[0]))
copy_task(7, 17, lines[:1], description=fenced("記録", project, lines[0]))
copy_task(8, 17, lines[:1], claimed=2)
copy_task(9, 17, lines[:1], project_id=other)
copy_task(10, 17, ["出来事\t足りない行\n"])
copy_task(11, 20, lines[1:2], status="backlog")
seeded = "\t".join(("出来事", "seed", *lines[3].split("\t")[2:]))
copy_task(12, 21, [seeded])
copy_task(13, 30, [seeded], description=fenced("写し", project, seeded, mark=""))
copy_task(14, 31, lines[1:2], description=fenced("写し", project, lines[1], mark=""))
listed.setdefault("backlog", []).append({"id": store, "identifier": "STORE-1", "title": "改善のループの記録",
                                         "project_id": project, "created_at": "2026-11-01T00:00:00Z",
                                         "metadata": {"improve_store": True}})


def record_task(number, sweep_id, first, content, claimed=None, **changed):
    ident = uid(0x200 + number)
    last = first + (claimed or len(content)) - 1
    body = {"id": ident, "identifier": f"REC-{number}",
            "title": f"改善のループの掃除の記録 {sweep_id} {first}〜{last} 行目", "status": "done",
            "project_id": project, "creator_id": sweeper, "creator_type": "agent",
            "created_at": f"2026-12-01T02:00:{number:02d}Z", "description_revision": 0, "metadata": {},
            "description": fenced("記録", project, "".join(content))}
    listed.setdefault("done", []).append(
        {name: body[name] for name in ("id", "identifier", "title", "project_id", "created_at", "metadata")})
    body.update(changed)
    save(f"issues/{ident}.json", body)
    recorded[number] = ident


record_task(1, "SWEEP-1", 1, sweep[:3])
record_task(2, "SWEEP-1", 4, sweep[3:])
record_task(3, "SWEEP-1", 1, sweep[1:4])
record_task(4, "SWEEP-2", 1, sweep[:1], creator_id=stranger)
record_task(5, "SWEEP-2", 1, sweep[:1], creator_type="member")
record_task(6, "SWEEP-2", 1, sweep[:1], description=fenced("記録", other, sweep[0]))
record_task(7, "SWEEP-2", 1, sweep[:1], description=fenced("写し", project, sweep[0]))
record_task(8, "SWEEP-2", 1, sweep[:1], project_id=other)
record_task(9, "SWEEP-2", 1, sweep[:1], description_revision=1)
record_task(10, "SWEEP-2", 1, [judgment])
record_task(11, "SWEEP-2", 1, [sweep[0].rstrip("\n") + "\t" + sweep[1]])
record_task(12, "SWEEP-3", 3, sweep[:1])
for status, found in listed.items():
    save(f"copy-list-{status}-0.json", {"issues": found, "has_more": False})
save("issue-list-empty.json", {"issues": [], "has_more": False})
save("ids.json", {"project": project, "watcher": watcher, "sweeper": sweeper,
                  "copies": copied, "records": recorded})
PY
ids=$logs_dir/ids.json
id() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$ids" "$1"; }
run_logs() {
	env IMPROVE_TEST_DIR="$logs_dir" IMPROVE_TEST_ROOT="$root" PATH="$logs_dir/bin:$PATH" \
		python3 "$improve" logs --project "$(id project)" --watcher "$(id watcher)" --sweep-agent "$(id sweeper)" --out "$logs_dir/out" "$@"
}
run_logs >"$logs_dir/logs.json"
python3 - "$root" "$logs_dir" "$logs_dir/valid.tsv" <<'PY'
import json
import os
import sys
from pathlib import Path

work, valid = Path(sys.argv[2]), Path(sys.argv[3]).read_text(encoding="utf-8")
ids = json.loads((work / "ids.json").read_text(encoding="utf-8"))
got = json.loads((work / "logs.json").read_text(encoding="utf-8"))
sweep_kinds = ("出来事", "数えない", "ずれ", "類の判定", "結果")
valid_lines = valid.splitlines(keepends=True)
assert (work / "out" / "watcher.tsv").read_text(encoding="utf-8") == valid + valid_lines[0] + valid_lines[1]
assert (work / "out" / "sweep.tsv").read_text(encoding="utf-8") == "".join(
    line for line in valid_lines if line.split("\t")[0] in sweep_kinds) + next(
    line for line in valid_lines if line.split("\t")[0] in sweep_kinds)
assert got["watcher"] == {"file": str(work / "out" / "watcher.tsv"), "copies": 4, "rows": 17}, got
assert got["sweep"] == {"file": str(work / "out" / "sweep.tsv"), "records": 4, "rows": 8}, got
assert sorted(os.listdir(work / "out")) == ["sweep.tsv", "watcher.tsv"]
assert all(os.stat(work / "out" / name).st_mode & 0o777 == 0o600 for name in os.listdir(work / "out"))
copy_skips = {item["task"]: item["reason"] for item in got["skipped"] if set(item) == {"task", "reason"}}
assert set(copy_skips) == {f"COPY-{number}" for number in (*range(4, 11), 12, 13, 14)} | {f"REC-{number}" for number in range(4, 12)}, got["skipped"]
for number, reason in ((4, "作り手"), (5, "本文が変わっています"), (6, "プロジェクトの ID が違います"),
                       (7, "種類かプロジェクトの ID が違います"), (8, "行数"), (9, "自分のプロジェクトにありません"),
                       (10, "欄が要ります"), (12, "基準値の行があります"), (13, "プロジェクトの ID が違います"),
                       (14, "プロジェクトの ID が違います")):
    assert reason in copy_skips[f"COPY-{number}"], (number, copy_skips)
for number, reason in ((4, "今の掃除の担当ではありません"), (5, "今の掃除の担当ではありません"),
                       (6, "プロジェクトの ID が違います"), (7, "種類かプロジェクトの ID が違います"),
                       (8, "自分のプロジェクトにありません"), (9, "本文が変わっています"), (10, "置けない行の種類"),
                       (11, "欄が要ります")):
    assert reason in copy_skips[f"REC-{number}"], (number, copy_skips)
assert "足りない行" not in json.dumps(got, ensure_ascii=False)
assert [item for item in got["skipped"] if "lines" in item] == [
    {"lines": "17〜19 行目", "reason": "写しがありません"},
    {"lines": "1〜2 行目", "reason": "掃除の記録がありません", "sweep": "SWEEP-3"}], got
calls = [json.loads(line) for line in (work / "calls.jsonl").read_text(encoding="utf-8").splitlines()]
assert {tuple(call[:2]) for call in calls} == {("issue", "list"), ("issue", "get")}, calls
statuses = sorted(["backlog", "todo", "in_progress", "in_review", "blocked", "done", "cancelled"])
queried = sorted(call[call.index("--status") + 1] for call in calls if call[:2] == ["issue", "list"])
assert queried == sorted(statuses * 2), queried
assert all(call[call.index("--project") + 1] == ids["project"] for call in calls if call[:2] == ["issue", "list"]), calls
assert {call[2] for call in calls if call[:2] == ["issue", "get"]} == {*ids["copies"].values(), *ids["records"].values()}, calls
PY
status=0
python3 "$improve" logs --project x --watcher x --sweep-agent x --out "$logs_dir/none" >/dev/null 2>"$test_dir/err" || status=$?
[[ $status -eq 2 ]] && grep -qF "UUID" "$test_dir/err" || fail "ID の形: UUID の指定を断っていません（${status}）"
[[ ! -e $logs_dir/none ]] || fail "ID の形が不正なのに出力先を作りました"

echo "== 基準値から選ぶ（select）"
sel_dir=$test_dir/select
mkdir -p "$sel_dir/base"
python3 - "$sel_dir/base" <<'PY'
import sys
from pathlib import Path

base = Path(sys.argv[1])
sizes = [18] * 46 + [51] + [1] * 14
tasks = ["R01", "R02", "R03", "R04", "R05"]
rows = []
number = 0
for index, size in enumerate(sizes):
    name = f"誤りの類 {index:02d} を、確認しなかった"
    for item in range(size):
        number += 1
        task = "R09" if number % 45 == 0 else tasks[number % len(tasks)]
        rows.append(f"| {task}-{number} | 差し戻し | 実装 → レビュー | 起きたこと {number} | {name} | {task} |")
assert len(rows) == 893
(base / "pdca-baseline-result.md").write_text(
    "# 見本\n\n## 起きたことの一覧\n\n| 番号 | 種類 | 工程 | 起きたこと | 類 | 出どころ |\n| --- | --- | --- | --- | --- | --- |\n"
    + "\n".join(rows) + "\n\n## 数えない記録\n", encoding="utf-8")
(base / "pdca-baseline-task-index.tsv").write_text(
    "番号\tタスク識別子\n" + "".join(f"{task}\tDEMO-{n}\n" for n, task in enumerate(tasks, start=1)), encoding="utf-8")
(base / "rule-mechanism-map.md").write_text("見本\n", encoding="utf-8")
PY
write_checksums "$sel_dir/base" "$sel_dir/sums"
python3 "$improve" seed --source "$sel_dir/base" --log "$sel_dir/watcher.tsv" --checksums "$sel_dir/sums" --cutoff "$cutoff" >"$sel_dir/seed.json"
echo '{"tasks": []}' >"$sel_dir/tasks.json"
cat >"$sel_dir/usage.json" <<'JSON'
{"read_at": "2026-12-05T00:00:00+00:00",
 "claude": {"week": {"used_percent": 31, "resets_at": "2026-12-07T00:00:00+00:00"}, "session": {"used_percent": 0, "resets_at": "2026-12-05T05:00:00+00:00"}},
 "codex": {"week": {"used_percent": 18, "resets_at": "2026-12-07T00:00:00+00:00"}, "allowed": true}}
JSON
run_select() {
	python3 "$improve" select --watcher "$sel_dir/watcher.tsv" --snapshot "$sel_dir/tasks.json" --usage "$sel_dir/usage.json" --pass 1 "$@"
}
run_select --at 2026-12-05T00:00:00Z >"$sel_dir/select.json"
python3 - "$root" "$sel_dir" <<'PY'
import json
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2])
got = json.loads((work / "select.json").read_text(encoding="utf-8"))
seed = json.loads((work / "seed.json").read_text(encoding="utf-8"))
rows = improve.read_log(work / "watcher.tsv")
summary = got["summary"]
unresolved = [fields for kind, fields in rows if kind == "出来事" and fields[7].startswith("解決できない:")]
assert len(seed["unresolved"]) == len(unresolved) == 19, (seed["unresolved"], len(unresolved))
assert summary == {"events": 893, "classes": 61, "recurring": 47, "once": 14, "repeats": 832}, summary
assert sum(item["count"] >= 2 for item in got["classes"]) == 47
assert sum(item["count"] == 1 for item in got["classes"]) == 14
assert sum(item["count"] for item in got["classes"]) == 893
counts = {}
for kind, fields in rows:
    if kind == "出来事":
        counts[fields[1]] = counts.get(fields[1], 0) + 1
assert {item["key"]: item["count"] for item in got["classes"]} == counts
assert [item["count"] for item in got["classes"]] == sorted((item["count"] for item in got["classes"]), reverse=True)
assert got["classes"][0]["count"] == 51
conclusions = [item["conclusion"] for item in got["classes"]]
assert conclusions[:3] == ["作る"] * 3 and set(conclusions[3:47]) == {"作らない:上限"}
assert set(conclusions[47:]) == {"作らない:1回だけ"}
assert len(got["rows"]) == 61
assert sum(line.startswith("判定\t") for line in got["rows"]) == 61
assert all(improve.parse_log(line + "\n") for line in got["rows"])
print(f"8-1 build-the-lever: 出来事 {summary['events']}、再発 {summary['repeats']}（基準の 893 と 832 に一致）")
print(f"8-1 show-me-your-work: 2 回以上の類 {summary['recurring']}、1 回の類 {summary['once']}（基準の 47 と 14 に一致）")
PY
run_select --at 2026-12-28T12:24:37Z >"$sel_dir/edge.json"
run_select --at 2026-12-28T12:24:38Z >"$sel_dir/past.json"
python3 - "$sel_dir" <<'PY'
import json
import sys
from pathlib import Path

work = Path(sys.argv[1])
edge = json.loads((work / "edge.json").read_text(encoding="utf-8"))
past = json.loads((work / "past.json").read_text(encoding="utf-8"))
assert edge["summary"]["events"] == 893 and past["summary"]["events"] == 0, (edge["summary"], past["summary"])
assert past["window"] == {"from": "2026-11-30T12:24:38Z", "to": "2026-12-28T12:24:38Z"}, past["window"]
PY
status=0
python3 "$improve" select --watcher "$sel_dir/watcher.tsv" --snapshot "$sel_dir/tasks.json" --usage "$sel_dir/usage.json" --pass 1 --at 2026-12-05 >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]] || fail "select の時刻の形を断っていません（${status}）"
echo '{"tasks": [{"identifier": "x"}]}' >"$sel_dir/bad-tasks.json"
expect_error "タスクの一覧の形" "タスクの一覧の 1 件目" python3 "$improve" select --watcher "$sel_dir/watcher.tsv" --snapshot "$sel_dir/bad-tasks.json" --usage "$sel_dir/usage.json" --pass 1 --at 2026-12-05T00:00:00Z
expect_error "監視の記録の形" "監視の記録" python3 "$improve" select --watcher "$fixtures/baseline/pdca-baseline-task-index.tsv" --snapshot "$sel_dir/tasks.json" --usage "$sel_dir/usage.json" --pass 1 --at 2026-12-05T00:00:00Z

echo "== 選び方の規則（select）"
python3 - "$root" "$test_dir" <<'PY'
import json
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2]) / "rules"
work.mkdir()
AT = "2026-12-05T00:00:00Z"
OK = {"claude": {"week": {"used_percent": 31, "resets_at": "x"}, "session": {"used_percent": 0, "resets_at": "x"}},
      "codex": {"week": {"used_percent": 18, "resets_at": "x"}, "allowed": True}}
number = iter(range(1, 1000))


def name(label):
    return f"{label} を、しなかった"


def key(label):
    return improve.class_key(name(label))


def event(label, task, when, kind="差し戻し", writer="監視", origin=None):
    return ("出来事", (writer, key(label), name(label), kind, "実装", "起きた", origin or f"comment-{next(number)}", task, when))


def read(task, when):
    return ("読んだ", ("1", task, when))


def snapshot(*tasks):
    return [{"identifier": ident, "status": status, "class": key(label), "auto": auto, "closed_at": closed}
            for ident, status, label, auto, closed in tasks]


def run(rows, tasks=(), usage=OK, sweep=(), at=AT, pass_number=1):
    case = work / f"case{next(number)}"
    case.mkdir()
    improve.write_copy(case / "watcher.tsv", rows)
    improve.write_copy(case / "sweep.tsv", sweep)
    (case / "tasks.json").write_text(json.dumps({"tasks": snapshot(*tasks)}), encoding="utf-8")
    (case / "usage.json").write_text(json.dumps(usage), encoding="utf-8")
    return improve.select(case / "watcher.tsv", case / "sweep.tsv", case / "tasks.json", case / "usage.json", at, pass_number)


def verdicts(result):
    return {item["name"]: item["conclusion"] for item in result["classes"]}


def twice(label, first="2026-11-20T00:00:00Z", second="2026-11-25T00:00:00Z", prefix="T"):
    a, b = f"{prefix}-{next(number)}", f"{prefix}-{next(number)}"
    return [read(a, first), read(b, second), event(label, a, "2026-11-01T00:00:00Z"), event(label, b, "2026-11-01T00:00:00Z")]


rows = twice("甲") + [read("S-1", "2026-11-10T00:00:00Z"), event("乙", "S-1", "2026-12-04T00:00:00Z"),
                      read("S-0", "2026-10-01T00:00:00Z"), event("甲", "S-0", "2026-11-30T00:00:00Z")]
result = run(rows)
assert verdicts(result) == {name("甲"): "作る", name("乙"): "作らない:1回だけ"}, result
assert result["classes"][0]["count"] == 2 and result["classes"][0]["tried"] == "なし"
assert result["window"] == {"from": "2026-11-07T00:00:00Z", "to": AT}

rows = [read("S-2", "2026-10-01T00:00:00Z"), event("丙", "S-2", "2026-11-30T00:00:00Z", kind="実行の停止"),
        event("丙", "S-2", "2026-12-01T00:00:00Z", kind="実行の停止"),
        event("丁", "S-2", "2026-11-30T00:00:00Z", kind="差し戻し"), event("丁", "S-2", "2026-11-30T00:00:00Z", kind="差し戻し", origin="other")]
assert verdicts(run(rows)) == {name("丙"): "作る"}, run(rows)

rows = [event("戊", "解決できない:R09", "2026-11-30T12:24:37Z", writer="seed"),
        event("戊", "解決できない:R09", "2026-11-30T12:24:37Z", writer="seed")]
assert verdicts(run(rows)) == {name("戊"): "作る"}
assert verdicts(run(rows, at="2026-12-29T00:00:00Z")) == {}

duplicate = event("己", "S-3", "2026-12-01T00:00:00Z", origin="same")
assert verdicts(run([duplicate, duplicate])) == {name("己"): "作らない:1回だけ"}

rows = twice("庚") + [("未分類", ("1", "差し戻し", "comment-u", "S-9", "2026-11-20T00:00:00Z"))]
assert run(rows)["summary"]["events"] == 2

rows = twice("辛") + twice("壬")
result = run(rows, tasks=[("SQUA-300", "in_review", "辛", False, None), ("SQUA-301", "done", "壬", False, "2026-11-22T00:00:00Z")])
assert verdicts(result) == {name("辛"): "作らない:開いたタスク SQUA-300", name("壬"): "作らない:1回だけ"}, result
assert [item["count"] for item in result["classes"] if item["name"] == name("壬")] == [1]
for status in ("backlog", "todo", "in_progress", "in_review", "blocked"):
    got = run(twice("辛"), tasks=[("SQUA-310", status, "辛", False, None)])
    assert verdicts(got) == {name("辛"): "作らない:開いたタスク SQUA-310"}, status
got = run(twice("辛"), tasks=[("SQUA-311", "cancelled", "辛", True, "2026-11-01T00:00:00Z")])
assert verdicts(got) == {name("辛"): "作る"}, got

labels = ("子", "丑", "寅")
rows = twice("卯")
autos = [(f"SQUA-32{n}", "todo", label, True, None) for n, label in enumerate(labels)]
assert verdicts(run(rows, tasks=autos)) == {name("卯"): "作らない:上限"}
assert verdicts(run(rows, tasks=autos[:2])) == {name("卯"): "作る"}
assert verdicts(run(rows, tasks=[autos[0], (autos[1][0], "done", "丑", True, "2026-11-01T00:00:00Z"), autos[2]])) == {name("卯"): "作る"}
partial = ("作りかけ", ("1", key("辰"), "SQUA-330"))
assert verdicts(run(rows + [partial], tasks=autos[:2])) == {name("卯"): "作らない:上限"}
made = ("作った", ("1", key("辰"), "SQUA-330"))
assert verdicts(run(rows + [partial, made], tasks=autos[:2])) == {name("卯"): "作る"}
listed = snapshot(("SQUA-330", "done", "辰", True, "2026-11-01T00:00:00Z"))
assert verdicts(run(rows + [partial], tasks=autos[:2] + [("SQUA-330", "done", "辰", True, "2026-11-01T00:00:00Z")])) == {name("卯"): "作る"}
assert verdicts(run(twice("巳") + [("作りかけ", ("1", key("巳"), "SQUA-331"))])) == {name("巳"): "作らない:開いたタスク SQUA-331"}

rows = twice("A") + twice("B") + twice("C") + [read("S-4", "2026-11-20T00:00:00Z"), event("C", "S-4", "2026-11-01T00:00:00Z"), event("C", "S-4", "2026-11-01T00:00:00Z", origin="more")]
got = run(rows, tasks=[("SQUA-340", "todo", "子", True, None)])
first, second = sorted(("A", "B"), key=key)
assert [(item["name"], item["conclusion"]) for item in got["classes"]] == [
    (name("C"), "作る"), (name(first), "作る"), (name(second), "作らない:上限")], got

def usage(week=31, session=0, codex=18):
    return {"claude": {"week": {"used_percent": week, "resets_at": "x"},
                       "session": None if session is None else {"used_percent": session, "resets_at": "x"}},
            "codex": {"week": {"used_percent": codex, "resets_at": "x"}, "allowed": True}}


rows = twice("午")
for label, value, reason in (
        ("Claude 週", usage(week=80), "Claude の週"), ("Claude 5 時間", usage(session=95), "Claude の 5 時間"),
        ("Codex 週", usage(codex=80), "Codex の週"),
        ("読めない", {"claude": {"error": "x"}, "codex": {"error": "y"}}, "読めない")):
    got = run(rows, usage=value)
    assert verdicts(got) == {name("午"): "見送り"}, (label, got)
    assert reason in got["classes"][0]["reason"], (label, got)
    assert got["rows"][0].startswith("見送り\t1\t") and improve.parse_log(got["rows"][0] + "\n"), got["rows"]
assert run(rows, usage=usage(week=80))["rows"][0].split("\t")[4:] == ["80", "18"]
assert run(rows, usage={"claude": {"error": "x"}, "codex": {"error": "y"}})["rows"][0].split("\t")[4:] == ["不明", "不明"]
assert verdicts(run(rows, usage=usage(week=79.9, session=79.9, codex=79.9))) == {name("午"): "作る"}
assert verdicts(run(rows, usage=usage(session=None))) == {name("午"): "作る"}
assert verdicts(run(rows, usage=usage(week=79.9, session=None, codex=79.9))) == {name("午"): "作る"}
got = run(rows, usage=usage(week=80, session=None))
assert verdicts(got) == {name("午"): "見送り"} and "Claude の週" in got["classes"][0]["reason"], got
assert "5 時間" not in got["classes"][0]["reason"], got
assert got["rows"][0].split("\t")[4:] == ["80", "18"], got["rows"]
got = run(rows, usage=usage(week=10, session=None, codex=80))
assert verdicts(got) == {name("午"): "見送り"} and "Claude" not in got["classes"][0]["reason"], got
assert got["rows"][0].split("\t")[4:] == ["10", "80"], got["rows"]
for label, value in (
        ("session なし", {"claude": {"week": {"used_percent": 31}}, "codex": {"week": {"used_percent": 18}}}),
        ("session が数でない", {"claude": {"week": {"used_percent": 31}, "session": {"used_percent": "x"}},
                                "codex": {"week": {"used_percent": 18}}}),
        ("session が空の枠", {"claude": {"week": {"used_percent": 31}, "session": {}}, "codex": {"week": {"used_percent": 18}}}),
        ("session が文字列", {"claude": {"week": {"used_percent": 31}, "session": "x"}, "codex": {"week": {"used_percent": 18}}})):
    got = run(rows, usage=value)
    assert verdicts(got) == {name("午"): "見送り"} and "Claude の使用率を読めない" in got["classes"][0]["reason"], (label, got)
    assert "Codex の使用率を読めない" not in got["classes"][0]["reason"], (label, got)
    assert got["rows"][0].split("\t")[4:] == ["不明", "18"], (label, got["rows"])
got = run(rows, usage={"claude": {"week": {"used_percent": 31}, "session": None}, "codex": {"error": "y"}})
assert "Codex の使用率を読めない" in got["classes"][0]["reason"] and "Claude" not in got["classes"][0]["reason"], got
assert got["rows"][0].split("\t")[4:] == ["31", "不明"], got["rows"]
case = work / "no-usage"
case.mkdir()
improve.write_copy(case / "w.tsv", rows)
(case / "t.json").write_text('{"tasks": []}', encoding="utf-8")
got = improve.select(case / "w.tsv", None, case / "t.json", case / "missing.json", AT, 1)
assert verdicts(got) == {name("午"): "見送り"}
got = run(twice("未") + [read("S-5", "2026-11-20T00:00:00Z"), event("申", "S-5", "2026-11-01T00:00:00Z")], usage=usage(week=90))
assert verdicts(got) == {name("未"): "見送り", name("申"): "作らない:1回だけ"}

rows = twice("酉")
first = run(rows)
assert len(first["rows"]) == 1 and first["rows"][0].split("\t")[1:] == ["1", key("酉"), "2", "作る", "なし"], first["rows"]
assert run(rows + [("判定", ("1", key("酉"), "2", "作る", "なし"))])["rows"] == []
changed = run(rows + [("判定", ("1", key("酉"), "2", "作る", "なし"))], usage=usage(week=90))
assert len(changed["rows"]) == 1 and changed["rows"][0].startswith("見送り\t1\t"), changed["rows"]
assert run(rows + [("見送り", ("1", key("酉"), "使用率が高い", "90", "18"))], usage=usage(week=90))["rows"] == []
back = run(rows + [("見送り", ("1", key("酉"), "使用率が高い", "90", "18"))], pass_number=2)
assert len(back["rows"]) == 1 and back["rows"][0].split("\t")[1:3] == ["2", key("酉")] and "作る" in back["rows"][0], back["rows"]
once = run([read("S-6", "2026-11-20T00:00:00Z"), event("戌", "S-6", "2026-11-01T00:00:00Z")])
assert once["rows"][0].split("\t")[1:] == ["1", key("戌"), "1", "作らない:1回だけ", "なし"], once["rows"]
assert run([read("S-6", "2026-11-20T00:00:00Z"), event("戌", "S-6", "2026-11-01T00:00:00Z"), ("判定", ("1", key("戌"), "1", "作らない:1回だけ", "なし"))])["rows"] == []

def outcome(label, task, verdict):
    return ("結果", ("S-1", key(label), task, "0.5", "10", "0.5", "10", verdict, ""))


sweep = [outcome("亥", "SQUA-12", "外れ"), outcome("亥", "SQUA-9", "外れ"), outcome("亥", "SQUA-10", "当たり"),
         outcome("亥", "SQUA-11", "まだ"), outcome("亥", "SQUA-13", "外れ"), outcome("亥", "SQUA-13", "当たり"),
         outcome("別", "SQUA-14", "外れ")]
got = run(twice("亥"), sweep=sweep)
assert got["classes"][0]["tried"] == "SQUA-9、SQUA-12", got
assert got["rows"][0].endswith("\t作る\tSQUA-9、SQUA-12"), got["rows"]

sweep_event = event("卯", "S-7", "2026-11-20T00:00:00Z", writer="掃除")
got = run(twice("卯")[:3] + [sweep_event], sweep=[sweep_event])
assert verdicts(got) == {name("卯"): "作る"} and got["summary"]["events"] == 2, got
print("select の規則: 確認した")
PY

echo "== 分類の検証（classify）"
python3 - "$root" "$test_dir" <<'PY'
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2]) / "classify"
work.mkdir()
AT = "2026-12-05T00:00:00Z"
WHEN = "2026-11-20T00:00:00Z"
name = "検証の結果を、書かなかった"
key = improve.class_key(name)


def unclassified(origin, when=WHEN, task="SQUA-9", kind="差し戻し"):
    return ("未分類", ("1", kind, origin, task, when))


def counted(origin, when=WHEN, task="SQUA-9", kind="差し戻し", label=name, writer="掃除"):
    return ("出来事", (writer, improve.class_key(label), label, kind, "実装", "起きた", origin, task, when))


def dropped(origin, reason="誤りでない", writer="掃除"):
    return ("数えない", (writer, reason, "根拠", origin))


def check(watcher, sweep):
    case = work / f"case{len(list(work.iterdir()))}"
    case.mkdir()
    improve.write_copy(case / "watcher.tsv", watcher)
    improve.write_copy(case / "sweep.tsv", sweep)
    return improve.classify(case / "watcher.tsv", case / "sweep.tsv", AT)


def refuse(watcher, sweep, expected):
    try:
        check(watcher, sweep)
    except ValueError as error:
        assert expected in str(error), (expected, str(error))
    else:
        raise AssertionError(f"断っていません: {expected}")


assert check([], []) == {"unclassified": 0, "counted": 0, "not_counted": 0}
assert check([unclassified("c-1"), unclassified("c-2")], [counted("c-1"), dropped("c-2", "対処")]) == {
    "unclassified": 2, "counted": 1, "not_counted": 1}
assert check([unclassified("c-1"), unclassified("c-1")], [counted("c-1")])["unclassified"] == 1
for reason in ("対処", "読めない", "誤りでない", "前からある", "その場限り"):
    assert check([unclassified("c-1")], [dropped("c-1", reason)])["not_counted"] == 1
refuse([unclassified("c-1"), unclassified("c-2")], [counted("c-1")], "分類の行がない未分類があります: c-2")
refuse([unclassified("c-1")], [], "分類の行がない未分類があります: c-1")
refuse([unclassified("c-1")], [counted("c-1"), dropped("c-1")], "c-1: 分類の行が 2 つ以上あります")
refuse([unclassified("c-1")], [counted("c-1"), counted("c-1", label="別のことを、しなかった")], "c-1: 分類の行が 2 つ以上あります")
refuse([unclassified("c-1")], [dropped("c-1", "外の障害")], "c-1: 掃除が選べない理由です")
refuse([unclassified("c-1")], [counted("c-1", writer="監視")], "c-1: 掃除の行の書いたものが 掃除 ではありません")
refuse([unclassified("c-1")], [dropped("c-1", writer="seed")], "c-1: 掃除の行の書いたものが 掃除 ではありません")
refuse([unclassified("c-1")], [counted("c-1", when="2026-11-21T00:00:00Z")], "c-1: 種類・タスク・時刻が未分類の行と違います")
refuse([unclassified("c-1")], [counted("c-1", task="SQUA-8")], "c-1: 種類・タスク・時刻が未分類の行と違います")
refuse([unclassified("c-1")], [counted("c-1", kind="人間の訂正")], "c-1: 種類・タスク・時刻が未分類の行と違います")
refuse([unclassified("c-1")], [counted("c-1", label="検証の結果を書いた")], "何をしなかったか")
existing = ("出来事", ("seed", improve.class_key("使用上限に達して実行が止まった"), "使用上限に達して実行が止まった",
                      "実行の停止", "実装", "起きた", "R01-1", "DEMO-1", "2026-11-30T12:24:37Z"))
assert check([existing, unclassified("c-1")], [counted("c-1", label="使用上限に達して実行が止まった")])["counted"] == 1
refuse([existing, unclassified("c-1")], [counted("c-1", label="別の止まり方をした")], "すでにある類の名前か")
for expected in ("c-1: 類の名前は", "c-2: 掃除が選べない理由です"):
    refuse([unclassified("c-1"), unclassified("c-2")], [counted("c-1", label="検証の結果を書いた"), dropped("c-2", "外の障害")], expected)
assert check([unclassified("c-1", when="2026-09-01T00:00:00Z"), unclassified("c-2", when="2026-12-06T00:00:00Z")], []) == {
    "unclassified": 0, "counted": 0, "not_counted": 0}
refuse([unclassified("c-1")], [dropped("c-9", "外の障害")], "c-9: 掃除が選べない理由です")
print("classify の規則: 確認した")
PY
cls_dir=$test_dir/classify-cli
mkdir -p "$cls_dir"
printf '未分類\t1\t差し戻し\tcomment-7\tSQUA-9\t2026-11-20T00:00:00Z\n' >"$cls_dir/watcher.tsv"
: >"$cls_dir/sweep.tsv"
expect_error "分類の行がない" "分類の行がない未分類があります: comment-7" python3 "$improve" classify --watcher "$cls_dir/watcher.tsv" --sweep "$cls_dir/sweep.tsv" --at 2026-12-05T00:00:00Z
printf '数えない\t掃除\t対処\t根拠\tcomment-7\n' >"$cls_dir/sweep.tsv"
python3 "$improve" classify --watcher "$cls_dir/watcher.tsv" --sweep "$cls_dir/sweep.tsv" --at 2026-12-05T00:00:00Z >"$cls_dir/out.json"
python3 -c 'import json,sys; assert json.load(open(sys.argv[1])) == {"unclassified": 1, "counted": 0, "not_counted": 1}' "$cls_dir/out.json" || fail "classify の出力が違います"
printf '判定\t1\tc9d81a2180e\t2\t作る\tなし\n' >"$cls_dir/not-sweep.tsv"
expect_error "掃除の記録に置けない行" "この記録に置けない行の種類です: 判定" python3 "$improve" classify --watcher "$cls_dir/watcher.tsv" --sweep "$cls_dir/not-sweep.tsv" --at 2026-12-05T00:00:00Z

echo "== 未分類は分類されてから数える（2-2）"
python3 - "$root" "$test_dir" <<'PY'
import json
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2]) / "unclassified"
work.mkdir()
AT = "2026-12-05T00:00:00Z"
name = "検証の結果を、書かなかった"
key = improve.class_key(name)
watcher = [("読んだ", ("1", "SQUA-1", "2026-11-20T00:00:00Z")),
           ("出来事", ("監視", key, name, "差し戻し", "実装", "起きた", "comment-1", "SQUA-1", "2026-11-01T00:00:00Z")),
           ("未分類", ("1", "差し戻し", "comment-2", "SQUA-1", "2026-11-20T00:00:00Z"))]
sweep = [("出来事", ("掃除", key, name, "差し戻し", "実装", "起きた", "comment-2", "SQUA-1", "2026-11-20T00:00:00Z"))]
improve.write_copy(work / "watcher.tsv", watcher)
improve.write_copy(work / "empty.tsv", [])
improve.write_copy(work / "sweep.tsv", sweep)
(work / "tasks.json").write_text('{"tasks": []}', encoding="utf-8")
(work / "usage.json").write_text(json.dumps({
    "claude": {"week": {"used_percent": 1, "resets_at": "x"}, "session": {"used_percent": 1, "resets_at": "x"}},
    "codex": {"week": {"used_percent": 1, "resets_at": "x"}, "allowed": True}}), encoding="utf-8")
before = improve.select(work / "watcher.tsv", work / "empty.tsv", work / "tasks.json", work / "usage.json", AT, 1)
assert before["summary"]["events"] == 1 and before["classes"][0]["conclusion"] == "作らない:1回だけ", before
assert improve.classify(work / "watcher.tsv", work / "sweep.tsv", AT)["counted"] == 1
after = improve.select(work / "watcher.tsv", work / "sweep.tsv", work / "tasks.json", work / "usage.json", AT, 1)
assert after["summary"]["events"] == 2 and after["classes"][0]["count"] == 2 and after["classes"][0]["conclusion"] == "作る", after
print("8-1 reflect: 分類のない未分類は classify が断り、分類のあとだけ select が数える")

old = "".join(map(chr, (0x898B, 0x5F35, 0x308A)))
aside = ("数えない", ("監視", "読めない", "タスクを読めなかった", "run-9"))
improve.write_copy(work / "current.tsv", [*watcher, aside])
former = (work / "current.tsv").read_text(encoding="utf-8").replace("\t監視\t", f"\t{old}\t")
assert former.count(old) == 2, former
(work / "former.tsv").write_text(former, encoding="utf-8")
assert improve.read_log(work / "former.tsv") == improve.read_log(work / "current.tsv")


def selected(path):
    return improve.select(path, work / "empty.tsv", work / "tasks.json", work / "usage.json", AT, 1)


assert selected(work / "former.tsv") == selected(work / "current.tsv")
for kind, fields in (watcher[1], aside):
    try:
        improve.format_row(kind, (old, *fields[1:]))
    except ValueError as error:
        assert "書いたもの" in str(error), error
    else:
        raise AssertionError("前の値の行を書けてしまいました")
print("6-4 前の値: 書いたもの が前の値の行は 監視 と読み、前の値では書けない")
PY

echo "== 検証の手順のずれ（drift）"
drift_dir=$test_dir/drift
repo=$drift_dir/repo
mkdir -p "$repo/scripts" "$repo/tests" "$drift_dir/bin" "$drift_dir/issues"
: >"$repo/scripts/exists.sh"
: >"$repo/tests/run.sh"
cat >"$repo/AGENTS.md" <<'MD'
完了の条件:

```bash
bash scripts/exists.sh
bash scripts/gone.sh
bash -n scripts/gone-too.sh
python3 -I tests/gone_test.py.
```

`bash tests/run.sh` と `bash scripts/gone.sh` を使う。bash 3.2 と bash $HOME/x.sh と bash tests/*-test.sh と bash /usr/bin/x.sh と bash ../x.sh と bash scripts/exists.sh も書く。
MD
cat >"$repo/CONTRIBUTING.md" <<'MD'
`bash scripts/gone.sh` を実行する。
MD
cat >"$drift_dir/issues/skill.json" <<'JSON'
{"id": "__ID__", "name": "verify",
 "content": "`bash scripts/skill-gone.sh` と `bash tests/run.sh`",
 "files": [{"path": "a.md", "content": "python3 tests/skill-file-gone.py"}]}
JSON
cat >"$drift_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
dir=$IMPROVE_TEST_DIR
stub_args=("$@")
stub() { python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$dir" multica calls.jsonl "$@" -- "${stub_args[@]}"; }
case "$1 $2" in
	"skill get")
		[[ $# -eq 6 && $4 == --with-content && $5 == --output && $6 == json ]]
		stub emit-json "$dir/issues/skill.json" skill-get ;;
	*) echo "想定していない multica の呼び出し: $*" >&2; exit 2 ;;
esac
MOCK
chmod +x "$drift_dir/bin/multica"
skill_id=$(printf '%s-%s-%s-%s-%s' 00000000 0000 4000 8000 000000000501)
sed -i.bak "s/__ID__/$skill_id/" "$drift_dir/issues/skill.json"
rm "$drift_dir/issues/skill.json.bak"
run_drift() {
	local sweep_id=$1 at=$2
	shift 2
	env IMPROVE_TEST_DIR="$drift_dir" IMPROVE_TEST_ROOT="$root" PATH="$drift_dir/bin:$PATH" \
		python3 "$improve" drift --repository "$repo" --skill "$skill_id" --sweep-id "$sweep_id" --at "$at" "$@"
}
run_drift S-1 2026-12-01T00:00:00Z --out "$drift_dir/sweep.tsv" >"$drift_dir/drift1.json"
python3 - "$root" "$drift_dir" <<'PY'
import json
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2])
got = json.loads((work / "drift1.json").read_text(encoding="utf-8"))
rows = improve.read_log(work / "sweep.tsv", improve.SWEEP_KINDS)
gaps = [fields for kind, fields in rows if kind == "ずれ"]
assert gaps == [("S-1", "scripts/gone.sh", "AGENTS.md"), ("S-1", "scripts/gone-too.sh", "AGENTS.md"),
                ("S-1", "tests/gone_test.py", "AGENTS.md"), ("S-1", "scripts/gone.sh", "CONTRIBUTING.md"),
                ("S-1", "scripts/skill-gone.sh", "スキル verify"), ("S-1", "tests/skill-file-gone.py", "スキル verify")], gaps
events = [fields for kind, fields in rows if kind == "出来事"]
assert len(events) == 6 and got["gaps"] == 6 and got["added"] == 6, got
assert all(fields[0] == "掃除" and fields[1] == "cd73e361375" and fields[2] == "検証の手順を、コードの変更に合わせて直さなかった"
           and fields[7] == "S-1" and fields[8] == "2026-12-01T00:00:00Z" for fields in events)
assert events[0][5] == "scripts/gone.sh が AGENTS.md に書かれているが、リポジトリにない", events[0]
assert len({fields[6] for fields in events}) == 6
assert len(got["rows"]) == 12
PY
[[ ! -e $repo/scripts/gone.sh ]] || fail "drift が手順のコマンドを実行しました"
python3 - "$repo" <<'PY'
import sys
from pathlib import Path

repo = Path(sys.argv[1])
repo.joinpath("CONTRIBUTING.md").write_text("`bash scripts/gone.sh` を実行する。`bash scripts/new-gone.sh` も実行する。\n", encoding="utf-8")
PY
run_drift S-2 2026-12-02T00:00:00Z --previous S-1 --sweep "$drift_dir/sweep.tsv" --out "$drift_dir/sweep.tsv" >"$drift_dir/drift2.json"
python3 - "$drift_dir" <<'PY'
import json
import sys
from pathlib import Path

got = json.loads((Path(sys.argv[1]) / "drift2.json").read_text(encoding="utf-8"))
assert got["gaps"] == 7 and got["added"] == 1, got
added = [row.split("\t") for row in got["rows"] if row.startswith("出来事\t")]
assert len(added) == 1 and added[0][6] == "scripts/new-gone.sh が CONTRIBUTING.md に書かれているが、リポジトリにない", got["rows"]
PY
: >"$repo/scripts/gone.sh"
: >"$repo/scripts/gone-too.sh"
: >"$repo/scripts/new-gone.sh"
run_drift S-3 2026-12-03T00:00:00Z --previous S-2 --sweep "$drift_dir/sweep.tsv" --out "$drift_dir/sweep.tsv" >"$drift_dir/drift3.json"
rm "$repo/scripts/gone.sh"
run_drift S-4 2026-12-04T00:00:00Z --previous S-3 --sweep "$drift_dir/sweep.tsv" --out "$drift_dir/sweep.tsv" >"$drift_dir/drift4.json"
python3 - "$root" "$drift_dir" <<'PY'
import json
import sys
from pathlib import Path

import improve

work = Path(sys.argv[2])
third = json.loads((work / "drift3.json").read_text(encoding="utf-8"))
fourth = json.loads((work / "drift4.json").read_text(encoding="utf-8"))
assert third["gaps"] == 3 and third["added"] == 0, third
assert all(row.startswith("ずれ\t") for row in third["rows"]), third
assert fourth["gaps"] == 5 and fourth["added"] == 2, fourth
rows = improve.read_log(work / "sweep.tsv", improve.SWEEP_KINDS)
events = [fields for kind, fields in rows if kind == "出来事"]
assert len(events) == 6 + 1 + 0 + 2, len(events)
broke = [fields[5] for fields in events if fields[7] == "S-4"]
assert broke == ["scripts/gone.sh が AGENTS.md に書かれているが、リポジトリにない",
                 "scripts/gone.sh が CONTRIBUTING.md に書かれているが、リポジトリにない"], broke
PY
echo "3-5: 残っているずれは数えず、直して壊れ直したずれは 1 件足す"
: >"$drift_dir/empty.tsv"
run_drift S-5 2026-12-05T00:00:00Z --previous S-4 --sweep "$drift_dir/empty.tsv" >"$drift_dir/drift5.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["added"] == d["gaps"] == 5, d' "$drift_dir/drift5.json" || fail "前の掃除のずれがないときは、すべてを足します"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["added"] == d["gaps"], d' "$drift_dir/drift5.json"
run_drift S-6 2026-12-05T00:00:00Z >"$drift_dir/drift6.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["added"] == d["gaps"] == 5, d' "$drift_dir/drift6.json" || fail "--previous がないときは、すべてを足します"
expect_error "手順の文書がない" "AGENTS.md を読めません" env IMPROVE_TEST_DIR="$drift_dir" IMPROVE_TEST_ROOT="$root" PATH="$drift_dir/bin:$PATH" python3 "$improve" drift --repository "$drift_dir" --skill "$skill_id" --sweep-id S-1 --at 2026-12-05T00:00:00Z
status=0
python3 "$improve" drift --repository "$repo" --skill x --sweep-id S-1 --at 2026-12-05T00:00:00Z >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]] || fail "スキルの ID の形を断っていません（${status}）"
python3 - "$drift_dir" <<'PY'
import json
import sys
from pathlib import Path

calls = [json.loads(line) for line in (Path(sys.argv[1]) / "calls.jsonl").read_text(encoding="utf-8").splitlines()]
assert calls and all(call[:2] == ["skill", "get"] for call in calls), calls
PY

echo "== 類の正誤と対策の効果（results、hits）"
python3 - "$root" "$test_dir" <<'PY'
import json
import subprocess
import sys
import uuid
from pathlib import Path

import improve

work = Path(sys.argv[2]) / "results"
work.mkdir()
AT = "2026-12-05T00:00:00Z"
PLANNER, OTHER, MEMBER = str(uuid.uuid4()), str(uuid.uuid4()), str(uuid.uuid4())
LABELS = {}


def key(label):
    name = f"{label} を、しなかった"
    LABELS[improve.class_key(name)] = name
    return improve.class_key(name)


def day(base, days):
    from datetime import datetime, timedelta
    return (datetime.strptime(base, "%Y-%m-%dT%H:%M:%SZ") + timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")


def history(label, before, after, created, closed, size=6):
    k = key(label)
    rows = []
    for index in range(size):
        task = f"{label}-前-{index}"
        rows.append(("読んだ", ("1", task, day(created, -(index + 1)))))
        if index < before:
            rows.append(("出来事", ("監視", k, LABELS[k], "差し戻し", "実装", "起きた", f"c-{task}", task, "2026-01-01T00:00:00Z")))
    for index in range(size):
        task = f"{label}-後-{index}"
        rows.append(("読んだ", ("1", task, day(closed, index + 1))))
        if index < after:
            rows.append(("出来事", ("監視", k, LABELS[k], "差し戻し", "実装", "起きた", f"c-{task}", task, "2026-01-01T00:00:00Z")))
    return rows


def comment(identifier, author_id, author_type, content):
    return {"id": identifier, "author_id": author_id, "author_type": author_type, "content": content}


def task(identifier, label, status, created, closed, comments):
    return {"identifier": identifier, "status": status, "class": key(label), "auto": True, "closed_at": closed,
            "created_at": created, "comments": comments}


def tsv(path, rows):
    improve.write_copy(path, rows)


def run(case, tasks, watcher, sweep=(), out=False, at=AT):
    case.mkdir(exist_ok=True)
    tsv(case / "watcher.tsv", watcher)
    if not (case / "sweep.tsv").exists():
        tsv(case / "sweep.tsv", sweep)
    (case / "tasks.json").write_text(json.dumps({"tasks": tasks}), encoding="utf-8")
    return improve.results(case / "watcher.tsv", case / "sweep.tsv", case / "tasks.json", [PLANNER], "S-1", at,
                           case / "sweep.tsv" if out else None)


ok = lambda text: [comment("k-1", PLANNER, "agent", text)]
watcher = (history("甲", 3, 1, "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z")
           + history("乙", 1, 2, "2026-06-01T00:00:00Z", "2026-06-20T00:00:00Z")
           + history("戊", 3, 0, "2026-11-25T00:00:00Z", "2026-11-30T00:00:00Z")
           + history("己", 2, 0, "2026-08-01T00:00:00Z", "2026-08-20T00:00:00Z", size=3))
tasks = [
    task("IMP-1", "甲", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z", ok("類の判定: 正しい")),
    task("IMP-2", "乙", "done", "2026-06-01T00:00:00Z", "2026-06-20T00:00:00Z", ok("類の判定: 正しい 対策が効かなかった")),
    task("IMP-3", "丙", "cancelled", "2026-10-01T00:00:00Z", "2026-10-02T00:00:00Z",
         [comment("k-2", MEMBER, "member", "類の判定: 誤検出 偶然の一致")]),
    task("IMP-4", "丁", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z",
         [comment("k-3", OTHER, "agent", "類の判定: 正しい")]),
    task("IMP-5", "戊", "done", "2026-11-25T00:00:00Z", "2026-11-30T00:00:00Z", ok("類の判定: 正しい")),
    task("IMP-6", "己", "done", "2026-08-01T00:00:00Z", "2026-08-20T00:00:00Z", ok("類の判定: 正しい")),
    task("IMP-7", "庚", "in_progress", "2026-12-01T00:00:00Z", None, ok("類の判定: 正しい")),
]
case = work / "main"
first = run(case, tasks, watcher, out=True)
by = {item["task"]: item for item in first["tasks"]}
assert [by[name]["judgement"] for name in sorted(by)] == ["正しい", "正しい", "誤検出", "未判定", "正しい", "正しい", "正しい"], by
assert by["IMP-1"]["result"] == "当たり" and by["IMP-1"]["before"] == [3, 6] and by["IMP-1"]["after"] == [1, 6], by["IMP-1"]
assert by["IMP-2"]["result"] == "外れ", by["IMP-2"]
assert by["IMP-5"]["result"] == "まだ" and by["IMP-6"]["result"] == "まだ", (by["IMP-5"], by["IMP-6"])
assert "result" not in by["IMP-3"] and "result" not in by["IMP-4"] and "result" not in by["IMP-7"]
rows = improve.read_log(case / "sweep.tsv")
done = {fields[2]: fields for kind, fields in rows if kind == "結果"}
assert done["IMP-1"][3:] == ("0.5000", "6", "0.1667", "6", "当たり", ""), done["IMP-1"]
print("8-1 hillclimb: 1 つの類の前後の率が results で出る（前 0.5000、後 0.1667、当たり）")

again = run(case, tasks, watcher, out=True)
assert again["rows"] == [] and again["tasks"] == first["tasks"], again
tsv(work / "plain-watcher.tsv", watcher)
clean = work / "clean"
one = run(clean, tasks, watcher)
two = run(clean, tasks, watcher)
assert one == two and len(one["rows"]) == 11, one

edge = history("辛", 0, 0, "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z", size=5)
edge = [row for row in edge if row[1][1] != "辛-後-4"]
edge += [("読んだ", ("1", "辛-境", "2026-10-20T00:00:00Z")), ("読んだ", ("1", "辛-外", "2026-11-17T00:00:00Z")),
         ("出来事", ("監視", key("辛"), LABELS[key("辛")], "差し戻し", "実装", "起きた", "c-1", "辛-境", "2026-01-01T00:00:00Z")),
         ("出来事", ("監視", key("辛"), LABELS[key("辛")], "差し戻し", "実装", "起きた", "c-2", "辛-外", "2026-10-25T00:00:00Z"))]
edge_task = [task("IMP-9", "辛", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z", ok("類の判定: 正しい"))]
got = run(work / "edge", edge_task, edge)["tasks"][0]
assert got["before"] == [0, 5] and got["after"] == [1, 5], got

none = [task("IMP-10", "子", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z", ok("類の判定: 正しい"))]
none_case = work / "none"
got = run(none_case, none, history("子", 0, 2, "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z"), out=True)
assert got["tasks"][0]["result"] == "比較できない" and "比較できない" in got["tasks"][0]["reason"], got
assert [r for r in got["rows"] if "\t保留\t" in r and "比較できない" in r] and not [r for r in got["rows"] if "\t外れ\t" in r], got

void = [task("IMP-8", "壬", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z", ok("類の判定: 正しい"))]
void_case = work / "void"
got = run(void_case, void, [])["tasks"][0]
assert got["result"] == "まだ" and got["before"] == [0, 0] and got["after"] == [0, 0], got
assert improve.read_log(void_case / "sweep.tsv") == [] and run(void_case, void, [], out=True)["rows"][1].split("\t")[4:8] == ["-", "0", "-", "0"]

flip = [task("IMP-1", "甲", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z",
             [comment("k-1", PLANNER, "agent", "類の判定: 正しい"), comment("k-4", OTHER, "agent", "類の判定: 誤検出"),
              comment("k-5", MEMBER, "member", "対策を見た\n類の判定: 誤検出 やはり違う")])]
assert run(work / "flip", flip, watcher)["tasks"][0]["judgement"] == "誤検出"
flip[0]["comments"] = [comment("k-1", PLANNER, "agent", "類の判定: 保留")]
assert run(work / "odd", flip, watcher)["tasks"][0]["judgement"] == "未判定"

sweep_path = case / "sweep.tsv"
extra = [("結果", ("S-2", *done["IMP-1"][1:3], *done["IMP-1"][3:8], "対策を入れて、再発が減った"))]
improve.append_rows(sweep_path, extra)
total = improve.hits(sweep_path)
assert total["class"] == {"correct": 5, "false_alarm": 1, "undetermined": 1, "rate": 0.8333}, total
print("7-2 hits:", json.dumps(total, ensure_ascii=False, sort_keys=True))
assert total["treatment"] == {"hit": 1, "miss": 0, "not_yet": 2, "pending": 1, "rate": 1.0}, total
miss_note = [("結果", ("S-3", *done["IMP-2"][1:3], *done["IMP-2"][3:8], "別の原因で増えた"))]
improve.append_rows(sweep_path, miss_note)
assert improve.hits(sweep_path)["treatment"] == {"hit": 1, "miss": 1, "not_yet": 2, "pending": 0, "rate": 0.5}
held = [("結果", ("S-4", *done["IMP-2"][1:3], *done["IMP-2"][3:7], "保留", ""))]
improve.append_rows(sweep_path, held)
assert improve.hits(sweep_path)["treatment"] == {"hit": 1, "miss": 0, "not_yet": 2, "pending": 1, "rate": 1.0}
assert run(case, tasks, watcher, out=True)["rows"] == []
empty = work / "empty.tsv"
tsv(empty, [])
assert improve.hits(empty) == {"class": {"correct": 0, "false_alarm": 0, "undetermined": 0, "rate": None},
                               "treatment": {"hit": 0, "miss": 0, "not_yet": 0, "pending": 0, "rate": None}}

bad = [dict(tasks[0], comments="x")]
(work / "bad.json").write_text(json.dumps({"tasks": bad}), encoding="utf-8")
try:
    improve.results(case / "watcher.tsv", case / "sweep.tsv", work / "bad.json", [PLANNER], "S-1", AT, None)
except ValueError as error:
    assert "comments" in str(error)
else:
    raise AssertionError("コメントの形が違うのに止まりませんでした")
no_created = [dict(tasks[0])]
del no_created[0]["created_at"]
(work / "no-created.json").write_text(json.dumps({"tasks": no_created}), encoding="utf-8")
try:
    improve.results(case / "watcher.tsv", empty, work / "no-created.json", [PLANNER], "S-1", AT, None)
except ValueError as error:
    assert "created_at" in str(error)
else:
    raise AssertionError("created_at がないのに止まりませんでした")

result = subprocess.run([sys.executable, str(Path(sys.argv[1]) / "common/monitor/squad-improve"), "hits", "--sweep", str(sweep_path)],
                        capture_output=True, text=True)
assert result.returncode == 0 and json.loads(result.stdout)["class"]["correct"] == 5, result
result = subprocess.run([sys.executable, str(Path(sys.argv[1]) / "common/monitor/squad-improve"), "results", "--watcher", str(case / "watcher.tsv"),
                         "--snapshot", str(case / "tasks.json"), "--planner", PLANNER, "--sweep-id", "S-9", "--at", AT],
                        capture_output=True, text=True)
assert result.returncode == 0 and len(json.loads(result.stdout)["tasks"]) == 7, result

second = [task("IMP-1", "甲", "done", "2026-10-01T00:00:00Z", "2026-10-20T00:00:00Z",
               [comment("k-6", OTHER, "agent", "類の判定: 正しい")])]
(work / "second.json").write_text(json.dumps({"tasks": second}), encoding="utf-8")


def judged(*planners):
    command = [sys.executable, str(Path(sys.argv[1]) / "common/monitor/squad-improve"), "results", "--watcher", str(case / "watcher.tsv"),
               "--snapshot", str(work / "second.json"), "--sweep-id", "S-10", "--at", AT]
    for planner in planners:
        command += ["--planner", planner]
    done = subprocess.run(command, capture_output=True, text=True)
    assert done.returncode == 0, done
    return json.loads(done.stdout)["tasks"][0]["judgement"]


assert judged(PLANNER) == "未判定" and judged(PLANNER, OTHER) == "正しい" and judged(OTHER, PLANNER) == "正しい"
PY

echo "== 監視の拾う側（watch）"
watch_dir=$test_dir/watch
uid() { printf '00000000-0000-4000-8000-%012x' "$1"; }
project=$(uid 1) other_project=$(uid 2) squad=$(uid 3) sweeper=$(uid 10)
baseline_task=$(uid 0x20)
mkdir -p "$watch_dir/bin" "$watch_dir/guard/run-stops"
chmod 700 "$watch_dir/guard" "$watch_dir/guard/run-stops"
export IMPROVE_TEST_DIR=$watch_dir IMPROVE_TEST_ROOT=$root
cat >"$watch_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$IMPROVE_TEST_DIR" multica calls.jsonl world "$IMPROVE_TEST_DIR/world.json" "$@" -- "$@"
MOCK
chmod +x "$watch_dir/bin/multica"
cat >"$watch_dir/bin/gh" <<'MOCK'
#!/bin/bash
set -euo pipefail
python3 "$IMPROVE_TEST_ROOT/tests/cli-stub.py" improve "$IMPROVE_TEST_DIR" gh gh-calls.jsonl gh "$IMPROVE_TEST_DIR/world.json" "$@" -- "$@"
MOCK
chmod +x "$watch_dir/bin/gh"
cat >"$watch_dir/usage-read" <<'MOCK'
#!/bin/bash
set -euo pipefail
cat "$IMPROVE_TEST_DIR/usage.json"
MOCK
printf '%s' '{"claude":{"week":{"used_percent":90},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}' >"$watch_dir/usage.json"
cat >"$watch_dir/run-watch.sh" <<SH
#!/bin/bash
exec env PATH='$watch_dir/bin':"\$PATH" SQUAD_KIT_STATE_DIR='$watch_dir/guard' python3 '$improve' watch --project '$project' --squad '$squad' --state '$watch_dir/state' --watcher '$(uid 9)' --sweep-agent '$sweeper' --usage-read '$watch_dir/usage-read' --repo drecom/multica-squad-kit "\$@"
SH
chmod +x "$watch_dir/run-watch.sh"
baseline_values=(--baseline-checksums "$test_dir/checksums.txt" --baseline-cutoff "$cutoff")
cat >"$watch_dir/helpers.py" <<'PY'
import json
import os
import sys
from pathlib import Path

root = Path(os.environ["IMPROVE_TEST_ROOT"])
work = Path(os.environ["IMPROVE_TEST_DIR"])
import improve

uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
CUTOFF = "2026-11-30T12:24:37Z"
LOG = "improve-log.tsv"


def load():
    return json.loads((work / "world.json").read_text(encoding="utf-8"))


def save(world):
    (work / "world.json").write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")


def log(folder="state"):
    return improve.read_log(work / folder / LOG)


def out(name):
    return json.loads((work / name).read_text(encoding="utf-8"))


def issue(world, number, identifier, status, project, updated, **metadata):
    world["issues"][uid(number)] = {
        "id": uid(number), "identifier": identifier, "title": identifier, "status": status, "project_id": project,
        "metadata": metadata, "created_at": f"2026-11-01T00:{number % 60:02d}:00Z", "updated_at": updated,
        "creator_id": uid(9), "creator_type": "member"}


def attach(world, text, name=LOG):
    world["serial"] += 1
    identifier = uid(0xa000 + world["serial"])
    world["attachments"][identifier] = {"name": name, "text": text}
    return identifier


def comment(world, task, author, kind, content, attached=()):
    world["serial"] += 1
    number = world["serial"]
    world["comments"].setdefault(task, []).append({
        "id": uid(0xc000 + number), "author_id": author, "author_type": kind, "content": content,
        "created_at": f"2026-12-01T00:{number // 60:02d}:{number % 60:02d}Z",
        "attachments": [{"id": identifier, "filename": name} for identifier, name in attached]})
    return uid(0xc000 + number)


PHASE6_KEYS = ("judged", "held", "created", "finished", "unmarked", "create_stopped")
PHASE6_KINDS = ("判定", "見送り", "作った", "作りかけ")


def plain(rows):
    return [row for row in rows if row[0] not in PHASE6_KINDS]


def without_phase6(got):
    return {name: value for name, value in got.items() if name not in PHASE6_KEYS}


def text_of(rows):
    return "".join(improve.format_row(kind, fields) + "\n" for kind, fields in rows)


COPY_TITLE = "改善のループの記録の写し "
RECORD_TITLE = "改善のループの掃除の記録 "
REPORT_TITLE = "改善のループの掃除の報告 "


def copies(world, project=uid(1)):
    found = [task for task in world["issues"].values()
             if task["project_id"] == project and task["title"].startswith(COPY_TITLE)]
    return sorted(found, key=lambda task: task["created_at"])


def tasks(world):
    return [task for task in world["issues"].values()
            if not task["title"].startswith((COPY_TITLE, RECORD_TITLE, REPORT_TITLE))]


def record_body(text, stated=uid(1)):
    return f"改善のループ: 記録 {stated}\n\n```\n{text}```\n"


def add_record(world, sweep, first, text, creator=uid(10), stated=uid(1), updated="2026-12-01T06:40:00Z",
               revision=0):
    world["counter"] += 1
    number = world["counter"]
    world["issues"][uid(0xe000 + number)] = {
        "id": uid(0xe000 + number), "identifier": f"REC-{number}",
        "title": f"{RECORD_TITLE}{sweep} {first}〜{first + len(text.splitlines()) - 1} 行目", "status": "done",
        "project_id": uid(1), "metadata": {}, "created_at": updated, "updated_at": updated, "creator_id": creator,
        "creator_type": "agent", "description": record_body(text, stated), "description_revision": revision,
        "assignee_id": None}
    return f"REC-{number}"


def copy_body(rows, project=uid(1), mark=" 基準値なし"):
    return f"改善のループ: 写し {project}{mark}\n\n```\n{text_of(rows)}```\n"


def add_copy(world, first, rows, stated=uid(1), creator=uid(9), mark=" 基準値なし"):
    world["counter"] += 1
    number = world["counter"]
    created = f"2099-06-01T{number // 3600:02d}:{number // 60 % 60:02d}:{number % 60:02d}Z"
    world["issues"][uid(0xd000 + number)] = {
        "id": uid(0xd000 + number), "identifier": f"COPY-{number}",
        "title": f"{COPY_TITLE}{first}〜{first + len(rows) - 1} 行目", "status": "done", "project_id": uid(1),
        "metadata": {}, "created_at": created, "updated_at": created, "creator_id": creator, "creator_type": "member",
        "description": copy_body(rows, stated, mark), "description_revision": 0, "assignee_id": None}
    return f"COPY-{number}"


def recorded_calls():
    return [json.loads(line) for line in (work / "calls.jsonl").read_text(encoding="utf-8").splitlines()]


def writes(calls):
    return [call for call in calls
            if call[:2] in (["issue", "create"], ["issue", "update"], ["issue", "status"], ["issue", "assign"])
            or call[:3] in (["issue", "comment", "add"], ["issue", "comment", "delete"], ["issue", "metadata", "set"])]


def sources(rows):
    found = []
    for kind, fields in rows:
        if kind == "読んだ":
            found.append(("読んだ", fields[1]))
        elif kind == "出来事" and fields[0] == "監視":
            found.append((kind, fields[6]))
        elif kind == "未分類":
            found.append((kind, fields[2]))
        elif kind == "数えない" and fields[0] == "監視":
            found.append((kind, fields[3]))
    return found
PY
python3 - "$watch_dir" "$fixtures" <<'PY'
import json
import re
import sys
from pathlib import Path

work, fixtures = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, str(work))
from helpers import *

defined = {}
for path in sorted((root / "common" / "agents").glob("*.md")):
    match = re.search(r"^role:[ \t]*(.+)$", path.read_text(encoding="utf-8"), re.M)
    if match:
        defined[path.stem] = match.group(1).strip()
expected_groups = dict.fromkeys(("claude-implementer", "codex-implementer", "claude-fixer", "codex-fixer"), "実装・修正")
expected_groups.update(dict.fromkeys((
    "claude-code-reviewer", "codex-code-reviewer", "claude-ux-reviewer", "codex-ux-reviewer",
    "claude-security-reviewer", "codex-security-reviewer", "claude-performance-reviewer",
    "codex-performance-reviewer", "qa", "codex-qa", "claude-principal", "codex-principal"), "レビュー"))
assert set(expected_groups) <= set(defined), sorted(defined)
assert {name: improve.role_group(role) for name, role in defined.items()} == {
    name: expected_groups.get(name, "その他") for name in defined}
roles = {name: defined[name] for name in ("orchestrator", "claude-implementer", "claude-code-reviewer", "claude-planner")}
project, other, squad = uid(1), uid(2), uid(3)
leader, implementer, reviewer, stranger, planner, watcher, sweeper, human = (uid(n) for n in (4, 5, 6, 7, 8, 9, 10, 11))
world = {"counter": 0, "serial": 0, "run_page": 2, "watcher": watcher, "squad": {"id": squad, "leader_id": leader},
         "members": [{"member_id": leader, "member_type": "agent", "role": roles["orchestrator"]},
                     {"member_id": implementer, "member_type": "agent", "role": roles["claude-implementer"]},
                     {"member_id": reviewer, "member_type": "agent", "role": roles["claude-code-reviewer"]},
                     {"member_id": planner, "member_type": "agent", "role": roles["claude-planner"]},
                     {"member_id": human, "member_type": "member", "role": "member"}],
         "runs": {}, "issues": {}, "comments": {}, "attachments": {}, "repository": "drecom/multica-squad-kit", "pulls": []}
issue(world, 0x31, "DEMO-11", "done", project, "2026-12-01T01:00:00Z")
issue(world, 0x32, "DEMO-12", "cancelled", project, "2026-12-01T02:00:00Z")
issue(world, 0x33, "DEMO-13", "done", other, "2026-12-01T01:30:00Z")
issue(world, 0x34, "DEMO-14", "done", project, "2026-11-29T00:00:00Z")
issue(world, 0x35, "DEMO-15", "in_progress", project, "2026-12-01T01:00:00Z")
t1 = uid(0x31)
ids = {
    "A": comment(world, t1, leader, "agent", "同じ誤り: レビューの指摘 3 回目"),
    "fenced": comment(world, t1, leader, "agent", "```\n同じ誤り: 偽 5 回目\n```"),
    "B": comment(world, t1, leader, "agent", "修正の依頼: 指摘 1 を直してください"),
    "C": comment(world, t1, implementer, "agent", "- 見直し: できなかった（サブエージェントが失敗した）。直したもの: なし"),
    "D": comment(world, t1, implementer, "agent", "見直し: 新しいコンテキストで、設計に照らした。直したもの: 読み違いを直した"),
    "E": comment(world, t1, reviewer, "agent", "❌ 指摘 1: 境界の値"),
    "F": comment(world, t1, human, "member", "ここは A ではなく B にしてください"),
    "G": comment(world, t1, human, "member", "承認します"),
    "H": comment(world, t1, stranger, "agent", "同じ誤り: 外の人 2 回目"),
    "I": comment(world, t1, planner, "agent", "見直し: できなかった（ロールの外）"),
}
runs = lambda number, agent, status, task, created, completed, squad_id=squad: {
    "id": uid(0x500 + number), "agent_id": agent, "issue_id": uid(task), "status": status, "created_at": created,
    "started_at": created, "completed_at": completed, "squad_id": squad_id}
world["runs"] = {
    implementer: [runs(1, implementer, "failed", 0x31, "2026-12-01T00:30:00Z", "2026-12-01T00:40:00Z"),
                  runs(4, implementer, "failed", 0x31, "2026-12-01T00:20:00Z", "2026-12-01T00:25:00Z"),
                  runs(10, implementer, "failed", 0x31, "2026-12-01T00:15:00Z", "2026-12-01T00:16:00Z", uid(0x99)),
                  runs(3, implementer, "completed", 0x31, "2026-12-01T00:10:00Z", "2026-12-01T00:12:00Z"),
                  runs(11, implementer, "running", 0x31, "2026-12-01T00:05:00Z", None),
                  runs(12, implementer, "failed", 0x3f, "2026-12-01T00:02:00Z", "2026-12-01T00:03:00Z")],
    reviewer: [runs(2, reviewer, "failed", 0x31, "2026-12-01T00:50:00Z", "2026-12-01T00:55:00Z")],
    leader: [runs(7, leader, "failed", 0x33, "2026-12-01T01:00:00Z", "2026-12-01T01:05:00Z")]}
stops = [
    {"time": "2026-12-01T00:39:50Z", "task": t1, "agent": implementer, "session": "s1", "reason": "rate_limit", "source": "stop-failure"},
    {"time": "2026-12-01T00:55:00Z", "task": uid(0x502), "agent": reviewer, "session": "s2", "reason": "overloaded", "source": "stop-failure"},
    {"time": "2026-12-01T00:25:10Z", "task": t1, "agent": leader, "session": "s3", "reason": "billing_error", "source": "stop-failure"}]
stop_file = work / "guard" / "run-stops" / "2026-12.jsonl"
stop_file.write_text("".join(json.dumps(row) + "\n" for row in stops), encoding="utf-8")
stop_file.chmod(0o600)
save(world)
(work / "ids.json").write_text(json.dumps(ids), encoding="utf-8")
PY
"$watch_dir/run-watch.sh" --since "$cutoff" --at 2026-12-01T06:00:00Z >"$watch_dir/pass1.json"
python3 - "$watch_dir" <<'PY'
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, ids, rows, world = out("pass1.json"), out("ids.json"), log(), load()
new = plain(rows)
key = improve.class_key
again, check = "修正で同じ誤りが直らなかった", "push の前の照合をしなかった"
day = "2026-12-01T01:00:00Z"
expected = [
    ("範囲", ("1", CUTOFF, CUTOFF, "0", "0")),
    ("読んだ", ("1", "DEMO-11", day)),
    ("出来事", ("監視", key(again), again, "同じ誤りの再発", "リーダー", "同じ誤りが修正のあとも出たと、リーダーが書いた", ids["A"], "DEMO-11", day)),
    ("未分類", ("1", "差し戻し", ids["B"], "DEMO-11", day)),
    ("出来事", ("監視", key(check), check, "照合ができなかった", "実装・修正", "push の前の照合ができなかったと書かれた", ids["C"], "DEMO-11", day)),
    ("未分類", ("1", "照合で直したもの", ids["D"], "DEMO-11", day)),
    ("未分類", ("1", "差し戻し", ids["E"], "DEMO-11", day)),
    ("未分類", ("1", "人間の訂正と好み", ids["F"], "DEMO-11", day)),
    ("読んだ", ("1", "DEMO-12", "2026-12-01T02:00:00Z")),
    ("出来事", ("監視", key("停止:rate_limit"), "停止:rate_limit", "実行の停止", "実装・修正", "実行が failed で終わった（理由: rate_limit）", uid(0x501), "DEMO-11", "2026-12-01T00:40:00Z")),
    ("出来事", ("監視", key("停止:不明"), "停止:不明", "実行の停止", "実装・修正", "実行が failed で終わった（理由: 不明）", uid(0x504), "DEMO-11", "2026-12-01T00:25:00Z")),
    ("数えない", ("監視", "外の障害", "実行が止まった理由は外の障害（overloaded）", uid(0x502))),
    ("範囲", ("1", CUTOFF, "2026-12-01T06:00:00Z", "2", "3")),
]
assert new == expected, new
assert without_phase6(got) == {"pass": 1, "from": CUTOFF, "to": "2026-12-01T06:00:00Z", "rebuilt": False, "tasks": 2, "runs": 3, "events": 4,
               "unclassified": 4, "not_counted": 1, "copied": 17, "stopped_hours": None, "classified": 0, "ignored": 0,
               "unreadable_runs": [uid(0x50c)], "skipped": []}, got
copy, = copies(world)
assert (copy["title"], copy["status"], copy["creator_id"], copy["assignee_id"], copy["metadata"]) == (
    COPY_TITLE + "1〜17 行目", "done", uid(9), None, {}), copy
assert copy["description"] == copy_body(rows), copy
assert len(rows) == 17 and rows[-1][0] == "範囲", rows
for text in (text_of(rows), copy["description"]):
    assert uid(0x50c) not in text and uid(0x507) not in text, text
state = json.loads((work / "state" / "state.json").read_text(encoding="utf-8"))
assert state == {"watcher": uid(9), "copy_time": "2026-12-01T06:00:00Z", "copy_rows": 17, "copy_last": 17, "project": uid(1), "since": CUTOFF}, state
assert oct((work / "state").stat().st_mode & 0o777) == "0o700" and oct((work / "state" / "state.json").stat().st_mode & 0o777) == "0o600"
written = writes(recorded_calls())
assert len(written) == 1 and written[0][:4] == ["issue", "create", "--project", uid(1)], written
assert "--allow-duplicate" in written[0] and "--attachment" not in written[0], written
read = {fields[1] for kind, fields in rows if kind == "読んだ"}
assert not {"DEMO-13", "DEMO-14", "DEMO-15"} & read, read
seen = sources(rows)
assert len(seen) == len(set(seen)), seen
PY

echo "== 監視: 掃除の分類を拾う・カーソルで二重に記録しない"
python3 - "$watch_dir" <<'PY'
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world, ids = load(), out("ids.json")
project, implementer, reviewer, stranger, sweeper = uid(1), uid(5), uid(6), uid(7), uid(10)
world["issues"][uid(0x31)]["updated_at"] = "2026-12-01T06:00:00Z"
issue(world, 0x36, "DEMO-16", "done", project, "2026-12-01T06:30:00Z")
ids["C2"] = comment(world, uid(0x36), implementer, "agent", "見直し: できなかった（確認の道具が使えなかった）。直したもの: なし")
world["runs"][reviewer].insert(0, {
    "id": uid(0x508), "agent_id": reviewer, "issue_id": uid(0x36), "status": "failed", "created_at": "2026-12-01T05:50:00Z",
    "started_at": "2026-12-01T05:50:00Z", "completed_at": "2026-12-01T06:00:00Z", "squad_id": uid(3)})
issue(world, 0x40, "SWEEP-1", "done", project, "2026-12-01T06:40:00Z", improve_log=True)
day = "2026-12-01T01:00:00Z"
klass = "指摘の直し方が足りなかった"
def rows_text(*rows):
    return "".join(improve.format_row(kind, fields) + "\n" for kind, fields in rows)
valid = rows_text(("出来事", ("掃除", improve.class_key(klass), klass, "差し戻し", "review", "指摘が戻った", ids["B"], "DEMO-11", day)),
                  ("数えない", ("掃除", "誤りでない", "確認の質問だった", ids["D"])))
mismatch = rows_text(("出来事", ("掃除", improve.class_key(klass), klass, "人間の訂正と好み", "review", "指摘が戻った", ids["E"], "DEMO-11", day)))
by_watcher = rows_text(("出来事", ("監視", improve.class_key(klass), klass, "差し戻し", "review", "指摘が戻った", ids["E"], "DEMO-11", day)))
outside = rows_text(("数えない", ("掃除", "外の障害", "実行が止まった", ids["E"])))
by_stranger = rows_text(("出来事", ("掃除", improve.class_key(klass), klass, "人間の訂正と好み", "review", "言った", ids["F"], "DEMO-11", day)))
records, first = {}, 1
for name, body, options in (("valid", valid, {}), ("mismatch", mismatch, {}), ("by_watcher", by_watcher, {}),
                            ("outside", outside, {}), ("broken", "出来事\t足りない\n", {}),
                            ("by_stranger", by_stranger, {"creator": stranger}),
                            ("moved_in", by_stranger, {"stated": uid(2)}), ("edited", by_stranger, {"revision": 1})):
    records[name] = add_record(world, "SWEEP-1", first, body, **options)
    first += len(body.splitlines())
again = rows_text(("出来事", ("掃除", improve.class_key(klass), klass, "人間の訂正と好み", "review", "言った", ids["F"], "DEMO-11", day)),
                  ("数えない", ("掃除", "誤りでない", "確認の質問だった", ids["E"])))
records["again"] = add_record(world, "SWEEP-1", 1, again, updated="2026-12-01T06:41:00Z")
ids["records"] = records
save(world)
(work / "ids.json").write_text(json.dumps(ids), encoding="utf-8")
PY
"$watch_dir/run-watch.sh" --at 2026-12-01T07:00:00Z >"$watch_dir/pass2.json"
cp "$watch_dir/state/improve-log.tsv" "$watch_dir/after-pass2.tsv"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, ids, rows = out("pass2.json"), out("ids.json"), log()
new = plain(rows[next(index for index, (kind, fields) in enumerate(rows) if kind == "範囲" and fields[1] != fields[2]) + 1:])
key = improve.class_key
check, klass = "push の前の照合をしなかった", "指摘の直し方が足りなかった"
assert new[:3] == [
    ("読んだ", ("2", "DEMO-16", "2026-12-01T06:30:00Z")),
    ("出来事", ("監視", key(check), check, "照合ができなかった", "実装・修正", "push の前の照合ができなかったと書かれた", ids["C2"], "DEMO-16", "2026-12-01T06:30:00Z")),
    ("出来事", ("監視", key("停止:不明"), "停止:不明", "実行の停止", "レビュー", "実行が failed で終わった（理由: 不明）", uid(0x508), "DEMO-16", "2026-12-01T06:00:00Z"))], new
assert new[3] == ("出来事", ("掃除", key(klass), klass, "差し戻し", "review", "指摘が戻った", ids["B"], "DEMO-11", "2026-12-01T01:00:00Z")), new
assert new[4] == ("数えない", ("掃除", "誤りでない", "確認の質問だった", ids["D"])), new
assert new[5] == ("範囲", ("2", "2026-12-01T06:00:00Z", "2026-12-01T07:00:00Z", "1", "1")) and len(new) == 6, new
skipped = got.pop("skipped")
assert without_phase6(got) == {"pass": 2, "from": "2026-12-01T06:00:00Z", "to": "2026-12-01T07:00:00Z", "rebuilt": False, "tasks": 1, "runs": 1,
               "events": 2, "unclassified": 0, "not_counted": 0, "copied": 0, "stopped_hours": None, "classified": 2,
               "unreadable_runs": [], "ignored": 1}, got
assert all(set(item) == {"task", "reason"} for item in skipped), skipped
reasons = {item["task"]: item["reason"] for item in skipped}
records = ids["records"]
assert len(skipped) == 6 and set(reasons) == {records[name] for name in records if name not in ("valid", "mismatch", "again")}, skipped
assert "書いたものが 掃除 ではありません" in reasons[records["by_watcher"]], reasons
assert "掃除が選べない理由です: 外の障害" in reasons[records["outside"]], reasons
assert "作り手が今の掃除の担当ではありません" in reasons[records["by_stranger"]], reasons
assert "プロジェクトの ID が違います" in reasons[records["moved_in"]], reasons
assert "作ったあとに本文が変わっています" in reasons[records["edited"]], reasons
unclassified = {fields[2] for kind, fields in rows if kind == "未分類"}
swept = {fields[6] if kind == "出来事" else fields[3] for kind, fields in rows if fields[0] == "掃除"}
assert unclassified - swept == {ids["E"], ids["F"]}, (unclassified, swept)
seen = sources(rows)
assert len(seen) == len(set(seen)), seen
PY

echo "== 監視: 前のパスが途中で止まっても同じ出来事を二度記録しない（1-2）"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

path = work / "state" / LOG
lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
assert lines[-1].startswith("範囲\t2\t"), lines[-1]
path.write_text("".join(lines[:-1]), encoding="utf-8")
PY
"$watch_dir/run-watch.sh" --at 2026-12-01T07:00:00Z >"$watch_dir/pass2-again.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows = out("pass2-again.json"), log()
before = improve.read_log(work / "after-pass2.tsv")
assert rows == before[:-1] + [("範囲", ("2", "2026-12-01T06:00:00Z", "2026-12-01T07:00:00Z", "1", "0"))], rows[len(before) - 1:]
assert (got["tasks"], got["runs"], got["events"], got["unclassified"], got["classified"], got["ignored"]) == (1, 0, 0, 0, 0, 1), got
assert len(got["skipped"]) == 6, got
seen = sources(rows)
assert len(seen) == len(set(seen)) and len(rows) == len(before), seen
PY

echo "== 監視: パスが重なったら 1 つだけが動く（3-3）"
python3 - "$watch_dir" <<'PY'
import fcntl
import json
import os
import subprocess
import sys
from pathlib import Path

work = Path(sys.argv[1])
state = work / "state"
descriptor = os.open(state / "lock", os.O_RDWR | os.O_CREAT, 0o600)
fcntl.flock(descriptor, fcntl.LOCK_EX)
old = "".join(map(chr, (0x898B, 0x5F35, 0x308A)))
current = (state / "improve-log.tsv").read_text(encoding="utf-8")
former = current.replace("\t監視\t", f"\t{old}\t")
assert former != current
(state / "improve-log.tsv").write_text(former, encoding="utf-8")
log_before, calls_before = (state / "improve-log.tsv").read_bytes(), (work / "calls.jsonl").read_bytes()
state_before = (state / "state.json").read_bytes()
result = subprocess.run([str(work / "run-watch.sh"), "--at", "2026-12-01T07:30:00Z"], capture_output=True, text=True)
assert result.returncode == 0 and json.loads(result.stdout) == {"locked": True}, result
assert (state / "improve-log.tsv").read_bytes() == log_before and (work / "calls.jsonl").read_bytes() == calls_before
assert (state / "state.json").read_bytes() == state_before
fcntl.flock(descriptor, fcntl.LOCK_UN)
os.close(descriptor)
result = subprocess.run([str(work / "run-watch.sh"), "--at", "2026-12-01T07:30:00Z"], capture_output=True, text=True)
assert result.returncode == 0 and json.loads(result.stdout)["pass"] == 3, result
after = (state / "improve-log.tsv").read_text(encoding="utf-8")
assert after.startswith(former) and old not in after[len(former):], after[len(former):]
(state / "improve-log.tsv").write_text(current + after[len(former):], encoding="utf-8")
PY

echo "== 監視: 24 時間止まったら出る・写しを足す（1-5）"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
issue(world, 0x37, "DEMO-17", "cancelled", uid(1), "2026-12-02T00:00:00Z")
comment(world, uid(0x37), uid(11), "member", "ここの表現を変えてください")
save(world)
PY
"$watch_dir/run-watch.sh" --at 2026-12-03T08:00:00Z >"$watch_dir/pass4.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows, world = out("pass4.json"), log(), load()
assert got["pass"] == 4 and got["from"] == "2026-12-01T07:30:00Z" and got["stopped_hours"] == 48.5, got
assert got["tasks"] == 1 and got["unclassified"] == 1 and got["runs"] == 0, got
first, second = copies(world)
assert second["title"] == f"{COPY_TITLE}18〜{len(rows)} 行目" and got["copied"] == len(rows) - 17, (second, got)
assert second["description"] == copy_body(rows[17:]) and first["description"] == copy_body(rows[:17])
assert [call[:2] for call in writes(recorded_calls())] == [["issue", "create"]] * 2
state = json.loads((work / "state" / "state.json").read_text(encoding="utf-8"))
assert state["copy_rows"] == len(rows) and state["copy_last"] == len(rows), state
PY
env PATH="$watch_dir/bin:$PATH" python3 "$improve" logs --project "$project" --watcher "$(uid 9)" --sweep-agent "$sweeper" --out "$watch_dir/logs-out" --at 2026-12-04T09:00:00Z >"$watch_dir/logs-stopped.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("logs-stopped.json")
assert got["last_pass"] == "2026-12-03T08:00:00Z" and got["stopped"] is True, got
assert got["watcher"]["rows"] == len(log()) and got["watcher"]["copies"] == 2, got
PY
env PATH="$watch_dir/bin:$PATH" python3 "$improve" logs --project "$project" --watcher "$(uid 9)" --sweep-agent "$sweeper" --out "$watch_dir/logs-out" --at 2026-12-04T07:00:00Z \
	| python3 -c 'import json, sys; got = json.load(sys.stdin); assert got["stopped"] is False and got["last_pass"] == "2026-12-03T08:00:00Z", got'

echo "== 監視: 状態を失っても写しから立て直す・行が重ならない（7-5）"
python3 - "$watch_dir" <<'PY'
import shutil
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world, rows = load(), log()
add_copy(world, 1, rows[3:6])
skipped = [add_copy(world, len(rows), rows[:1], creator=uid(7)),
           add_copy(world, len(rows), rows[:1], stated=uid(2))]
issue(world, 0x38, "STORE-1", "backlog", uid(1), "2026-12-01T00:00:00Z", improve_store=True)
world["issues"][uid(0x38)]["title"] = "改善のループの記録"
comment(world, uid(0x38), uid(9), "member", "前の写し", [(attach(world, text_of(rows[:3])), LOG)])
save(world)
(work / "skipped.json").write_text(json.dumps(skipped), encoding="utf-8")
(work / "before-loss.tsv").write_text(text_of(rows), encoding="utf-8")
(work / "calls-before-loss").write_text(str(len(recorded_calls())), encoding="utf-8")
shutil.rmtree(work / "state")
PY
cp "$watch_dir/world.json" "$watch_dir/world-kept.json"
"$watch_dir/run-watch.sh" --at 2026-12-03T09:00:00Z >"$watch_dir/pass-rebuilt.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows, before = out("pass-rebuilt.json"), log(), improve.read_log(work / "before-loss.tsv")
assert got["rebuilt"] is True and got["tasks"] == 0 and got["runs"] == 0 and got["copied"] == 1, got
assert got["pass"] == 5 and got["from"] == "2026-12-03T08:00:00Z" and got["stopped_hours"] is None, got
assert rows[:-1] == before, "立て直した記録が写しの行と合いません"
assert rows[-1] == ("範囲", ("5", "2026-12-03T08:00:00Z", "2026-12-03T09:00:00Z", "0", "0")), rows[-1]
assert len(rows) == len(set(rows)), "行が重なっています"
seen = sources(rows)
assert len(seen) == len(set(seen)), seen
assert {item["task"] for item in got["skipped"] if set(item) == {"task", "reason"}} == set(out("skipped.json")), got
calls = recorded_calls()[int((work / "calls-before-loss").read_text(encoding="utf-8")):]
assert [call[:2] for call in writes(calls)] == [["issue", "create"]] and not any(uid(0x38) in call for call in calls), calls
state = json.loads((work / "state" / "state.json").read_text(encoding="utf-8"))
assert state["copy_rows"] == state["copy_last"] == len(rows) and state["watcher"] == uid(9), state
PY

echo "== 監視: 写しがなければ --since から数え直す・基準値の引数は受けない・--since は実行より先にしない（5-8）"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
for task in copies(world):
    del world["issues"][task["id"]]
save(world)
PY
"$watch_dir/run-watch.sh" --state "$watch_dir/state-nocopy" --since "$cutoff" --at 2026-12-03T09:00:00Z >"$watch_dir/pass-nocopy.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows = out("pass-nocopy.json"), log("state-nocopy")
assert got["rebuilt"] is False and got["pass"] == 1 and got["from"] == CUTOFF, got
assert not improve.has_seed(rows), rows
PY
expect_error "--since が実行より先" "--since が、実行する時刻より先です" "$watch_dir/run-watch.sh" --project "$other_project" --state "$watch_dir/state-none" --since 2026-12-03T09:00:01Z --at 2026-12-03T09:00:00Z
[[ ! -e $watch_dir/state-none ]] || fail "--since が先なのに状態を作りました"
for place in other moved own; do
	python3 - "$watch_dir" "$fixtures" "$place" <<'PLACE'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

fixtures, place = Path(sys.argv[2]), sys.argv[3]
world = load()
world["comments"].pop(uid(0x20), None)
issue(world, 0x20, "BASE-1", "done", uid(1) if place == "own" else uid(2), "2026-11-01T00:00:00Z")
for baseline in sorted((fixtures / "baseline").iterdir()):
    attached = attach(world, baseline.read_text(encoding="utf-8"), baseline.name)
    comment(world, uid(0x20), uid(11), "member", "基準値", [(attached, baseline.name)])
if place == "moved":
    world["issues"][uid(0x20)]["project_id"] = uid(1)
save(world)
PLACE
	cp "$watch_dir/world.json" "$test_dir/world-before"
	cp "$watch_dir/calls.jsonl" "$test_dir/calls-before"
	status=0
	"$watch_dir/run-watch.sh" --state "$watch_dir/state-baseline" --baseline-task "$baseline_task" "${baseline_values[@]}" \
		--at 2026-12-03T09:00:00Z >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ $status -eq 2 && ! -s $test_dir/out ]] || fail "基準値の引数（${place}）: 終了コードが 2 ではありません（${status}）"
	grep -qF -- '--baseline-task' "$test_dir/err" || fail "基準値の引数（${place}）: $(cat "$test_dir/err")"
	[[ ! -e $watch_dir/state-baseline ]] || fail "基準値の引数（${place}）: 状態か記録を作りました"
	cmp -s "$test_dir/world-before" "$watch_dir/world.json" && cmp -s "$test_dir/calls-before" "$watch_dir/calls.jsonl" \
		|| fail "基準値の引数（${place}）: Multica を呼びました"
done
echo "== 監視: --since を渡さなければ、空の記録を作って今から数える"
"$watch_dir/run-watch.sh" --project "$other_project" --state "$watch_dir/state-empty" --at 2026-12-03T09:00:00Z >"$watch_dir/pass-empty.json"
python3 - "$watch_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows = out("pass-empty.json"), log("state-empty")
at = "2026-12-03T09:00:00Z"
assert got["pass"] == 1 and got["from"] == at and got["to"] == at and got["rebuilt"] is False, got
assert rows == [("範囲", ("1", at, at, "0", "0"))] * 2, rows
PY
ln -s "$watch_dir/state" "$watch_dir/state-link"
expect_error "状態のディレクトリがリンク" "シンボリックリンク" "$watch_dir/run-watch.sh" --state "$watch_dir/state-link" --at 2026-12-03T09:00:00Z
mkdir -p "$watch_dir/state-half"
cp "$watch_dir/state/improve-log.tsv" "$watch_dir/state-half/improve-log.tsv"
expect_error "状態の片方だけ残った" "state.json がありません" "$watch_dir/run-watch.sh" --state "$watch_dir/state-half" --at 2026-12-03T09:00:00Z
expect_error "パスの時刻が戻った" "前のパスの終わりより前" "$watch_dir/run-watch.sh" --at 2026-11-01T00:00:00Z

echo "== 監視: project のない前の状態と基準値の行がある記録は引き継がず、新しいディレクトリと --since で始め直す（5-8）"
python3 - "$watch_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
for task in copies(world):
    del world["issues"][task["id"]]
save(world)
PY
for place in own moved other seed; do
	python3 - "$watch_dir" "$place" <<'PLACE'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

place = sys.argv[2]
directory = work / f"state-old-{place}"
directory.mkdir(mode=0o700)
saved = {"watcher": uid(9), "copy_time": None, "copy_rows": 0, "read": []}
writer = "seed" if place == "seed" else "監視"
(directory / LOG).write_text(text_of([("数えない", (writer, "外の障害", "前の行", uid(0x999)))]), encoding="utf-8")
if place == "seed":
    saved.update(project=uid(1), copy_last=0)
else:
    world = load()
    world["comments"].pop(uid(0x39), None)
    issue(world, 0x39, "STORE-3", "backlog", uid(1) if place == "own" else uid(2), "2026-11-01T00:00:00Z",
          improve_store=True)
    world["issues"][uid(0x39)]["title"] = "改善のループの記録"
    comment(world, uid(0x39), uid(9), "member", "前の写し",
            [(attach(world, (directory / LOG).read_text(encoding="utf-8")), LOG)])
    if place == "moved":
        world["issues"][uid(0x39)]["project_id"] = uid(1)
    save(world)
    saved["store"] = uid(0x39)
improve.write_state(directory, saved)
(work / "calls-before-old").write_text(str(len(recorded_calls())), encoding="utf-8")
PLACE
	cp "$watch_dir/state-old-$place/state.json" "$test_dir/state-before"
	cp "$watch_dir/state-old-$place/improve-log.tsv" "$test_dir/log-before"
	message="このプロジェクトの状態のディレクトリだと確認できません"
	[[ $place != seed ]] || message="基準値の行があるので、引き継げません"
	expect_error "前の状態（${place}）" "$message" "$watch_dir/run-watch.sh" --state "$watch_dir/state-old-$place" --at 2026-12-03T09:00:00Z
	cmp -s "$test_dir/state-before" "$watch_dir/state-old-$place/state.json" \
		&& cmp -s "$test_dir/log-before" "$watch_dir/state-old-$place/improve-log.tsv" || fail "前の状態（${place}）: 状態か記録を書き換えました"
	python3 - "$watch_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

calls = recorded_calls()[int((work / "calls-before-old").read_text(encoding="utf-8")):]
assert writes(calls) == [], writes(calls)
PY
done
cat "$watch_dir"/state-old-*/state.json "$watch_dir"/state-old-*/improve-log.tsv >"$test_dir/old-before"
"$watch_dir/run-watch.sh" --state "$watch_dir/state-restart" --since "$cutoff" --at 2026-12-03T09:00:00Z >"$watch_dir/pass-restart.json"
cat "$watch_dir"/state-old-*/state.json "$watch_dir"/state-old-*/improve-log.tsv | cmp -s "$test_dir/old-before" - || fail "始め直しで前のディレクトリが変わりました"
python3 - "$watch_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got, rows, world = out("pass-restart.json"), log("state-restart"), load()
assert got["rebuilt"] is False and got["pass"] == 1 and got["from"] == CUTOFF, got
assert got["unreadable_runs"] == [uid(0x50c)], got
read = {fields[1] for kind, fields in rows if kind == "読んだ"}
own = {task["identifier"] for task in world["issues"].values() if task["project_id"] == uid(1)}
assert {"DEMO-11", "DEMO-12"} <= read <= own, read
made = copies(world)
assert "".join(task["description"].split("```\n")[1] for task in made) == text_of(rows[:got["copied"]]), made
text = text_of(rows) + "".join(task["description"] for task in made)
for absent in ("DEMO-13", uid(0x507), uid(0x50c), uid(0x999)):
    assert absent not in text, absent
PY
cp "$watch_dir/state-restart/improve-log.tsv" "$test_dir/log-before"
for target in improve-log.tsv other.tsv; do
	expect_error "seed の出力先が状態のディレクトリ" "監視の状態のディレクトリです" python3 "$improve" seed --source "$fixtures/baseline" \
		--log "$watch_dir/state-restart/$target" --checksums "$test_dir/checksums.txt" --cutoff "$cutoff"
	expect_error "drift の出力先が状態のディレクトリ" "監視の状態のディレクトリです" run_drift S-9 2026-12-05T00:00:00Z \
		--out "$watch_dir/state-restart/$target"
	expect_error "results の出力先が状態のディレクトリ" "監視の状態のディレクトリです" python3 "$improve" results \
		--watcher "$watch_dir/state-restart/improve-log.tsv" --snapshot /dev/null --planner "$(uid 8)" --sweep-id S-9 \
		--at 2026-12-05T00:00:00Z --out "$watch_dir/state-restart/$target"
done
cmp -s "$test_dir/log-before" "$watch_dir/state-restart/improve-log.tsv" && [[ ! -e $watch_dir/state-restart/other.tsv ]] \
	|| fail "状態のディレクトリへ書きました"

echo "== 監視: 写しは新しいタスクにし、作りかけは次の回に片付ける（5-7、5-8）"
copy_dir=$test_dir/copy
mkdir -p "$copy_dir/guard/run-stops"
chmod 700 "$copy_dir/guard" "$copy_dir/guard/run-stops"
cp -R "$watch_dir/bin" "$copy_dir/bin"
cp "$watch_dir/usage-read" "$watch_dir/usage.json" "$watch_dir/helpers.py" "$copy_dir/"
sed "s#$watch_dir#$copy_dir#g" "$watch_dir/run-watch.sh" >"$copy_dir/run-watch.sh"
chmod +x "$copy_dir/run-watch.sh"
export IMPROVE_TEST_DIR=$copy_dir
cat >"$copy_dir/step.py" <<'PY'
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from helpers import *

STATE = work / "state"


def state_of(folder="state"):
    return json.loads((work / folder / "state.json").read_text(encoding="utf-8"))


def add_rows(*names):
    improve.append_rows(STATE / LOG, [("数えない", ("監視", "外の障害", name, uid(0x900 + len(name)))) for name in names])


def keep():
    shutil.copytree(STATE, work / "kept", dirs_exist_ok=True)


def undo():
    shutil.copy(work / "kept" / "state.json", STATE / "state.json")
    shutil.copy(work / "kept" / LOG, STATE / LOG)


def mark():
    (work / "mark").write_text(str(len(recorded_calls())) if (work / "calls.jsonl").exists() else "0", encoding="utf-8")


def since():
    return recorded_calls()[int((work / "mark").read_text(encoding="utf-8")):]
PY
copy_step() { python3 - "$copy_dir"; }
copy_watch() { "$copy_dir/run-watch.sh" --at "$@"; }
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world = {"counter": 0, "serial": 0, "run_page": 2, "watcher": uid(9), "squad": {"id": uid(3), "leader_id": uid(4)},
         "members": [], "runs": {}, "issues": {}, "comments": {}, "attachments": {}, "fail": [],
         "repository": "drecom/multica-squad-kit", "pulls": []}
issue(world, 0x40, "STORE-1", "backlog", uid(1), "2026-11-01T00:00:00Z", improve_store=True)
world["issues"][uid(0x40)]["title"] = "改善のループの記録"
comment(world, uid(0x40), uid(9), "member", "前の写し", [(attach(world, ""), LOG)])
save(world)
(work / "moved.json").write_text(json.dumps(world["comments"]), encoding="utf-8")
STATE.mkdir(mode=0o700)
(STATE / LOG).write_text("", encoding="utf-8")
add_rows("一", "二二", "三三三")
improve.write_state(STATE, {"project": uid(1), "watcher": uid(9), "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
mark()
PY
copy_watch 2026-12-10T00:00:00Z >"$copy_dir/first.json"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world, calls = load(), since()
copy, = copies(world)
assert log()[3:] == [("範囲", ("1", "2026-12-10T00:00:00Z", "2026-12-10T00:00:00Z", "0", "0"))], log()
assert copy["title"] == COPY_TITLE + "1〜4 行目" and copy["description"] == copy_body(log()), copy
assert [call[:4] for call in writes(calls)] == [["issue", "create", "--project", uid(1)]], writes(calls)
assert not any("--attachment" in call for call in calls), calls
assert not [call for call in calls if uid(0x40) in call], calls
assert world["comments"] == out("moved.json")
assert state_of()["copy_last"] == 4, state_of()
keep()
PY
copy_watch 2026-12-11T01:00:00Z >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert [task["title"] for task in copies(load())] == [COPY_TITLE + "1〜4 行目", COPY_TITLE + "5〜5 行目"]
undo()
mark()
PY
copy_watch 2026-12-11T01:00:00Z >"$copy_dir/again.json"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert writes(since()) == [] and out("again.json")["copied"] == 0, since()
assert len(copies(load())) == 2 and state_of()["copy_rows"] == state_of()["copy_last"] == 5, state_of()
keep()
PY
copy_watch 2026-12-12T02:00:00Z >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world = load()
made = copies(world)[-1]
assert made["title"] == COPY_TITLE + "6〜6 行目", made
(work / "made.json").write_text(json.dumps([made["id"], made["description"]]), encoding="utf-8")
made["description"] = made["description"].replace("2026-12-11T01:00:00Z", "2026-12-11T01:00:01Z")
save(world)
undo()
mark()
PY
expect_error "同じ行から始まる違う中身の写し" "別のホストも監視していないか" copy_watch 2026-12-12T02:00:00Z
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert writes(since()) == [] and state_of()["copy_last"] == 5, state_of()
world = load()
identifier, description = out("made.json")
world["issues"][identifier]["description"] = description
save(world)
PY
copy_watch 2026-12-12T02:00:00Z >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert len(copies(load())) == 4 and state_of()["copy_last"] == 7, state_of()
world = load()
moved = add_copy(world, 8, [("数えない", ("監視", "外の障害", "移ってきた行", uid(0x999)))], stated=uid(2))
save(world)
(work / "moved-in.json").write_text(json.dumps(moved), encoding="utf-8")
mark()
PY
copy_watch 2026-12-13T03:00:00Z >"$copy_dir/moved-in-pass.json"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

own = [task for task in copies(load()) if task["identifier"].startswith("NEW-")]
assert own[-1]["title"] == COPY_TITLE + "8〜8 行目" and own[-1]["description"] == copy_body(log()[7:8]), own[-1]
assert [call[:2] for call in writes(since())] == [["issue", "create"]], since()
skipped = {item["task"]: item["reason"] for item in out("moved-in-pass.json")["skipped"]}
assert "プロジェクトの ID が違います" in skipped[out("moved-in.json")], skipped
world = load()
world["fail"] = ["create"]
save(world)
add_rows("作れないときの行")
keep()
PY
expect_error "写しを作れない" "Multica の呼び出しに失敗しました: issue create" copy_watch 2026-12-14T04:00:00Z
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

kept = improve.read_log(work / "kept" / LOG)
assert log()[:-1] == kept and log()[-1][0] == "範囲", log()
assert state_of() == state_of("kept"), state_of()
world = load()
world["fail"] = []
save(world)
PY
copy_watch 2026-12-14T04:00:00Z >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world = load()
own = [task for task in copies(world) if task["identifier"].startswith("NEW-")]
assert own[-1]["title"] == COPY_TITLE + "9〜11 行目" and own[-1]["description"] == copy_body(log()[8:11]), own[-1]
own[0]["description_revision"] = 1
save(world)
(work / "head-lost.json").write_text(json.dumps(own[0]["id"]), encoding="utf-8")
mark()
PY
expect_error "1 行目の写しが使えない" "監視のコマンドに --since 2026-11-17T05:00:00Z を足して" \
	copy_watch 2026-12-15T05:00:00Z --state "$copy_dir/state-head"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert writes(since()) == [] and not (work / "state-head" / LOG).exists(), since()
assert state_of("state-head")["since"] == "2026-12-15T05:00:00Z", state_of("state-head")
world = load()
world["issues"][out("head-lost.json")]["description_revision"] = 0
next(task for task in copies(world) if task["title"] == COPY_TITLE + "5〜5 行目")["description_revision"] = 1
save(world)
PY
copy_watch 2026-12-15T05:00:00Z --state "$copy_dir/state-gap" >"$copy_dir/gap.json"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

got, rows = out("gap.json"), log("state-gap")
assert got["rebuilt"] is True and {"lines": "5〜5 行目", "reason": "写しがありません"} in got["skipped"], got
assert got["from"] == "2026-12-10T00:00:00Z", got
assert rows[:-2] == log()[:4] + log()[5:11], rows
assert rows[-2] == ("範囲", (got["pass"].__str__(), got["from"], got["from"], "0", "0")), rows[-2]
assert state_of("state-gap")["copy_rows"] == 12 and state_of("state-gap")["copy_last"] == 13, state_of("state-gap")
PY
copy_watch 2026-12-15T05:10:00Z --state "$copy_dir/state-gap" >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

own = [task for task in copies(load()) if task["identifier"].startswith("NEW-")]
assert own[-1]["title"] == COPY_TITLE + "12〜13 行目" and own[-1]["description"] == copy_body(log("state-gap")[10:12]), own[-1]
big = work / "state-big"
big.mkdir(mode=0o700)
(big / LOG).write_text(text_of([("数えない", ("監視", "外の障害", "x" * size, uid(0x999)))
                                for size in (14000, 14000, 14000, 40000, 10, 10)]), encoding="utf-8")
improve.write_state(big, {"project": uid(2), "watcher": uid(9), "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
PY
copy_watch 2026-12-16T00:00:00Z --project "$other_project" --state "$copy_dir/state-big" >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

made = [task for task in copies(load(), uid(2)) if task["identifier"].startswith("NEW-")]
assert [task["title"].removeprefix(COPY_TITLE) for task in made] == ["1〜2 行目", "3〜3 行目", "4〜4 行目", "5〜7 行目"], made
assert [len(task["description"].encode("utf-8")) <= 30000 for task in made] == [True, True, False, True]
rows = log("state-big")
assert [task["description"] for task in made] == [copy_body(rows[start:end], uid(2)) for start, end in ((0, 2), (2, 3), (3, 4), (4, 7))]
moving = work / "state-move"
moving.mkdir(mode=0o700)
(moving / LOG).write_text(text_of([("数えない", ("監視", "外の障害", "移る前", uid(0x999)))]), encoding="utf-8")
improve.write_state(moving, {"project": uid(5), "watcher": uid(9), "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
PY
copy_watch 2026-12-17T00:00:00Z --project "$(uid 5)" --state "$copy_dir/state-move" >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world = load()
made, = copies(world, uid(5))
world["move_after_get"] = {made["id"]: uid(6)}
save(world)
(work / "moving.json").write_text(json.dumps(made["id"]), encoding="utf-8")
improve.write_state(work / "state-move", {"project": uid(5), "watcher": uid(9), "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
improve.append_rows(work / "state-move" / LOG, [("数えない", ("監視", "外の障害", "移ったあと", uid(0x998)))])
mark()
PY
copy_watch 2026-12-17T01:00:00Z --project "$(uid 5)" --state "$copy_dir/state-move" >/dev/null
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world, identifier = load(), out("moving.json")
assert world["issues"][identifier]["project_id"] == uid(6) and not world["comments"].get(identifier), world["issues"][identifier]
assert [call[:4] for call in writes(since())] == [["issue", "create", "--project", uid(5)]], since()
made, = copies(world, uid(5))
assert made["title"] == COPY_TITLE + "3〜4 行目" and made["description"] == copy_body(log("state-move")[2:4], uid(5)), made
assert state_of("state-move")["copy_last"] == 4, state_of("state-move")
PY

echo "-- 監視: ほかのプロジェクトの状態のディレクトリや、作り元を確認できない状態は、写しの前に止める"
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

world = load()
issue(world, 0x47, "STORE-2", "backlog", uid(2), "2026-11-01T00:00:00Z", improve_store=True)
save(world)
saved = {"watcher": uid(9), "copy_time": None, "copy_rows": 0, "read": []}
for folder, extra in (("state-other", {"project": uid(2), "copy_last": 0}), ("state-old-other", {"store": uid(0x47)}),
                      ("state-unknown", {"copy_last": 0})):
    directory = work / folder
    directory.mkdir(mode=0o700)
    (directory / LOG).write_text(text_of([("数えない", ("監視", "外の障害", "別のプロジェクト", uid(0x999)))]), encoding="utf-8")
    improve.write_state(directory, {**saved, **extra})
mark()
PY
for folder in state-other state-old-other state-unknown; do
	cp "$copy_dir/$folder/state.json" "$test_dir/state-before"
	expect_error "$folder" "このプロジェクトの状態のディレクトリだと確認できません" copy_watch 2026-12-18T00:00:00Z --state "$copy_dir/$folder"
	cmp -s "$test_dir/state-before" "$copy_dir/$folder/state.json" || fail "$folder: 状態を書き換えました"
done
copy_step <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

assert writes(since()) == [], writes(since())
PY
export IMPROVE_TEST_DIR=$watch_dir

echo "== 監視: 実行の停止の理由を読む行の信頼"
python3 - "$watch_dir" <<'PY'
import os
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

base = work / "stops"
directory = base / "run-stops"
directory.mkdir(parents=True)
directory.chmod(0o700)
row = json.dumps({"time": "2026-12-01T00:00:00Z", "task": "t", "agent": "a", "reason": "rate_limit"})
file = directory / "2026-12.jsonl"
file.write_text(row + "\n" + "壊れた行\n" + json.dumps({"time": 1}) + "\n", encoding="utf-8")
file.chmod(0o600)
assert [r["reason"] for r in improve.stop_rows(directory, "2026-12")] == ["rate_limit"]
assert improve.stop_rows(directory, "2026-11") == []
file.chmod(0o644)
assert improve.stop_rows(directory, "2026-12") == []
file.chmod(0o600)
os.link(file, directory / "linked.jsonl")
assert improve.stop_rows(directory, "2026-12") == []
(directory / "linked.jsonl").unlink()
directory.chmod(0o755)
assert improve.stop_rows(directory, "2026-12") == []
directory.chmod(0o700)
file.rename(directory / "real.jsonl")
os.symlink(directory / "real.jsonl", file)
assert improve.stop_rows(directory, "2026-12") == []
PY

echo "== 監視: 判定と起票（2-1、2-2、2-4、3-1、3-2、3-4、4-1、4-4）"
create_dir=$test_dir/create
mkdir -p "$create_dir/guard/run-stops"
chmod 700 "$create_dir/guard" "$create_dir/guard/run-stops"
cp -R "$watch_dir/bin" "$create_dir/bin"
cp "$watch_dir/usage-read" "$watch_dir/helpers.py" "$create_dir/"
sed "s#$watch_dir#$create_dir#g" "$watch_dir/run-watch.sh" >"$create_dir/run-watch.sh"
chmod +x "$create_dir/run-watch.sh"
cat >"$create_dir/run-recall.sh" <<SH
#!/bin/bash
exec env PATH='$create_dir/bin':"\$PATH" python3 '$improve' recall --repo drecom/multica-squad-kit "\$@"
SH
chmod +x "$create_dir/run-recall.sh"
cat >>"$create_dir/helpers.py" <<'PY'


def klass():
    return json.loads((work / "names.json").read_text(encoding="utf-8"))


def ev(writer, name, kind, source, task, time, group="レビュー"):
    return ("出来事", (writer, improve.class_key(name), name, kind, group, "起きたこと", source, task, time))


def created_task(world, identifier):
    return next(task for task in world["issues"].values() if task["identifier"] == identifier)


def by_title(world, name):
    return [task for task in world["issues"].values() if task["title"] == improve.IMPROVE_PREFIX + name]


def new_rows(before):
    return log("state")[before:]


def mark(name):
    (work / name).write_text(str(len(log("state"))), encoding="utf-8")


def marked_at(name):
    return int((work / name).read_text(encoding="utf-8"))
PY
export IMPROVE_TEST_DIR=$create_dir
python3 - "$create_dir" <<'PY'
import json
import sys
from pathlib import Path

work = Path(sys.argv[1])
sys.path.insert(0, str(work))
from helpers import *

project, squad = uid(1), uid(3)
leader, watcher, sweeper = uid(4), uid(9), uid(10)
what, machine = improve.PICK_EVENTS["同じ誤りの再発"][0], improve.PICK_EVENTS["同じ誤りの再発"][1]
names = {"M": machine, "O": "テストの名前を変えて参照を直さなかった", "H": "表記の統一を忘れた", "S": "指摘の取りこぼし",
         "L": "引数の順を取り違えた", "N": "設定の既定値を読み違えた"}
(work / "names.json").write_text(json.dumps({name: [value, improve.class_key(value)] for name, value in names.items()},
                                            ensure_ascii=False), encoding="utf-8")
day = "2026-12-05T00:00:00Z"
rows = [("範囲", ("1", CUTOFF, "2026-12-09T00:00:00Z", "3", "0")),
        *[("読んだ", ("1", f"DEMO-{number}", day)) for number in (1, 2, 3)],
        improve.event_row(machine, "同じ誤りの再発", "リーダー", what, "m1", "DEMO-1", day),
        ev("監視", names["O"], "指摘", "o1", "DEMO-2", day), ev("監視", names["O"], "指摘", "o2", "DEMO-3", day),
        ev("監視", names["H"], "指摘", "DEMO-5 の m [#33]", "DEMO-5", "2026-12-04T00:00:00Z"),
        ev("監視", names["H"], "指摘", "h2", "DEMO-6", day),
        ("未分類", ("1", "指摘", "s1", "DEMO-2", day)), ("未分類", ("1", "指摘", "s2", "DEMO-3", day))]
state = work / "state"
state.mkdir(mode=0o700)
(state / LOG).write_text(text_of(rows), encoding="utf-8")
improve.write_state(state, {"project": project, "watcher": watcher, "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
world = {"counter": 0, "serial": 0, "run_page": 2, "watcher": watcher, "squad": {"id": squad, "leader_id": leader},
         "members": [], "runs": {}, "issues": {}, "comments": {}, "attachments": {}, "fail": [],
         "repository": "drecom/multica-squad-kit",
         "pulls": [{"number": number, "title": "公開の変更", "state": "MERGED"} for number in (33, 40, 41)]}
issue(world, 0x40, "STORE-1", "backlog", project, "2026-12-08T00:00:00Z", improve_store=True)
world["issues"][uid(0x40)]["title"] = "改善のループの記録"
issue(world, 0x41, "SWEEP-1", "in_progress", project, "2026-12-08T00:00:00Z", improve_log=True)
issue(world, 0x51, "DEMO-21", "in_progress", project, "2026-12-08T00:00:00Z", improve_class=improve.class_key(names["O"]))
issue(world, 0x50, "DEMO-20", "done", project, "2026-10-01T00:00:00Z")
world["issues"][uid(0x50)].update(title="表記の統一を直した", description="対策の前の普通のタスク")
issue(world, 0x52, "DEMO-22", "done", project, "2026-11-20T00:00:00Z", improve_class=improve.class_key(names["H"]),
      improve_auto=True)
world["issues"][uid(0x52)].update(title=improve.IMPROVE_PREFIX + names["H"],
                                  description="対策を入れた https://github.com/drecom/multica-squad-kit/pull/40")
save(world)
PY
pass_at() { "$create_dir/run-watch.sh" --at "$1" >"$create_dir/$2.json"; }
usage_is() { printf '%s' "$1" >"$create_dir/usage.json"; }
[ -f "$create_dir/usage-read" ] && [ ! -x "$create_dir/usage-read" ] || fail "使用率を読むスクリプトは、実行の権限がないまま実行します（配る squad-usage-read と同じ）"

echo "-- 1 回目と読めない使用率: 作らない、見送り（2-1、2-2、3-2）"
usage_is '{}'
pass_at 2026-12-09T01:00:00Z p1
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p1.json"), klass(), load()
M, O, H = (names[name][1] for name in "MOH")
assert got["created"] == [] and got["finished"] == [] and got["create_stopped"] is None, got
assert got["judged"] == 2 and got["held"] == 1, got
rows = log("state")
judged = {fields[1]: fields[3] for kind, fields in rows if kind == "判定"}
assert judged == {M: "作らない:1回だけ", O: "作らない:開いたタスク DEMO-21"}, judged
held = [fields for kind, fields in rows if kind == "見送り"]
assert held == [("2", H, "Claude の使用率を読めない、Codex の使用率を読めない", "不明", "不明")], held
assert not any(kind == "作った" for kind, _ in rows)
assert sum(kind == "未分類" for kind, _ in rows) == 2 and len(tasks(world)) == 5, "未分類のままで、タスクを作ってはいけません"
mark("after-p1")
PY
usage_is '{"claude":{"week":{"used_percent":90},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}'
pass_at 2026-12-09T01:30:00Z p1b
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, world = out("p1b.json"), load()
assert got["created"] == [] and got["judged"] == 0 and got["held"] == 0, got
assert [kind for kind, _ in new_rows(marked_at("after-p1"))] == ["範囲"], "同じ見送りの行を足してはいけません"
assert len(tasks(world)) == 5
PY

echo "-- 2 回目と使用率が下がった: 機械の類、分類のあとの類、見送りの類が作られる（2-1、2-2、2-4、3-2、4-1）"
usage_is '{"claude":{"week":{"used_percent":10},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}'
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world, names = load(), klass()
issue(world, 0x54, "DEMO-4", "done", uid(1), "2026-12-09T01:45:00Z")
comment(world, uid(0x54), uid(4), "agent", "同じ誤り: レビューの指摘 2 回目")
S, H = names["S"][1], names["H"][1]
day = "2026-12-05T00:00:00Z"
text = text_of([ev("掃除", names["S"][0], "指摘", "s1", "DEMO-2", day), ev("掃除", names["S"][0], "指摘", "s2", "DEMO-3", day),
                ("結果", ("掃除", H, "DEMO-7", "0.2500", "4", "0.2500", "4", "外れ", ""))])
add_record(world, "SWEEP-1", 1, text, updated="2026-12-09T01:45:00Z")
save(world)
PY
pass_at 2026-12-09T02:00:00Z p2
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p2.json"), klass(), load()
M, H, S, O = (names[name][1] for name in "MHSO")
order = sorted((M, H, S))
assert got["classified"] == 2 and got["create_stopped"] is None and got["finished"] == [], got
assert got["judged"] == 3 and len(got["created"]) == 3, got
rows = new_rows(marked_at("after-p1"))
made = [fields for kind, fields in rows if kind == "作った"]
assert [fields[1] for fields in made] == order and [fields[2] for fields in made] == got["created"], made
tried = {fields[1]: (fields[2], fields[3], fields[4]) for kind, fields in rows if kind == "判定"}
assert tried == {M: ("2", "作る", "なし"), H: ("2", "作る", "DEMO-7"), S: ("2", "作る", "なし")}, tried
assert not any(fields[1] == O for kind, fields in rows if kind == "判定"), "開いたタスクのある類は変わりません"
for identifier, key in zip(got["created"], order):
    task = created_task(world, identifier)
    assert task["metadata"] == {"improve_class": key, "improve_auto": True}, task["metadata"]
    assert task["status"] == "todo" and task["assignee_id"] == uid(3) and task["project_id"] == uid(1), task
    name = next(value[0] for value in names.values() if value[1] == key)
    assert task["title"] == improve.IMPROVE_PREFIX + name, task["title"]
    body = task["description"]
    assert f"類: {name}\n" in body and f"類のキー: {key}\n" in body and "回数: 2（" in body, body
    assert "\n## 出どころ\n" in body and "\n## 前の試み\n" in body and "\n## 対策の表\n" in body, body
    assert "| 対策 | 使う、または使わない理由 |" in body and body.rstrip().endswith("要件の合意: まだ"), body
    assert "推す対策: 要件の合意で決める" in body and "動くはずの数: 1 タスクあたり 0.5000 回（読んだタスク 4 件）" in body, body
    assert all(f"| {level} | |" in body for level in improve.LEVELS), body
hold = created_task(world, got["created"][order.index(H)])["description"]
assert "前に試した: DEMO-7" in hold and "出どころ: h2" in hold, hold
assert "出どころ: DEMO-5 の m [#33]" in hold and "- 出どころの PR drecom/multica-squad-kit#33" in hold and "- 出どころのタスク DEMO-5" in hold, hold
assert "- 閉じた改善のタスク DEMO-22（done、PR drecom/multica-squad-kit#40）" in hold, hold
assert "- 言葉「表記」に当たったタスク DEMO-20（done）表記の統一を直した" in hold, hold
assert "- PR drecom/multica-squad-kit#33（MERGED）公開の変更" in hold, hold
assert "- PR drecom/multica-squad-kit#40（MERGED）公開の変更" in hold, hold
assert "multica-squad-kit#41" not in hold, hold
machine = created_task(world, got["created"][order.index(M)])["description"]
assert "- 出どころのタスク DEMO-1" in machine and "出どころ: " in machine and "前に試した: なし" in machine, machine
assert len(tasks(world)) == 9
PY

echo "-- 上限: 開いた自動の改善のタスクが 3 件あると作られない（3-1）"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

improve.append_rows(work / "state" / LOG, [ev("監視", klass()["L"][0], "指摘", "l1", "DEMO-8", "2026-12-09T02:30:00Z"),
                                          ev("監視", klass()["L"][0], "指摘", "l2", "DEMO-9", "2026-12-09T02:31:00Z")])
mark("before-p3")
PY
pass_at 2026-12-09T03:00:00Z p3
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p3.json"), klass(), load()
L = names["L"][1]
assert got["created"] == [] and got["create_stopped"] is None and len(tasks(world)) == 9, got
rows = new_rows(marked_at("before-p3"))
assert [fields[3] for kind, fields in rows if kind == "判定" and fields[1] == L] == ["作らない:上限"], rows
assert not any(kind == "作った" for kind, _ in rows)
others = [fields[3] for kind, fields in rows if kind == "判定" and fields[1] != L]
assert len(others) == 3 and all(value.startswith("作らない:開いたタスク ") for value in others), others
PY

echo "-- 同じ類の開いたタスク: 閉じると上限が空いて作られる（3-1）"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
closing = next(task for task in world["issues"].values() if task["metadata"].get("improve_class") == klass()["H"][1]
               and task["status"] == "todo")
closing.update(status="done", updated_at="2026-12-09T03:30:00Z")
save(world)
mark("before-p4")
PY
pass_at 2026-12-09T04:00:00Z p4
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p4.json"), klass(), load()
L, H = names["L"][1], names["H"][1]
assert len(got["created"]) == 1 and got["finished"] == [] and got["create_stopped"] is None, got
rows = new_rows(marked_at("before-p4"))
assert [fields[1:] for kind, fields in rows if kind == "作った"] == [(L, got["created"][0])], rows
assert not any(kind == "判定" and fields[1] == H for kind, fields in rows), "閉じた類は、閉じたあとの出来事だけを数えます"
assert created_task(world, got["created"][0])["metadata"]["improve_class"] == L
PY

echo "-- 作りかけ: 途中で止まったら記録して、次のパスで作り終える（3-4）"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world, names = load(), klass()
next(task for task in world["issues"].values() if task["metadata"].get("improve_class") == names["S"][1]
     and task["status"] == "todo").update(status="done", updated_at="2026-12-09T04:40:00Z")
world["fail"] = ["metadata:improve_auto"]
save(world)
improve.append_rows(work / "state" / LOG, [ev("監視", names["N"][0], "指摘", "n1", "DEMO-10", "2026-12-09T04:30:00Z"),
                                          ev("監視", names["N"][0], "指摘", "n2", "DEMO-11", "2026-12-09T04:31:00Z")])
mark("before-p5")
(work / "count-p5").write_text(str(len(tasks(world))), encoding="utf-8")
(work / "calls-p5").write_text(str(len(recorded_calls())), encoding="utf-8")
PY
pass_at 2026-12-09T05:00:00Z p5
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p5.json"), klass(), load()
N = names["N"][1]
made = by_title(world, names["N"][0])
assert got["created"] == [] and got["finished"] == [] and "metadata" in got["create_stopped"], got
assert len(made) == 1 and len(tasks(world)) == int((work / "count-p5").read_text(encoding="utf-8")) + 1
task = made[0]
assert task["status"] == "todo" and task["assignee_id"] == uid(3) and task["metadata"] == {"improve_class": N}, task
rows = new_rows(marked_at("before-p5"))
assert [fields[1:] for kind, fields in rows if kind == "作りかけ"] == [(N, task["identifier"])], rows
assert not any(kind == "作った" for kind, _ in rows)
made_calls = recorded_calls()[int((work / "calls-p5").read_text(encoding="utf-8")):]
create, = [call for call in made_calls if call[:2] == ["issue", "create"] and call[call.index("--title") + 1] == task["title"]]
assert create[create.index("--status") + 1] == "todo" and create[create.index("--assignee-id") + 1] == uid(3), create
assert not any(call[:2] in (["issue", "assign"], ["issue", "status"]) for call in made_calls), made_calls
assert [call[call.index("--key") + 1] for call in made_calls if call[:3] == ["issue", "metadata", "set"]][-2:] == [
    "improve_class", "improve_auto"], made_calls
world["fail"] = []
world["issues"][task["id"]]["metadata"]["repository"] = "drecom/leader-choice"
save(world)
mark("before-p6")
(work / "count-p6").write_text(str(len(tasks(world))), encoding="utf-8")
(work / "calls-p6").write_text(str(len(recorded_calls())), encoding="utf-8")
PY
pass_at 2026-12-09T06:00:00Z p6
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p6.json"), klass(), load()
N = names["N"][1]
task = by_title(world, names["N"][0])[0]
assert got["created"] == [] and got["finished"] == [task["identifier"]] and got["create_stopped"] is None, got
assert got["unmarked"] == [], got
assert len(tasks(world)) == int((work / "count-p6").read_text(encoding="utf-8")), "同じ類のタスクを新しく作ってはいけません"
assert task["metadata"] == {"improve_class": N, "improve_auto": True, "repository": "drecom/leader-choice"}, task["metadata"]
assert task["status"] == "todo" and task["assignee_id"] == uid(3), task
rows = new_rows(marked_at("before-p6"))
assert [fields[1:] for kind, fields in rows if kind == "作った"] == [(N, task["identifier"])], rows
assert [fields[3] for kind, fields in rows if kind == "判定" and fields[1] == N] == ["作らない:開いたタスク " + task["identifier"]], rows
made_calls = recorded_calls()[int((work / "calls-p6").read_text(encoding="utf-8")):]
changes = [call for call in writes(made_calls) if call[:2] != ["issue", "create"]]
assert [call[:4] for call in changes] == [["issue", "metadata", "set", task["id"]]], changes
assert changes[0][changes[0].index("--key") + 1] == "improve_auto", changes
mark("before-p7")
PY
pass_at 2026-12-09T07:00:00Z p7
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, names, world = out("p7.json"), klass(), load()
assert got["created"] == [] and got["finished"] == [] and len(tasks(world)) == int((work / "count-p6").read_text(encoding="utf-8"))
rows = new_rows(marked_at("before-p7"))
assert not any(kind == "判定" and fields[1] == names["N"][1] for kind, fields in rows), "結論が変わらなければ判定の行を足しません"
assert sum(kind == "作った" for kind, _ in log("state")) == 5, "作った行は類ごとに 1 行です"
PY

echo "-- リポジトリが複数: タスクの repository はリーダーが決める"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

world, names = load(), klass()
next(task for task in world["issues"].values() if task["metadata"].get("improve_class") == names["M"][1]
     and task["status"] == "todo").update(status="done", updated_at="2026-12-09T07:05:00Z")
issue(world, 0x7a, "DEMO-30", "done", uid(1), "2026-11-20T00:00:00Z", improve_class=improve.class_key("確認の順番を入れ違えた"))
comment(world, uid(0x7a), uid(4), "agent", "前の対策 https://github.com/drecom/other-repository/pull/40")
world["repositories"] = [world["repository"], "drecom/other-repository"]
world["pulls"].append({"repository": "drecom/other-repository", "number": 40, "title": "別のリポジトリの変更", "state": "OPEN"})
save(world)
improve.append_rows(work / "state" / LOG, [ev("監視", "確認の順番を入れ違えた", "指摘", "p1", "DEMO-12", "2026-12-09T07:06:00Z"),
                                          ev("監視", "確認の順番を入れ違えた", "指摘", "p2", "DEMO-13", "2026-12-09T07:07:00Z")])
PY
"$create_dir/run-watch.sh" --repo drecom/other-repository --at 2026-12-09T07:10:00Z >"$create_dir/p8.json"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got, world = out("p8.json"), load()
assert len(got["created"]) == 1 and got["create_stopped"] is None, got
task = created_task(world, got["created"][0])
key = improve.class_key("確認の順番を入れ違えた")
assert task["metadata"] == {"improve_class": key, "improve_auto": True}, task["metadata"]
assert task["status"] == "todo" and task["assignee_id"] == uid(3), task
body = task["description"]
assert "- 出どころのタスク DEMO-12" in body and "- 出どころのタスク DEMO-13" in body, body
assert "- 閉じた改善のタスク DEMO-30（done、PR drecom/other-repository#40）" in body, body
assert "- PR drecom/other-repository#40（OPEN）別のリポジトリの変更" in body, body
PY

echo "-- recall: 前の試みの候補（4-4）"
python3 - "$create_dir" >"$create_dir/H.key" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

print(klass()["H"][1])
PY
h_key=$(cat "$create_dir/H.key")
"$create_dir/run-recall.sh" "$h_key" --project "$project" --watcher "$create_dir/state/improve-log.tsv" --at 2026-12-09T07:00:00Z >"$create_dir/recall.json"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("recall.json")
assert got["unreadable"] == [] and got["name"] == klass()["H"][0] and got["key"] == klass()["H"][1], got
assert [(item["task"], item["status"], item["pull_requests"]) for item in got["closed"]][0] == ("DEMO-22", "done", [
    {"repository": "drecom/multica-squad-kit", "number": 40}]), got["closed"]
assert {"DEMO-20", "DEMO-22"} <= {item["task"] for item in got["found"]}, "自動化の前の普通のタスクも出ます"
assert [(item["repository"], item["number"]) for item in got["pull_requests"]] == [
    ("drecom/multica-squad-kit", 33), ("drecom/multica-squad-kit", 40)], got
assert got["origin_pull_requests"] == [{"repository": "drecom/multica-squad-kit", "number": 33}], got
assert {item["task"] for item in got["origins"]} == {"DEMO-5", "DEMO-6"}, got["origins"]
world = load()
world["fail"] = ["gh"]
save(world)
PY
"$create_dir/run-recall.sh" "$h_key" --project "$project" --watcher "$create_dir/state/improve-log.tsv" --at 2026-12-09T07:00:00Z >"$create_dir/recall-gh.json"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("recall-gh.json")
assert got["unreadable"] == ["PR"] and got["pull_requests"] == [], got
assert {"DEMO-20", "DEMO-22"} <= {item["task"] for item in got["found"]}, "読めない元があっても、ほかの候補は出ます"
world = load()
world["fail"] = []
world["repositories"] = [world["repository"], "drecom/other-repository"]
world["pulls"].append({"repository": "drecom/other-repository", "number": 40, "title": "別のリポジトリの変更", "state": "OPEN"})
comment(world, uid(0x52), uid(4), "agent", "続き https://github.com/drecom/other-repository/pull/40")
save(world)
PY
echo "-- recall: 複数のリポジトリの PR はリポジトリと番号の組で扱う"
"$create_dir/run-recall.sh" "$h_key" --project "$project" --watcher "$create_dir/state/improve-log.tsv" --at 2026-12-09T07:00:00Z --repo drecom/other-repository >"$create_dir/recall-multi.json"
python3 - "$create_dir" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("recall-multi.json")
kit, other = "drecom/multica-squad-kit", "drecom/other-repository"
closed = next(item for item in got["closed"] if item["task"] == "DEMO-22")
assert closed["pull_requests"] == [{"repository": kit, "number": 40}, {"repository": other, "number": 40}], closed
assert got["origin_pull_requests"] == [{"repository": None, "number": 33}], got
assert [(item["repository"], item["number"], item["title"]) for item in got["pull_requests"]] == [
    (kit, 40, "公開の変更"), (other, 40, "別のリポジトリの変更")], got
assert got["unreadable"] == [], got
lines = improve.recall_lines(got)
assert "- 出どころの PR #33（リポジトリは不明）" in lines and f"- PR {other}#40（OPEN）別のリポジトリの変更" in lines, lines
PY
expect_error "記録にない類のキー" "このキーの類が記録にありません" "$create_dir/run-recall.sh" c0123456789 --project "$project" --watcher "$create_dir/state/improve-log.tsv"
expect_error "類のキーの形" "類のキー" "$create_dir/run-recall.sh" bad --project "$project" --watcher "$create_dir/state/improve-log.tsv"

echo "== 監視: 47 類での一覧照会と、正規の掃除のずれからの起票"
usage_is '{"claude":{"week":{"used_percent":90},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}'
cp "$create_dir/calls.jsonl" "$create_dir/calls-before-scale.jsonl"
python3 - "$create_dir" "$sel_dir/watcher.tsv" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
world["fail"] = []
for task in copies(world):
    del world["issues"][task["id"]]
save(world)
rows = [(kind, ("監視", *fields[1:]) if kind in ("出来事", "数えない") and fields[0] == "seed" else fields)
        for kind, fields in improve.read_log(sys.argv[2])]
raw, _, _ = improve.count_events(rows, improve.read_times(rows), {}, "2026-11-12T00:00:00Z", "2026-12-10T00:00:00Z")
assert sum(count >= 2 for count in raw.values()) == 47, raw
improve.write_copy(work / "state" / LOG, rows)
improve.write_state(work / "state", {"project": uid(1), "watcher": uid(9), "copy_time": None, "copy_rows": 0, "copy_last": 0, "read": []})
PY
pass_at 2026-12-10T00:00:00Z scale1
pass_at 2026-12-10T00:10:00Z scale2
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

before = (work / "calls-before-scale.jsonl").read_text(encoding="utf-8").splitlines()
calls = [json.loads(line) for line in (work / "calls.jsonl").read_text(encoding="utf-8").splitlines()[len(before):]]
snapshot = [call for call in calls if call[:2] == ["issue", "list"] and "--status" not in call]
assert len(snapshot) == 2 and all("--metadata" not in call for call in snapshot), snapshot
assert not any("improve_class=" in arg for call in calls if call[:2] == ["issue", "list"] for arg in call)
assert out("scale2.json")["held"] == 0
improve.write_copy(work / "state" / LOG, [("範囲", ("1", "2026-12-10T00:00:00Z", "2026-12-10T00:10:00Z", "0", "0"))])
world = load()
for task in world["issues"].values():
    if task["metadata"].get("improve_auto") is True:
        task["status"], task["updated_at"] = "done", "2026-12-09T07:00:00Z"
issue(world, 0x42, "SWEEP-2", "in_review", uid(1), "2026-12-10T00:20:00Z", improve_log=True)
rows = []
for path in ("scripts/old.sh", "scripts/older.sh"):
    rows.append(("ずれ", ("SWEEP-2", path, "AGENTS.md")))
    rows.append(ev("掃除", improve.DRIFT_CLASS, improve.DRIFT_KIND, improve.drift_source(path, "AGENTS.md"),
                   "SWEEP-2", "2026-12-10T00:20:00Z", group="検証"))
for writer in (uid(7), uid(10), uid(10)):
    add_record(world, "SWEEP-2", 1, text_of(rows), creator=writer, updated="2026-12-10T00:20:00Z")
save(world)
PY
usage_is '{"claude":{"week":{"used_percent":10},"session":{"used_percent":3}},"codex":{"week":{"used_percent":5}}}'
pass_at 2026-12-10T00:30:00Z drift-create
pass_at 2026-12-10T00:40:00Z drift-again
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

task, = by_title(load(), improve.DRIFT_CLASS)
assert task["identifier"] in out("drift-create.json")["created"] and task["status"] == "todo", task
assert task["identifier"] not in out("drift-again.json")["created"]
events = [fields for kind, fields in log() if kind == "出来事" and fields[3] == improve.DRIFT_KIND]
assert len(events) == 2 and {fields[7] for fields in events} == {"SWEEP-2"}, events
PY

echo "-- 掃除の記録の 2 つの部分が監視の時間の境をまたぐ: 後の部分の手順のずれも数える"
split_part() {
	python3 - "$create_dir" "$1" "$2" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

part, updated = sys.argv[2:]
world = load()
path = "scripts/split.sh"
gap = [("ずれ", ("SWEEP-3", path, "AGENTS.md"))]
event = [ev("掃除", improve.DRIFT_CLASS, improve.DRIFT_KIND, improve.drift_source(path, "AGENTS.md"),
            "SWEEP-3", "2026-12-10T00:49:00Z", group="検証")]
if part == "1":
    issue(world, 0x43, "SWEEP-3", "in_review", uid(1), updated, improve_log=True)
add_record(world, "SWEEP-3", int(part), text_of(gap if part == "1" else event), updated=updated)
save(world)
PY
}
split_part 1 2026-12-10T00:49:59Z
pass_at 2026-12-10T00:50:00Z split-first
split_part 2 2026-12-10T00:50:01Z
pass_at 2026-12-10T00:55:00Z split-second
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

events = [fields for kind, fields in log() if kind == "出来事" and fields[3] == improve.DRIFT_KIND]
assert [fields[7] for fields in events].count("SWEEP-3") == 1 and len(events) == 3, (events, out("split-second.json"))
PY

echo "-- 改善のタスク: マークを書く前に移る・読めないときは書かない、確認のあとに移っても担当と状態は変わらない（5-10）"
for effect in move lose move-after-get; do
	python3 - "$create_dir" "$effect" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

effect = sys.argv[2]
world = load()
for task in world["issues"].values():
    if task["metadata"].get("improve_auto") is True:
        task["status"], task["updated_at"] = "done", "2026-12-10T00:45:00Z"
world.update(after_create=effect, moved_to=uid(2), move_after_get={}, fail=[])
save(world)
hour = {"move": 1, "lose": 2, "move-after-get": 3}[effect]
improve.write_copy(work / "state" / LOG, [("範囲", ("1", "2026-12-10T00:50:00Z", f"2026-12-10T0{hour}:00:00Z", "0", "0")),
                                          ev("監視", f"移る見本 {effect}", "指摘", f"{effect}-1", "DEMO-12", f"2026-12-10T0{hour}:01:00Z"),
                                          ev("監視", f"移る見本 {effect}", "指摘", f"{effect}-2", "DEMO-13", f"2026-12-10T0{hour}:02:00Z")])
(work / "calls-move").write_text(str(len(recorded_calls())), encoding="utf-8")
PY
	case $effect in move) at=01 ;; lose) at=02 ;; *) at=03 ;; esac
	pass_at "2026-12-10T$at:10:00Z" moved
	python3 - "$create_dir" "$effect" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

effect = sys.argv[2]
got, world = out("moved.json"), load()
made_calls = recorded_calls()[int((work / "calls-move").read_text(encoding="utf-8")):]
assert got["created"] == [] and got["create_stopped"], (effect, got)
assert not any(call[:2] in (["issue", "assign"], ["issue", "status"]) for call in made_calls), made_calls
marks = [call[call.index("--key") + 1] for call in made_calls if call[:3] == ["issue", "metadata", "set"]]
found = by_title(world, f"移る見本 {effect}")
if effect == "lose":
    assert marks == [] and found == [], (marks, found)
else:
    task, = found
    assert task["project_id"] == uid(2) and task["status"] == "todo" and task["assignee_id"] == uid(3), task
    assert marks == ([] if effect == "move" else ["improve_class"]), (effect, marks)
    assert "自分のプロジェクトにありません" in got["create_stopped"], got
world["after_create"] = None
save(world)
PY
done

echo "-- マークのない前の作りかけ: 数えて識別子を出し、何も書かない（5-10）"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
for task in world["issues"].values():
    if task["metadata"].get("improve_auto") is True:
        task["status"], task["updated_at"] = "done", "2026-12-10T03:30:00Z"
world["move_after_get"] = {}
for number, name, status, head, metadata in (
        (0x61, "マークのない作りかけ", "todo", "", {}),
        (0x62, "止まった作りかけ", "backlog", "", {"improve_class": improve.class_key("止まった作りかけ"), "improve_auto": True}),
        (0x63, "移ってきた作りかけ", "todo", f"改善のループ: 改善のタスク {uid(2)}\n\n", {})):
    issue(world, number, f"OLD-{number}", status, uid(1), "2026-12-10T03:30:00Z", **metadata)
    world["issues"][uid(number)].update(title=improve.IMPROVE_PREFIX + name + ("（前のタイトル）" if "改善のループ" in head else ""),
                                        description=f"{head}類: {name}\n類のキー: {improve.class_key(name)}\n")
save(world)
rows = [("範囲", ("1", "2026-12-10T03:10:00Z", "2026-12-10T04:00:00Z", "0", "0"))]
for number, name in enumerate(("マークのない作りかけ", "止まった作りかけ", "移ってきた作りかけ")):
    rows += [ev("監視", name, "指摘", f"u{number}-{turn}", f"DEMO-{turn}", f"2026-12-10T04:0{turn}:00Z") for turn in (1, 2)]
improve.write_copy(work / "state" / LOG, rows)
(work / "calls-unmarked").write_text(str(len(recorded_calls())), encoding="utf-8")
(work / "before-unmarked").write_text(json.dumps([world["issues"][uid(number)] for number in (0x61, 0x62, 0x63)]), encoding="utf-8")
PY
pass_at 2026-12-10T04:10:00Z unmarked
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got, world = out("unmarked.json"), load()
assert got["unmarked"] == ["OLD-97", "OLD-98"] and got["finished"] == [], got
issue(world, 0x64, "OLD-100", "todo", uid(1), "2026-12-10T03:30:00Z", improve_class=improve.class_key("上限の見本"),
      improve_auto=True)
world["issues"][uid(0x64)].update(
    title=improve.IMPROVE_PREFIX + "上限の見本（前のタイトル）",
    description=f"改善のループ: 改善のタスク {uid(2)}\n\n類: 上限の見本\n類のキー: {improve.class_key('上限の見本')}\n")
save(world)
task, = [created_task(world, identifier) for identifier in got["created"]]
assert task["title"] == improve.IMPROVE_PREFIX + "移ってきた作りかけ", task["title"]
assert [world["issues"][uid(number)] for number in (0x61, 0x62, 0x63)] == out("before-unmarked")
made_calls = recorded_calls()[int((work / "calls-unmarked").read_text(encoding="utf-8")):]
assert not any(uid(number) in call for number in (0x61, 0x62, 0x63) for call in writes(made_calls)), made_calls
rows = improve.read_log(work / "state" / LOG)
rows += [ev("監視", "上限の見本", "指摘", f"limit-{turn}", f"DEMO-{turn}", f"2026-12-10T04:1{turn}:00Z") for turn in (1, 2)]
improve.write_copy(work / "state" / LOG, rows)
PY
pass_at 2026-12-10T04:20:00Z limit
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("limit.json")
assert got["created"] == [] and got["unmarked"] == ["OLD-97", "OLD-98"], got
key = improve.class_key("上限の見本")
assert [fields[3] for kind, fields in log("state") if kind == "判定" and fields[1] == key] == ["作らない:上限"]
PY

echo "-- 掃除の記録と報告: 自分のプロジェクトの完了のタスクにし、既存のタスクに書かない（5-6、5-9）"
report_args=(--project "$project" --watcher "$(uid 9)" --sweep-agent "$sweeper" --sweep-id SWEEP-9
	--text-file "$create_dir/report.md" --records "$create_dir/records.tsv")
run_report() {
	env PATH="$create_dir/bin:$PATH" python3 "$improve" report "${report_args[@]}"
}
printf '## 掃除の結果\n\n本文の見本\n' >"$create_dir/report.md"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

world = load()
world["caller"] = uid(10)
save(world)
rows = [("ずれ", ("SWEEP-9", f"scripts/{name}.sh", "AGENTS.md")) for name in ("one", "two")]
(work / "records.tsv").write_text(text_of(rows), encoding="utf-8")
(work / "calls-report").write_text(str(len(recorded_calls())), encoding="utf-8")
(work / "before-report").write_text(json.dumps(world["issues"]), encoding="utf-8")
PY
run_report >"$create_dir/report1.json"
run_report >"$create_dir/report2.json"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got, again, world = out("report1.json"), out("report2.json"), load()
assert again == got, (got, again)
assert all(world["issues"][key] == value for key, value in out("before-report").items()), "既存のタスクは変えません"
made_calls = recorded_calls()[int((work / "calls-report").read_text(encoding="utf-8")):]
changes = writes(made_calls)
assert [call[:2] for call in changes] == [["issue", "create"]] * 2, changes
assert all(call[call.index("--project") + 1] == uid(1) for call in changes), changes
assert all(call[call.index("--status") + 1] == "done" and "--assignee-id" not in call for call in changes), changes
report = world["issues"][got["report"]["id"]]
assert report["title"] == REPORT_TITLE + "SWEEP-9", report["title"]
assert report["description"] == (
    f"改善のループ: 報告 {uid(1)}\n\n## 掃除の結果\n\n本文の見本\n\n"
    "### 始めるか閉じるかを人間が決める改善のタスク\n\nマークがないので監視は始めない: OLD-97、OLD-98\n"), report["description"]
record, = [task for task in world["issues"].values() if task["identifier"] in got["records"]]
assert record["title"] == RECORD_TITLE + "SWEEP-9 1〜2 行目", record["title"]
assert record["description"] == record_body((work / "records.tsv").read_text(encoding="utf-8")), record["description"]
(work / "calls-report").write_text(str(len(recorded_calls())), encoding="utf-8")
rows = [("ずれ", ("SWEEP-9", f"scripts/{name}.sh", "AGENTS.md")) for name in ("one", "two", "three")]
(work / "records.tsv").write_text(text_of(rows), encoding="utf-8")
PY
run_report >"$create_dir/report3.json"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got, first, world = out("report3.json"), out("report1.json"), load()
assert got["report"] == first["report"] and got["records"][:1] == first["records"] and len(got["records"]) == 2, got
made_calls = writes(recorded_calls()[int((work / "calls-report").read_text(encoding="utf-8")):])
assert [call[call.index("--title") + 1] for call in made_calls] == [RECORD_TITLE + "SWEEP-9 3〜3 行目"], made_calls
(work / "records.tsv").write_text(text_of([("ずれ", ("SWEEP-9", "scripts/other.sh", "AGENTS.md"))]), encoding="utf-8")
PY
expect_error "前の実行の記録と違う" "掃除の記録が手元の記録と違います" run_report
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

world, got = load(), out("report3.json")
rows = [("ずれ", ("SWEEP-9", f"scripts/{name}.sh", "AGENTS.md")) for name in ("one", "two", "three")]
(work / "records.tsv").write_text(text_of(rows), encoding="utf-8")
for identifier in got["records"]:
    next(task for task in world["issues"].values() if task["identifier"] == identifier)["project_id"] = uid(2)
world["issues"][got["report"]["id"]]["project_id"] = uid(2)
save(world)
(work / "calls-report").write_text(str(len(recorded_calls())), encoding="utf-8")
(work / "before-report").write_text(json.dumps(world["issues"]), encoding="utf-8")
PY
run_report >"$create_dir/report4.json"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got, moved, world = out("report4.json"), out("report3.json"), load()
assert got["report"]["id"] != moved["report"]["id"] and not set(got["records"]) & set(moved["records"]), got
assert all(world["issues"][key] == value for key, value in out("before-report").items()), "移ったタスクは変えません"
made_calls = writes(recorded_calls()[int((work / "calls-report").read_text(encoding="utf-8")):])
assert [call[:2] for call in made_calls] == [["issue", "create"]] * 2, made_calls
assert all(call[call.index("--project") + 1] == uid(1) for call in made_calls), made_calls
report = world["issues"][got["report"]["id"]]
report["description"] = report["description"].replace(f"改善のループ: 報告 {uid(1)}", f"改善のループ: 報告 {uid(2)}")
save(world)
(work / "report-rewritten").write_text(report["id"], encoding="utf-8")
PY
run_report >"$create_dir/report5.json"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("report5.json")
assert got["report"]["id"] != (work / "report-rewritten").read_text(encoding="utf-8"), "別のプロジェクトの報告は使いません"
assert got["records"] == out("report4.json")["records"], got
world = load()
world["issues"][got["report"]["id"]]["description_revision"] = 1
save(world)
(work / "report-edited").write_text(got["report"]["id"], encoding="utf-8")
PY
run_report >"$create_dir/report6.json"
python3 - "$create_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from helpers import *

got = out("report6.json")
assert got["report"]["id"] != (work / "report-edited").read_text(encoding="utf-8"), "本文が変わった報告は使いません"
PY
export IMPROVE_TEST_DIR=$watch_dir

echo "== 監視: 分かれた掃除の記録はどの届き方でも出来事が 1 件になり、使えない根拠は数えない（5-8）"
split_dir=$test_dir/split
mkdir -p "$split_dir/guard/run-stops"
chmod 700 "$split_dir/guard" "$split_dir/guard/run-stops"
cp -R "$watch_dir/bin" "$split_dir/bin"
cp "$watch_dir/usage-read" "$watch_dir/usage.json" "$watch_dir/helpers.py" "$split_dir/"
sed "s#$watch_dir#$split_dir#g" "$watch_dir/run-watch.sh" >"$split_dir/run-watch.sh"
chmod +x "$split_dir/run-watch.sh"
export IMPROVE_TEST_DIR=$split_dir
cat >"$split_dir/step.py" <<'PY'
import copy
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from helpers import *

SINCE = "2026-12-01T00:00:00Z"
SEED = ("数えない", ("seed", "誤りでない", "基準値", "seed-1"))
OTHER = ("数えない", ("監視", "外の障害", "止まった", "run-1"))


def blank():
    return {"counter": 0, "serial": 0, "run_page": 2, "watcher": uid(9), "squad": {"id": uid(3), "leader_id": uid(4)},
            "members": [], "runs": {}, "issues": {}, "comments": {}, "attachments": {}, "fail": [],
            "repository": "drecom/multica-squad-kit", "pulls": []}


def drift(path="a", sweep="SWEEP-1"):
    path = f"scripts/{path}.sh"
    name = improve.DRIFT_CLASS
    return (("ずれ", (sweep, path, "AGENTS.md")),
            ("出来事", ("掃除", improve.class_key(name), name, improve.DRIFT_KIND, "検証", "直していない",
                        improve.drift_source(path, "AGENTS.md"), sweep, "2026-12-01T05:00:00Z")))


def record(world, first, rows, at, **options):
    return add_record(world, "SWEEP-1", first, text_of(rows), updated=at, **options)


def zero(time=CUTOFF, end=None, number="1"):
    return ("範囲", (number, time, end or time, "0", "0"))


def watch(folder, at, since=None):
    arguments = [str(work / "run-watch.sh"), "--state", str(work / folder), "--at", at]
    if since is not None:
        arguments += ["--since", since]
    return subprocess.run(arguments, capture_output=True, text=True, encoding="utf-8")


def run(folder, at, since=None):
    result = watch(folder, at, since)
    assert result.returncode == 0, (folder, at, result.stderr)
    return json.loads(result.stdout)


def events(folder):
    return [fields[6] for kind, fields in log(folder) if kind == "出来事" and fields[3] == improve.DRIFT_KIND]


def source(path="a"):
    return improve.drift_source(f"scripts/{path}.sh", "AGENTS.md")


def check(folder, at, count, ignored=0, since=None):
    got = run(folder, at, since)
    assert events(folder) == [source()] * count and got["ignored"] == ignored, (folder, at, events(folder), got)
    return got
PY

python3 - "$split_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

gap, event = drift()
first, later = "2026-12-01T06:00:00Z", "2026-12-01T07:00:00Z"

world = blank()
record(world, 1, [gap, event], "2026-12-01T05:00:00Z")
save(world)
check("same", first, 1, since=SINCE)
check("same", later, 1)
got = run("same", "2026-12-01T08:00:00Z", since="2026-11-01T00:00:00Z")
assert got["from"] == "2026-11-01T00:00:00Z" and events("same") == [source()], got
assert zero("2026-11-01T00:00:00Z", number=str(got["pass"])) in log("same"), log("same")
got = run("same", "2026-12-01T09:00:00Z", since="2026-12-01T08:30:00Z")
assert got["from"] == "2026-12-01T08:00:00Z", got

state = work / "same" / "state.json"
state.write_text(json.dumps({**json.loads(state.read_text(encoding="utf-8")), "read": ["DEMO-1"], "gaps": []}),
                 encoding="utf-8")
run("same", "2026-12-01T10:00:00Z")
assert not {"read", "gaps"} & set(json.loads(state.read_text(encoding="utf-8")))

classified = [
    ("出来事", ("掃除", improve.class_key("手順を飛ばす"), "手順を飛ばす", "やり直し", "検証", "直した",
                "comment-1", "DEMO-1", "2026-12-01T05:00:00Z")),
    ("数えない", ("掃除", "誤りでない", "もとから記録にない", "comment-2")),
]
world = blank()
record(world, 1, classified, "2026-12-01T05:00:00Z")
save(world)
got = run("no-pending", first, since=SINCE)
assert got["ignored"] == 2 and got["classified"] == 0, got
assert not {"出来事", "数えない"} & {kind for kind, _ in log("no-pending")}, log("no-pending")

world = blank()
record(world, 1, [gap], "2026-12-01T05:00:00Z")
record(world, 2, [event], "2026-12-01T05:00:00Z")
save(world)
check("two-tasks", first, 1, since=SINCE)
check("two-tasks", later, 1)

world = blank()
record(world, 1, [gap], "2026-12-01T05:00:00Z")
save(world)
check("basis-first", first, 0, since=SINCE)
world = load()
record(world, 2, [event], "2026-12-01T06:30:00Z")
save(world)
check("basis-first", later, 1)
check("basis-first", "2026-12-01T08:00:00Z", 1)
world = load()
record(world, 3, [drift("b")[0]], "2026-12-01T08:30:00Z")
save(world)
check("basis-first", "2026-12-01T09:00:00Z", 1)

world = blank()
record(world, 1, [event], "2026-12-01T05:00:00Z")
save(world)
check("event-first", first, 0, ignored=1, since=SINCE)
world = load()
record(world, 2, [gap], "2026-12-01T06:30:00Z")
save(world)
check("event-first", later, 1)
check("event-first", "2026-12-01T08:00:00Z", 1)

world = blank()
record(world, 1, [gap], "2026-11-20T00:00:00Z")
record(world, 2, [event], "2026-12-01T05:00:00Z")
save(world)
check("new-since", first, 1, since=SINCE)
check("new-since", later, 1)

world = blank()
record(world, 1, [gap], "2026-12-01T05:00:00Z")
save(world)
check("long-stop", first, 0, since=SINCE)
world = load()
record(world, 2, [event], "2026-12-02T05:00:00Z")
save(world)
check("long-stop", "2027-01-20T06:00:00Z", 1)
check("long-stop", "2027-01-20T07:00:00Z", 1)
PY

echo "-- 監視が自分で作った写しから立て直しても、出来事は 1 件"
python3 - "$split_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

gap, event = drift()
save(blank())
check("origin", "2026-12-01T06:00:00Z", 0, since=SINCE)
world = load()
record(world, 1, [gap], "2026-12-02T05:00:00Z")
save(world)
check("origin", "2026-12-02T08:00:00Z", 0)
world = load()
made = copies(world)
assert len(made) == 2, made
record(world, 2, [event], "2026-12-03T05:00:00Z")
for folder, kept in (("from-earlier", made[:1]), ("from-both", made)):
    restored = copy.deepcopy(world)
    for task in made:
        if task not in kept:
            del restored["issues"][task["id"]]
    save(restored)
    check(folder, "2026-12-03T09:00:00Z", 1)
    assert log(folder)[0] == zero(SINCE), log(folder)
    check(folder, "2026-12-03T10:00:00Z", 1)
check("from-both", "2026-12-04T11:00:00Z", 1)
check("from-event", "2026-12-04T12:00:00Z", 1)
PY

echo "-- 使えない根拠は数えず、重なる行は使えるタスクの先に作られたほうを使う"
python3 - "$split_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

gap, event = drift()
unusable = {
    "stranger": ([gap], {"creator": uid(7)}),
    "edited": ([gap], {"revision": 1}),
    "moved": ([gap], {"stated": uid(2)}),
    "writer": ([gap, ("出来事", ("監視", *event[1][1:]))], {}),
    "reason": ([gap, ("数えない", ("掃除", "外の障害", "止まった", "run-2"))], {}),
}
for name, (rows, options) in unusable.items():
    world = blank()
    broken = record(world, 1, rows, "2026-12-01T05:00:00Z", **options)
    record(world, 1 + len(rows), [event], "2026-12-01T05:10:00Z")
    save(world)
    got = check(f"unusable-{name}", "2026-12-01T06:00:00Z", 0, ignored=1, since=SINCE)
    assert [item["task"] for item in got["skipped"]] == [broken], (name, got["skipped"])

world = blank()
broken = add_record(world, "SWEEP-1", 1, "ずれ\t足りない\n", updated="2026-12-01T05:00:00Z")
record(world, 2, [event], "2026-12-01T05:10:00Z")
save(world)
got = check("unusable-shape", "2026-12-01T06:00:00Z", 0, ignored=1, since=SINCE)
assert [item["task"] for item in got["skipped"]] == [broken], got["skipped"]

for name, rows in (("overlap-writer", unusable["writer"][0]), ("overlap-reason", unusable["reason"][0])):
    world = blank()
    broken = record(world, 1, rows, "2026-12-01T04:00:00Z")
    record(world, 1, [gap, event], "2026-12-01T05:00:00Z")
    save(world)
    got = check(name, "2026-12-01T06:00:00Z", 1, since=SINCE)
    assert [item["task"] for item in got["skipped"]] == [broken], (name, got["skipped"])

for name, options in (("overlap-unusable", {"creator": uid(7)}), ("overlap-usable", {})):
    world = blank()
    earlier, later = (drift("b"), drift()) if options else (drift(), drift("b"))
    record(world, 1, earlier, "2026-12-01T04:00:00Z", **options)
    record(world, 1, later, "2026-12-01T05:00:00Z")
    save(world)
    check(name, "2026-12-01T06:00:00Z", 1, since=SINCE)
PY

echo "-- 掃除の記録を読めない回は行と範囲を書かず、次の回に数える"
python3 - "$split_dir" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from step import *

save(blank())
check("unread", "2026-12-01T06:00:00Z", 0, since=SINCE)
kept, state = log("unread"), (work / "unread" / "state.json").read_bytes()
world = load()
record(world, 1, drift(), "2026-12-01T06:30:00Z")
identifier, = [key for key, task in world["issues"].items() if task["title"].startswith(RECORD_TITLE)]
world["issues"]["hidden"] = world["issues"].pop(identifier)
save(world)
result = watch("unread", "2026-12-01T07:00:00Z")
assert result.returncode == 1 and f"issue get {identifier}" in result.stderr, result
assert log("unread") == kept and (work / "unread" / "state.json").read_bytes() == state
world = load()
world["issues"][identifier] = world["issues"].pop("hidden")
save(world)
check("unread", "2026-12-01T08:00:00Z", 1)
PY

echo "-- 基準値の行がある写しとマークのない写しは、立て直しと logs に入らず、終わったタスクに数えない"
python3 - "$split_dir" <<'PY'
import os
import sys

sys.path.insert(0, sys.argv[1])
from step import *

samples = {
    "same-copy": [(1, [zero(), SEED], "")],
    "other-copy": [(1, [zero()], ""), (2, [SEED], "")],
    "seed-absent": [(1, [zero(), OTHER], "")],
    "marked-seed": [(1, [zero(), SEED], " 基準値なし")],
}
since, now = "2026-12-01T05:00:00Z", "2026-12-01T06:00:00Z"
for name, made in samples.items():
    world = blank()
    added = [add_copy(world, first, rows, mark=mark) for first, rows, mark in made]
    for task in copies(world):
        task["updated_at"] = "2026-12-01T05:30:00Z"
    save(world)
    result = watch(name, now)
    assert result.returncode == 1 and "記録の写しの 1 行目がないか使えない" in result.stderr, (name, result)
    got = run(name, now, since=since)
    assert got["tasks"] == 0 and {kind for kind, _ in log(name)} == {"範囲"}, (name, got, log(name))
    assert set(added) <= {item["task"] for item in got["skipped"]}, (name, got["skipped"])
    world = load()
    for task in copies(world):
        if task["identifier"] not in added:
            del world["issues"][task["id"]]
    save(world)
    listed = subprocess.run(
        [sys.executable, str(root / "common/monitor/squad-improve"), "logs", "--project", uid(1), "--watcher", uid(9),
         "--sweep-agent", uid(10), "--out", str(work / f"out-{name}"), "--at", now],
        env={**os.environ, "PATH": f"{work / 'bin'}:{os.environ['PATH']}"}, capture_output=True, text=True,
        encoding="utf-8", check=True)
    shown = json.loads(listed.stdout)
    assert shown["watcher"]["rows"] == 0, (name, shown)
    assert set(added) <= {item["task"] for item in shown["skipped"]}, (name, shown)

for name, rows, expected in (
        ("partway-first", [zero(), ("読んだ", ("1", "DEMO-1", "2026-11-30T13:00:00Z"))], CUTOFF),
        ("partway-later", [zero(), zero(CUTOFF, "2026-12-01T01:00:00Z"),
                           ("読んだ", ("2", "DEMO-1", "2026-12-01T02:00:00Z"))], "2026-12-01T01:00:00Z")):
    world = blank()
    add_copy(world, 1, rows)
    add_copy(world, 1 + len(rows), [zero(CUTOFF, "2026-12-01T03:00:00Z", "2")], mark="")
    save(world)
    got = run(name, now)
    assert got["from"] == expected and log(name)[:len(rows)] == rows, (name, got, log(name))
    save(world)
    got = run(f"{name}-late", now, since="2026-12-01T05:00:00Z")
    assert got["from"] == expected and zero("2026-12-01T05:00:00Z") not in log(f"{name}-late"), (name, got)
    save(world)
    got = run(f"{name}-early", now, since="2026-11-01T00:00:00Z")
    assert got["from"] == "2026-11-01T00:00:00Z", (name, got)
    assert zero("2026-11-01T00:00:00Z", number=str(got["pass"])) in log(f"{name}-early"), log(f"{name}-early")
PY
export IMPROVE_TEST_DIR=$watch_dir

echo "== cli-stub の種類"
python3 - "$root" <<'PY'
import runpy
import sys
from pathlib import Path

root = Path(sys.argv[1])
stub = runpy.run_path(str(root / "tests/cli-stub.py"))
assert stub["fixture_files"]["improve"] == "improve-cli-fixture.py"
assert (root / "tests" / stub["fixture_files"]["improve"]).is_file()
PY

echo "OK"
