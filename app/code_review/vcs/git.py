from __future__ import annotations

from pathlib import Path
import subprocess

from .working_copy import ChangeFact, VcsError, make_fact, unified_diff


class GitWorkingCopy:
    vcs = "git"

    def __init__(self, root: Path):
        self.root = root.resolve()

    def _run(self, args: list[str], check=True) -> subprocess.CompletedProcess:
        process = subprocess.run(["git", *args], cwd=self.root, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if check and process.returncode:
            raise VcsError(process.stderr.decode("utf-8", "replace") or "Git 命令失败")
        return process

    def _base(self, path: str | None) -> bytes:
        if not path:
            return b""
        process = self._run(["show", f"HEAD:{path}"], check=False)
        return b"" if process.returncode else process.stdout

    def _current(self, path: str | None) -> bytes:
        if not path:
            return b""
        target = self.root / path
        return target.read_bytes() if target.exists() and target.is_file() else b""

    def changes(self) -> list[ChangeFact]:
        tokens = self._run(["status", "--porcelain=v1", "-z", "--untracked-files=all"]).stdout.split(b"\0")
        entries = [token for token in tokens if token]
        result = []
        index = 0
        while index < len(entries):
            entry = entries[index].decode("utf-8", "surrogateescape")
            code, path = entry[:2], entry[3:]
            old_path = None
            new_path = path
            if "R" in code or "C" in code:
                index += 1
                old_path = entries[index].decode("utf-8", "surrogateescape")
                change_type = "renamed"
            elif code == "??" or "A" in code:
                change_type = "added"
            elif "D" in code:
                change_type = "deleted"
                old_path, new_path = path, None
            else:
                change_type = "modified"
                old_path = path
            before = self._base(old_path or (None if change_type == "added" else new_path))
            after = self._current(new_path)
            result.append(make_fact(
                self.vcs, change_type, old_path, new_path, code, before, after,
                staged=code[0] not in (" ", "?"), unstaged=code[1] != " " or code == "??",
            ))
            index += 1
        return result

    def base_bytes(self, change: ChangeFact) -> bytes:
        return self._base(change.oldPath or (None if change.changeType == "added" else change.newPath))

    def current_bytes(self, change: ChangeFact) -> bytes:
        return self._current(change.newPath)

    def current_diff(self, change: ChangeFact) -> bytes:
        if change.status == "??":
            return unified_diff(change.oldPath, change.newPath, b"", self.current_bytes(change))
        paths = [path for path in [change.oldPath, change.newPath] if path]
        return self._run(["diff", "HEAD", "--", *paths]).stdout
