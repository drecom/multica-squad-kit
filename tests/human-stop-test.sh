#!/usr/bin/env bash
# 人間を待つ止まり方を消した文が戻っていないことと、その検査が働くことを確認する。設計は docs/severity-autonomy.md の「消す文と確認の方法」。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/human-stop.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
tsv="$root/tests/fixtures/human-stop/removed.tsv"
refs=common/skills/squad-handoff/references

# 検査の本体。第 1 引数は検査する木の根、第 2 引数は語の一覧。語は、そのまま文のどこかにあるか、`行:` で始めて「- 語」だけの行にあるかで探す。
cat >"$test_dir/check.py" <<'PY'
import os
import re
import sys

root, tsv = sys.argv[1], sys.argv[2]
errors = []


def read_lines(path):
    with open(path, encoding="utf-8", errors="ignore") as f:
        return f.read().splitlines()


def files_under(rel):
    path = os.path.join(root, rel)
    if os.path.isfile(path):
        return [rel]
    found = []
    for d, _, names in os.walk(path):
        for n in names:
            found.append(os.path.relpath(os.path.join(d, n), root))
    return sorted(found)


# 1. 消した語が、指示・スキル・流れの説明・案内・質問のどこにもない。squad-cli-lib は SQUAD_READ_RANGE_ で始まる行だけを見る。
words = []
with open(tsv, encoding="utf-8") as f:
    for line in f.read().splitlines():
        scene, word = line.split("\t")
        words.append((scene, word))
if not words:
    errors.append("語の一覧が空: %s" % tsv)
targets = []
for rel in ("common/agents", "common/skills", "common/squad.md", "common/monitor", "manual.md", "CONTRIBUTING.md", "lib/questions.sh"):
    found = files_under(rel)
    if not found:
        errors.append("検査する場所がない: %s" % rel)
    targets += found
for rel in targets:
    lines = read_lines(os.path.join(root, rel))
    if rel == "common/monitor/squad-cli-lib":
        lines = [l for l in lines if l.startswith("SQUAD_READ_RANGE_")]
    for no, text in enumerate(lines, 1):
        for scene, word in words:
            if word.startswith("行:"):
                hit = text.strip() == "- " + word[2:]
            else:
                hit = word in text
            if hit:
                errors.append("消した語がある（%s）: %s:%d: %s" % (scene, rel, no, word))

# 2. 人間を呼ぶ文が、許す語のどれかも持つ。否定（人間を呼ばない）は呼ぶ文ではない。
allowed = ("致命的な問題", "fatal.md", "要件の合意", "マージの依頼", "マージを頼む")
calls = re.compile("人間を呼[びぶん]")
refs = "common/skills/squad-handoff/references"
scopes = [(refs + "/" + n, None) for n in ("leader-repeat.md", "leader-fix-request.md", "leader-pr-link.md", "leader-pr-ci.md")]
scopes += [("common/agents/designer.md", None), (refs + "/leader-pr-merge.md", "## コンフリクトの状態の確認")]
for rel, heading in scopes:
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        errors.append("検査する文書がない: %s" % rel)
        continue
    lines = read_lines(path)
    first = 1
    if heading is not None:
        starts = [i for i, l in enumerate(lines) if l == heading]
        if len(starts) != 1:
            errors.append("節がない、または複数ある: %s %s" % (rel, heading))
            continue
        first = starts[0] + 1
        end = len(lines)
        for i in range(starts[0] + 1, len(lines)):
            if lines[i].startswith("## "):
                end = i
                break
        lines = lines[starts[0]:end]
    for no, text in enumerate(lines, first):
        if calls.search(text) and not any(w in text for w in allowed):
            errors.append("人間を呼ぶ文に許す語がない: %s:%d: %s" % (rel, no, text.strip()[:80]))

for e in errors:
    print("FAIL " + e, file=sys.stderr)
sys.exit(1 if errors else 0)
PY
check() { python3 -I "$test_dir/check.py" "$1" "$tsv"; }

check "$root"
echo 'PASS human-stop: 消した語が指示・スキル・流れの説明・案内・質問に戻っておらず、人間を呼ぶ文はすべて許す語を持つ'

# 検査の入力の写しを作る。
copy_root() {
	local dst=$1
	mkdir -p "$dst/common/skills/squad-handoff" "$dst/lib"
	cp -R "$root/common/agents" "$dst/common/agents"
	cp -R "$root/common/monitor" "$dst/common/monitor"
	cp -R "$root/$refs" "$dst/$refs"
	cp "$root/common/squad.md" "$dst/common/squad.md"
	cp "$root/manual.md" "$root/CONTRIBUTING.md" "$dst/"
	cp "$root/lib/questions.sh" "$dst/lib/questions.sh"
}
append() { printf '%s\n' "$2" >>"$1"; }
expect_fail() {
	local label=$1 dir=$2 needle=$3
	if check "$dir" >"$test_dir/out" 2>"$test_dir/err"; then
		echo "FAIL human-stop: 通ってしまった: $label" >&2
		exit 1
	fi
	grep -qF -- "$needle" "$test_dir/err" || { echo "FAIL human-stop: 出力に「${needle}」がない: $label" >&2; cat "$test_dir/err" >&2; exit 1; }
}
expect_pass() {
	local label=$1 dir=$2
	check "$dir" >"$test_dir/out" 2>"$test_dir/err" || { echo "FAIL human-stop: 落ちてしまった: $label" >&2; cat "$test_dir/err" >&2; exit 1; }
}

# 一覧の語をひとつずつ置くと、場面と場所を出して落ちる。
n=0
while IFS=$'\t' read -r scene word; do
	n=$((n + 1))
	d="$test_dir/word-$n"
	copy_root "$d"
	case $word in
	行:*) put="- ${word#行:}" ;;
	*) put="前の文。${word}。後ろの文" ;;
	esac
	append "$d/common/agents/orchestrator.md" "$put"
	expect_fail "語を置く: $word" "$d" "消した語がある（${scene}）: common/agents/orchestrator.md"
	rm -rf "$d"
done <"$tsv"
test "$n" -ge 20 || { echo "FAIL human-stop: 語の一覧が少ない: $n" >&2; exit 1; }

# 置き場所ごと: 見る場所にあれば落ち、見ない行にあれば通る。
d="$test_dir/places"
copy_root "$d"
for rel in common/squad.md manual.md CONTRIBUTING.md lib/questions.sh common/monitor/squad-cli-lib "$refs/leader-pr-ci.md"; do
	cp -R "$d" "$d.next"
	append "$d.next/$rel" '設計の承認'
	case $rel in
	common/monitor/squad-cli-lib) expect_pass 'squad-cli-lib の SQUAD_READ_RANGE_ で始まらない行は見ない' "$d.next" ;;
	*) expect_fail "置き場所: $rel" "$d.next" "$rel" ;;
	esac
	rm -rf "$d.next"
done
cp -R "$d" "$d.next"
append "$d.next/common/monitor/squad-cli-lib" 'SQUAD_READ_RANGE_X=設計の承認'
expect_fail 'squad-cli-lib の SQUAD_READ_RANGE_ の行' "$d.next" 'common/monitor/squad-cli-lib'
rm -rf "$d.next"

# 行: の語は、「- 語」だけの行にあるときだけ落ちる。後ろに文が続く新しい書き方は通る。
cp -R "$d" "$d.next"
append "$d.next/common/agents/qa.md" '- 受け入れ条件があいまいで、期待する結果を決められないときは、人間を呼ばず、リーダーへ返す'
expect_pass '行: の語に文が続く行は消した行ではない' "$d.next"
rm -rf "$d.next"

# 人間を呼ぶ文: 許す語がなければ落ち、あれば通る。否定は呼ぶ文に数えない。
for rel in "$refs/leader-repeat.md" "$refs/leader-fix-request.md" "$refs/leader-pr-link.md" "$refs/leader-pr-ci.md" common/agents/designer.md; do
	cp -R "$d" "$d.next"
	append "$d.next/$rel" '同じ失敗が続くので、人間を呼んで止まる。'
	expect_fail "許す語のない呼び方: $rel" "$d.next" "人間を呼ぶ文に許す語がない: $rel"
	rm -rf "$d.next"
	cp -R "$d" "$d.next"
	append "$d.next/$rel" '致命的な問題に当たるので、人間を呼ぶ。'
	append "$d.next/$rel" 'ここでは人間を呼ばない。'
	expect_pass "許す語のある呼び方と否定: $rel" "$d.next"
	rm -rf "$d.next"
done
for word in 致命的な問題 fatal.md 要件の合意 マージの依頼 マージを頼む; do
	cp -R "$d" "$d.next"
	append "$d.next/$refs/leader-pr-link.md" "$word のときだけ人間を呼ぶ。"
	expect_pass "許す語: $word" "$d.next"
	rm -rf "$d.next"
done

# leader-pr-merge.md は「コンフリクトの状態の確認」の節だけを見る。ほかの節の文は見ない。
merge="$refs/leader-pr-merge.md"
cp -R "$d" "$d.next"
python3 -I - "$d.next/$merge" <<'PY'
import sys

p = sys.argv[1]
s = open(p, encoding="utf-8").read()
head = "## コンフリクトの状態の確認\n"
assert s.count(head) == 1
open(p, "w", encoding="utf-8").write(s.replace(head, head + "\n3 回目は人間を呼んで止まる。\n"))
PY
expect_fail 'コンフリクトの節に許す語のない呼び方' "$d.next" "人間を呼ぶ文に許す語がない: $merge"
rm -rf "$d.next"
cp -R "$d" "$d.next"
python3 -I - "$d.next/$merge" <<'PY'
import sys

p = sys.argv[1]
s = open(p, encoding="utf-8").read()
head = "## 規則の入れ直し\n"
assert s.count(head) == 1
open(p, "w", encoding="utf-8").write(s.replace(head, head + "\n3 回目は人間を呼んで止まる。\n"))
PY
expect_pass 'ほかの節の呼び方は見ない' "$d.next"
rm -rf "$d.next"

# 節の見出しが消えたら、見逃さずに落ちる。
cp -R "$d" "$d.next"
sed -i.bak 's/^## コンフリクトの状態の確認$/## 別の見出し/' "$d.next/$merge" && rm -f "$d.next/$merge.bak"
expect_fail '節の見出しがない' "$d.next" "節がない、または複数ある: $merge"
rm -rf "$d.next"
echo 'PASS human-stop: 語を置くと場面と場所を出して落ち、見ない行と許す語のある行と否定は通り、節の見出しが消えても落ちる'
