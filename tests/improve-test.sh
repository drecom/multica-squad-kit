#!/usr/bin/env bash
# scripts/improve.py の類のキー、判断の記録の読み書き、ハーネスの量、基準値の seed、写しを集める logs を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/improve.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
improve=$root/scripts/improve.py
fixtures=$root/tests/fixtures/improve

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

sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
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

python3 "$improve" harness --repository "$repo" --commit "$sha" >"$test_dir/harness.json"
python3 - "$test_dir/harness.json" "$fixtures/harness-expected.json" "$sha" <<'PY'
import json
import sys

got = json.load(open(sys.argv[1]))
want = json.load(open(sys.argv[2]))
assert got.pop("commit") == sys.argv[3], got
assert got == want, (got, want)
PY
python3 "$improve" harness --repository "$repo" --commit "$sha" | cmp -s - "$test_dir/harness.json" || fail "同じコミットの出力が毎回同じではありません"
(cd "$repo" && python3 "$improve" harness --commit HEAD~1 | cmp -s - "$test_dir/harness.json") || fail "--repository を省いた現在の場所で数えられません"
python3 "$improve" harness --repository "$repo" --commit "$later" >"$test_dir/later.json"
python3 - "$test_dir/later.json" "$later" <<'PY'
import json
import sys

got = json.load(open(sys.argv[1]))
assert got["commit"] == sys.argv[2]
assert got["groups"]["役の指示"] == {"files": 4, "lines": 11}, got
assert got["total"] == {"files": 10, "lines": 25}, got
PY
expect_error "ないコミット" "git rev-parse" python3 "$improve" harness --repository "$repo" --commit 0000000000000000000000000000000000000000
expect_error "オプションに見えるコミット" "git rev-parse" python3 "$improve" harness --repository "$repo" --commit=--version
empty=$test_dir/empty
mkdir -p "$empty"
git -C "$empty" init -q
git -C "$empty" config user.name test
git -C "$empty" config user.email test@example.com
git -C "$empty" config commit.gpgsign false
git -C "$empty" commit -q --allow-empty -m empty
python3 "$improve" harness --repository "$empty" --commit HEAD | python3 -c '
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
python3 "$improve" seed --source "$seed_dir" --log "$test_dir/seed.tsv" --checksums "$test_dir/checksums.txt" >"$test_dir/seed.json"
python3 - "$root" "$test_dir/seed.json" "$test_dir/seed.tsv" <<'PY'
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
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
expect_error "seed の二度流し" "済んでいます" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/seed.tsv" --checksums "$test_dir/checksums.txt"
[[ $(cat "$test_dir/seed.tsv") == "$before" ]] || fail "二度目の seed が記録を変えました"
printf '範囲\t1\t2026-11-01T00:00:00Z\t2026-11-30T12:24:37Z\t0\t0\n' >"$test_dir/prior.tsv"
python3 "$improve" seed --source "$seed_dir" --log "$test_dir/prior.tsv" --checksums "$test_dir/checksums.txt" >/dev/null
[[ $(head -n 1 "$test_dir/prior.tsv" | cut -f1) == 範囲 && $(wc -l <"$test_dir/prior.tsv") -eq 11 ]] || fail "既にある行の後ろに足していません"

for name in pdca-baseline-result.md pdca-baseline-task-index.tsv rule-mechanism-map.md; do
	bad=$test_dir/bad-$name
	mkdir -p "$bad"
	cp "$seed_dir"/* "$bad/"
	printf '\n' >>"$bad/$name"
	expect_error "SHA-256 の不一致: $name" "${name}（SHA-256 が合いません）" python3 "$improve" seed --source "$bad" --log "$bad.tsv" --checksums "$test_dir/checksums.txt"
	[[ ! -e $bad.tsv ]] || fail "SHA-256 が合わないのに記録を作りました: $name"
done
expect_error "実物の SHA-256 との不一致" "SHA-256 が合いません" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/real.tsv"
[[ ! -e $test_dir/real.tsv ]] || fail "実物の SHA-256 に合わないのに記録を作りました"
missing=$test_dir/missing
mkdir -p "$missing"
cp "$seed_dir"/* "$missing/"
rm "$missing/rule-mechanism-map.md"
expect_error "ファイルがない" "rule-mechanism-map.md（ファイルがありません）" python3 "$improve" seed --source "$missing" --log "$missing.tsv" --checksums "$test_dir/checksums.txt"
head -n 2 "$test_dir/checksums.txt" >"$test_dir/short-checksums.txt"
expect_error "SHA-256 の一覧に足りない" "3 つのファイルと合いません" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/x.tsv" --checksums "$test_dir/short-checksums.txt"
expect_error "SHA-256 の一覧の形" "SHA-256 の一覧は" python3 "$improve" seed --source "$seed_dir" --log "$test_dir/x.tsv" --checksums "$fixtures/baseline/rule-mechanism-map.md"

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
	expect_error "$label" "$expected" python3 "$improve" seed --source "$folder" --log "$folder.tsv" --checksums "$folder.sums"
	[[ ! -e $folder.tsv ]] || fail "$label: 途中までの記録が残っています"
}
broken_case 番号の重複 "同じ番号" pdca-baseline-result.md '| R01-2 |' '| R01-1 |'
broken_case 出どころの形 "出どころは" pdca-baseline-result.md '| #12 |' '| PR12 |'
broken_case 類が空 "類の名前" pdca-baseline-result.md '| 使用上限に達して実行が止まった |' '|  |'
broken_case 一覧の節がない "の節がありません" pdca-baseline-result.md '## 起きたことの一覧' '## 別の節'
broken_case 対応の一覧の重複 "対応の一覧" pdca-baseline-task-index.tsv 'R02	DEMO-2' 'R01	DEMO-2'
broken_case 対応の一覧の識別子 "対応の一覧" pdca-baseline-task-index.tsv 'DEMO-2' 'demo'

echo "== 写しを集める（logs）"
logs_dir=$test_dir/logs
mkdir -p "$logs_dir/bin" "$logs_dir/comments" "$logs_dir/attachments" "$logs_dir/issues"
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
		[[ $3 == --project && $5 == --status && $7 == --metadata && $8 == improve_log=true && $9 == --limit && ${10} == 100 && ${11} == --offset && ${13} == --output && ${14} == json ]]
		page=$dir/issue-list-$6-${12}.json
		[[ -f $page ]] || page=$dir/issue-list-empty.json
		stub emit-json "$page" issue-list ;;
	"issue comment")
		[[ $3 == list && $# -eq 7 && $5 == --full && $6 == --output && $7 == json ]]
		stub emit-json "$dir/comments/$4.json" comment-list ;;
	"attachment download")
		[[ $# -eq 5 && $4 == -o ]]
		stub download "$dir/attachments/$3" "$5" ;;
	*) echo "想定していない multica の呼び出し: $*" >&2; exit 2 ;;
esac
MOCK
chmod +x "$logs_dir/bin/multica"
python3 - "$logs_dir" "$fixtures/records-valid.tsv" <<'PY'
import json
import sys
from pathlib import Path

work, valid = Path(sys.argv[1]), Path(sys.argv[2])
lines = valid.read_text(encoding="utf-8").splitlines(keepends=True)
sweep = [line for line in lines if line.split("\t")[0] in ("出来事", "数えない", "ずれ", "類の判定", "結果")]
judgment = next(line for line in lines if line.startswith("判定\t"))
uid = lambda number: f"00000000-0000-4000-8000-{number:012x}"
project, store, watcher, sweeper, stranger, other = (uid(n) for n in (1, 2, 3, 4, 5, 6))
task1, task2, task3 = uid(0x11), uid(0x12), uid(0x13)
files = {
    "a1": "".join(lines),
    "a2": "".join(lines),
    "a3": "".join(lines) + "出来事\t足りない行\n",
    "a4": lines[0],
    "a5": "".join(sweep),
    "a6": "".join(sweep),
    "a7": "".join(sweep) + judgment,
    "a8": sweep[0].rstrip("\n") + "\t" + sweep[1],
}
attachment = {name: uid(0xa0 + number) for number, name in enumerate(files, start=1)}
for name, text in files.items():
    (work / "attachments" / attachment[name]).write_text(text, encoding="utf-8")
count = iter(range(1, 100))


def comment(author, *named):
    number = next(count)
    return {"id": uid(0xc00 + number), "author_id": author, "author_type": "agent",
            "created_at": f"2026-12-01T00:00:{number:02d}Z",
            "attachments": [{"id": attachment.get(name, uid(0xb00 + number)), "filename": filename}
                            for name, filename in named]}


def save(path, body):
    (work / path).write_text(json.dumps(body, ensure_ascii=False), encoding="utf-8")


log = "improve-log.tsv"
save(f"issues/{store}.json", {"id": store, "project_id": project, "metadata": {"improve_store": True}})
save(f"issues/{other}.json", {"id": other, "project_id": project, "metadata": {"improve_store": False}})
save(f"comments/{store}.json", [
    comment(stranger, ("a2", log)),
    comment(watcher, ("a1", log)),
    comment(watcher, ("a3", log)),
    comment(watcher, ("none", "notes.txt")),
    comment(watcher, ("a4", log)),
])
task = lambda ident, created, owner, flag: {
    "id": ident, "project_id": owner, "created_at": created, "metadata": {"improve_log": flag}}
save("issue-list-empty.json", {"issues": [], "has_more": False})
save("issue-list-in_review-0.json", {"issues": [task(task1, "2026-12-01T00:00:00Z", project, True)], "has_more": True})
save("issue-list-in_review-1.json", {"issues": [task(task3, "2026-12-03T00:00:00Z", uid(0x99), True)], "has_more": False})
save("issue-list-done-0.json", {"issues": [task(task2, "2026-12-02T00:00:00Z", project, True)], "has_more": False})
save(f"comments/{task1}.json", [comment(sweeper, ("a5", log)), comment(stranger, ("a6", log))])
save(f"comments/{task2}.json", [comment(sweeper, ("a7", log)), comment(sweeper, ("a8", log))])
save("ids.json", {"attachments": attachment, "project": project, "store": store, "watcher": watcher,
                  "sweeper": sweeper, "other": other, "tasks": [task1, task2, task3]})
PY
ids=$logs_dir/ids.json
id() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$ids" "$1"; }
run_logs() {
	env IMPROVE_TEST_DIR="$logs_dir" IMPROVE_TEST_ROOT="$root" PATH="$logs_dir/bin:$PATH" \
		python3 "$improve" logs --project "$(id project)" --store "${store_id:-$(id store)}" --watcher "$(id watcher)" --sweep-agent "$(id sweeper)" --out "$logs_dir/out"
}
run_logs >"$logs_dir/logs.json"
python3 - "$root" "$logs_dir" "$fixtures/records-valid.tsv" <<'PY'
import json
import os
import sys
from pathlib import Path

work, valid = Path(sys.argv[2]), Path(sys.argv[3]).read_text(encoding="utf-8")
ids = json.loads((work / "ids.json").read_text(encoding="utf-8"))
attachment = ids["attachments"]
got = json.loads((work / "logs.json").read_text(encoding="utf-8"))
sweep_kinds = ("出来事", "数えない", "ずれ", "類の判定", "結果")
valid_lines = valid.splitlines(keepends=True)
assert (work / "out" / "watcher.tsv").read_text(encoding="utf-8") == valid + valid_lines[0]
assert (work / "out" / "sweep.tsv").read_text(encoding="utf-8") == "".join(
    line for line in valid_lines if line.split("\t")[0] in sweep_kinds)
assert got["watcher"] == {"file": str(work / "out" / "watcher.tsv"), "attachments": 2, "rows": 16}, got
assert got["sweep"] == {"file": str(work / "out" / "sweep.tsv"), "attachments": 1, "rows": 7}, got
assert sorted(os.listdir(work / "out")) == ["sweep.tsv", "watcher.tsv"]
assert all(os.stat(work / "out" / name).st_mode & 0o777 == 0o600 for name in os.listdir(work / "out"))
skipped = {item["attachment"]: item for item in got["skipped"]}
assert set(skipped) == {attachment[name] for name in ("a2", "a3", "a6", "a7", "a8")}, got["skipped"]
assert "書き手" in skipped[attachment["a2"]]["reason"] and "書き手" in skipped[attachment["a6"]]["reason"]
assert "欄が要ります" in skipped[attachment["a3"]]["reason"]
assert "足りない行" not in json.dumps(got, ensure_ascii=False)
assert "置けない行の種類" in skipped[attachment["a7"]]["reason"]
assert "欄が要ります" in skipped[attachment["a8"]]["reason"] and skipped[attachment["a8"]]["task"] == ids["tasks"][1]
calls = [json.loads(line) for line in (work / "calls.jsonl").read_text(encoding="utf-8").splitlines()]
downloaded = [call[2] for call in calls if call[:2] == ["attachment", "download"]]
assert downloaded == [attachment[name] for name in ("a1", "a3", "a4", "a5", "a7", "a8")], downloaded
queried = sorted({call[call.index("--status") + 1] for call in calls if call[:2] == ["issue", "list"]})
assert queried == sorted(["backlog", "todo", "in_progress", "in_review", "blocked", "done", "cancelled"]), queried
listed = [call[3] for call in calls if call[:3] == ["issue", "comment", "list"]]
assert listed == [ids["store"], ids["tasks"][0], ids["tasks"][1]], listed
PY
store_id=$(id other) expect_error "記録のタスクでない" "improve_store=true" run_logs
status=0
python3 "$improve" logs --project x --store x --watcher x --sweep-agent x --out "$logs_dir/none" >/dev/null 2>"$test_dir/err" || status=$?
[[ $status -eq 2 ]] && grep -qF "UUID" "$test_dir/err" || fail "ID の形: UUID の指定を断っていません（${status}）"
[[ ! -e $logs_dir/none ]] || fail "ID の形が不正なのに出力先を作りました"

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
