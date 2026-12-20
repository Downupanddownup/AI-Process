from __future__ import annotations

from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

from .working_copy import ChangeFact, VcsError, make_fact, unified_diff


class SvnWorkingCopy:
    vcs = "svn"

    def __init__(self, root: Path):
        self.root = root.resolve()

    def _run(self, args: list[str], check=True) -> subprocess.CompletedProcess:
        process = subprocess.run(["svn", *args], cwd=self.root, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if check and process.returncode:
            raise VcsError(process.stderr.decode("utf-8", "replace") or "SVN 命令失败")
        return process

    def _relative(self, value: str | None) -> str | None:
        if not value:
            return None
        path = Path(value)
        try:
            return path.resolve().relative_to(self.root).as_posix()
        except ValueError:
            return Path(value).as_posix()

    def _base(self, path: str | None) -> bytes:
        if not path:
            return b""
        process = self._run(["cat", "-r", "BASE", str(self.root / path)], check=False)
        return b"" if process.returncode else process.stdout

    def _current(self, path: str | None) -> bytes:
        if not path:
            return b""
        target = self.root / path
        return target.read_bytes() if target.exists() and target.is_file() else b""

    def changes(self) -> list[ChangeFact]:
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
        moved_targets = {item["movedTo"] for item in raw if item["movedTo"]}
        for item in raw:
            if item["path"] in moved_targets and item["item"] == "deleted":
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
            before = self._base(old_path or (None if change_type == "added" else new_path))
            after = self._current(new_path)
            result.append(make_fact(self.vcs, change_type, old_path, new_path, item["item"], before, after))
        return result

    def base_bytes(self, change: ChangeFact) -> bytes:
        return self._base(change.oldPath or (None if change.changeType == "added" else change.newPath))

    def current_bytes(self, change: ChangeFact) -> bytes:
        return self._current(change.newPath)

    def current_diff(self, change: ChangeFact) -> bytes:
        if change.status == "unversioned":
            return unified_diff(change.oldPath, change.newPath, b"", self.current_bytes(change))
        paths = [path for path in [change.oldPath, change.newPath] if path]
        return self._run(["diff", *[str(self.root / path) for path in paths]]).stdout
