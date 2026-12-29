#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/common/monitor/squad-cli-lib"

run_count_cases() {
    {
        printf '%s\n' "$SQUAD_CLI_COMMENT_LEAF_PY"
        cat
    } | python3 -I - "$@"
}

run_count_cases <<'PY'
def check(label, body, expected):
    actual = leaf_line_kinds(split_comment_lines(body))
    if actual != expected:
        raise AssertionError(f"{label}: {actual!r} != {expected!r}\n本文: {body!r}")


def check_blocks(label, body, expected, footnote=False):
    actual = block_line_kinds(split_comment_lines(body), footnote)
    if actual != expected:
        raise AssertionError(f"{label}: {actual!r} != {expected!r}\n本文: {body!r}")


marker = "前の回: R"
body = "/note\r\n前の回: R\rこ\u2028こ\u2029こ\u0085こ\n前の回: R\x00\n"
assert split_comment_lines(body) == ["/note", marker, "こ\u2028こ\u2029こ\u0085こ", marker + "\x00"]
assert split_comment_lines("") == []
assert split_comment_lines("\n") == [""]
assert split_comment_lines("a\n\n") == ["a", ""]
check("NUL を置き換えて HTML の開始を判定", "<pre\0>\n" + marker, ["paragraph"] * 2)
print("PASS count: CRLF と CR を LF にそろえ、行の番号と元の文字を保つ")

check("連続する段落", f"{marker}\n{marker} \t\n\n{marker}", ["paragraph", "paragraph", "blank", "paragraph"])
check("setext の文と下線", f"/note\n{marker}\n{marker}\n---\t\n{marker}", [
    "setext", "setext", "setext", "setext_underline", "paragraph",
])
check("水平線と ATX 見出し", f"---\n# {marker}\n- - -\n####### 文\n{marker}", [
    "thematic_break", "atx", "thematic_break", "paragraph", "paragraph",
])
check("字下げのコードは段落を遮らない", f"文\n \t{marker}\n\n\t{marker}\n\n    {marker}\n\n{marker}", [
    "paragraph", "paragraph", "blank", "indented_code", "indented_code", "indented_code", "blank", "paragraph",
])
check("タブの字下げは 4 の倍数の列まで", f"  \t```\n   \t{marker}\n{marker}", [
    "indented_code", "indented_code", "paragraph",
])
check("字下げした囲み、閉じる長さと末尾", f"文\n   ```` 試す\n{marker}\n```\n```` x\n  `````\t\n{marker}", [
    "paragraph", "fence", "fence", "fence", "fence", "fence", "paragraph",
])
check("閉じない囲み", f"~~~\n{marker}\n```\n~~~\t末尾", ["unclosed_fence"] * 4)
check("バッククォートの情報文字列", f"``` a`b\n{marker}", ["paragraph"] * 2)
print("PASS count: 段落、setext、ATX、区切り線、タブ、字下げと囲みを区別する")

for start, end in [
    ("<sCrIpT>", "</TeXtArEa>"),
    ("<!--", "-->"),
    ("<?xml", "?>"),
    ("<!doctype", ">"),
    ("<![CDATA[", "]]>"),
]:
    check(f"終了記号のある HTML {start}", f"文\n  {start}\n\n{marker}\n{end} {marker}\n{marker}", [
        "paragraph", "html", "html", "html", "html", "paragraph",
    ])
check("同じ行で閉じる HTML", f"<!-- 注 -->\n{marker}", ["html", "paragraph"])
check("ブロックのタグは段落を遮る", f"文\n<search/>\n{marker}\n</search>\n \t\n{marker}", [
    "paragraph", "html", "html", "html", "blank", "paragraph",
])
check("完全なタグは空行まで、段落は遮らない", f'文\n<x a="b">\n{marker}\n\n<x a="b">\n{marker}\n\n{marker}', [
    "paragraph", "paragraph", "paragraph", "blank", "html", "html", "blank", "paragraph",
])
check("HTML タグと似た文字列", f"<divx> 残り\n{marker}\n\n<pre/>\n{marker}", [
    "paragraph", "paragraph", "blank", "paragraph", "paragraph",
])
print("PASS count: HTML 7 種の開始と終了、段落を遮る条件")

check("参照の定義と行をまたぐタイトル", f'[a]:\n  /u(v) "タイトル\n{marker}\n終わり"\n[b]: <>\n{marker}\n---', [
    "reference", "reference", "reference", "reference", "reference", "setext", "setext_underline",
])
check("参照の定義だけのあとに区切り線", "[a]: /u\n---", ["reference", "thematic_break"])
check("タイトルが行末まで閉じないときはリンク先で終わる", f'[a]: /u\n"タイトル\n{marker}', [
    "reference", "paragraph", "paragraph",
])
check("参照の定義は段落を遮らない", f"文\n[a]: /u\n{marker}", ["paragraph"] * 3)
check("タイトルの行に続く余分な文字", f'[a]: /u "タイトル" 残り\n{marker}', ["paragraph"] * 2)
print("PASS count: 段落先頭の参照の定義を、リンク先とタイトルの行まで区別する")
quote, item, note = "引用", "項目", "脚注"
para = (None, "paragraph")
blank = (None, "blank")
check_blocks("怠惰な続きは項目と引用の中", f"- a\n{marker}\n\n> a\n{marker}", [
    (item, "paragraph"), (item, "paragraph"), blank, (quote, "paragraph"), (quote, "paragraph"),
])
check_blocks("空行で入れ物が閉じる", f"- a\n\n{marker}\n\n> a\n\n{marker}", [
    (item, "paragraph"), blank, para, blank, (quote, "paragraph"), blank, para,
])
check_blocks("入れ子の項目は空行のあとの列 0 で閉じる", f"- a\n  - b\n\n{marker}", [
    (item, "paragraph"), (item, "paragraph"), blank, para,
])
check_blocks("入れ子の項目の怠惰な続き", f"- a\n  - b\n{marker}\n\n{marker}", [
    (item, "paragraph"), (item, "paragraph"), (item, "paragraph"), blank, para,
])
check_blocks("入れ物の外の列 0 の行は数える", f"> a\n\n{marker}\n- a\n\n{marker}", [
    (quote, "paragraph"), blank, para, (item, "paragraph"), blank, para,
])
check_blocks("引用の中の項目と、項目の中の引用", f"> - a\n> {marker}\n{marker}\n\n- > a\n{marker}\n\n{marker}", [
    (quote, "paragraph"), (quote, "paragraph"), (quote, "paragraph"), blank,
    (item, "paragraph"), (item, "paragraph"), blank, para,
])
check_blocks("引用の中の setext は引用の理由、引用の外の下線は区切り線", f"> a\n> ---\n{marker}\n\n> a\n---\n{marker}", [
    (quote, "setext"), (quote, "setext_underline"), para, blank, (quote, "paragraph"), (None, "thematic_break"), para,
])
check_blocks("空の項目と空行", f"-\n\n{marker}\n\n-\n  {marker}\n\n{marker}", [
    blank, blank, para, blank, blank, (item, "paragraph"), blank, para,
])
check_blocks("項目の中の字下げのコードのあとの列 0 は外の行", f"- a\n\n      {marker}\n{marker}", [
    (item, "paragraph"), blank, (item, "indented_code"), para,
])
print("PASS count: 引用と項目、怠惰な続き、入れ子、空行での閉じ方")

check_blocks("引用の中の囲みは外の行で閉じ、閉じない理由を残す", f"> ```\n{marker}\n\n> ```\n> {marker}\n> ```\n{marker}", [
    (quote, "unclosed_fence"), para, blank, (quote, "fence"), (quote, "fence"), (quote, "fence"), para,
])
check_blocks("項目の中の囲みは空行をまたぎ、字下げで続く", f"- ```\n  {marker}\n\n  x\n  ```\n{marker}", [
    (item, "fence"), (item, "fence"), (item, "fence"), (item, "fence"), (item, "fence"), para,
])
check_blocks("引用の中の HTML は引用の空行で閉じる", f"> <div>\n> {marker}\n>\n> {marker}\n{marker}", [
    (quote, "html"), (quote, "html"), blank, (quote, "paragraph"), (quote, "paragraph"),
])
check_blocks("引用の中の参照の定義", f"> [a]: /u\n> {marker}", [(quote, "reference"), (quote, "paragraph")])
check_blocks("項目の中の区切り線のあとは外の行", f"- a\n  ***\n{marker}", [
    (item, "paragraph"), (item, "thematic_break"), para,
])
print("PASS count: 入れ物の中の囲み、HTML、参照の定義、区切り線")

check_blocks("段落を遮る項目は、空でなく 1 から始まるものだけ", f"文\n2. a\n-\n1. a\n{marker}", [
    (None, "setext"), (None, "setext"), (None, "setext_underline"), (item, "paragraph"), (item, "paragraph"),
])
check_blocks("引用の怠惰な続きは字下げが 4 以上でも段落", f"> a\n    {marker}\n{marker}", [
    (quote, "paragraph"), (quote, "paragraph"), (quote, "paragraph"),
])
check_blocks("タブの後ろの字下げ", f">\ta\n>\t\t{marker}\n\t{marker}", [
    (quote, "paragraph"), (quote, "paragraph"), (quote, "paragraph"),
])
check_blocks("記号だけの引用の行は空行", f">\n>\n{marker}", [blank, blank, para])
print("PASS count: 項目の開始が段落を遮る条件、字下げとタブ")

check_blocks("脚注を読まないときは参照の定義と段落", f"[^1]: a\n{marker}\n\n{marker}", [
    (None, "reference"), para, blank, para,
])
check_blocks("脚注を読むと怠惰な続きまで脚注の中", f"[^1]: a\n{marker}\n\n{marker}", [
    (note, "paragraph"), (note, "paragraph"), blank, para,
], footnote=True)
check_blocks("脚注の続きは 4 桁の字下げ", f"[^1]: a\n\n    b\n{marker}\n\n{marker}", [
    (note, "paragraph"), blank, (note, "paragraph"), (note, "paragraph"), blank, para,
], footnote=True)
check_blocks("脚注の中の項目の理由は外の脚注", f"[^1]: - a\n{marker}\n\n{marker}", [
    (note, "paragraph"), (note, "paragraph"), blank, para,
], footnote=True)
check_blocks("段落を遮る脚注", f"文\n[^1]: a\n\n{marker}", [para, (note, "paragraph"), blank, para], footnote=True)
print("PASS count: 脚注を読むときと読まないとき")

check("葉だけの射影は入れ物を問わない", f"> a\n- b\n\n{marker}", ["paragraph", "paragraph", "blank", "paragraph"])
for footnote in (False, True):
    for body in ["", "\n", ">", "-", "> > >", "- - -\n  - -", "[^a]:", "[^a]: > - ```\n", "```\n> a", ">\x00 a\x00"]:
        kinds = block_line_kinds(split_comment_lines(body), footnote)
        assert len(kinds) == len(split_comment_lines(body)), body
print("PASS count: どんな本文でも例外を出さず、行ごとに種類を返す")
def check_inline(label, body, expected, footnote=False):
    actual = inline_line_reasons(split_comment_lines(body), footnote)
    if actual != expected:
        raise AssertionError(f"{label}: {actual!r} != {expected!r}\n本文: {body!r}")


N = None
check_inline("行をまたぐコードのスパン", "a `b\nc` d\ne", [N, "コード", N])
check_inline("バッククォートの数が同じ連なりで閉じる", "``a ` b\nc`` d\ne", [N, "コード", N])
check_inline("数の違う連なりでは閉じず、閉じなければ文字どおり", "`a\nb``\nc", [N, N, N])
check_inline("閉じないコードは別の段落を巻き込まない", "`a\nb\n\nc `d\ne` f", [N, N, N, N, "コード"])
check_inline("バックスラッシュで逃がしたバッククォートは開かない", "\\`a\nb`\nc", [N, N, N])
check_inline("コードの中のバックスラッシュは読まない", "`a\\` b\nc`", [N, N])
check_inline("3 本の連なりの先頭を逃がすと 2 本で開く", "\\```a\nb``\nc", [N, "コード", N])
check_inline("コードの中の角括弧と山括弧は範囲を作らない", "`[a\n<b` c\nd", [N, "コード", N])
check_inline("3 行にわたるコード", "`a\nb\nc` d", [N, "コード", "コード"])
check_inline("1 行で閉じるコードは何もしない", "`a` `b`\nc", [N, N])

check_inline("行をまたぐ開きタグ", "<a href=x\nclass=y>t\nu", [N, "HTML", N])
check_inline("属性の値が引用符で行をまたぐ", "<a b=\"1\n2\">t\nu", [N, "HTML", N])
check_inline("閉じタグの `>` が行頭なら引用の開始で、タグは続かない", "x </a\n  >y\nz", [N, N, N])
check_inline("行をまたぐコメント", "x <!-- a\nb -->y\nz", [N, "HTML", N])
check_inline("コメントの特別な短い形", "x <!-->y\nz <!--->w\nv", [N, N, N])
check_inline("処理命令", "x <?a\nb?>c\nd", [N, "HTML", N])
check_inline("宣言", "x <!A b\nc>d\ne", [N, "HTML", N])
check_inline("CDATA", "x <![CDATA[a\nb]]>c\nd", [N, "HTML", N])
check_inline("閉じないコメントは文字どおり", "x <!-- a\nb\nc", [N, N, N])
check_inline("タグにならない山括弧", "<a b='\nc\n<1>\nd", [N, N, N, N])
check_inline("行をまたがない HTML は範囲を作らない", "<a b> c\nd", [N, N])
check_inline("自動リンクは範囲を作らず、中のバッククォートも読まない", "<http://a`b>\nc` d\ne", [N, N, N])
check_inline("自動リンクの中に似た形があっても HTML ではない", "<http://a\nb>\nc", [N, N, N])
check_inline("メールの自動リンク", "<a@b.c> `d\ne` f", [N, "コード"])

check_inline("リンクのタイトルが行をまたぐ", "[a](/u \"b\nc\")\nd", [N, "リンクのタイトル", N])
check_inline("単引用符のタイトル", "[a](/u 'b\nc')\nd", [N, "リンクのタイトル", N])
check_inline("括弧のタイトル", "[a](/u (b\nc))\nd", [N, "リンクのタイトル", N])
check_inline("画像のタイトル", "![a](/u \"b\nc\")\nd", [N, "リンクのタイトル", N])
check_inline("タイトルの前に改行があってもよい", "[a](/u\n\"b\nc\")\nd", [N, N, "リンクのタイトル", N])
check_inline("タイトルの中の逃がした引用符", "[a](/u \"b\\\"\nc\")\nd", [N, "リンクのタイトル", N])
check_inline("山括弧のリンク先", "[a](<u v> \"b\nc\")\nd", [N, "リンクのタイトル", N])
check_inline("タイトルのあとに閉じ括弧がなければリンクではない", "[a](/u \"b\nc\" x)\nd", [N, N, N])
check_inline("リンク先だけのリンクはタイトルを持たない", "[a](/u\nb)\nc", [N, N, N])
check_inline("リンクの本文が行をまたいでもタイトルでなければ範囲ではない", "[a\nb](/u)\nc", [N, N, N])
check_inline("参照のリンクのタイトルは読まない", "[a][b]\n[b]: /u \"x\ny\"\nz", [N, N, N, N])
check_inline("リンクの中のリンクは外側を無効にする", "[a [b](/u) c](/v \"t\nu\")\nd", [N, N, N])
check_inline("画像の中のリンクは外側の画像を無効にしない", "![a [b](/u) c](/v \"t\nu\")\nd", [N, "リンクのタイトル", N])
check_inline("リンクの本文の中のコードが先に決まる", "[a `](/u \"b\nc\")` d\ne", [N, "コード", N])
check_inline("逃がした開き括弧はリンクにならない", "\\[a](/u \"b\nc\")\nd", [N, N, N])
check_inline("逃がした感嘆符は画像にならず、リンクになる", "\\![a](/u \"b\nc\")\nd", [N, "リンクのタイトル", N])
check_inline("リンクのタイトルの中のバッククォートは読まない", "[a](/u \"`b\nc\") `d\ne` f", [N, "リンクのタイトル", "コード"])

check_inline("最も左の範囲が勝つ: コードが先", "`a <b\nc` d>\ne", [N, "コード", N])
check_inline("最も左の範囲が勝つ: HTML が先", "<a b='`\nc'> d` e\nf", [N, "HTML", N])
check_inline("タイトルはコードと HTML の外だけで探す", "`[a](/u \"b\n\")` c\nd", [N, "コード", N])

check_inline("setext の文の行", "a `b\nc`\n---\nd", [N, "コード", N, N])
check_inline("段落ごとに数える", "a `b\n\nc` d\n\ne `f\ng` h", [N, N, N, N, N, "コード"])
check_inline("引用の中の段落の続き", "> a `b\n> c` d\n> e", [N, "コード", N])
check_inline("項目の中の怠惰な続き", "- a `b\nc` d", [N, "コード"])
check_inline("囲みの中は段落ではない", "```\na `b\nc` d\n```", [N, N, N, N])
check_inline("HTML ブロックの中は段落ではない", "<div>\na `b\nc` d", [N, N, N])
check_inline("参照の定義の行は段落の文ではない", "[a]: /u \"b\nc\"\nd `e\nf` g", [N, N, N, "コード"])
check_inline("脚注の中の段落", "[^1]: a `b\n    c` d", [N, "コード"], footnote=True)
check_inline("文頭の空白は無視して先頭の文字で判定", "a `b\n  c` d", [N, "コード"])
print("PASS count: 行をまたぐコードのスパン・HTML・リンクのタイトルを、行頭ごとに区別する")

import time
for body in [
    "`" * 1 + "a\n" * 5000,
    "".join("`" * (i % 50 + 1) + " x\n" for i in range(5000)),
    "<a" + " b" * 20000,
    "<!--" + "x\n" * 20000,
    "[" * 20000 + "](" + "x\n" * 100,
    "[a](/u \"" + "b\n" * 20000,
    "<a b=\"" + "c\n" * 20000,
    "[a](" * 20000 + "\n",
    "[a](u \"b\" " * 20000,
]:
    started = time.monotonic()
    lines = split_comment_lines(body)
    assert len(inline_line_reasons(lines)) == len(lines)
    assert time.monotonic() - started < 5, body[:20]
for footnote in (False, True):
    for body in ["", "\n", "`", "``\n`", "<", "<!--", "[", "](", "[a](", "[a](/u \"", "![", "\\", ">\x00 `a\n b`", "- `a\n\n  `\n"]:
        assert len(inline_line_reasons(split_comment_lines(body), footnote)) == len(split_comment_lines(body)), body
import random
generator = random.Random(238)
for _ in range(3000):
    text = "".join(generator.choice("()()\\ \n<a>\"x") for _ in range(generator.randint(0, 24)))
    scan = DestinationScan(text)
    for start in range(len(text) + 1):
        if (start and text[start - 1] == "\\") or text.startswith("<", start):
            continue
        assert scan.end(start) == link_destination_end(text, start), (text, start)
print("PASS count: 範囲の読み取りは例外を出さず、長い本文でも線形の時間で終わる")
PY

run_count_cases <<'PY'
OK = "数える"


def verdicts(body):
    return [OK if counted else (reason or "") for counted, reason in count_lines(body)]


def check_count(label, body, expected):
    actual = verdicts(body)
    if actual != expected:
        raise AssertionError(f"{label}: {actual!r} != {expected!r}\n本文: {body!r}")


def check_groups(label, body, expected):
    actual = reading_groups(split_comment_lines(body))
    if actual != expected:
        raise AssertionError(f"{label}: {actual!r} != {expected!r}\n本文: {body!r}")


def check_plan(label, body, expected_readings):
    groups = reading_groups(split_comment_lines(body))
    actual = len(reading_plan(groups)[0])
    if actual != expected_readings:
        raise AssertionError(f"{label}: 読み方 {actual} 通り != {expected_readings}\n本文: {body!r}")


B = "修正の依頼: 1 回目\n前の回: R"
N2 = [OK, OK]

check_groups("どれにも当たらない", "a\nb", [])
check_groups("/note だけ", "/note", ["note"])
check_groups("/note と空白", "/note\ta", ["note"])
check_groups("/note の直後に文字があれば当たらない", "/notea\nb", [])
check_groups("表", "a | b", ["table"])
check_groups("脚注", "a [^1]", ["footnote"])
check_groups("数式", "a $$ b", ["math"])
check_groups("前付けは閉じる行が要る", "---\na", [])
check_groups("前付け", "---\na\n---", ["front"])
check_groups("前付けは + でも", "+++\na\n+++", ["front"])
check_groups("開きと閉じが違えば前付けではない", "---\na\n+++", [])
check_groups("1 行目が --- でなければ前付けではない", "a\n---\nb\n---", [])
check_groups("/note を除くと始まる前付け", "/note\n---\na\n---", ["note", "front"])
check_groups("/note と同じ行の --- も除いた後の最初の行", "/note ---\na\n---", ["note", "front"])
check_groups("行の区切り", "a\u2028b", ["separators"])
check_groups("U+0085 と U+2029 も行の区切り", "a\u0085b\u2029c", ["separators"])
check_groups("表の順に並ぶ", "/note\n---\n|\n$$\n[^1]\n---\n\u2028", ["note", "table", "footnote", "math", "front", "separators"])
print("PASS count: 重ねる読み方の群が当たる条件")

check_count("`/note` 1 つだけ", "/note\n" + B, ["", OK, OK])
check_count("`/note` の同じ行に依頼", "/note " + B, N2)
check_count("CR で分けても同じ", B.replace("\n", "\r"), N2)
check_count("CRLF でも同じ", B.replace("\n", "\r\n"), N2)
check_count("setext の見出しの文", "前の回: R\n---", [OK, "見出し"])
check_count("`/note` と前付けを併せた読み方", f"/note\n---\n{B}\n---\n{B}", ["", "見出し", "前付け", "前付け", "見出し", OK, OK])
check_count("前付けだけの読み方では 1 行目が --- でない", f"{B}\n---\n{B}", [OK, OK, "見出し", OK, OK])
check_count("1 行目が --- の前付け", f"---\n{B}\n---\n{B}", ["前付け", "前付け", "前付け", "見出し", OK, OK])
check_count("+++ の前付け", f"+++\n{B}\n+++\n{B}", ["前付け", "前付け", "前付け", "前付け", OK, OK])
check_count("--- と +++ は閉じられない", f"---\n{B}\n+++\n{B}", ["", OK, OK, OK, OK, OK])
check_count("/note と空白の後ろの囲み", "/note ```\nB", ["閉じない囲み", "/note の後ろの書き方"])
check_count("/note の後ろの引用", "/note > a\nB", ["引用", "/note の後ろの書き方"])
check_count("/note の同じ行の前付け", f"/note ---\n{B}\n---\nC", ["前付け", "前付け", "前付け", "見出し", OK])
print("PASS count: 読み方の表の行を、効くときと効かないときで読む")

check_count("表の中", f"a | b\n--- | ---\nB\n\n{B}", ["表", "表", "表", "", OK, OK])
check_count("表の行は縦線がなくても続く", "|a|\n|-|\nB\nC\n\nD", ["表"] * 4 + ["", OK])
check_count("表は次のブロックで終わる", "|a|\n|-|\n> q\nD", ["表", "表", "引用", "引用"])
check_count("表の見出しの前の行は段落に残す", "p\n|a|\n|-|\nB", [OK, "表", "表", "表"])
check_count("欄の数が違えば表ではない", "a | b\n:- | -- | --\nc", [OK, OK, OK])
check_count("縦線のない下線は setext", "a | b\n---\nc", [OK, "見出し", OK])
check_count("逃がした縦線は欄を分けない", "a \\| b\n- | -\nc", [OK, "項目", "項目"])
check_count("脚注の中の続き", "[^1]: c\n    D\n\nB", ["リンクの定義", "行頭の空白か書式文字", "", OK])
check_count("脚注の怠惰な続き", "[^1]: c\nB", ["リンクの定義", "脚注"])
check_count("数式のブロック", "$$\nB\n$$\nC", ["数式", "数式", "数式", OK])
check_count("閉じない数式は終わりまで", "$$\nB\nC", ["数式", "数式", "数式"])
check_count("同じ行で閉じる数式", "$$ x $$\nB", ["数式", OK])
check_count("$$ だけの行でなければ閉じない", "$$\nx $$\nB", ["数式", "数式", "数式"])
check_count("入れ物の終わりで数式も終わる", "> $$\n> x\n\nB", ["引用", "引用", "", OK])
check_count("基本の読み方が怠惰な続きにする行は引用", "> $$\n> x\nB", ["引用", "引用", "引用"])
check_count("引用の中の表は引用の理由", "> a | b\n> - | -\nB", ["引用", "引用", "引用"])
print("PASS count: 表・脚注・数式・前付けのそれぞれの中の行を数えない")

check_count("区切りの文字がある行は数えない", "B\na\u2028b\nC", [OK, "制御文字", OK])
check_count("区切りで囲みが開く", "a\u2028```\nB", ["制御文字", "閉じない囲み"])
check_count("区切りで始まる見出しは次の行へ影響しない", "a\u2028# h\nB", ["制御文字", OK])
check_count("区切りのあとの引用", "a\u2028> q\nB", ["制御文字", "引用"])
check_count("区切りだけの行", "B\n\u2029\nC", [OK, "制御文字", OK])
check_count("区切りの前のコードのスパン", "a `b\u2028\nc` d", ["制御文字", "コード"])
print("PASS count: U+2028・U+2029・U+0085 でも行に分けた読み方を重ねる")

check_count("行頭の空白", "a\n b", [OK, "行頭の空白か書式文字"])
check_count("行頭の U+00A0・U+3000・U+FEFF", "a\n\u00a0b\n\u3000c\n\ufeffd", [OK] + ["行頭の空白か書式文字"] * 3)
check_count("行頭のタブ", "a\n\tb", [OK, "行頭の空白か書式文字"])
check_count("制御文字", "a\x01\nb\x7f\nc\x00\nd\ud800", ["制御文字"] * 4)
check_count("制御文字より先に行頭の空白", "a\n \x01", [OK, "行頭の空白か書式文字"])
check_count("字下げのコード", "a\n\n    b\n\nc", [OK, "", "字下げ", "", OK])
check_count("囲み", "```\na\n```\nb", ["囲み"] * 3 + [OK])
check_count("閉じない囲み", "```\na\nb", ["閉じない囲み"] * 3)
check_count("HTML のブロック", "<div>\na\n\nb", ["HTML", "HTML", "", OK])
check_count("見出し", "# a\nb\n===\nc", ["見出し", OK, "見出し", OK])
check_count("リンクの定義", "[a]: /u\nb", ["リンクの定義", OK])
check_count("区切りの線は理由なし", "a\n\n***\nb", [OK, "", "", OK])
check_count("コード", "a `b\nc` d\ne", [OK, "コード", OK])
check_count("リンクのタイトル", "[a](/u \"b\nc\")\nd", [OK, "リンクのタイトル", OK])
check_count("空の本文", "", [])
check_count("空行だけ", "\n\n", ["", ""])
print("PASS count: 数えない行の理由を入れ物と葉の種類から決める")

check_count("引用の中の閉じない囲み", "> ```\n> a", ["引用", "引用"])
check_count("項目の中の閉じない囲み", "- a\n  ```\n  b\n\nC", ["項目", "項目", "項目", "項目", OK])
check_count("入れ子の入れ物は最も外の理由", "> - a\n>   > b\nC", ["引用", "引用", "引用"])
check_count("入れ物の外の閉じない囲み", "```\n> a", ["閉じない囲み", "閉じない囲み"])
check_count("囲みのまま入れ物が終わる", "> ```\n> a\n\nB", ["引用", "引用", "", OK])
assert block_line_kinds(split_comment_lines("> ```\n> a"), False) == [("引用", "unclosed_fence")] * 2
print("PASS count: 入れ物の中の閉じない囲みは、最も外の入れ物の理由にする")

check_count("1 基本の読み方で数えなければ、その理由", "- a\nB\n|", ["項目", "項目", "項目"])
check_count("2 群 1 つの読み方は表の上の群から", "x | y\n--|--\n[^1]: a\nrow", ["表", "表", "表", "表"])
check_count("2 脚注だけなら脚注", "x\n[^1]: a\nrow", [OK, "脚注", "脚注"])
check_count("3 群 2 つの読み方の理由", f"/note\n---\n{B}\n---\n{B}", ["", "見出し", "前付け", "前付け", "見出し", OK, OK])
check_count("/note の群だけで分かれる行は /note の後ろの書き方", "/note > a\nB\nC", ["引用", "/note の後ろの書き方", "/note の後ろの書き方"])
print("PASS count: 数えない理由を決まった順で 1 つ選ぶ")

SPREAD = f"/note\n{B}\n\na | b\n--- | ---\n\n{B}\n\n[^1]: c\n\n$$\nx\n$$"
check_groups("k = 4", SPREAD, ["note", "table", "footnote", "math"])
check_count("k が 4 以上は最初に分かれる行から後を数えない", SPREAD, ["", OK, OK, "", "表", "表", "", "拡張の重なり", "拡張の重なり", "", "リンクの定義", "", "数式", "数式", "数式"])
check_count("本文の終わりまで続く", SPREAD + "\n\nC", ["", OK, OK, "", "表", "表", "", "拡張の重なり", "拡張の重なり", "", "リンクの定義", "", "数式", "数式", "数式", "", "拡張の重なり"])
check_count("分かれる前の行は数える", "a\nB\n|\n$$\n[^1]\n\u2028\nC", [OK, OK, OK, "数式", "数式", "制御文字", "数式"])
check_count("分かれる行がなければ何も止めない", "a\nB\n|\nC\nx $$ [^1] \u2028", [OK, OK, OK, OK, "制御文字"])
check_count("最も早く分かれる群が決める", "B\n\n[^1]: x\n\n$$\nx\n$$\n\u2028\n|\nC", [OK, "", "リンクの定義", "", "数式", "数式", "数式", "制御文字", "拡張の重なり", "拡張の重なり"])
check_count("/note の後ろの囲みで除いた読み方が分かれる", "/note ```\nB\n|\n$$\n[^1]\n---", ["閉じない囲み"] + ["/note の後ろの書き方"] * 4 + ["見出し"])
check_count("1 行目の前付けと k が 4 以上は、基本の読み方の理由を先にする", "---\nB\n---\nC\n|\n$$\n[^1]\n\u2028", ["前付け", "前付け", "見出し", "拡張の重なり", "拡張の重なり", "数式", "数式", "制御文字"])
check_plan("k = 0", "a", 1)
check_plan("k = 1", "/note", 2)
check_plan("k = 3 は 8 通り", "/note\n|\n$$", 8)
check_plan("k = 4 で /note があれば 2 つの基本と各 3 群で 8 通り", "/note\n|\n$$\n[^1]", 8)
check_plan("k = 4 で /note がなければ基本と 4 群で 5 通り", "|\n$$\n[^1]\n\u2028", 5)
check_plan("k = 5 で /note がなければ 6 通り", "---\n|\n$$\n[^1]\n---\n\u2028", 6)
check_plan("k = 6 は多くて 12 通り", "/note\n---\n|\n$$\n[^1]\n---\n\u2028", 12)
print("PASS count: k が 4 以上では組み合わせを解析せず、最初に分かれる行より後を拡張の重なりで数えない")

check_count("除いた読み方の 1 行目は固定の行の頭にできる", "/note 前の回: R", [OK])
check_count("1 行目の制御文字", "/note \x01a", ["制御文字"])
check_count("1 行目の /note の後ろの空白", "/note \u3000a", ["行頭の空白か書式文字"])
check_count("1 行目が /note だけなら行はあっても数えない", "/note\nB", ["", OK])
print("PASS count: /note の群の 1 行目は、除いた読み方だけで判定する")

import random
import time
generator = random.Random(15)
pieces = ["/note", "/note ", "---", "+++", "|", "a | b", "--- | ---", "$$", "[^1]: x", "> ", "- ", "    ", "\t", "```", "~~~", "<div>", "<!--", "`", "\u2028", "\u0085", "B", "修正の依頼: 1 回目", "\x00", "\ud800", "\u3000", "[a](/u \"", "\"", ")", "#", "=", "[x]: y", "1. "]
for _ in range(3000):
    body = "\n".join("".join(generator.choice(pieces) for _ in range(generator.randint(0, 4))) for _ in range(generator.randint(1, 9)))
    result = count_lines(body)
    assert len(result) == len(split_comment_lines(body)), body
    assert all(reason is None for counted, reason in result if counted), body
    groups = reading_groups(split_comment_lines(body))
    assert len(reading_plan(groups)[0]) <= (8 if len(groups) <= 3 else 12), body
for body in ["", "\n", "/note", "/note ", "---", "---\n---", "|", "$$", "[^1]:", "\u2028", "/note\n---\n---", "\x00", "\ud800"]:
    assert len(count_lines(body)) == len(split_comment_lines(body)), body
for body in [
    "/note\n" + "a | b\n--|--\n$$\n[^1]: x\n---\n\u2028\n" * 3000,
    "B\n" * 20000 + "|\n$$\n\u2028\n[^1]: x\n---",
    "|\n" * 20000 + "$$\n",
    "- a\n" * 20000 + "\u2028",
]:
    started = time.monotonic()
    lines = split_comment_lines(body)
    assert len(count_lines(body)) == len(lines)
    assert time.monotonic() - started < 20, body[:20]
print("PASS count: どんな本文でも例外を出さず、読み方は 12 通りまでで、長い本文でも終わる")
PY

run_count_cases "$root" <<'PY'
import re, sys

root = sys.argv[1]
scripts = ("squad-review-next", "squad-review-wait", "squad-pr-watch")
call = re.compile(r'(?:field|has_line|startswith)\(([^()]*)\)')
literal = re.compile(r'["\']([^"\'\s:$\\{}<>/]+:)')
excluded = {
    "ロール:": "squad-review-pick の出力の行で、コメントではない",
    "区切り:": "squad-run-cut の記録の行で、本文の読み方を通らない",
}
found = {}
for name in scripts:
    text = open(f"{root}/common/monitor/{name}", encoding="utf-8").read()
    for found_call in call.finditer(text):
        for head in literal.findall(found_call.group(1)):
            found.setdefault(head, set()).add(name)
required = {"フロー:", "未実行:", "マージの前の CI の待ち:", "確認したコミット:", "確認するコミット:", "修正の依頼:", "マージの依頼:", "返事の回:", "返事の待ち:"}
missing = sorted(h for h in (set(found) | required) if h not in excluded and h not in FIXED_LINE_HEADS)
assert not missing, f"固定の行の頭の一覧にない: {missing}（見つけた場所: { {h: sorted(found.get(h, [])) for h in missing} }）"
assert len(found) >= 8, f"比べる頭を拾えていない: {sorted(found)}"
for head in FIXED_LINE_HEADS:
    assert head.endswith(":") and head == head.strip(), head
print(f"PASS count: 3 つの実行ファイルが比べる行の頭 {len(found)} 個と必須の頭が、固定の行の頭の一覧に入っている")
PY

limit=$(python3 -I -c 'print("あ" * 300)')
sha=$(python3 -I -c 'print("a" * 40)')
for scope_line in "確認の範囲: 差分（${sha}..${sha}）" "確認の範囲: 差分と全体の見直し（${sha}..${sha}）" '確認の範囲: PR の全体'; do
    printf '%s\n%s' "$scope_line" "$limit" | "$root/common/monitor/squad-card" count -
done
echo 'PASS count: 確認の範囲: の行は、300 字に数えない'

issue_id() { printf '%08d-0000-4000-8000-%012d' 0 "$1"; }
separate="別タスク: [SHOP-12](mention://issue/$(issue_id 12))"
card=$("$root/common/monitor/squad-card" action '{"question": "確認", "action": "返事を書く", "reason": "依頼を読むため", "done": "返事で終わる", "replies": ["済んだ"]}')
"$root/common/monitor/squad-card" count --human "結論"$'\n'"$separate"$'\n'"$card" >/dev/null
for extra in '（2 件）' '。推奨が 2 件残る' ' 2 件' " [SHOP-13](mention://issue/$(issue_id 13))"; do
    if "$root/common/monitor/squad-card" count --human "結論"$'\n'"$separate$extra"$'\n'"$card" >/dev/null 2>&1; then
        echo "別タスク: の行の後ろに文を足せた: $extra" >&2
        exit 1
    fi
done
echo 'PASS count: 別タスク: の行はリンクだけの形を通し、後ろに件数や文を足すと count --human が断る'
