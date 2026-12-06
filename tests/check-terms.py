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

DAN_ALLOWED = re.compile(
    "|".join(
        [
            DAN + cp(0x843D),
            cp(0x666E) + DAN,
            cp(0x4E00) + DAN,
            "(?<=[0-9] )" + DAN + "(?=" + cp(0x307E, 0x3067) + ")",
        ]
    )
)
JAPANESE = "[" + cp(0x3040) + "-" + cp(0x30FF) + cp(0x3400) + "-" + cp(0x4DBF) + cp(0x4E00) + "-" + cp(0x9FFF) + "]"
JA_CHAR = re.compile(JAPANESE)
HAN_ALLOWED = re.compile("設計" + NO + HAN)
ISSUE_EXTERNAL = ("After PRs merge, move the issue to",)
ISSUE_EXCLUDED = re.compile(
    "|".join(
        [
            r"`[^`\n]*`",
            r"https?://\S+",
            "GitHub " + NO + " issue",
            r"sub-issue",
        ]
        + [re.escape(value) for value in ISSUE_EXTERNAL]
    ),
    re.IGNORECASE,
)
ISSUE = re.compile(r"(?<![A-Za-z0-9_/.-])issue(?![A-Za-z0-9_/.-])", re.IGNORECASE)

SIMPLE = [
    (HAN, f"「{HAN}」は「バージョン」にする"),
    (DAN + KAI, f"「{DAN}{KAI}」は「ステージ」か「フェーズ」にする"),
    (KA + DAI, f"「{KA}{DAI}」は「タスク」にする"),
    (
        SHINKOU + "(?:" + YAKU + "|" + NO + YAKU + "|" + NO + TANTOU + ")",
        "役の名前の進行は「リーダー」にする",
    ),
    ("AI ?" + NO + ZANRYOU, "AI の使用の上限は「使用上限」と書く"),
    (TASHIKAME, f"「{TASHIKAME}」は確認にする（文に合わなければ検証か照合）"),
    (SEKISHO, f"「{SEKISHO}」はガードにする（仕組みでなければ、確認・判定・決まり）"),
]


def tracked_files(root):
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        check=True,
        capture_output=True,
    ).stdout
    return [root / name for name in out.decode("utf-8").split("\0") if name]


def check_text(path, text):
    errors = []
    for number, line in enumerate(text.splitlines(), 1):
        plain = HAN_ALLOWED.sub("", line)
        for pattern, reason in SIMPLE:
            if re.search(pattern, plain):
                errors.append(f"{path}:{number}: {reason}")
        rest = DAN_ALLOWED.sub("", line)
        rest = rest.replace(DAN + KAI, "")
        if DAN in rest:
            errors.append(
                f"{path}:{number}: 「{DAN}」は、設計の単位ならフェーズ、sub-issue の順ならステージ、処理の流れの 1 つなら手順にする"
            )
        stripped = ISSUE_EXCLUDED.sub(" ", line)
        for match in ISSUE.finditer(stripped):
            before = stripped[: match.start()].rstrip(" ")[-1:]
            after = stripped[match.end() :].lstrip(" ")[:1]
            if (before and JA_CHAR.match(before)) or (after and JA_CHAR.match(after)):
                errors.append(
                    f"{path}:{number}: Multica の `issue` は「タスク」、GitHub の `issue` は「GitHub の issue」と書く"
                )
                break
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
