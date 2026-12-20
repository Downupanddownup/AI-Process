from __future__ import annotations

from dataclasses import asdict, dataclass
import hashlib
import subprocess
from pathlib import Path
from typing import Protocol

from ..models import change_id


class VcsError(RuntimeError):
    pass


@dataclass
class ChangeFact:
    changeId: str
    changeType: str
    oldPath: str | None
    newPath: str | None
    status: str
    baseSha256: str
    currentSha256: str
    binary: bool
    staged: bool = False
    unstaged: bool = False

    def to_dict(self) -> dict:
        return asdict(self)


def run_vcs(args, cwd=None, check=True):
    process = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    if check and process.returncode:
        raise VcsError(process.stderr.decode("utf-8", "replace").strip() or f"{args[0]} 命令失败")
    return process


@dataclass
class ChangeStatus:
    vcs: str
    changeType: str
    oldPath: str | None
    newPath: str | None
    status: str
    staged: bool = False
    unstaged: bool = False

    @property
    def changeId(self):
        return change_id(self.vcs, self.changeType, self.oldPath, self.newPath)

    def to_dict(self):
        return dict(asdict(self), changeId=self.changeId)

    def with_contents(self, adapter):
        return make_fact(self.vcs, self.changeType, self.oldPath, self.newPath, self.status,
                         adapter.base_bytes(self), adapter.current_bytes(self), self.staged, self.unstaged)


class WorkingCopy(Protocol):
    def statuses(self) -> list[ChangeStatus]: ...

    vcs: str
    root: Path

    def changes(self) -> list[ChangeFact]: ...
    def base_bytes(self, change: ChangeFact | ChangeStatus) -> bytes: ...
    def current_bytes(self, change: ChangeFact | ChangeStatus) -> bytes: ...
    def current_diff(self, change: ChangeFact | ChangeStatus) -> bytes: ...


def content_hash(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def make_fact(vcs: str, change_type: str, old_path: str | None, new_path: str | None,
              status: str, base: bytes, current: bytes, staged=False, unstaged=False) -> ChangeFact:
    return ChangeFact(
        changeId=change_id(vcs, change_type, old_path, new_path),
        changeType=change_type,
        oldPath=old_path,
        newPath=new_path,
        status=status,
        baseSha256=content_hash(base),
        currentSha256=content_hash(current),
        binary=b"\x00" in base[:8192] or b"\x00" in current[:8192],
        staged=staged,
        unstaged=unstaged,
    )


def unified_diff(old_path: str | None, new_path: str | None, before: bytes, after: bytes) -> bytes:
    import difflib

    before_text = before.decode("utf-8", "replace").splitlines(keepends=True)
    after_text = after.decode("utf-8", "replace").splitlines(keepends=True)
    result = difflib.unified_diff(
        before_text, after_text,
        fromfile=old_path or "/dev/null", tofile=new_path or "/dev/null",
    )
    return "".join(result).encode("utf-8")
