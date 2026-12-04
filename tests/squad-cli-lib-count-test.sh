#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/common/monitor/squad-cli-lib"

# 文書直下の葉を確認する。見張りの判定への接続は別のフェーズで行う。
python3 -I -c "$SQUAD_CLI_COMMENT_LEAF_PY"$'\n'"$(cat <<'PY'
def check(label, body, expected):
    actual = leaf_line_kinds(split_comment_lines(body))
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
PY
)"
