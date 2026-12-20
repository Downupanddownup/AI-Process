from __future__ import annotations

import hashlib
import json
from pathlib import Path

ORIGINS = {"ai", "preexisting", "mixed", "unknown"}
CHANGE_TYPES = {"added", "modified", "deleted", "renamed", "unknown"}


def change_id(vcs: str, change_type: str, old_path: str | None, new_path: str | None) -> str:
    value = json.dumps([vcs, change_type, old_path, new_path], ensure_ascii=False, separators=(",", ":"))
    return "chg-" + hashlib.sha256(value.encode("utf-8")).hexdigest()[:16]


def facts_fingerprint(changes: list[dict]) -> str:
    value = json.dumps(changes, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def read_json(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as handle:
        value = json.load(handle)
    if not isinstance(value, dict):
        raise ValueError(f"JSON 根节点必须是对象：{path}")
    return value


def write_json_atomic(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".tmp")
    with temporary.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(value, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
        handle.flush()
    temporary.replace(path)


def safe_relative_path(root: Path, relative: str) -> Path:
    target = (root / relative).resolve()
    if root.resolve() not in target.parents and target != root.resolve():
        raise ValueError(f"路径越出报告目录：{relative}")
    return target
