from __future__ import annotations

from pathlib import Path
import subprocess

from .working_copy import ChangeFact, ChangeStatus, run_vcs, unified_diff


class GitWorkingCopy:
    vcs = "git"

    def __init__(self, root: Path):
        self.root = root.resolve()

    def _run(self, args: list[str], check=True) -> subprocess.CompletedProcess:
        return run_vcs(["git", *args], self.root, check)

    def _base(self, path: str | None) -> bytes:
        if not path:
            return b""
        process = self._run(["show", f"HEAD:{path}"])
        return process.stdout

    def _current(self, path: str | None) -> bytes:
        if not path:
            return b""
        target = self.root / path
        return target.read_bytes() if target.exists() and target.is_file() else b""

    def changes(self) -> list[ChangeFact]:
        return [item.with_contents(self) for item in self.statuses()]

    def statuses(self) -> list[ChangeStatus]:
        tokens = self._run(["status", "--porcelain=v1", "-z", "--untracked-files=all"]).stdout.split(b"\0")
        entries = iter(token for token in tokens if token)
        result = []
        for token in entries:
            entry = token.decode("utf-8", "surrogateescape")
            code, path = entry[:2], entry[3:]
            old_path = None
            new_path = path
            if "R" in code or "C" in code:
                old_path = next(entries).decode("utf-8", "surrogateescape")
                change_type = "renamed"
            elif code == "??" or "A" in code:
                change_type = "added"
            elif "D" in code:
                change_type = "deleted"
                old_path, new_path = path, None
            else:
                change_type = "modified"
                old_path = path
            result.append(ChangeStatus(self.vcs, change_type, old_path, new_path, code,
                                       staged=code[0] not in (" ", "?"), unstaged=code[1] != " " or code == "??"))
        return result

    def base_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._base(change.oldPath or (None if change.changeType == "added" else change.newPath))

    def current_bytes(self, change: ChangeFact | ChangeStatus) -> bytes:
        return self._current(change.newPath)

    def current_diff(self, change: ChangeFact | ChangeStatus) -> bytes:
        if change.status == "??":
            return unified_diff(change.oldPath, change.newPath, b"", self.current_bytes(change))
        paths = [path for path in [change.oldPath, change.newPath] if path]
        return self._run(["diff", "HEAD", "--", *paths]).stdout
