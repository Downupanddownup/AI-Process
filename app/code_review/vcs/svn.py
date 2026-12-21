from __future__ import annotations

import os
from pathlib import Path
import stat
import subprocess
import xml.etree.ElementTree as ET

from .svn_ignore import SvnIgnoreRules, load_client_global_ignores, load_descendant_ignore_rules
from .svn_unversioned import iter_unversioned_files, path_kind
from .working_copy import ChangeFact, ChangeStatus, VcsError, run_vcs, unified_diff


class SvnWorkingCopy:
    vcs = "svn"

    def __init__(self, root: Path, config_dir: str | Path | None = None):
        self.root = root.resolve()
        self.config_dir = Path(config_dir).resolve() if config_dir is not None else None
        self._client_ignore_rules: SvnIgnoreRules | None = None

    def _run(self, args: list[str | Path], check=True) -> subprocess.CompletedProcess:
        config = ["--config-dir", str(self.config_dir)] if self.config_dir is not None else []
        targets = [str(arg) + "@" if isinstance(arg, Path) and "@" in str(arg) else str(arg) for arg in args]
        return run_vcs(["svn", *config, *targets], self.root, check)

    def _relative(self, value: str | None) -> str | None:
        if not value:
            return None
        candidate = Path(value)
        if not candidate.is_absolute():
            candidate = self.root / candidate
        candidate = Path(os.path.abspath(candidate))
        try:
            return candidate.relative_to(self.root).as_posix()
        except ValueError as exc:
            raise VcsError(f"SVN 返回了工作副本外的路径：{value}") from exc

    def _base(self, path: str | None) -> bytes:
        if not path:
            return b""
        process = self._run(["cat", "-r", "BASE", self.root / path])
        return process.stdout

    def _current(self, path: str | None, allow_missing=False) -> bytes:
        if not path:
            return b""
        target = self.root / path
        try:
            info = target.lstat()
            if stat.S_ISDIR(info.st_mode):
                return b""
            return target.read_bytes()
        except FileNotFoundError as exc:
            if allow_missing:
                return b""
            raise VcsError(f"无法读取当前文件 {path}：{exc}") from exc
        except OSError as exc:
            raise VcsError(f"无法读取当前文件 {path}：{exc}") from exc

    def changes(self) -> list[ChangeFact]:
        return [item.with_contents(self) for item in self.statuses()]

    def _ignore_rules(self, parent: Path) -> SvnIgnoreRules:
        if self._client_ignore_rules is None:
            self._client_ignore_rules = load_client_global_ignores(self.config_dir)
        return load_descendant_ignore_rules(parent, self._run, self._client_ignore_rules)

    def statuses(self) -> list[ChangeStatus]:
        process = self._run(["status", "--xml", "--ignore-externals", self.root])
        try:
            xml = ET.fromstring(process.stdout.decode("utf-8", "replace"))
        except ET.ParseError as exc:
            raise VcsError(f"无法解析 SVN 状态：{exc}") from exc
        raw = []
        for entry in xml.findall(".//entry"):
            status = entry.find("wc-status")
            if status is None or status.attrib.get("item") == "external":
                continue
            raw.append({
                "path": self._relative(entry.attrib["path"]),
                "item": status.attrib.get("item", "unknown"),
                "movedFrom": self._relative(status.attrib.get("moved-from")),
                "movedTo": self._relative(status.attrib.get("moved-to")),
            })
        result = []
        unversioned_directories = []
        moved_sources = {item["movedFrom"] for item in raw if item["movedFrom"]}
        for item in raw:
            if item["path"] in moved_sources and item["item"] == "deleted":
                continue
            path = item["path"]
            old_path = item["movedFrom"]
            kind = path_kind(self.root / path) if path else "missing"
            if item["item"] in ("added", "unversioned") and kind in ("directory", "link"):
                if item["item"] == "unversioned" and kind == "directory":
                    unversioned_directories.append(path)
                continue
            if old_path:
                change_type, new_path = "renamed", path
            elif item["item"] in ("added", "unversioned"):
                change_type, new_path = "added", path
            elif item["item"] == "deleted":
                change_type, old_path, new_path = "deleted", path, None
            else:
                change_type, old_path, new_path = "modified", path, path
            result.append(ChangeStatus(self.vcs, change_type, old_path, new_path, item["item"]))

        known_paths = {change.newPath for change in result if change.newPath}
        rules_by_parent = {}
        covered_roots = []
        for path in sorted(unversioned_directories):
            if any(path == parent or path.startswith(parent + "/") for parent in covered_roots):
                continue
            covered_roots.append(path)
            parent = (self.root / path).parent
            if parent not in rules_by_parent:
                rules_by_parent[parent] = self._ignore_rules(parent)
            for relative in iter_unversioned_files(self.root, path, rules_by_parent[parent]):
                if relative not in known_paths:
                    known_paths.add(relative)
                    result.append(ChangeStatus(self.vcs, "added", None, relative, "unversioned"))
        return result

    def base_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._base(change.oldPath or (None if change.changeType == "added" else change.newPath))

    def current_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._current(change.newPath, allow_missing=change.status == "missing")

    def current_diff(self, change: ChangeFact | ChangeStatus) -> bytes:
        if change.status == "unversioned":
            return unified_diff(change.oldPath, change.newPath, b"", self.current_bytes(change))
        paths = [path for path in [change.oldPath, change.newPath] if path]
        if any("@" in path for path in paths):
            before = self.base_bytes(change)
            after = self.current_bytes(change)
            if b"\x00" in before[:8192] or b"\x00" in after[:8192]:
                return b""
            return unified_diff(change.oldPath, change.newPath, before, after)
        return self._run(["diff", *[self.root / path for path in paths]]).stdout
