import json
import shutil
import sys
from pathlib import Path


LIST_KEYS = {"issues": list, "has_more": bool}
SEARCH_KEYS = {"issues": list}
ISSUE_KEYS = {"id": str, "identifier": str, "title": str, "status": str, "project_id": str, "metadata": dict,
              "created_at": str, "updated_at": str, "creator_id": str, "creator_type": str, "description": str,
              "assignee_id": (str, type(None)), "description_revision": int}
COMMENT_KEYS = {"id": str, "author_id": str, "author_type": str, "content": str, "created_at": str,
                "attachments": list}
ATTACHMENT_KEYS = {"id": str, "filename": str}
SKILL_KEYS = {"id": str, "name": str, "content": str, "files": list}
SKILL_FILE_KEYS = {"path": str, "content": str}
SQUAD_KEYS = {"id": str, "name": str, "leader_id": str}
AGENT_KEYS = {"id": str, "name": str, "archived_at": (str, type(None))}
MEMBER_KEYS = {"member_id": str, "member_type": str, "role": str}
AUTOPILOT_KEYS = {"id": str, "title": str, "project_id": str, "status": str, "assignee_type": str,
                  "assignee_id": str}
RUN_KEYS = {"id": str, "agent_id": str, "status": str, "created_at": str}


def require(value, keys, label):
    if not isinstance(value, dict):
        raise AssertionError(f"{label} が JSON のオブジェクトではありません")
    for name, kind in keys.items():
        if name in value and not isinstance(value[name], kind):
            raise AssertionError(f"{label} の {name} のデータ型が CLI の実物と違います")


def check_list(shape, body, keys):
    if not isinstance(body, list):
        raise AssertionError(f"{shape} が配列ではありません")
    for item in body:
        require(item, keys, shape)


def check(shape, body):
    if shape == "issue-get":
        require(body, ISSUE_KEYS, shape)
    elif shape == "issue-list":
        require(body, LIST_KEYS, shape)
        for issue in body["issues"]:
            require(issue, ISSUE_KEYS, shape)
    elif shape == "issue-search":
        require(body, SEARCH_KEYS, shape)
        for issue in body["issues"]:
            require(issue, ISSUE_KEYS, shape)
    elif shape == "comment-list":
        check_list(shape, body, COMMENT_KEYS)
        for comment in body:
            for attachment in comment.get("attachments", []):
                require(attachment, ATTACHMENT_KEYS, shape)
    elif shape == "comment":
        require(body, COMMENT_KEYS, shape)
    elif shape == "skill-get":
        require(body, SKILL_KEYS, shape)
        for file in body["files"]:
            require(file, SKILL_FILE_KEYS, shape)
    elif shape == "squad-get":
        require(body, SQUAD_KEYS, shape)
    elif shape == "squad-members":
        check_list(shape, body, MEMBER_KEYS)
    elif shape == "agent-get":
        require(body, AGENT_KEYS, shape)
    elif shape in ("agent-tasks", "issue-runs"):
        check_list(shape, body, RUN_KEYS)
    elif shape == "agent-list":
        check_list(shape, body, AGENT_KEYS)
    elif shape == "autopilot-list":
        require(body, {"autopilots": list, "total": int}, shape)
        check_list(shape, body["autopilots"], AUTOPILOT_KEYS)
    else:
        raise ValueError(f"unknown improve fixture shape: {shape}")


def emit(shape, body, notice=""):
    check(shape, body)
    print(json.dumps(body, ensure_ascii=False))
    if notice:
        print(notice, file=sys.stderr)


def option(args, name):
    return args[args.index(name) + 1] if name in args else None


def new_id(world):
    world["counter"] += 1
    return f"00000000-0000-4000-8000-{0xf000 + world['counter']:012x}"


def new_time(world):
    return f"2099-01-01T{world['counter'] // 3600:02d}:{world['counter'] // 60 % 60:02d}:{world['counter'] % 60:02d}Z"


def fail(message, code=1):
    print(message, file=sys.stderr)
    raise SystemExit(code)


def list_runs(world, agent, args):
    runs = world["runs"].get(agent, [])
    cursor = option(args, "--before")
    if cursor is not None:
        keys = [f"{run['created_at']}|{run['id']}" for run in runs]
        if cursor not in keys:
            fail("--before の値が一覧にありません")
        runs = runs[keys.index(cursor) + 1:]
    size = world.get("run_page", 200)
    page, more = runs[:size], len(runs) > size
    notice = f'More runs available; use --before "{page[-1]["created_at"]}|{page[-1]["id"]}" to see older runs' if more else ""
    emit("agent-tasks", page, notice)


def list_issues(world, args):
    wanted = {"project_id": option(args, "--project")}
    if "--status" in args:
        wanted["status"] = option(args, "--status")
    since, until = option(args, "--updated-since"), option(args, "--updated-until")
    if (since is None) != (until is None):
        fail("--updated-since と --updated-until は組で渡してください", 2)
    metadata = option(args, "--metadata")
    issues = []
    for issue in world["issues"].values():
        if any(issue.get(name) != value for name, value in wanted.items()):
            continue
        if metadata is not None:
            key, _, value = metadata.partition("=")
            if str(issue["metadata"].get(key)).lower() != value:
                continue
        if since is not None and not since <= issue["updated_at"] < until:
            continue
        issues.append(issue)
    issues.sort(key=lambda issue: (issue["created_at"], issue["id"]))
    size, offset = min(int(option(args, "--limit")), world.get("page_cap", 100)), int(option(args, "--offset") or 0)
    page = [{name: value for name, value in issue.items() if name != "description_revision"}
            for issue in issues[offset:offset + size]]
    emit("issue-list", {"issues": page, "has_more": offset + size < len(issues), "limit": size,
                        "offset": offset, "total": len(issues)})


def refuse(world, step):
    if step in world.get("fail", []):
        fail(f"{step} に失敗しました", 1)


def create_issue(world, args):
    refuse(world, "create")
    identifier = f"NEW-{len(world['issues']) + 1}"
    path = option(args, "--description-file")
    if path is not None and "--allow-external-file" not in args:
        fail("--allow-external-file が要ります", 2)
    description = Path(path).read_text(encoding="utf-8") if path is not None else ""
    by_agent = description.startswith(("改善のループ: 教訓の候補 ", "改善のループ: 記録 ", "改善のループ: 報告 "))
    if "--allow-duplicate" not in args and any(
            issue["title"] == option(args, "--title") and issue["project_id"] == option(args, "--project")
            and issue["status"] not in ("done", "cancelled") for issue in world["issues"].values()):
        fail("同じタイトルのタスクがあります", 1)
    issue = {"id": new_id(world), "identifier": identifier, "title": option(args, "--title"),
             "status": option(args, "--status"), "project_id": option(args, "--project"), "metadata": {},
             "created_at": new_time(world), "updated_at": new_time(world),
             "creator_id": world["caller" if by_agent else "watcher"], "creator_type": "agent" if by_agent else "member",
             "description": description, "assignee_id": option(args, "--assignee-id"), "description_revision": 0}
    world["issues"][issue["id"]] = issue
    emit("issue-get", issue)
    effect = world.get("after_create") if issue["title"].startswith("改善: ") else None
    if effect == "move":
        issue["project_id"] = world["moved_to"]
    elif effect == "lose":
        del world["issues"][issue["id"]]
    elif effect == "move-after-get":
        world.setdefault("move_after_get", {})[issue["id"]] = world["moved_to"]


def search_issues(world, args):
    word, project = args[2], option(args, "--project")
    found = [dict(issue, match_source="title") for issue in world["issues"].values()
             if issue["project_id"] == project and (word in issue["title"] or word in issue.get("description", ""))
             and ("--include-closed" in args or issue["status"] not in ("done", "cancelled"))]
    emit("issue-search", {"issues": found[:int(option(args, "--limit"))]})


def add_comment(world, args):
    issue = world["issues"].get(args[3]) or fail("タスクがありません")
    author, author_type, content, attachments = world["watcher"], "member", option(args, "--content"), []
    if "--content-file" in args:
        if "--allow-external-file" not in args:
            fail("--allow-external-file が要ります", 2)
        author, author_type = world["caller"], "agent"
        content = Path(option(args, "--content-file")).read_text(encoding="utf-8")
    if "--attachment" in args:
        path = Path(option(args, "--attachment"))
        attachment = new_id(world)
        world["attachments"][attachment] = {"name": path.name, "text": path.read_text(encoding="utf-8")}
        attachments = [{"id": attachment, "filename": path.name}]
    comment = {"id": new_id(world), "author_id": author, "author_type": author_type, "content": content,
               "created_at": new_time(world), "parent_id": None, "attachments": attachments}
    world["comments"].setdefault(issue["id"], []).append(comment)
    emit("comment", comment)


def answer(world, args):
    if args[:2] == ["squad", "get"]:
        emit("squad-get", world["squad"])
    elif args[:3] == ["squad", "member", "list"]:
        emit("squad-members", world["members"])
    elif args[:2] == ["autopilot", "list"]:
        refuse(world, "autopilot-list")
        emit("autopilot-list", {"autopilots": world["autopilots"], "total": len(world["autopilots"])})
    elif args[:2] == ["agent", "get"]:
        emit("agent-get", world["agents"].get(args[2]) or fail("エージェントがありません"))
    elif args[:2] == ["agent", "tasks"]:
        list_runs(world, args[2], args)
    elif args[:2] == ["agent", "list"]:
        if "--include-archived" not in args:
            fail("--include-archived が要ります", 2)
        emit("agent-list", list(world["agents"].values()))
    elif args[:2] == ["issue", "runs"]:
        emit("issue-runs", world["issue_runs"].get(args[2], []))
    elif args[:2] == ["issue", "list"]:
        list_issues(world, args)
    elif args[:2] == ["issue", "get"]:
        emit("issue-get", world["issues"].get(args[2]) or fail("タスクがありません"))
        if args[2] in world.get("move_after_get", {}):
            world["issues"][args[2]]["project_id"] = world["move_after_get"][args[2]]
    elif args[:2] == ["issue", "create"]:
        create_issue(world, args)
    elif args[:3] == ["issue", "metadata", "set"]:
        issue = world["issues"].get(args[3]) or fail("タスクがありません")
        refuse(world, "metadata:" + option(args, "--key"))
        value = option(args, "--value")
        issue["metadata"][option(args, "--key")] = value if option(args, "--type") == "string" else json.loads(value)
    elif args[:2] == ["issue", "assign"]:
        issue = world["issues"].get(args[2]) or fail("タスクがありません")
        refuse(world, "assign")
        if "--no-start" not in args:
            fail("--no-start が要ります", 2)
        issue["assignee_id"] = option(args, "--to-id")
    elif args[:2] == ["issue", "status"]:
        issue = world["issues"].get(args[2]) or fail("タスクがありません")
        refuse(world, "status")
        issue["status"] = args[3]
    elif args[:2] == ["issue", "search"]:
        search_issues(world, args)
    elif args[:3] == ["issue", "comment", "list"]:
        emit("comment-list", world["comments"].get(args[3], []))
    elif args[:3] == ["issue", "comment", "add"]:
        add_comment(world, args)
    elif args[:2] == ["attachment", "download"]:
        found = world["attachments"].get(args[2])
        if found is None:
            fail("添付がありません")
        (Path(option(args, "-o")) / found["name"]).write_text(found["text"], encoding="utf-8")
    else:
        fail(f"想定していない multica の呼び出し: {' '.join(args)}", 2)



def run(work, action, *spec):
    if action == "emit-json":
        file, shape = spec
        body = json.loads(Path(file).read_text(encoding="utf-8"))
        emit(shape, body)
    elif action == "download":
        file, folder = spec
        shutil.copyfile(file, Path(folder) / "improve-log.tsv")
    elif action == "world":
        file, *args = spec
        path = Path(file)
        world = json.loads(path.read_text(encoding="utf-8"))
        answer(world, args)
        path.write_text(json.dumps(world, ensure_ascii=False), encoding="utf-8")
    elif action == "gh":
        file, *args = spec
        world = json.loads(Path(file).read_text(encoding="utf-8"))
        refuse(world, "gh")
        repositories = world.get("repositories", [world["repository"]])
        if (args[:2] != ["pr", "view"] or not args[2].isdigit() or args[3] != "--repo" or args[4] not in repositories
                or args[5:] != ["--json", "number,title,state"]):
            fail(f"想定していない gh の呼び出し: {' '.join(args)}", 2)
        found = next((pull for pull in world.get("pulls", []) if pull["number"] == int(args[2])
                      and pull.get("repository", world["repository"]) == args[4]), None)
        if found is None:
            fail("PR がありません")
        print(json.dumps(found, ensure_ascii=False))
    else:
        raise ValueError(f"unknown improve fixture action: {action}")
