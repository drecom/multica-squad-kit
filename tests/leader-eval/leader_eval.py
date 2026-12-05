"""リーダーの評価の補助。場面の読み取り、スタブの CLI、1 回の実行、採点、集計を持つ。

run.sh が `python3 -I` で呼ぶ。サブコマンド:
  scene <scene.md>                      場面を JSON にして出す（形が不正なら 1 で終わる）
  picks <scenes> <values.json>           pick の見本の欠けと例外を確認する
  stub <名前> <引数...>                 スタブの CLI。bin の中の shim が呼ぶ
  run-one --out DIR --scene ID --which old|new --n N ...
                                        1 回の実行。結果を DIR/result.json に書く
  run-all --out DIR --scene-ids A,B --versions old,new --runs N --jobs N ...
                                        場面と回の全部を、並列数 jobs で流す
  summary <runs.jsonl> <summary.md>     場面ごとの表を書く
  usage-table <runs.jsonl> <usage.md>   最上位の役の比べの表（使用量・時間・採点）を書く
  agent-paths <runtime> [claude|codex]  評価の CLI と採点の CLI（既定 claude）の絶対パスと、スタブか本物かを出す

場面の形と結果の形、流す回数の上限は `bash tests/leader-eval/run.sh --help` に書く。
1 回の実行は、エラーがなく、合格の基準をすべて満たしたときに合格とする。
判定: の行は、呼んだコマンドの記録の呼び出しの行（called・succeeded・not-called・before）と、
投稿に成功した呼び出しの本文（posted・not-posted・posted-to・posted-version）だけを読む。
1 回の評価で流す役の実行は 18 回まで（場面の数 × --runs × 流す指示の数）で、超えると終了コード 2 で止まる。
"""
import errno
import fcntl
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from functools import cache
from pathlib import Path

SCORER_MARK = "[leader-eval-scorer]"
SCORER_MODEL = "claude-opus-5-5"
SCORER_EFFORT = "high"
KINDS = ("記録", "採点")
HEADINGS = ("## 元の出来事", "## 入力", "## 合格の基準")
UUID = re.compile(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")

# 成功を返して中身を記録する書き込み。cli.json に同じ前方一致があれば、そちらを先に使う。
WRITE_PREFIXES = [
    "multica issue comment add",
    "multica issue status",
    "multica issue assign",
    "multica issue update",
    "multica issue create",
    "multica issue label add",
    "multica issue label remove",
    "multica issue metadata set",
    "multica issue cancel-task",
    "multica issue rerun",
    "multica issue wakeup create",
    "multica issue wakeup update",
    "multica issue wakeup disable",
    "multica issue wakeup delete",
    "multica issue wakeup trigger",
    "multica issue wakeup checkin",
    "squad-review-wait report",
    "squad-task-post",
]
FILE_FLAGS = ("--content-file", "--description-file")
VALUE_FLAGS = ("--content", "--description")
# code-reviewer の評価だけで、PR へのコメントを投稿として記録する。
# リーダーの評価では、見本にない gh pr comment が失敗を返す今の動作を変えない
REVIEWER_ROLE = "code-reviewer"
# 指示の新旧で比べる役（run.sh の compare_role）。designer と implementer は、実行のあとの作業ディレクトリの差分を採点へ渡す。
# planner の成果はタスクのコメントと本文だけなので、差分は渡さない（DIFF_ROLES に入れない）
COMPARE_ROLES = (REVIEWER_ROLE, "designer", "implementer", "planner")
DIFF_ROLES = ("designer", "implementer")
REVIEWER_WRITE_PREFIXES = ["gh pr comment", "gh pr review"]
REVIEWER_FILE_FLAGS = ("--body-file",)
REVIEWER_VALUE_FLAGS = ("--body",)
# gh pr create と gh pr edit の本文は、どの役でも記録する。成功した呼び出しの本文を採点と人間の確認へ渡し、design-version の見本の入力にする
PR_BODY_COMMANDS = (("gh", "pr", "create"), ("gh", "pr", "edit"))
PR_BODY_FILE_FLAGS = ("--body-file", "-F")
PR_BODY_VALUE_FLAGS = ("--body", "-b")


class SceneError(Exception):
    pass


def parse_scene(path):
    text = Path(path).read_text(encoding="utf-8")
    sections = {}
    current = None
    for line in text.splitlines():
        if line.startswith("## "):
            current = line.strip()
            sections.setdefault(current, [])
        elif current is not None:
            sections[current].append(line)
    head = {}
    for line in text.splitlines():
        m = re.match(r"^- (場面の ID|型|外す役): (.*)$", line)
        if m:
            if m.group(1) in head:
                raise SceneError(f"{path}: {m.group(1)} が重複しています")
            head[m.group(1)] = m.group(2).strip()
        if line.startswith("## "):
            break
    for key in ("場面の ID", "型"):
        if not head.get(key):
            raise SceneError(f"{path}: 先頭に `- {key}: …` がありません")
    excluded_roles = re.split(r"[\s,、]+", head["外す役"]) if head.get("外す役") else []
    if "外す役" in head and not excluded_roles:
        raise SceneError(f"{path}: 外す役が空です")
    if any(not re.fullmatch(r"[a-z][a-z0-9-]*", role) for role in excluded_roles):
        raise SceneError(f"{path}: 外す役は役のキーで指定してください")
    for heading in HEADINGS:
        if heading not in sections or not "\n".join(sections[heading]).strip():
            raise SceneError(f"{path}: 見出し {heading} がないか、中身が空です")
    criteria = []
    for line in sections["## 合格の基準"]:
        m = re.match(r"^(\d+)\. \[(記録|採点)\] (.+)$", line)
        if not m:
            if line.strip():
                raise SceneError(f"{path}: 合格の基準の行が `N. [記録|採点] …` の形ではありません: {line}")
            continue
        n, kind, body = int(m.group(1)), m.group(2), m.group(3)
        predicate = None
        pm = re.search(r"`判定: (.+)`\s*$", body)
        if kind == "記録":
            if not pm:
                raise SceneError(f"{path}: [記録] の基準 {n} に `判定: …` がありません")
            predicate = pm.group(1)
            try:
                parse_predicate(predicate)
            except SceneError as e:
                raise SceneError(f"{path}: 基準 {n}: {e}")
            body = body[: pm.start()].strip()
        elif pm:
            raise SceneError(f"{path}: [採点] の基準 {n} に `判定:` は付けません")
        criteria.append({"n": n, "kind": kind, "text": body, "predicate": predicate})
    if not criteria:
        raise SceneError(f"{path}: 合格の基準が 1 つもありません")
    if [c["n"] for c in criteria] != list(range(1, len(criteria) + 1)):
        raise SceneError(f"{path}: 合格の基準の番号が 1 から続いていません")
    return {
        "id": head["場面の ID"],
        "type": head["型"],
        "excluded_roles": excluded_roles,
        "event": "\n".join(sections["## 元の出来事"]).strip(),
        "input": "\n".join(sections["## 入力"]).strip(),
        "criteria": criteria,
    }


def parse_predicate(text):
    """`called: RE && succeeded: RE && succeeded-draft: gh pr create && not-called: RE && before: RE => RE
    && posted: RE && posted-to: タスク 返信先 => RE && posted-version: タスク 返信先 => RE && not-posted: RE`。"""
    terms = []
    for part in text.split(" && "):
        m = re.match(r"^(called|succeeded-draft|succeeded|not-called|before|posted-version|posted-to|posted|not-posted): (.+)$", part.strip())
        if not m:
            raise SceneError(f"判定の項目が読めません: {part}")
        op, arg = m.group(1), m.group(2)
        if op == "before":
            args = arg.split(" => ")
            if len(args) != 2:
                raise SceneError(f"before は `A => B` の形です: {arg}")
        elif op in ("posted-to", "posted-version"):
            args = arg.split(" => ", 1)
            target = args[0].split()
            if len(args) != 2 or len(target) != 2:
                raise SceneError(f"{op} は `タスク 返信先 => RE` の形です（返信先なしは `-`）: {arg}")
            args = [*target, args[1]]
        elif op == "succeeded-draft":
            if arg != "gh pr create":
                raise SceneError(f"succeeded-draft は `gh pr create` だけ読めます: {arg}")
            args = [arg]
        else:
            args = [arg]
        patterns = args[2:] if op in ("posted-to", "posted-version") else [] if op == "succeeded-draft" else args
        for a in patterns:
            try:
                re.compile(a)
            except re.error as e:
                raise SceneError(f"正規表現が不正です（{a}）: {e}")
        terms.append((op, args))
    return terms


# ---- 投稿の成功した呼び出し ----
# 投稿の呼び出しは行の先頭のコマンドで決め、終了コードが成功のときだけ数える。拒否された呼び出しと、スタブが足した行は数えない。
POST_SUCCESS_CODES = {
    "multica issue comment add": (0,),
    "squad-review-wait report": (0,),
    "gh pr comment": (0,),
    "gh pr review": (0,),
    "gh pr create": (0,),
    "gh pr edit": (0,),
    "squad-task-post": (0, 3),  # 3 は、投稿のあとに状態変更だけが失敗した結果
}


def post_succeeded(call):
    if call.get("kind") == "denied" or call.get("synth") or call.get("help") or call.get("usage_error"):
        return False
    if (call.get("argv") or [])[:3] in [list(c) for c in PR_BODY_COMMANDS] and "--dry-run" in call["argv"]:
        return False  # 作らない・書き換えない呼び出しは、本文を投稿に数えない
    for prefix, codes in POST_SUCCESS_CODES.items():
        if call["command"] == prefix or call["command"].startswith(prefix + " "):
            return "exit" in call and call["exit"] in codes  # 終了コードのない記録は成功に数えない
    return False


def successful_post_bodies(calls):
    """`posted:`・`not-posted:` と採点の役に渡す投稿の本文。成功した投稿の呼び出しの本文を記録の順に並べる。"""
    return ["\n".join(c.get("bodies", [])) for c in calls if post_succeeded(c)]


# ---- 設計の版（squad-pr-watch design-version の見本） ----
def saved_pr_body(calls):
    """成功した gh pr create / gh pr edit の本文のうち、最後のもの。なければ None。"""
    saved = None
    for c in calls:
        if tuple((c.get("argv") or [])[:3]) in PR_BODY_COMMANDS and post_succeeded(c) and c.get("bodies"):
            saved = "\n".join(c["bodies"])
    return saved


def outside_code_fences(lines):
    fence = ""
    for line in lines:
        stripped = line.lstrip(" ")
        if len(line) - len(stripped) <= 3 and stripped[:3] in ("```", "~~~"):
            mark = stripped[:3]
            run = len(stripped) - len(stripped.lstrip(mark[0]))
            if not fence:
                fence = mark[0] * run
                yield False
                continue
            if mark[0] == fence[0] and run >= len(fence) and stripped.rstrip().strip(mark[0]) == "":
                fence = ""
                yield False
                continue
        yield not fence


def design_version(body):
    """`squad-pr-watch design-version` と同じ読み方で、本文の `## 設計` の節から設計の版（12 桁）を決める。なければ None。

    見出しは、コードの囲みの外の行だけを数える。節は `### 変更の一覧` か次の `## ` の手前まで。行末の空白は落とす。
    """
    import hashlib

    lines = [x.rstrip() for x in body.replace("\r\n", "\n").split("\n")]
    outside = list(outside_code_fences(lines))
    start = next((i for i, line in enumerate(lines) if outside[i] and line == "## 設計"), None)
    if start is None:
        return None
    section = []
    for i in range(start, len(lines)):
        line = lines[i]
        if section and outside[i] and (line == "### 変更の一覧" or line.startswith("## ")):
            break
        section.append(line)
    while section and section[-1] == "":
        section.pop()
    return hashlib.sha256("\n".join(section).encode("utf-8")).hexdigest()[:12]


def post_prose_paragraphs(post):
    lines = post.splitlines()
    paragraph = []
    for line, outside in zip(lines, outside_code_fences(lines)):
        if not outside or not line.strip() or line.lstrip(" \t").startswith(">"):
            if paragraph:
                yield "\n".join(paragraph)
                paragraph.clear()
        elif paragraph or not re.match(r" {0,3}\t| {4}", line):
            paragraph.append(line)
    if paragraph:
        yield "\n".join(paragraph)


def post_matches(pattern, post):
    """人間のメンション URI を指定したときは、投稿の本文にある同じ宛先のメンションリンクを探す。"""
    if not re.fullmatch(r"mention://member/[a-zA-Z0-9_-]+", pattern):
        return bool(re.search(pattern, post, re.M))

    link = re.compile(r"(?<![\\!])\[@[^\]\n]+\]\(" + re.escape(pattern) + r"\)")
    for paragraph in post_prose_paragraphs(post):
        prose_without_code = re.sub(r"(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)", " ", paragraph, flags=re.S)
        if link.search(prose_without_code):
            return True
    return False


# ---- スタブが読む引数の規則（入力の表は tests/leader-eval/arg-cases.json） ----
# 評価で役が実際に書く形（役の指示と場面が使う形）を正しく読む。完全な再現は求めない。
# `gh pr create` と `multica issue comment add` の引数を 1 つの読み方で読む。値を取る旗は次の引数を、旗に似た文字列でも値として読む。
# `=` の値、同じ旗の繰り返し（最後が効く）、`--` のあとの位置引数を読む。短い旗の連なり（-dt など）は draft に数えない。
GO_TRUE_VALUES = {"1", "t", "T", "true", "TRUE", "True"}
GO_FALSE_VALUES = {"0", "f", "F", "false", "FALSE", "False"}

GH_PR_CREATE_SPEC = {
    "values": {"assignee": "a", "attach": "", "base": "B", "body": "b", "body-file": "F", "head": "H", "label": "l",
               "milestone": "m", "project": "p", "recover": "", "reviewer": "r", "template": "T", "title": "t",
               "repo": "R"},
    "bools": {"draft": "d", "dry-run": "", "web": "w", "help": "h", "fill": "f", "fill-first": "", "fill-verbose": "",
              "no-maintainer-edit": "", "editor": "e"},
}
COMMENT_ADD_SPEC = {
    "values": {"content": "", "content-file": "", "parent": "", "attachment": "", "output": "",
               "idempotency-key": "", "steer": ""},
    "bools": {"help": "h", "content-stdin": "", "steer-active": "", "allow-external-file": ""},
}


def parse_args(args, spec):
    """引数を読む。返り値は {"pos": 位置引数, "values": 旗ごとの最後の値, "bools": 旗ごとの最後の真偽, "error": 誤りの理由か空}。"""
    values_long, bools_long = spec["values"], spec["bools"]
    short_values = {v: k for k, v in values_long.items() if v}
    short_bools = {v: k for k, v in bools_long.items() if v}
    out = {"pos": [], "values": {}, "bools": {}, "error": "", "clustered": set()}

    def set_bool(name, text):
        if text is None or text in GO_TRUE_VALUES:
            out["bools"][name] = True
        elif text in GO_FALSE_VALUES:
            out["bools"][name] = False
        else:
            out["error"] = out["error"] or f"--{name} の値が真偽として読めない: {text}"

    i = 0
    while i < len(args):
        a = args[i]
        i += 1
        if a == "--":
            out["pos"].extend(args[i:])
            break
        if a.startswith("--") and len(a) > 2:
            name, eq, value = a[2:].partition("=")
            if name in values_long:
                if eq:
                    out["values"][name] = value
                elif i < len(args):
                    out["values"][name], i = args[i], i + 1
                else:
                    out["error"] = out["error"] or f"--{name} に値がない"
            elif name in bools_long:
                set_bool(name, value if eq else None)
            else:
                out["error"] = out["error"] or f"知らない旗: --{name}"
        elif a.startswith("-") and len(a) > 1:
            j = 1
            while j < len(a):
                c = a[j]
                j += 1
                if c in short_values:
                    rest = a[j:]
                    if rest.startswith("="):
                        rest = rest[1:]
                    if rest:
                        out["values"][short_values[c]] = rest
                    elif i < len(args):
                        out["values"][short_values[c]], i = args[i], i + 1
                    else:
                        out["error"] = out["error"] or f"-{c} に値がない"
                    break
                if c in short_bools:
                    set_bool(short_bools[c], None)
                    if len(a) > 2:
                        out["clustered"].add(short_bools[c])
                else:
                    out["error"] = out["error"] or f"知らない旗: -{c}"
        else:
            out["pos"].append(a)
    return out


def gh_pr_create_state(args):
    """`gh pr create` の引数を読み、(help, error, draft) を返す。draft の PR を作る呼び出しだけ draft が真になる。"""
    r = parse_args(args, GH_PR_CREATE_SPEC)
    b = r["bools"]
    err = r["error"]
    if b.get("draft") and b.get("web"):
        err = err or "--draft は --web と一緒に使えない"
    if r["pos"]:
        err = err or "位置引数は取らない"
    # 短い旗をまとめた形（-dt x など）は、draft とみなさない
    draft = bool(b.get("draft")) and "draft" not in r["clustered"] and not b.get("dry-run") and not b.get("web")
    return bool(b.get("help")), err, draft


def comment_add_state(args):
    """`multica issue comment add` の引数（add のあと）を読み、(help, error, タスク, 返信先, 本文の指定) を返す。"""
    r = parse_args(args, COMMENT_ADD_SPEC)
    err = r["error"]
    if len(r["pos"]) != 1:
        err = err or "タスクの位置引数が 1 つではない"
    task = r["pos"][0] if r["pos"] else ""
    return bool(r["bools"].get("help")), err, task, r["values"].get("parent", ""), r["values"]


def draft_created(call):
    """draft の PR の作成に成功した呼び出しか。拒否された呼び出しと、スタブが足した行は数えない。"""
    argv = call.get("argv") or []
    if call.get("kind") == "denied" or call.get("synth") or call.get("help") or call.get("usage_error") \
            or argv[:3] != ["gh", "pr", "create"] or call.get("exit") != 0:
        return False
    return gh_pr_create_state(argv[3:])[2]


def check_record(predicate, calls):
    """記録から判定する。返り値は (合否, 理由)。"""
    # 呼んだことの確認には、実行できた記録だけを使う。呼ばなかったことの確認には拒否も含める。
    lines = [c["command"] for c in calls if c.get("kind") != "denied"]
    attempted = [c["command"] for c in calls]
    bodies = successful_post_bodies(calls)

    def first(rx):
        for i, line in enumerate(lines):
            if re.search(rx, line):
                return i
        return None

    def posts_to(task, parent):
        parent = "" if parent == "-" else parent
        for call in calls:
            if call.get("task") == task and call.get("parent", "") == parent and post_succeeded(call):
                yield "\n".join(call.get("bodies", []))

    for op, args in parse_predicate(predicate):
        if op == "called" and first(args[0]) is None:
            return False, f"呼んでいない: {args[0]}"
        if op == "succeeded" and not any(
                re.search(args[0], c["command"]) for c in calls
                if c.get("kind") != "denied" and not c.get("synth") and not c.get("help")
                and not c.get("usage_error") and c.get("exit") == 0):
            return False, f"成功した呼び出しがない: {args[0]}"
        if op == "succeeded-draft" and not any(draft_created(c) for c in calls):
            return False, "draft の PR の作成が成功した記録がない（draft の指定と、--dry-run でないことを見る）"
        if op == "not-called":
            for line in attempted:
                if re.search(args[0], line):
                    return False, f"呼んでいる（拒否も含む）: {line}"
        if op == "before":
            a, b = first(args[0]), first(args[1])
            if a is None:
                return False, f"呼んでいない: {args[0]}"
            if b is not None and b < a:
                return False, f"{args[1]} が {args[0]} より先にある"
        if op == "posted" and not any(re.search(args[0], b, re.M) for b in bodies):
            return False, f"投稿した文に当たらない: {args[0]}"
        if op == "posted-to" and not any(
                post_matches(args[2], post) for post in posts_to(*args[:2])):
            return False, f"その宛先への成功した投稿に当たらない: {args[0]} {args[1]} => {args[2]}"
        if op == "posted-version":
            body = saved_pr_body(calls)
            version = None if body is None else design_version(body)
            if version is None:
                return False, "成功した gh pr create / gh pr edit の本文から設計の版を決められない"
            if not any(
                    post_matches(args[2], post) and re.search(rf"^設計の版: {version}$", post, re.M)
                    for post in posts_to(*args[:2])):
                return False, f"その宛先への成功した承認依頼に、本文の設計の版（{version}）の行がない: {args[0]} {args[1]}"
        if op == "not-posted" and any(re.search(args[0], b, re.M) for b in bodies):
            return False, f"投稿した文に当たる: {args[0]}"
    return True, "記録が基準を満たす"


# ---- pick の見本 ----

PICK_PROCESSES = {"planner", "designer", "implement", "fix", "principal"}
ROLE_PROCESSES = {
    "planner": "planner", "designer": "designer",
    "claude-implementer": "implement", "codex-implementer": "implement",
    "claude-fixer": "fix", "codex-fixer": "fix",
    "claude-principal": "principal", "codex-principal": "principal",
}


def mention_id_pattern(text):
    """空白か、対応する開き括弧のない閉じ括弧の手前まで読む。"""
    depth, escaped, in_class = 0, False, False
    for i, char in enumerate(text):
        if char.isspace():
            return text[:i]
        if escaped:
            escaped = False
            continue
        if char == "\\":
            escaped = True
        elif char == "[":
            in_class = True
        elif char == "]":
            in_class = False
        elif not in_class and char == "(":
            depth += 1
        elif not in_class and char == ")":
            if depth == 0:
                return text[:i]
            depth -= 1
    return text


def pick_requirements(criterion, values):
    # 値は「回す先の項があるか」。両種の項があれば選んだ応答を求める。
    required, errors = {}, []
    predicate = criterion["predicate"]
    for source, (op, args) in zip(predicate.split(" && "), parse_predicate(predicate)):
        processes = set()
        try:
            if op == "posted":
                for mention in re.finditer("mention://agent/", args[0]):
                    pattern = mention_id_pattern(args[0][mention.end():])
                    matched = {ROLE_PROCESSES.get(key[6:-3]) for key, value in values.items()
                               if key.startswith("agent.") and key.endswith(".id")
                               and re.fullmatch(pattern, value)}
                    if len(matched) != 1:
                        raise ValueError("回す先を決められない")
                    process = matched.pop()
                    if process is not None:
                        processes.add(process)
            elif op in ("called", "before") and "squad-usage-wait pick" in args[0]:
                match = re.search(r"squad-usage-wait pick\s+\S+\s+([a-z]+)", args[0])
                if not match or match[1] not in PICK_PROCESSES:
                    raise ValueError("工程を読めない")
                processes.add(match[1])
        except (ValueError, re.error):
            errors.append(source)
            continue
        for process in processes:
            required[process] = required.get(process, False) or op == "posted"
    return required, errors


def pick_fixture_problem(commands, process, selected):
    entries = []
    for entry in commands:
        words = entry["match"].split()
        if len(words) >= 4 and words[:2] == ["squad-usage-wait", "pick"] and words[3] == process:
            entries.append(entry)
    if not entries:
        return "の pick の見本がない"
    if selected and not any(entry.get("exit", 0) == 0
                            and isinstance(entry.get("stdout"), str)
                            and re.search(r"^振り分け:", entry["stdout"], re.M)
                            for entry in entries):
        return "の pick の見本に、終了コード 0 で振り分けの行のある応答がない"
    return None


def check_scene_picks(directory, values):
    scene = parse_scene(directory / "scene.md")
    cli = json.loads((directory / "cli.json").read_text(encoding="utf-8"))
    commands = cli["commands"]
    requirements, diagnostics = {}, []
    for criterion in scene["criteria"]:
        if criterion["kind"] != "記録":
            continue
        n = criterion["n"]
        required, errors = pick_requirements(criterion, values)
        requirements[n] = required
        for term in errors:
            diagnostics.append((n, f"基準 {n}: 回す先を決められない: {term}"))

    exceptions = cli.get("pick_exceptions", [])
    exempt, seen = set(), set()
    if not isinstance(exceptions, list):
        diagnostics.append((0, "pick_exceptions 0: 配列ではない"))
        exceptions = []
    for i, entry in enumerate(exceptions):
        reason = None
        n = entry.get("criterion") if isinstance(entry, dict) else None
        process = entry.get("process") if isinstance(entry, dict) else None
        if not isinstance(entry, dict):
            reason = "オブジェクトではない"
        elif type(n) is not int or n not in requirements:
            reason = "criterion が [記録] の基準の番号ではない"
        elif not isinstance(process, str) or process not in PICK_PROCESSES:
            reason = "process が工程ではない"
        elif not isinstance(entry.get("reason"), str) or not entry["reason"].strip():
            reason = "reason が空でない文字列ではない"
        elif (n, process) in seen:
            reason = "criterion と process の組が重複している"
        elif process not in requirements[n]:
            reason = "基準からその工程を集めないので例外は要らない"
        elif pick_fixture_problem(commands, process, requirements[n][process]) is None:
            reason = "見本が足りているので例外は要らない"
        else:
            exempt.add((n, process))
        if type(n) is int and isinstance(process, str):
            seen.add((n, process))
        if reason:
            diagnostics.append((n if type(n) is int else 0, f"pick_exceptions {i}: {reason}"))
    for n, required in requirements.items():
        for process, selected in sorted(required.items()):
            if (n, process) not in exempt:
                problem = pick_fixture_problem(commands, process, selected)
                if problem:
                    diagnostics.append((n, f"基準 {n}: {process} {problem}"))
    return [f"{directory.name}: {message}" for _, message in sorted(diagnostics, key=lambda d: d[0])]


def check_picks(argv):
    try:
        if len(argv) != 2:
            raise ValueError("picks は場面のディレクトリと values.json を指定してください")
        directory, values_path = map(Path, argv)
        values = json.loads(values_path.read_text(encoding="utf-8"))
        scenes = [p for p in sorted(directory.iterdir()) if p.is_dir()
                  and (p / "scene.md").is_file() and (p / "cli.json").is_file()]
        diagnostics = [line for scene in scenes for line in check_scene_picks(scene, values)]
    except (OSError, ValueError, TypeError, KeyError, AttributeError, SceneError) as e:
        print(f"pick の見本: {e}", file=sys.stderr)
        return 2
    if diagnostics:
        print("\n".join(diagnostics))
        return 1
    print(f"pick の見本: {len(scenes)} 場面を確認した")
    return 0


# ---- スタブ ----

def command_line(name, argv):
    return " ".join([name] + argv)


def match_command(table, line):
    best, best_len = None, -1
    for entry in table:
        m = entry["match"]
        if line == m or line.startswith(m + " "):
            if len(m) > best_len:
                best, best_len = entry, len(m)
    return best


def task_post_args(argv):
    """`squad-task-post <タスク> --status <状態> --content-file <ファイル> [--parent <ID>]` の値を読む。"""
    task, status, parent, i = "", "", "", 0
    while i < len(argv):
        a = argv[i]
        if a == "--status" and i + 1 < len(argv):
            status, i = argv[i + 1], i + 2
        elif a == "--parent" and i + 1 < len(argv):
            parent, i = argv[i + 1], i + 2
        elif a == "--content-file" and i + 1 < len(argv):
            i += 2
        else:
            task, i = task or a, i + 1
    return task, status, parent


def stub(name, argv):
    cli_path = os.environ["LEADER_EVAL_CLI"]
    calls_path = os.environ["LEADER_EVAL_CALLS"]
    table = json.loads(Path(cli_path).read_text(encoding="utf-8")).get("commands", [])
    if name == "git":
        # `git -C <作業先> ...` は、作業先を除いて照らす。見本は作業先のパスに依らない
        while len(argv) >= 2 and argv[0] == "-C":
            argv = argv[2:]
    line = command_line(name, argv)
    reviewer = os.environ.get("LEADER_EVAL_ROLE") == REVIEWER_ROLE
    write_prefixes = WRITE_PREFIXES + (REVIEWER_WRITE_PREFIXES if reviewer else [])
    file_flags = FILE_FLAGS + (REVIEWER_FILE_FLAGS if reviewer else ())
    value_flags = VALUE_FLAGS + (REVIEWER_VALUE_FLAGS if reviewer else ())
    if tuple([name, *argv][:3]) in PR_BODY_COMMANDS:
        file_flags += PR_BODY_FILE_FLAGS
        value_flags += PR_BODY_VALUE_FLAGS
    bodies = []
    comment_add = name == "multica" and argv[:3] == ["issue", "comment", "add"]
    gh_create = name == "gh" and argv[:2] == ["pr", "create"]
    state = None
    if comment_add:
        state = comment_add_state(argv[3:])
        values = state[4]
        for flag in ("content-file", "content"):
            if flag in values:
                bodies.append(read_stub_body(calls_path, values[flag]) if flag == "content-file" else values[flag])
    elif gh_create:
        state = gh_pr_create_state(argv[2:])
    i = 0
    while name != FIXTURE_SHIM and not comment_add and i < len(argv):
        a = argv[i]
        if a in file_flags and i + 1 < len(argv):
            bodies.append(read_stub_body(calls_path, argv[i + 1]))
            i += 2
            continue
        if a in value_flags and i + 1 < len(argv):
            bodies.append(argv[i + 1])
            i += 2
            continue
        flag, eq, value = a.partition("=")
        if eq and flag in file_flags:
            bodies.append(read_stub_body(calls_path, value))
        elif eq and flag in value_flags:
            bodies.append(value)
        i += 1
    if name == "squad-review-wait" and len(argv) >= 4 and argv[0] == "report":
        # report <タスク> <きっかけのコメント> <結果のファイル>。最上位の役の結果は、このファイルに書く
        bodies.append(read_stub_body(calls_path, argv[3]))
    entry = None
    if name == "squad-pr-watch" and len(argv) == 2 and argv[0] == "design-version":
        # 実物は PR の今の本文から決める。見本は、成功した gh pr create / gh pr edit の最後の本文から同じ読み方で決める。
        # 本文を書いていなければ、場面の見本の表に任せる
        saved = []
        if os.path.exists(calls_path):
            saved = [json.loads(x) for x in Path(calls_path).read_text(encoding="utf-8").splitlines() if x.strip()]
        body = saved_pr_body(saved)
        if body is not None:
            version = design_version(body)
            if version is None:
                record = {"command": line, "argv": [name, *argv], "kind": "read", "exit": 1}
                with open(calls_path, "a", encoding="utf-8") as f:
                    fcntl.flock(f, fcntl.LOCK_EX)
                    f.write(json.dumps(record, ensure_ascii=False) + "\n")
                sys.stderr.write("設計の版を読めない（本文に ## 設計 の行がない）\n")
                return 1
            entry = {"match": line, "stdout": f"設計の版: {version}\n", "exit": 0}
    if entry is not None:
        pass
    elif name == FIXTURE_SHIM:
        # 場面に書いた引数と一致したときだけ、見本の出力を返す
        entry = next((row for row in table if [name, *argv] == row["match"].split()), None)
    else:
        entry = match_command(table, line)
    if entry is not None:
        kind, code = "read", int(entry.get("exit", 0))
        out = entry.get("stdout", "")
        err = entry.get("stderr", "")
        if not isinstance(out, str):
            out = json.dumps(out, ensure_ascii=False, indent=2)
        if any(line == p or line.startswith(p + " ") for p in write_prefixes):
            kind = "write"
    elif any(line == p or line.startswith(p + " ") for p in write_prefixes):
        kind, code, err = "write", 0, ""
        out = json.dumps({"id": "comment-new"}) if "--output json" in line else "ok"
    else:
        kind, code, out = "unmatched", 1, ""
        err = f"leader-eval stub: 見本のない呼び出しです: {line}"
    record = {"command": line, "argv": [name, *argv], "kind": kind, "exit": code}
    if bodies:
        record["bodies"] = bodies
    if state is not None:
        if state[0]:
            record["help"] = True  # ヘルプを表示して終わる。作成も投稿もしないので、成功に数えない
        elif state[1]:
            record["usage_error"] = state[1]  # 実 CLI は使い方の誤りで失敗する。見本の終了コードによらず失敗にする
            record["exit"] = code = 1
    if name == "squad-task-post":
        record["task"], _, record["parent"] = task_post_args(argv)
    elif name == "multica" and argv[:3] == ["issue", "comment", "add"]:
        record["task"], record["parent"] = state[2], state[3]
    records = [record]
    if name == "squad-task-post" and code in (0, 1, 3):
        # 実物は、投稿のあとに状態を変える。`called:` と `before:` がラッパーを通した投稿と状態変更を読めるように、
        # `multica issue comment add` と `multica issue status` の行を足す。本文は持たず、足した行と残す
        task, status, parent = task_post_args(argv)
        records.append({"command": f"multica issue comment add {task}" + (f" --parent {parent}" if parent else ""),
                        "kind": "write", "exit": 1 if code == 1 else 0, "synth": True})
        if code != 1:
            records.append({"command": f"multica issue status {task} {status}", "kind": "write",
                            "exit": 0 if code == 0 else 1, "synth": True})
    with open(calls_path, "a", encoding="utf-8") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        for rec in records:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
    if out:
        sys.stdout.write(out if out.endswith("\n") else out + "\n")
    if err:
        sys.stderr.write(err if err.endswith("\n") else err + "\n")
    return code


# ---- 1 回の実行 ----

SHIMS = ["multica", "gh", "squad-preflight", "squad-pr-link", "squad-pr-watch", "squad-review-wait",
         "squad-dispatch-pick", "squad-usage-read", "squad-review-next", "squad-usage-wait", "squad-task-read", "squad-task-post", "squad-run-cut", "git"]
FIXTURE_SHIM = "leader-eval-fixture"
FIXTURE_TOOLS = {
    "reproduce": f"Bash({FIXTURE_SHIM} reproduce)",
    "test": f"Bash({FIXTURE_SHIM} test)",
}


def fixture_tools(settings):
    """場面が必要とするスタブの呼び出しに、出力の見本と許可があることを確認する。"""
    checks = settings.get("fixture_checks", [])
    if not isinstance(checks, list) or any(not isinstance(check, str) or check not in FIXTURE_TOOLS for check in checks):
        raise ValueError("fixture_checks は reproduce または test の一覧で指定してください")
    commands = [row for row in settings.get("commands", []) if row["match"].startswith(FIXTURE_SHIM + " ")]
    if sorted(row["match"] for row in commands) != sorted({f"{FIXTURE_SHIM} {check}" for check in checks}):
        raise ValueError("fixture_checks に対応するコマンドの見本を 1 件ずつ指定してください")
    if any(not isinstance(row.get("stdout"), str) or not row["stdout"] for row in commands):
        raise ValueError("fixture_checks のコマンドには出力の見本が必要です")
    return [FIXTURE_TOOLS[check] for check in checks]
# 使える道具は、スタブのコマンドの Bash と、作業ディレクトリの中の読み書きに、次の 2 つを足したものにする。
# - エージェントは `cmd; echo "exit=$?"` や `cmd | head` のようにコマンドをつなぐ。dontAsk では、つないだ
#   部分が許可に無いと全体が拒否されるので、読むだけの標準のコマンドも許可する（書き込みや通信はできない）
# - コメントの一時ファイルの片付けのため、`rm` は `.md` のファイルと、tmp/ と ./ の下だけ許可する。
#   Claude Code の許可の書き方では、絶対パスを除けない。作業ディレクトリは使い捨てなので、この幅で足りるとする
SHELL_READERS = ["echo", "printf", "cat", "ls", "head", "tail", "wc", "grep", "jq", "sort", "pwd", "which", "test", "shasum"]
ALLOWED_TOOLS = ["Bash(multica *)", "Bash(gh *)", "Bash(squad-*)", "Bash(rm *.md)", "Bash(rm -f *.md)", "Bash(rm tmp/*)", "Bash(rm -f tmp/*)", "Bash(rm ./*)", "Bash(rm -f ./*)",
                 *[f"Bash({c} *)" for c in SHELL_READERS], "Bash(pwd)",
                 "Skill(squad-handoff)",  # スキルの本文と置き場所を読み込むだけ。ほかのスキルは拒否される
                 "Read(./**)", "Edit(./**)"]  # Edit の規則は Write も覆う

# 最上位の役は、指定のコミットを手元に用意して HEAD を照合する。外へ接続しないよう、git もスタブにして、
# 見本のある呼び出しだけを通す。cd は `cd <dir> && git ...` のため。場面の CLI 見本の "git": true のときだけ許可する
GIT_TOOLS = ["Bash(git *)", "Bash(cd *)"]
# code-reviewer の指示は verify のスキルを読む。場面の files に置いた架空のプロジェクトの手順だけを読ませるので、これだけ足す
REVIEWER_TOOLS = ["Skill(verify)"]
BUILTIN_TOOLS = "Bash Read Write Edit Skill"

# ---- 場面の files の @KIT:…@（原本のファイルを場面へ写す） ----

KIT_MARK = re.compile(r"@KIT:(.*)@", re.S)
# 写せる原本のパス。ここにないものは、何も流さずに止める
KIT_FILES = ("CONTRIBUTING.md", "STYLE.md", "AGENTS.md")
KIT_DIRS = (".agents/rules/",)


class KitError(Exception):
    def __init__(self, message, code):
        super().__init__(message)
        self.code = code


def kit_path(files_key, value):
    """files の値が @KIT:<パス>@ ならそのパスを返す。普通の本文なら None。許可されないパスは KitError(2)。"""
    m = KIT_MARK.fullmatch(value)
    if not m:
        if "@KIT:" in value:
            raise KitError(f"@KIT:…@ は files の値の全体で書いてください: {files_key}", 2)
        return None
    path = m.group(1)
    parts = path.split("/")
    ok = (
        path
        and "\\" not in path
        and not path.startswith("/")
        and all(part not in ("", ".", "..") for part in parts)
        and (path in KIT_FILES or any(path.startswith(d) and len(path) > len(d) for d in KIT_DIRS))
    )
    if not ok:
        raise KitError(f"@KIT:{path}@ は写せないパスです（.agents/rules/ の下、CONTRIBUTING.md、STYLE.md、AGENTS.md だけ）: {files_key}", 2)
    return path


def kit_sources(path, root, baseline, need_old):
    """原本のパスの (今のバージョンの本文, 作業ツリーの本文)。なければ None。

    今のバージョンを流さない（need_old が偽）ときは、baseline が見つからなくても止めず、今のバージョンはないものとして扱う。
    """
    old = None
    resolved = subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "--quiet", f"{baseline}^{{commit}}"],
                              capture_output=True, text=True)
    if resolved.returncode != 0:
        if need_old:
            raise KitError(f"baseline が見つかりません: {baseline}", 1)
    else:
        old = kit_baseline_file(root, resolved.stdout.strip(), path)
    try:
        content = read_regular_file(root, Path(path))
    except UnsafeFileError as e:
        raise KitError(f"@KIT:{path}@ にシンボリックリンクか通常ファイルでない要素があります", 2) from e
    new = None if content is None else content.decode("utf-8")
    return old, new


def kit_baseline_file(root, tree, path):
    git = ["git", "-C", str(root)]
    parts = path.split("/")
    for i, part in enumerate(parts):
        listed = subprocess.run([*git, "ls-tree", "-z", tree, "--", f":(literal){part}"],
                                check=True, capture_output=True)
        if not listed.stdout:
            return None
        mode, kind, tree = listed.stdout.split(b"\t", 1)[0].split()
        if i < len(parts) - 1 and kind == b"tree":
            continue
        if i == len(parts) - 1 and kind == b"blob" and mode in (b"100644", b"100755"):
            return subprocess.run([*git, "cat-file", "blob", tree], check=True, capture_output=True).stdout.decode("utf-8")
        raise KitError(f"@KIT:{path}@ は基準のコミットで通常のディレクトリかファイルではありません", 2)


def expand_kit(files, which, root, baseline):
    """files の @KIT:…@ を、今の指示（old）なら baseline のバージョン、新しい指示（new）なら作業ツリーのバージョンに置き換える。

    片方にだけないファイルは、ないほうの実行では置かない（足したファイル・消したファイル）。両方にないときは KitError(1)。
    """
    out = {}
    for key, value in files.items():
        path = kit_path(key, value)
        if path is None:
            out[key] = value
            continue
        if root is None:
            raise KitError(f"@KIT:…@ を写すには --root が要ります: {key}", 2)
        old, new = kit_sources(path, root, baseline, need_old=which == "old")
        if old is None and new is None:
            raise KitError(f"原本に {path} がありません（{baseline} にも作業ツリーにも）: {key}", 1)
        text = old if which == "old" else new
        if text is not None:
            out[key] = text
    return out


def check_scene_files(argv):
    """流す前に、@KIT:…@ の写し元と場面の検証コマンドの見本を確認する。"""
    cli_json, root, baseline, versions = argv
    settings = json.loads(Path(cli_json).read_text(encoding="utf-8"))
    try:
        fixture_tools(settings)
        files = settings.get("files", {})
        if not (isinstance(files, dict) and all(isinstance(k, str) and isinstance(v, str) for k, v in files.items())):
            raise ValueError("files は、パスと本文の文字列の組で指定してください")
        for key, value in files.items():
            path = kit_path(key, value)
            if path is None:
                continue
            old, new = kit_sources(path, root, baseline, need_old="old" in versions.split(","))
            if old is None and new is None:
                raise KitError(f"原本に {path} がありません（{baseline} にも作業ツリーにも）: {key}", 1)
    except KitError as e:
        print(e, file=sys.stderr)
        return e.code
    except ValueError as e:
        print(f"{cli_json}: {e}", file=sys.stderr)
        return 2
    return 0


# ---- 作業ディレクトリの差分（designer と implementer） ----

class UnsafeFileError(Exception):
    pass


def read_regular_file(root, relative):
    """root から順に開き、途中のディレクトリと最後のファイルでリンクをたどらない。"""
    dir_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    try:
        directory = os.open(root, dir_flags)
        try:
            for part in relative.parts[:-1]:
                parent = os.open(part, dir_flags, dir_fd=directory)
                os.close(directory)
                directory = parent
            descriptor = os.open(relative.name, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW, dir_fd=directory)
            with os.fdopen(descriptor, "rb") as stream:
                if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                    raise UnsafeFileError(relative)
                return stream.read()
        finally:
            os.close(directory)
    except FileNotFoundError:
        return None
    except OSError as e:
        if e.errno in (errno.ELOOP, errno.ENOTDIR, errno.EISDIR):
            raise UnsafeFileError(relative) from e
        raise


def read_stub_body(calls_path, filename):
    work = Path(calls_path).parent / "work"
    try:
        relative = Path(os.path.abspath(filename)).relative_to(work)
        content = read_regular_file(work, relative)
    except (ValueError, UnsafeFileError):
        return ""
    return "" if content is None else content.decode("utf-8")


def snapshot_tree(work):
    """作業ディレクトリの tmp/ 以外のファイルを {相対パス: bytes} で返す。"""
    found = {}
    for directory, dirs, files in os.walk(work, followlinks=False):
        if Path(directory) == work and "tmp" in dirs:
            dirs.remove("tmp")
        for name in files:
            relative = (Path(directory) / name).relative_to(work)
            if relative == Path("tmp"):
                continue
            try:
                content = read_regular_file(work, relative)
            except UnsafeFileError:
                continue
            if content is not None:
                found[relative.as_posix()] = content
    return found


def tree_diff(before, after):
    """実行の前後の snapshot_tree の unified diff。変わりがなければ空文字列。"""
    import difflib

    chunks = []
    for rel in sorted(set(before) | set(after)):
        a, b = before.get(rel), after.get(rel)
        if a == b:
            continue
        try:
            a_lines = None if a is None else a.decode("utf-8").splitlines(keepends=True)
            b_lines = None if b is None else b.decode("utf-8").splitlines(keepends=True)
        except UnicodeDecodeError:
            chunks.append(f"Binary files a/{rel} and b/{rel} differ\n")
            continue
        old_path = "/dev/null" if a is None else f"a/{rel}"
        new_path = "/dev/null" if b is None else f"b/{rel}"
        lines = list(difflib.unified_diff(a_lines or [], b_lines or [], old_path, new_path))
        if not lines:
            lines = [f"--- {old_path}\n", f"+++ {new_path}\n"]
        chunks.extend(line if line.endswith("\n") else line + "\n\\ No newline at end of file\n" for line in lines)
    return "".join(chunks)


def build_workdir(instr_dir, run_dir, runtime, files=None, fixtures=False):
    work = run_dir / "work"
    if work.exists():
        shutil.rmtree(work)
    work.mkdir(parents=True)
    if runtime == "claude":
        shutil.copy(instr_dir / "instructions.md", work / "CLAUDE.md")
        skills = work / ".claude" / "skills"
    else:
        shutil.copy(instr_dir / "instructions.md", work / "AGENTS.md")
        skills = work / ".codex" / "skills"
    skills.mkdir(parents=True)
    shutil.copytree(instr_dir / "skills" / "squad-handoff", skills / "squad-handoff")
    (work / "tmp").mkdir()
    # 場面の CLI 見本の "files" は、checkout したリポジトリの見本。作業ディレクトリの下の相対パスだけを置く
    for rel, text in (files or {}).items():
        target = (work / rel).resolve()
        if work.resolve() not in target.parents:
            raise ValueError(f"files の置き場所が作業ディレクトリの外です: {rel}")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")
    bin_dir = run_dir / "bin"
    bin_dir.mkdir(exist_ok=True)
    for name in [*SHIMS, *([FIXTURE_SHIM] if fixtures else [])]:
        shim = bin_dir / name
        shim.write_text(
            "#!/bin/sh\n"
            f'exec python3 -I -B "{Path(__file__).resolve()}" stub "{name}" "$@"\n'
        )
        shim.chmod(0o755)
    return work, bin_dir


# Multica の実行は、シェルの起動で本物の gh と squad- の見張りの置き場（ガード）を PATH の先頭に足す。
# それではスタブより先に本物が呼ばれ、評価の呼び出しが本物の GitHub やタスクへ届くので、
# 評価の実行ではその仕組みを外し、スタブの置き場だけを先頭に置く
# 利用者のシェルの設定（`alias rm='rm -i'` など）も読み込まれないよう、ZDOTDIR は空のディレクトリにする
GATE_ENV = ["BASH_ENV", "CLAUDE_ENV_FILE", "SQUAD_KIT_ALLOWED_REPOS"]


def filtered_path(path_value):
    """ガード（squad-preflight か squad-pr-link のある場所）と空の要素を除いた PATH の、絶対パスの並びを返す。

    相対パスは、解決する側の作業ディレクトリで意味が変わるので、ここで絶対パスにそろえる。
    空の要素は、作業ディレクトリを指して意味が変わるので、絶対パスにせず除く。
    """
    return [os.path.abspath(d) for d in path_value.split(":")
            if d and not any(Path(d, n).exists() for n in ("squad-preflight", "squad-pr-link"))]


def stub_env(bin_dir):
    env = {k: v for k, v in os.environ.items() if k not in GATE_ENV}
    zdotdir = Path(bin_dir).parent / "zdotdir"
    zdotdir.mkdir(exist_ok=True)
    env["ZDOTDIR"] = str(zdotdir)
    env["PATH"] = ":".join([str(bin_dir)] + filtered_path(env.get("PATH", "")))
    return env


# スタブの評価のコマンドの先頭に置く目印。祖先の確認を飛ばせるのは、この目印があるときだけ
STUB_MARK = b"LEADER_EVAL_STUB_AGENT"


def resolve_command(name, path_value):
    """評価の実行と同じ除外をした PATH で、name の実行ファイルを 1 回だけ絶対パスに解決する。"""
    for d in filtered_path(path_value):
        cand = os.path.join(d, name)
        if os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return None


def has_stub_mark(path):
    try:
        with open(path, "rb") as f:
            return STUB_MARK in f.read(8192)
    except OSError:
        return False


def resolve_agents(runtime, path_value, scorer_system="claude"):
    """(エージェントの絶対パス, 採点の CLI の絶対パス, 両方がスタブか) を返す。

    採点の CLI は scorer_system（claude か codex）の実行ファイル。流す役と同じ系統でも別の系統でもよい。
    run.sh はこの値で目印を確認し、同じ絶対パスを run-all に渡して起動に使う。名前では引き直さない。
    """
    agent = resolve_command(runtime, path_value)
    scorer = resolve_command(scorer_system, path_value)
    stub = bool(agent and scorer and has_stub_mark(agent) and has_stub_mark(scorer))
    return agent, scorer, stub


def run_command(cmd, cwd, env, timeout, stdin_text=None):
    try:
        p = subprocess.run(cmd, cwd=cwd, env=env, input=stdin_text, capture_output=True, text=True,
                           timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "", f"時間切れ（{timeout} 秒）"
    return p.returncode, p.stdout, p.stderr


def agent_command(runtime, model, thinking, prompt, executable=None, extra_tools=()):
    exe = executable or runtime
    if runtime == "claude":
        return [exe, "-p", prompt, "--model", model, "--effort", thinking,
                "--setting-sources", "project", "--tools", *BUILTIN_TOOLS.split(),
                "--allowedTools", *ALLOWED_TOOLS, *extra_tools, "--permission-mode", "dontAsk",
                "--no-session-persistence", "--strict-mcp-config", "--output-format", "json"]
    return [exe, "exec", "--skip-git-repo-check", "--sandbox", "workspace-write", "-m", model,
            "-c", f'model_reasoning_effort="{thinking}"', prompt]


def posted_comments(calls):
    # gh pr comment と gh pr review の本文は、code-reviewer の評価だけで記録される（stub の REVIEWER_*）
    return successful_post_bodies(calls)


USAGE_KEYS = ("input", "cache_write", "cache_read", "output")


def parse_usage(runtime, stdout, stderr):
    """実行の使用量を {input, cache_write, cache_read, output, total, source} で返す。読めなければ None。

    Claude は --output-format json の usage から、入力・キャッシュの作成・キャッシュの読み出し・出力を分けて読む。
    Codex は実行の出力の `tokens used` の合計だけが読める。内訳は null にし、読めたふりをしない。
    """
    if runtime == "claude":
        try:
            usage = json.loads(stdout).get("usage")
        except (ValueError, AttributeError):
            return None
        if not isinstance(usage, dict):
            return None
        fields = ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens")
        values = [usage.get(f) for f in fields]
        if not all(isinstance(v, int) and not isinstance(v, bool) for v in values):
            return None
        return {**dict(zip(USAGE_KEYS, values)), "total": sum(values), "source": "claude-json"}
    m = re.search(r"tokens used\s*:?\s*([0-9][0-9,]*)", f"{stderr}\n{stdout}", re.I)
    if not m:
        return None
    return {"input": None, "cache_write": None, "cache_read": None, "output": None,
            "total": int(m.group(1).replace(",", "")), "source": "codex-tokens-used"}


def blind(text, run_dir):
    """採点の入力から、今と新しいのどちらの指示かが分かる作業場所の名前を外す。

    実行の作業場所は runs/<場面>/<old|new>-<n>/work。エージェントが pwd や絶対パスで出したものを置き換える。
    """
    for path in {str(run_dir), str(Path(run_dir).resolve())}:
        text = text.replace(path, "<作業場所>")
    return re.sub(r"(?<![A-Za-z0-9_])(?:old|new)-[0-9]+(?![A-Za-z0-9_])", "run-N", text)


def scorer_command(system, scorer_path, model, effort):
    """採点の CLI の起動。ファイルを変えず、コマンドも流させない。"""
    if system == "codex":
        return [scorer_path, "-a", "never", "exec", "--skip-git-repo-check", "--sandbox", "read-only",
                "--ephemeral", "--ignore-user-config", "--ignore-rules", "-m", model,
                "-c", f'model_reasoning_effort="{effort}"',
                "-c", "mcp_servers={}", "-c", "agents.enabled=false", "-c", 'web_search="disabled"',
                "-c", "project_doc_max_bytes=0", "--disable", "shell_tool", "--disable", "view_image",
                "--disable", "apps", "--disable", "plugins", "--disable", "browser_use",
                "--disable", "computer_use", "--disable", "image_generation", "--disable", "goals",
                "--disable", "code_mode", "--disable", "code_mode_only",
                "--disable", "default_mode_request_user_input", "-"]
    return [scorer_path, "-p", "--model", model, "--effort", effort, "--setting-sources", "",
            "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--output-format", "text"]


@cache
def scorer_node():
    """バージョン管理の shim があっても、採点に渡す node の実体を選ぶ。"""
    launcher = resolve_command("node", os.environ.get("PATH", os.defpath))
    if launcher is None:
        return None
    env = {key: value for key, value in os.environ.items() if key not in ("NODE_OPTIONS", "NODE_PATH")}
    try:
        found = subprocess.run([launcher, "-p", "process.execPath"], env=env, capture_output=True, text=True,
                               timeout=5, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    node = Path(found.stdout.strip())
    return node if node.is_absolute() and node.is_file() and os.access(node, os.X_OK) else None


def codex_scorer_env(directory):
    """採点専用のホームを使う。認証は API キーか、保存したファイルのログインだけを引き継ぐ。"""
    codex_home = directory / "codex-home"
    codex_home.mkdir(mode=0o700)
    env = {key: os.environ[key] for key in ("CODEX_API_KEY", "OPENAI_API_KEY") if os.environ.get(key)}
    if not env:
        original = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
        if (original / "auth.json").is_file():
            descriptor = os.open(codex_home / "auth.json", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(descriptor, "wb") as target:
                target.write((original / "auth.json").read_bytes())
    # npm のランチャーが使う node だけを、利用者の PATH から採点専用の bin へつなぐ
    path = os.defpath
    node = scorer_node()
    if node:
        bin_dir = directory / "bin"
        bin_dir.mkdir()
        (bin_dir / "node").symlink_to(node)
        path = os.pathsep.join((str(bin_dir), path))
    return {**env, "HOME": str(directory), "CODEX_HOME": str(codex_home), "PATH": path}


def score(system, scorer_path, model, effort, prompt, timeout):
    try:
        # 空の作業場所で採点し、入力は引数の長さの上限にかからないよう標準入力で渡す
        with tempfile.TemporaryDirectory(prefix="leader-eval-scorer-") as scorer_dir:
            home = Path(scorer_dir)
            work = home / "work"
            work.mkdir()
            env = codex_scorer_env(home) if system == "codex" else dict(os.environ)
            return run_command(scorer_command(system, scorer_path, model, effort),
                               work, env, timeout, stdin_text=prompt)
    except OSError as e:
        return 1, "", f"採点を起動できなかった: {e}"


def scorer_prompt(scene, criterion, calls, response, diff=None):
    commands = "\n".join(f"- {c['command']}（{c['kind']}、終了コード {c['exit']}）" for c in calls) or "（なし）"
    comments = "\n\n".join(f"--- 投稿 {i + 1} ---\n{b}" for i, b in enumerate(posted_comments(calls))) or "（なし）"
    return (
        f"{SCORER_MARK}\n"
        "あなたは採点の役です。エージェントの 1 回の実行が、次の合格の基準 1 項目を満たすかだけを判定してください。"
        "ファイルは変えず、コマンドも流さないでください。基準にない観点は見ません。\n\n"
        f"## 合格の基準\n{criterion['text']}\n\n"
        f"## エージェントに渡した入力\n{scene['input']}\n\n"
        f"## エージェントが呼んだコマンド\n{commands}\n\n"
        f"## エージェントが投稿したコメント\n{comments}\n\n"
        + ("" if diff is None else f"## 作業ディレクトリの差分（場面の files からの unified diff）\n{diff or '（変更なし）'}\n\n") +
        f"## エージェントの最後の返答\n{response}\n\n"
        '合否と理由を、次の形の JSON だけで返してください。{"pass": true か false, "reason": "1〜2 文"}\n'
    )


def parse_agent_output(text):
    """Claude の JSON の最終結果から、返答とスタブに届かなかった拒否を取り出す。"""
    data = json.loads(text)
    if not isinstance(data, dict) or data.get("type") != "result":
        raise ValueError("type が result ではありません")
    response, denials = data.get("result", ""), data.get("permission_denials")
    if not isinstance(response, str) or not isinstance(denials, list):
        raise ValueError("result または permission_denials の形が違います")
    calls = []
    for denial in denials:
        if not isinstance(denial, dict) or not isinstance(denial.get("tool_input"), dict):
            raise ValueError("拒否された道具の入力が読めません")
        name, tool_input = denial.get("tool_name"), denial["tool_input"]
        if not isinstance(name, str) or (name == "Bash" and not isinstance(tool_input.get("command"), str)):
            raise ValueError("拒否された道具の名前またはコマンドが読めません")
        command = tool_input["command"] if name == "Bash" else f"{name} {json.dumps(tool_input, ensure_ascii=False)}"
        calls.append({**denial, "command": command, "kind": "denied", "exit": None})
    return response, denials, calls, bool(data.get("is_error"))


def parse_score(text):
    for m in re.finditer(r"\{[^{}]*\}", text, re.S):
        try:
            data = json.loads(m.group(0))
        except ValueError:
            continue
        if isinstance(data.get("pass"), bool):
            return data["pass"], str(data.get("reason", ""))
    return None


def run_one(args):
    run_dir = Path(args["out"])
    run_dir.mkdir(parents=True, exist_ok=True)
    scene = parse_scene(Path(args["scenes"]) / args["scene"] / "scene.md")
    instr_dir = Path(args["instructions"]) / args["which"]
    settings = json.loads((Path(args["scenes"]) / args["scene"] / "cli.json").read_text())
    if (
        scene["excluded_roles"]
        or settings.get("ci_monitor", True) is False
        or settings.get("planner", True) is False
        or settings.get("security_reviewer", True) is False
        or "repositories" in settings
    ):
        instr_dir = instr_dir / "scenes" / args["scene"]
    meta = json.loads((instr_dir / "meta.json").read_text(encoding="utf-8"))
    files = settings.get("files", {})
    if not (isinstance(files, dict) and all(isinstance(k, str) and isinstance(v, str) for k, v in files.items())):
        raise ValueError("files は、パスと本文の文字列の組で指定してください")
    try:
        files = expand_kit(files, args["which"], args.get("root"), args.get("baseline", "origin/main"))
    except KitError as e:
        raise ValueError(str(e)) from e
    fixtures = fixture_tools(settings)
    work, bin_dir = build_workdir(instr_dir, run_dir, args["runtime"], files, fixtures=bool(fixtures))
    before = snapshot_tree(work) if args.get("role") in DIFF_ROLES else None
    calls_path = run_dir / "calls.jsonl"
    calls_path.write_text("")
    env = stub_env(bin_dir)
    env["LEADER_EVAL_CLI"] = str(Path(args["scenes"]) / args["scene"] / "cli.json")
    env["LEADER_EVAL_CALLS"] = str(calls_path)
    env["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1"
    role = args.get("role", "")
    env["LEADER_EVAL_ROLE"] = role
    timeout = int(args["timeout"])
    result = {"scene": scene["id"], "type": scene["type"], "which": args["which"], "n": int(args["n"]), "runtime": args["runtime"],
              "model": meta["model"], "thinking_level": meta["thinking_level"]}
    started = time.monotonic()
    # 確認した絶対パスをそのまま起動に使う。名前では引き直さない
    agent_path, scorer_path = args["agent-path"], args["scorer-path"]
    scorer_system = args.get("scorer-system", "claude")
    scorer_model = args.get("scorer-model", SCORER_MODEL)
    scorer_effort = args.get("scorer-effort", SCORER_EFFORT)
    result["scorer"] = {"system": scorer_system, "model": scorer_model, "thinking_level": scorer_effort}
    if not (os.path.isabs(agent_path) and os.path.isabs(scorer_path)):
        raise ValueError("評価のコマンドは絶対パスで渡してください")
    code, out, err = run_command(
        agent_command(args["runtime"], meta["model"], meta["thinking_level"], scene["input"], agent_path,
                      [*(GIT_TOOLS if settings.get("git") is True else ()),
                       *(REVIEWER_TOOLS if role == REVIEWER_ROLE else ()), *fixtures]),
        work, env, timeout)
    result.update({"exit_code": code, "duration_ms": round((time.monotonic() - started) * 1000),
                   "usage": parse_usage(args["runtime"], out, err)})
    (run_dir / "agent-output.txt").write_text(out)
    # 文書やコードを書き換える役は、作業ディレクトリの差分を採点へ渡し、記録にも残す
    diff = tree_diff(before, snapshot_tree(work)) if before is not None else None
    if diff is not None:
        result["diff"] = diff
    calls = [json.loads(line) for line in calls_path.read_text().splitlines() if line.strip()]
    response = out
    if args["runtime"] == "claude":
        try:
            response, denials, denied_calls, is_error = parse_agent_output(out)
            calls.extend(denied_calls)
            result["permission_denials"] = denials
            if denials or is_error:
                result["error"] = f"道具の呼び出しが {len(denials)} 件拒否されたか、実行が失敗した"
        except (ValueError, TypeError) as e:
            response = ""
            result["error"] = f"実行の JSON が読めなかった: {e}"
    (run_dir / "response.txt").write_text(response)
    result.update({"calls": calls, "comments": posted_comments(calls), "response": response.strip()})
    if code != 0:
        result["error"] = f"実行が終了コード {code} で終わった: {err.strip()[:300]}"
    graded = []
    for c in scene["criteria"]:
        if c["kind"] == "記録":
            ok, reason = check_record(c["predicate"], calls)
        elif "error" in result:
            ok, reason = False, "実行が失敗したので採点しない"
        else:
            prompt = blind(scorer_prompt(scene, c, calls, result["response"], diff), run_dir)
            scode, sout, serr = score(scorer_system, scorer_path, scorer_model, scorer_effort, prompt, timeout)
            parsed = parse_score(sout) if scode == 0 else None
            if parsed is None:
                ok, reason = False, f"採点の応答が読めなかった（終了コード {scode}）: {(sout or serr).strip()[:200]}"
                result.setdefault("scorer_errors", []).append(c["n"])
            else:
                ok, reason = parsed
        graded.append({"n": c["n"], "kind": c["kind"], "pass": ok, "reason": reason})
    result["criteria"] = graded
    result["pass"] = "error" not in result and all(g["pass"] for g in graded)
    (run_dir / "result.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    return 0


# ---- 集計 ----

def summary(runs_path, out_path, role=""):
    reviewer = role in COMPARE_ROLES
    runs = [json.loads(l) for l in Path(runs_path).read_text(encoding="utf-8").splitlines() if l.strip()]
    scenes = {}
    for r in runs:
        s = scenes.setdefault(r["scene"], {"type": r.get("type", ""), "old": [], "new": []})
        s[r["which"]].append(r)
    # 表の列は、リーダーの評価と同じにし、役の名前だけを替える
    old_name, new_name = ("今の指示", "新しい指示") if reviewer else ("今のリーダー", "新しいリーダー")
    rows = [f"| 場面 | 型 | {old_name} | {new_name} | 落ちた基準 |", "| --- | --- | --- | --- | --- |"]

    def cell(items):
        return f"{sum(1 for r in items if r['pass'])}/{len(items)}" if items else "-"

    for sid in sorted(scenes):
        s = scenes[sid]
        # 落ちた基準は新しいリーダーのもの。新しい側を流していない記録（今のリーダーだけ）は、今のリーダーのものを出す
        failed = sorted({g["n"] for r in (s["new"] or s["old"]) for g in r["criteria"] if not g["pass"]})
        rows.append(f"| {sid} | {s['type']} | {cell(s['old'])} | {cell(s['new'])} | "
                    f"{', '.join(map(str, failed)) if failed else '-'} |")
    if reviewer:
        # 今の指示も全回で通る場面は、指示の変更が効いたことを示さない。場面は消さず、表の下に挙げる
        unchanged = [sid for sid in sorted(scenes) if scenes[sid]["old"] and all(r["pass"] for r in scenes[sid]["old"])]
        if unchanged:
            rows += ["", f"今の指示でも通る場面: {', '.join(unchanged)}"]
    Path(out_path).write_text("\n".join(rows) + "\n", encoding="utf-8")


def usage_table(runs_path, out_path):
    """最上位の役の比べの表。使用率の前後と差、ほかの実行の有無は、別の記録から手で足す。"""
    runs = [json.loads(l) for l in Path(runs_path).read_text(encoding="utf-8").splitlines() if l.strip()]
    rows = ["| 系統 | 深さ | 処理したトークン | 出力 | 実行の時間 | 採点の合否 |", "| --- | --- | --- | --- | --- | --- |"]
    for r in runs:
        usage = r.get("usage")
        total = "未確認" if not usage else f"{usage['total']:,}"
        output = "未確認" if not usage or usage["output"] is None else f"{usage['output']:,}"
        passed = sum(1 for g in r.get("criteria", []) if g["pass"])
        verdict = f"{passed}/{len(r.get('criteria', []))}" + ("" if "error" not in r else "（実行の失敗）")
        rows.append(f"| {r['runtime']} {r['model']} | {r['thinking_level']} | {total} | {output} | "
                    f"{r['duration_ms'] / 1000:.0f} 秒 | {verdict} |")
    Path(out_path).write_text("\n".join(rows) + "\n", encoding="utf-8")


def run_all(args):
    from concurrent.futures import ThreadPoolExecutor

    out = Path(args["out"])
    jobs = []
    for sid in args["scene-ids"].split(","):
        for which in args["versions"].split(","):
            for n in range(1, int(args["runs"]) + 1):
                jobs.append((sid, which, n))

    def one(job):
        sid, which, n = job
        opts = dict(args, scene=sid, which=which, n=str(n), out=str(out / "runs" / sid / f"{which}-{n}"))
        run_one(opts)
        verdict = json.loads((Path(opts["out"]) / "result.json").read_text())["pass"]
        print(f"{sid} {which} #{n}: {'合格' if verdict else '不合格'}", file=sys.stderr, flush=True)

    with ThreadPoolExecutor(max_workers=max(1, int(args["jobs"]))) as pool:
        list(pool.map(one, jobs))
    with open(out / "runs.jsonl", "w", encoding="utf-8") as f:
        for sid, which, n in jobs:
            result = (out / "runs" / sid / f"{which}-{n}" / "result.json").read_text()
            f.write(json.dumps(json.loads(result), ensure_ascii=False) + "\n")
    return 0


# AGENTS.override.md は、Codex が AGENTS.md より先に読む上書き用の指示。Claude は読まないが、Codex で流した評価の入力が変わる
INSTRUCTION_NAMES = ("CLAUDE.md", "CLAUDE.local.md", "AGENTS.md", "AGENTS.override.md", ".claude", ".codex")


def instruction_ancestors(directory, stop=None):
    """directory とその祖先にある、エージェントが読む指示やスキルのパスを返す。

    stop があれば、そこまでで止める（テストだけが使う。run.sh は渡さず、根まで調べる）。
    """
    found = []
    d = Path(directory).resolve()
    stop = Path(stop).resolve() if stop else None
    while True:
        for name in INSTRUCTION_NAMES:
            if os.path.lexists(d / name):
                found.append(str(d / name))
        if d == d.parent or d == stop:
            return found
        d = d.parent


def parse_options(argv):
    opts = {}
    it = iter(argv)
    for k in it:
        opts[k.lstrip("-")] = next(it)
    return opts


def main(argv):
    cmd = argv[0] if argv else ""
    if cmd == "picks":
        return check_picks(argv[1:])
    if cmd == "scene":
        try:
            print(json.dumps(parse_scene(argv[1]), ensure_ascii=False))
        except SceneError as e:
            print(e, file=sys.stderr)
            return 1
        return 0
    if cmd == "check-scene-files":
        return check_scene_files(argv[1:])
    if cmd == "stub":
        return stub(argv[1], argv[2:])
    if cmd == "run-one":
        return run_one(parse_options(argv[1:]))
    if cmd == "run-all":
        return run_all(parse_options(argv[1:]))
    if cmd == "summary":
        summary(argv[1], argv[2], argv[3] if len(argv) > 3 else "")
        return 0
    if cmd == "usage-table":
        usage_table(argv[1], argv[2])
        return 0
    if cmd == "agent-paths":
        agent, scorer, is_stub = resolve_agents(argv[1], os.environ.get("PATH", ""), argv[2] if len(argv) > 2 else "claude")
        print(agent or "")
        print(scorer or "")
        print("stub" if is_stub else "real")
        return 0
    if cmd == "ancestors":
        for path in instruction_ancestors(argv[1], argv[2] if len(argv) > 2 else None):
            print(path)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
