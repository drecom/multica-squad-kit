#!/usr/bin/env python3
import re
import subprocess
import sys
from pathlib import Path


def cp(*codes):
    return "".join(chr(code) for code in codes)


HAN = cp(0x7248)
DAN = cp(0x6BB5)
KAI = cp(0x968E)
KA = cp(0x8AB2)
DAI = cp(0x984C)
SHINKOU = cp(0x9032, 0x884C)
YAKU = cp(0x5F79)
NO = cp(0x306E)
TANTOU = cp(0x62C5, 0x5F53)
ZANRYOU = cp(0x6B8B, 0x91CF)
TASHIKAME = cp(0x78BA, 0x304B, 0x3081)
SEKISHO = cp(0x95A2, 0x6240)
SHIRUSHI = cp(0x5370)

JAPANESE = "[" + cp(0x3040) + "-" + cp(0x30FF) + cp(0x3400) + "-" + cp(0x4DBF) + cp(0x4E00) + "-" + cp(0x9FFF) + "]"
ISSUE = r"(?<![A-Za-z0-9_/.-])(?i:issue)(?![A-Za-z0-9_/.-])"
ISSUE_EXTERNAL = ("After PRs merge, move the issue to",)
ISSUE_ALLOWED = [r"`[^`\n]*`", r"https?://\S+", "GitHub " + NO + " issue", r"sub-issue"] + [
    re.escape(value) for value in ISSUE_EXTERNAL
]
DAN_ALLOWED = [
    DAN + cp(0x843D),
    cp(0x666E) + DAN,
    cp(0x4E00) + DAN,
    "(?<=[0-9] )" + DAN + "(?=" + cp(0x307E, 0x3067) + ")",
    DAN + KAI,
]
SHIRUSHI_ALLOWED = ["目" + SHIRUSHI, SHIRUSHI + "字", "矢" + SHIRUSHI]

RULES = [
    (HAN, "設計" + NO + HAN, f"「{HAN}」は「バージョン」にする"),
    (DAN + KAI, None, f"「{DAN}{KAI}」は「ステージ」か「フェーズ」にする"),
    (KA + DAI, None, f"「{KA}{DAI}」は「タスク」にする"),
    (
        SHINKOU + "(?:" + YAKU + "|" + NO + YAKU + "|" + NO + TANTOU + ")",
        None,
        "役の名前の進行は「リーダー」にする",
    ),
    ("AI ?" + NO + ZANRYOU, None, "AI の使用の上限は「使用上限」と書く"),
    (TASHIKAME, None, f"「{TASHIKAME}」は確認にする（文に合わなければ検証か照合）"),
    (SEKISHO, None, f"「{SEKISHO}」はガードにする（仕組みでなければ、確認・判定・決まり）"),
    (SHIRUSHI, "|".join(SHIRUSHI_ALLOWED), f"「{SHIRUSHI}」はマークにする"),
    (
        DAN,
        "|".join(DAN_ALLOWED),
        f"「{DAN}」は、設計の単位ならフェーズ、sub-issue の順ならステージ、処理の流れの 1 つなら手順にする",
    ),
    (
        f"{JAPANESE} *{ISSUE}|{ISSUE} *{JAPANESE}",
        "(?i:" + "|".join(ISSUE_ALLOWED) + ")",
        "Multica の `issue` は「タスク」、GitHub の `issue` は「GitHub の issue」と書く",
    ),
]

HEADING = re.compile(r"(#{1,3}) ")
PUBLISHED = re.compile(r"## v[0-9]")


def tracked_files(root):
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        check=True,
        capture_output=True,
    ).stdout
    return [root / name for name in out.decode("utf-8").split("\0") if name]


def checked_lines(path, text):
    lines = enumerate(text.splitlines(), 1)
    if path.name != "CHANGELOG.md":
        yield from lines
        return
    upcoming = former_names = False
    for number, line in lines:
        if PUBLISHED.match(line):
            return
        heading = HEADING.match(line)
        if heading:
            if len(heading[1]) <= 2:
                upcoming = line.rstrip() == "## 次のバージョン"
            former_names = upcoming and line.rstrip() == "### 前の名前と新しい名前"
        if not former_names:
            yield number, line


def check_text(path, text):
    errors = []
    for number, line in checked_lines(path, text):
        for forbidden, allowed, message in RULES:
            rest = re.sub(allowed, " ", line) if allowed else line
            if re.search(forbidden, rest):
                errors.append(f"{path}:{number}: {message}")
    return errors


def main(argv):
    if argv:
        paths = [Path(arg) for arg in argv]
    else:
        root = Path(__file__).resolve().parent.parent
        paths = tracked_files(root)
    errors = []
    for path in paths:
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
            continue
        errors += check_text(path, text)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
