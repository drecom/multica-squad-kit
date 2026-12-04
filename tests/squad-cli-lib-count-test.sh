#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/common/monitor/squad-cli-lib"

# 文書直下の葉と、引用・項目・脚注の入れ物を確認する。見張りの判定への接続は別のフェーズで行う。
python3 -I -c "$SQUAD_CLI_COMMENT_LEAF_PY"$'\n'"$(cat <<'PY'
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

check("参照の定義と行をまたぐ題", f'[a]:\n  /u(v) "題\n{marker}\n終わり"\n[b]: <>\n{marker}\n---', [
    "reference", "reference", "reference", "reference", "reference", "setext", "setext_underline",
])
check("参照の定義だけのあとに区切り線", "[a]: /u\n---", ["reference", "thematic_break"])
check("題が行末まで閉じないときはリンク先で終わる", f'[a]: /u\n"題\n{marker}', [
    "reference", "paragraph", "paragraph",
])
check("参照の定義は段落を遮らない", f"文\n[a]: /u\n{marker}", ["paragraph"] * 3)
check("題の行に続く余分な文字", f'[a]: /u "題" 残り\n{marker}', ["paragraph"] * 2)
print("PASS count: 段落先頭の参照の定義を、リンク先と題の行まで区別する")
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
PY
)"
