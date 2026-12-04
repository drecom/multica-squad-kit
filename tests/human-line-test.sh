#!/usr/bin/env bash
# 変えない手順（セットアップの質問・回答ファイルの項目・導入先のひな形・短い道・マージ）が、今の main のままであることと、その検査が働くことを確認する。設計は docs/severity-autonomy.md の「変えない手順を確認する」。
# 配る ZIP の中でも流れるので、git を使わない。固定する値は tests/fixtures/human-line/ にある。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/human-line.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
fixture="$root/tests/fixtures/human-line"
refs=common/skills/squad-handoff/references

# 検査の本体。第 1 引数は検査する木の根、第 2 引数は固定する値の置き場。
# 節は、見出しから、次の同じ深さか浅い見出しの前まで。コードの囲みの中の行は見出しにしない。許した置き換えを戻した文の sha256 を、main の文の値と照らす。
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
        rows.append(line.split("\t"))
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


# セットアップの質問: question_order の 9 つの名前と順。
questions = read(root, "lib/questions.sh")
m = re.search(r"^question_order='([^']*)'", questions, re.M)
want = read(fixture, "question-order.txt").splitlines()
if m is None or m.group(1).split("\n") != want:
    errors.append("セットアップの質問の名前か順が違う: lib/questions.sh の question_order")

# 回答ファイルの項目: schema が 1 で、キーが 13 個のまま。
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

# 導入先のひな形: skeleton/project.md の見出しの並び。
lines = read(root, "skeleton/project.md").splitlines()
now = [lines[i] for i, _ in headings(lines)]
if now != read(fixture, "skeleton-headings.txt").splitlines():
    errors.append("ひな形の見出しの並びが違う: skeleton/project.md")

# 短い道とマージ: 許した置き換えを戻した文の sha256。
replacements = {}
for rid, count, new, old in table("replacements.tsv"):
    replacements.setdefault(rid, []).append((int(count), new, old))
for rid, rel, heading, want in table("sections.tsv"):
    lines = read(root, rel).splitlines()
    if heading.startswith("項目:"):
        word = heading[3:]
        text = "\n".join(l for l in lines if l.startswith("- ") and word in l) + "\n"
    else:
        text = section(lines, heading)
        if text is None:
            errors.append("節がない、または複数ある: %s %s" % (rel, heading))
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
echo 'PASS human-line: 質問の順・回答の項目・ひな形の見出し・短い道とマージの節が、許した置き換えのほかは main のままである'

# 検査の入力の写しを作る。
copy_root() {
	local dst=$1
	mkdir -p "$dst/lib" "$dst/skeleton" "$dst/$refs" "$dst/common/agents"
	cp "$root/lib/questions.sh" "$dst/lib/"
	cp "$root/skeleton/project.md" "$dst/skeleton/"
	cp "$root/$refs/leader-request.md" "$root/$refs/leader-pr-merge.md" "$dst/$refs/"
	cp "$root/common/agents/planner.md" "$dst/common/agents/"
}
# 写しの文字列を置き換える。置き換え前の文字列が 1 件だけあることも確認する。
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
q_swap() { swap "$1/lib/questions.sh" 'リポジトリ
メンバーの区別' 'メンバーの区別
リポジトリ'; }
q_drop() { swap "$1/lib/questions.sh" '外す役
Dependabot' 'Dependabot'; }
k_add() { swap "$1/lib/questions.sh" 'dependabot_webhook:$dependabot_webhook}' 'dependabot_webhook:$dependabot_webhook,extra:$extra}'; }
k_schema() { swap "$1/lib/questions.sh" '{schema:1,' '{schema:2,'; }
k_drop() { swap "$1/lib/questions.sh" 'member_key:$member_key,' ''; }
s_head() { swap "$1/skeleton/project.md" '## 重要の基準' '## 重要な基準'; }
sw_other() { swap "$1/$refs/leader-request.md" '設計の役、設計の確認、最上位の役の最終レビューを飛ばす' '設計の役、設計の確認、最上位の役の最終レビューを飛ばさない'; }
sw_word() { swap "$1/$refs/leader-request.md" '設計の役に設計を頼む。設計の確認から先は' '設計の役に設計を頼む。設計の承認から先は'; }
mb_other() { swap "$1/$refs/leader-pr-merge.md" '致命的な問題（進められない）で止まる。' '致命的な問題（進められない）で止まり、人間に返事を待つ。'; }
mb_sub() { swap "$1/$refs/leader-pr-merge.md" '### 手で書くマージの依頼の行' '### 手で書くマージの依頼の行を変える'; }
mr_other() { swap "$1/$refs/leader-pr-merge.md" '上の判定のとおり PR を作った役へ戻し、マージを頼まない。' '上の判定のとおり PR を作った役へ戻し、マージを頼む。'; }
pl_other() { python3 -I - "$1/common/agents/planner.md" <<'PY'
import sys

p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
i = [n for n, l in enumerate(lines) if l.startswith("- ") and "短い道" in l][0]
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
run '短い道の文が変わる' '変えない手順が変わった（short-way）' sw_other
run '短い道で許さない置き換えを戻す側へ変える' '許した置き換えの数が違う（short-way）' sw_word
run 'マージの前の確認の文が変わる' '変えない手順が変わった（merge-before）' mb_other
run 'マージの前の確認の下の節の見出しが変わる' '変えない手順が変わった（merge-before）' mb_sub
run '規則の入れ直しの文が変わる' '変えない手順が変わった（merge-reset）' mr_other
run 'planner の短い道の項目が変わる' '変えない手順が変わった（planner-short-way）' pl_other
run '節の見出しがない' '節がない、または複数ある' heading_gone
echo 'PASS human-line: 質問・回答の項目・ひな形・短い道・マージのどれかを許した置き換えのほかで変えると、場所を出して落ちる'
