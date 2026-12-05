"""Return multica CLI responses for the improve.py tests."""

import json
import shutil
from pathlib import Path


LIST_KEYS = {"issues": list, "has_more": bool}
ISSUE_KEYS = {"id": str, "project_id": str, "metadata": dict, "created_at": str}
COMMENT_KEYS = {"id": str, "author_id": str, "author_type": str, "created_at": str, "attachments": list}
ATTACHMENT_KEYS = {"id": str, "filename": str}
SKILL_KEYS = {"id": str, "name": str, "content": str, "files": list}
SKILL_FILE_KEYS = {"path": str, "content": str}


def require(value, keys, label):
    if not isinstance(value, dict):
        raise AssertionError(f"{label} が JSON のオブジェクトではありません")
    for name, kind in keys.items():
        if name in value and not isinstance(value[name], kind):
            raise AssertionError(f"{label} の {name} の型が CLI の実物と違います")


def check(shape, body):
    if shape == "issue-get":
        require(body, ISSUE_KEYS, shape)
    elif shape == "issue-list":
        require(body, LIST_KEYS, shape)
        for issue in body["issues"]:
            require(issue, ISSUE_KEYS, shape)
    elif shape == "comment-list":
        if not isinstance(body, list):
            raise AssertionError("comment-list が配列ではありません")
        for comment in body:
            require(comment, COMMENT_KEYS, shape)
            for attachment in comment.get("attachments", []):
                require(attachment, ATTACHMENT_KEYS, shape)
    elif shape == "skill-get":
        require(body, SKILL_KEYS, shape)
        for file in body["files"]:
            require(file, SKILL_FILE_KEYS, shape)
    else:
        raise ValueError(f"unknown improve fixture shape: {shape}")


def run(work, action, *spec):
    if action == "emit-json":
        file, shape = spec
        body = json.loads(Path(file).read_text(encoding="utf-8"))
        check(shape, body)
        print(json.dumps(body, ensure_ascii=False))
    elif action == "download":
        file, folder = spec
        shutil.copyfile(file, Path(folder) / "improve-log.tsv")
    else:
        raise ValueError(f"unknown improve fixture action: {action}")
