from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import xml.etree.ElementTree as ET

from .vcs.git import GitWorkingCopy
from .vcs.svn import SvnWorkingCopy
from .vcs.working_copy import VcsError


def _git_root(project: Path) -> Path | None:
    if not shutil.which("git"):
        return None
    process = subprocess.run(["git", "-C", str(project), "rev-parse", "--show-toplevel"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return Path(process.stdout.decode("utf-8", "replace").strip()).resolve() if process.returncode == 0 else None


def _svn_root(project: Path) -> Path | None:
    if not shutil.which("svn"):
        return None
    process = subprocess.run(["svn", "info", "--xml", str(project)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if process.returncode:
        return None
    try:
        root = ET.fromstring(process.stdout.decode("utf-8", "replace"))
        value = root.findtext(".//wc-root-abspath")
        return Path(value).resolve() if value else project.resolve()
    except ET.ParseError:
        return None


def open_working_copy(project: str | Path, selected: str | None = None):
    project_path = Path(project).resolve()
    roots = {"git": _git_root(project_path), "svn": _svn_root(project_path)}
    available = [name for name, root in roots.items() if root]
    if selected:
        if selected not in roots or not roots[selected]:
            raise VcsError(f"项目中未检测到 {selected} 工作副本：{project_path}")
    elif len(available) == 2:
        raise VcsError("REQUIRES_CHOICE：" + json.dumps({"requiresChoice": True, "available": available}, ensure_ascii=False))
    elif len(available) == 1:
        selected = available[0]
    else:
        raise VcsError(f"未检测到 Git 或 SVN 工作副本：{project_path}")
    return GitWorkingCopy(roots["git"]) if selected == "git" else SvnWorkingCopy(roots["svn"])


def detection_result(project: str | Path) -> dict:
    project_path = Path(project).resolve()
    roots = {"git": _git_root(project_path), "svn": _svn_root(project_path)}
    available = [name for name, root in roots.items() if root]
    return {
        "project": str(project_path),
        "available": available,
        "roots": {name: str(root) for name, root in roots.items() if root},
        "requiresChoice": len(available) == 2,
        "commands": {name: shutil.which(name) for name in ["git", "svn"]},
    }
