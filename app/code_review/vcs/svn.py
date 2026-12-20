from __future__ import annotations

from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

from .working_copy import ChangeFact, ChangeStatus, run_vcs, unified_diff


class SvnWorkingCopy:
    vcs = "svn"

    def __init__(self, root: Path):
        self.root = root.resolve()

    def _run(self, args: list[str], check=True) -> subprocess.CompletedProcess:
        return run_vcs(["svn", *args], self.root, check)

    def _relative(self, value: str | None) -> str | None:
        if not value:
            return None
        return (self.root / value).resolve().relative_to(self.root).as_posix()

    def _base(self, path: str | None) -> bytes:
        if not path:
            return b""
        process = self._run(["cat", "-r", "BASE", str(self.root / path)])
        return process.stdout

    def _current(self, path: str | None) -> bytes:
        if not path:
            return b""
        target = self.root / path
        return target.read_bytes() if target.exists() and target.is_file() else b""

    def changes(self) -> list[ChangeFact]:
        return [item.with_contents(self) for item in self.statuses()]

    def statuses(self) -> list[ChangeStatus]:
        process = self._run(["status", "--xml", str(self.root)])
        xml = ET.fromstring(process.stdout.decode("utf-8", "replace"))
        raw = []
        for entry in xml.findall(".//entry"):
            status = entry.find("wc-status")
            raw.append({
                "path": self._relative(entry.attrib["path"]),
                "item": status.attrib.get("item", "unknown"),
                "movedFrom": self._relative(status.attrib.get("moved-from")),
                "movedTo": self._relative(status.attrib.get("moved-to")),
            })
        result = []
        moved_sources = {item["movedFrom"] for item in raw if item["movedFrom"]}
        for item in raw:
            if item["path"] in moved_sources and item["item"] == "deleted":
                continue
            path = item["path"]
            old_path = item["movedFrom"]
            if old_path:
                change_type, new_path = "renamed", path
            elif item["item"] in ("added", "unversioned"):
                change_type, new_path = "added", path
            elif item["item"] == "deleted":
                change_type, old_path, new_path = "deleted", path, None
            else:
                change_type, old_path, new_path = "modified", path, path
            result.append(ChangeStatus(self.vcs, change_type, old_path, new_path, item["item"]))
        return result

    def base_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._base(change.oldPath or (None if change.changeType == "added" else change.newPath))

    def current_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._current(change.newPath)

    def current_diff(self, change: ChangeFact | ChangeStatus) -> bytes:
        if change.status == "unversioned":
            return unified_diff(change.oldPath, change.newPath, b"", self.current_bytes(change))
        paths = [path for path in [change.oldPath, change.newPath] if path]
        return self._run(["diff", *[str(self.root / path) for path in paths]]).stdout
