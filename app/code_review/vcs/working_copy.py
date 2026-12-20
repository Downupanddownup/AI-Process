from __future__ import annotations

from dataclasses import asdict, dataclass
import hashlib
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


class WorkingCopy(Protocol):
    vcs: str
    root: Path

    def changes(self) -> list[ChangeFact]: ...
    def base_bytes(self, change: ChangeFact) -> bytes: ...
    def current_bytes(self, change: ChangeFact) -> bytes: ...
    def current_diff(self, change: ChangeFact) -> bytes: ...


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
