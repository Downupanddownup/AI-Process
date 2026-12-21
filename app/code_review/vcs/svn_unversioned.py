from __future__ import annotations

import os
from pathlib import Path
import stat

from .svn_ignore import SvnIgnoreRules
from .working_copy import VcsError


FILE_ATTRIBUTE_REPARSE_POINT = 0x0400


def path_kind(path: Path) -> str:
    try:
        info = path.lstat()
    except FileNotFoundError:
        return "missing"
    except OSError as exc:
        raise VcsError(f"无法读取 SVN 路径 {path}：{exc}") from exc
    if getattr(info, "st_file_attributes", 0) & FILE_ATTRIBUTE_REPARSE_POINT or stat.S_ISLNK(info.st_mode):
        return "link"
    if stat.S_ISDIR(info.st_mode):
        return "directory"
    if stat.S_ISREG(info.st_mode):
        return "file"
    return "other"


def _contains_admin_directory(path: Path) -> bool:
    try:
        return os.path.lexists(path / ".svn")
    except OSError as exc:
        raise VcsError(f"无法检查嵌套 SVN 工作副本 {path}：{exc}") from exc


def iter_unversioned_files(work_copy_root: Path, relative_root: str, rules: SvnIgnoreRules):
    root = work_copy_root / relative_root
    if path_kind(root) != "directory" or _contains_admin_directory(root):
        return []

    result = []

    def scan(directory: Path):
        try:
            with os.scandir(directory) as entries:
                ordered = sorted(entries, key=lambda entry: entry.name)
        except OSError as exc:
            relative = directory.relative_to(work_copy_root).as_posix()
            raise VcsError(f"无法展开未纳管目录 {relative}：{exc}") from exc
        for entry in ordered:
            if entry.name == ".svn" or rules.matches_basename(entry.name):
                continue
            path = Path(entry.path)
            relative = path.relative_to(work_copy_root).as_posix()
            try:
                kind = path_kind(path)
            except VcsError as exc:
                raise VcsError(f"采集未纳管路径 {relative} 失败：{exc}") from exc
            if kind == "directory":
                if not _contains_admin_directory(path):
                    scan(path)
            elif kind == "file":
                result.append(relative)

    scan(root)
    return result
