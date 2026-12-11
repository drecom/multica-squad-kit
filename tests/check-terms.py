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
MICHI = cp(0x9053)
KEITOU = cp(0x7CFB, 0x7D71)
KATA = cp(0x578B)
BUHIN = cp(0x90E8, 0x54C1)
AIZU = cp(0x5408, 0x56F3)
TEATE = cp(0x624B, 0x5F53)
FUMU_HITO = cp(0x8E0F, 0x3080, 0x4EBA)
FUNDA_HITO = cp(0x8E0F, 0x3093, 0x3060, 0x4EBA)
OKOSHI = cp(0x8D77, 0x3053, 0x3057)
TA_TE_MA = cp(0x305F, 0x3066, 0x307E)
JIKI = cp(0x6642, 0x6A5F)
ATO = cp(0x8DE1)
MADO = cp(0x7A93)
ICHIZOKU = cp(0x4E00, 0x65CF)
MEIBO = cp(0x540D, 0x7C3F)
MIHARI = cp(0x898B, 0x5F35)
NAGARE = cp(0x6D41)
SA_SHI_SU_SE_SO = cp(0x3055, 0x3057, 0x3059, 0x305B, 0x305D)
GAI = cp(0x5BB3)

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
MICHI_ALLOWED = [cp(0x5206, 0x304B, 0x308C) + MICHI, cp(0x901A, 0x308A) + MICHI, MICHI + cp(0x5177)]
KATA_ALLOWED = [
    "残すコメントの" + KATA,
    "（" + KATA + " [0-9]+[^）]*）",
    "- " + KATA + ":",
    "データ" + KATA,
    cp(0x5B9A) + KATA,
    cp(0x7D99, 0x7D9A) + KATA,
    "1 " + cp(0x56DE) + KATA,
]
ATO_ALLOWED = [cp(0x8FFD) + ATO, cp(0x75D5) + ATO]
DAI_ALLOWED = [cp(code) + DAI for code in (0x554F, 0x8A71, 0x4E3B, 0x8B70, 0x4F8B, 0x96E3)]
NAGARE_ALLOWED = ["(?<!" + cp(0x4EE5) + ")" + cp(0x4E0A) + NAGARE, cp(0x4EA4) + NAGARE]
GAI_ALLOWED = [
    cp(code) + GAI for code in (0x969C, 0x88AB, 0x4FB5, 0x6709, 0x7121, 0x640D, 0x5F0A, 0x59A8, 0x963B)
]
YAKU_ALLOWED = [YAKU + cp(0x5272), YAKU + cp(0x7ACB), YAKU + "に" + cp(0x7ACB), YAKU + cp(0x76EE)]

RULES = [
    (HAN, "設計" + NO + HAN, f"「{HAN}」は「バージョン」にする"),
    (DAN + KAI, None, f"「{DAN}{KAI}」は「ステージ」か「フェーズ」にする"),
    (KA + DAI, None, f"「{KA}{DAI}」は「タスク」にする"),
    (
        SHINKOU + "(?:" + YAKU + "|" + NO + YAKU + "|" + NO + TANTOU + ")",
        None,
        "ロールの名前の進行は「リーダー」にする",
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
    (MICHI, "|".join(MICHI_ALLOWED), f"「{MICHI}」は、仕事の進め方ならフローに、通る先なら経路にする"),
    (KEITOU, None, f"「{KEITOU}」はランタイムにする"),
    (KATA, "|".join(KATA_ALLOWED), f"「{KATA}」は、書き方なら書式にする（値の種類はデータ{KATA}）"),
    (BUHIN, None, f"「{BUHIN}」は箇所にする（コードなら関数・ファイル・モジュール）"),
    (AIZU, None, f"「{AIZU}」は兆候にする"),
    (TEATE, None, f"「{TEATE}」は対策にする"),
    (f"{FUMU_HITO}|{FUNDA_HITO}", None, f"「{FUMU_HITO}」「{FUNDA_HITO}」は影響を受ける人にする"),
    (f"{OKOSHI}(?![{TA_TE_MA}])", None, f"名詞の「{OKOSHI}」は、再開の予約か起動にする"),
    (JIKI, None, f"「{JIKI}」はタイミングにする"),
    (ATO, "|".join(ATO_ALLOWED), f"「{ATO}」は実績にする"),
    (DAI, "|".join(DAI_ALLOWED), f"「{DAI}」はタイトルにする"),
    (MADO, None, f"「{MADO}」は、上限・期間・ウィンドウ・読む範囲のどれかにする"),
    (ICHIZOKU, None, f"「{ICHIZOKU}」はグループにする"),
    (MEIBO, None, f"「{MEIBO}」はロールの一覧にする"),
    (MIHARI, None, f"「{MIHARI}」で始まる語は、監視か監視スクリプトにする"),
    (
        f"{NAGARE}[{SA_SHI_SU_SE_SO}]",
        "|".join(NAGARE_ALLOWED),
        f"コマンドを動かす意味の「{NAGARE}す」は、実行する・再実行するにする",
    ),
    (GAI, "|".join(GAI_ALLOWED), f"「{GAI}」は起きる問題にする"),
    (YAKU, "|".join(YAKU_ALLOWED), f"「{YAKU}」はロールにする"),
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
