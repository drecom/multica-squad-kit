#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/human-line.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
fixture="$root/tests/fixtures/human-line"
refs=common/skills/squad-handoff/references

cat >"$test_dir/check.py" <<'PY'
import hashlib
import os
import re
import sys

root, fixture = sys.argv[1], sys.argv[2]
errors = []


def read(base, rel):
    with open(os.path.join(base, rel), encoding="utf-8") as f:
        return f.read()


def table(name):
    rows = []
    for line in read(fixture, name).splitlines():
        rows.append([re.sub(r"\\u([0-9a-f]{4})", lambda m: chr(int(m.group(1), 16)), c) for c in line.split("\t")])
    return rows


def headings(lines):
    fence = False
    found = []
    for i, line in enumerate(lines):
        if line.startswith("```"):
            fence = not fence
        elif not fence:
            m = re.match(r"(#+) ", line)
            if m:
                found.append((i, len(m.group(1))))
    return found


def section(lines, heading):
    found = headings(lines)
    starts = [(i, d) for i, d in found if lines[i] == heading]
    if len(starts) != 1:
        return None
    first, depth = starts[0]
    end = len(lines)
    for i, d in found:
        if i > first and d <= depth:
            end = i
            break
    return "\n".join(lines[first:end]) + "\n"


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


questions = read(root, "lib/questions.sh")
m = re.search(r"^question_fields='([^']*)'", questions, re.M)
want = read(fixture, "question-order.txt").splitlines()
if m is None or [row.split("\t")[0] for row in m.group(1).split("\n")] != want:
    errors.append("セットアップの質問の名前か順が違う: lib/questions.sh の question_fields")

m = re.search(r"\{schema:(\d+),((?:[a-z_]+:\$[a-z_]+,?)+)\}", questions)
want = read(fixture, "answer-keys.txt").splitlines()
if m is None:
    errors.append("回答の JSON を作る式が見つからない: lib/questions.sh")
else:
    keys = ["schema"] + [k.split(":")[0] for k in m.group(2).split(",")]
    if m.group(1) != "1":
        errors.append("回答の JSON の schema が 1 でない: %s" % m.group(1))
    if keys != want:
        errors.append("回答の JSON のキーが違う: %s" % ",".join(keys))

lines = read(root, "skeleton/project.md").splitlines()
now = [lines[i] for i, _ in headings(lines)]
if now != read(fixture, "skeleton-headings.txt").splitlines():
    errors.append("ひな形の見出しの並びが違う: skeleton/project.md")

replacements = {}
for rid, count, new, old in table("replacements.tsv"):
    replacements.setdefault(rid, []).append((int(count), new.replace("\\n", "\n"), old.replace("\\n", "\n")))
for rid, rel, heading, want in table("sections.tsv"):
    lines = read(root, rel).splitlines()
    if heading.startswith("項目:"):
        word = heading[3:]
        text = "\n".join(l for l in lines if l.startswith("- ") and word in l) + "\n"
    else:
        text = section(lines, heading)
        if text is None:
            errors.append("セクションがない、または複数ある: %s %s" % (rel, heading))
            continue
    for count, new, old in replacements.get(rid, []):
        if text.count(new) != count:
            errors.append("許した置き換えの数が違う（%s）: %d 件のはずが %d 件: %s" % (rid, count, text.count(new), new[:30]))
        text = text.replace(new, old)
    if digest(text) != want:
        errors.append("変えない手順が変わった（%s）: %s %s" % (rid, rel, heading))

for e in errors:
    print("FAIL " + e, file=sys.stderr)
sys.exit(1 if errors else 0)
PY
check() { python3 -I "$test_dir/check.py" "$1" "$fixture"; }

check "$root"
echo 'PASS human-line: 質問の順・回答の項目・ひな形の見出し・短縮フローとマージのセクションが、許した置き換えのほかは main のままである'

copy_root() {
	local dst=$1
	mkdir -p "$dst/lib" "$dst/skeleton" "$dst/$refs" "$dst/common/agents"
	cp "$root/lib/questions.sh" "$dst/lib/"
	cp "$root/skeleton/project.md" "$dst/skeleton/"
	cp "$root/$refs/leader-request.md" "$root/$refs/leader-pr-merge.md" "$dst/$refs/"
	cp "$root/$refs/role-planner.md" "$dst/$refs/"
}
swap() {
	python3 -I - "$@" <<'PY'
import sys

path, old, new = sys.argv[1:4]
s = open(path, encoding="utf-8").read()
assert s.count(old) == 1, (path, old, s.count(old))
open(path, "w", encoding="utf-8").write(s.replace(old, new))
PY
}
expect_fail() {
	local label=$1 dir=$2 needle=$3
	if check "$dir" >"$test_dir/out" 2>"$test_dir/err"; then
		echo "FAIL human-line: 通ってしまった: $label" >&2
		exit 1
	fi
	grep -qF -- "$needle" "$test_dir/err" || { echo "FAIL human-line: 出力に「${needle}」がない: $label" >&2; cat "$test_dir/err" >&2; exit 1; }
}

d="$test_dir/base"
copy_root "$d"
run() {
	local label=$1 needle=$2
	shift 2
	cp -R "$d" "$d.next"
	"$@" "$d.next"
	expect_fail "$label" "$d.next" "$needle"
	rm -rf "$d.next"
}
q_swap() { swap "$1/lib/questions.sh" $'リポジトリ\trepositories\nメンバーの区別\tmember_key' $'メンバーの区別\tmember_key\nリポジトリ\trepositories'; }
q_drop() { swap "$1/lib/questions.sh" $'スクワッドに入れる人間\tmember_ids\n使うランタイム\truntimes' $'使うランタイム\truntimes'; }
k_add() { swap "$1/lib/questions.sh" 'excluded_roles:$excluded_roles}' 'excluded_roles:$excluded_roles,extra:$extra}'; }
k_schema() { swap "$1/lib/questions.sh" '{schema:1,' '{schema:2,'; }
k_drop() { swap "$1/lib/questions.sh" 'member_key:$member_key,' ''; }
s_head() { swap "$1/skeleton/project.md" '## 重要の基準' '## 重要な基準'; }
sw_other() { swap "$1/$refs/leader-request.md" '設計のロール、設計の確認、最上位のロールの最終レビューを飛ばす' '設計のロール、設計の確認、最上位のロールの最終レビューを飛ばさない'; }
sw_word() { swap "$1/$refs/leader-request.md" '設計のロールに設計を頼む。設計の確認から先は' '設計のロールに設計を頼む。設計の承認から先は'; }
mb_other() { swap "$1/$refs/leader-pr-merge.md" '致命的な問題（進められない）で止まる（' '致命的な問題で 2 回待つ（'; }
mb_sub() { swap "$1/$refs/leader-pr-merge.md" '### 手で書くマージの依頼の行' '### 手で書くマージの依頼の行を変える'; }
mr_other() { swap "$1/$refs/leader-pr-merge.md" '判定表に従う。' '判定表を使わずにマージを頼む。'; }
pl_other() { python3 -I - "$1/$refs/role-planner.md" <<'PY'
import sys

p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
i = [n for n, l in enumerate(lines) if l.startswith("- ") and "短縮フロー" in l][0]
lines[i] += "あ"
open(p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
PY
}
heading_gone() { swap "$1/$refs/leader-pr-merge.md" '## 規則の入れ直し' '## 別の見出し'; }

run '質問の順が入れ替わる' 'セットアップの質問の名前か順が違う' q_swap
run '質問が減る' 'セットアップの質問の名前か順が違う' q_drop
run '回答のキーが増える' '回答の JSON のキーが違う' k_add
run '回答の schema が変わる' '回答の JSON の schema が 1 でない' k_schema
run '回答のキーが減る' '回答の JSON のキーが違う' k_drop
run 'ひな形の見出しが変わる' 'ひな形の見出しの並びが違う' s_head
run '短縮フローの文が変わる' '変えない手順が変わった（short-way）' sw_other
run '短縮フローで許さない置き換えを戻す側へ変える' '許した置き換えの数が違う（short-way）' sw_word
run 'マージの前の確認の文が変わる' '変えない手順が変わった（merge-before）' mb_other
run '「マージの前の確認」の中のセクションの見出しが変わる' '変えない手順が変わった（merge-before）' mb_sub
run '規則の入れ直しの文が変わる' '変えない手順が変わった（merge-reset）' mr_other
run 'planner の短縮フローの項目が変わる' '変えない手順が変わった（planner-short-way）' pl_other
run 'セクションの見出しがない' 'セクションがない、または複数ある' heading_gone
echo 'PASS human-line: 質問・回答の項目・ひな形・短縮フロー・マージのどれかを許した置き換えのほかで変えると、場所を出して落ちる'
