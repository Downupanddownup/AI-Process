from __future__ import annotations

from dataclasses import dataclass
import hashlib
from pathlib import Path

from .detect_vcs import open_working_copy
from .models import read_json
from .vcs.working_copy import VcsError


def _adapter(report_root: Path):
    report = read_json(report_root / "data" / "report.json")
    repository = report["repository"]
    return report, open_working_copy(repository["projectPath"], repository["vcs"])


def refresh_report(report_root: str | Path) -> dict:
    root = Path(report_root)
    report, adapter = _adapter(root)
    current = adapter.statuses()
    fact_statuses = {item["changeId"]: item.get("status")
                     for item in report.get("facts", {}).get("changes", [])}
    drift = []
    for snapshot in report.get("snapshots", []):
        path = snapshot.get("afterPath") or snapshot.get("newPath")
        if not path:
            old = snapshot.get("beforePath") or snapshot.get("oldPath")
            if old and (adapter.root / old).is_file():
                digest = hashlib.sha256((adapter.root / old).read_bytes()).hexdigest()
                drift.append({"changeId": snapshot["changeId"], "path": old, "currentSha256": digest})
            continue
        target = adapter.root / path
        exists = target.exists() and target.is_file()
        if not exists and fact_statuses.get(snapshot["changeId"]) == "missing":
            digest = snapshot["afterSha256"]
        else:
            digest = hashlib.sha256(target.read_bytes()).hexdigest() if exists else None
        if digest != snapshot["afterSha256"]:
            drift.append({"changeId": snapshot["changeId"], "path": path, "currentSha256": digest})
    return {
        "reportId": report["reportId"],
        "currentChanges": [change.to_dict() for change in current],
        "snapshotDrift": drift,
        "consistent": not drift,
        "currentChangeCount": len(current),
    }


def match_change(snapshot, statuses):
    # A previous name may already belong to a different file.
    path = snapshot.get("afterPath") or snapshot.get("newPath")
    old = snapshot.get("beforePath") or snapshot.get("oldPath")
    target = path or old
    if not target:
        raise VcsError("快照缺少文件路径")
    candidates = [item for item in statuses if target in (item.newPath, item.oldPath)]
    exact = [item for item in candidates if item.changeId == snapshot["changeId"]]
    if len(exact) == 1:
        return exact[0]
    if len(candidates) > 1 or (not path and candidates):
        raise VcsError(f"路径可能被复用，请在当前工作区核实：{target}")
    if candidates and candidates[0].changeType == "added" and old:
        raise VcsError(f"原路径现在是新增文件，请核实：{target}")
    return candidates[0] if candidates else None


@dataclass(frozen=True)
class LatestTextResult:
    before: str
    after: str
    label: str
    before_path: str | None = None
    after_path: str | None = None

    def __iter__(self):
        yield self.before
        yield self.after
        yield self.label


def latest_texts(report_root: str | Path, change_id: str) -> LatestTextResult:
    from .snapshot_store import decode_text, normalize_newlines

    report, adapter = _adapter(Path(report_root))
    snapshot = next(item for item in report["snapshots"] if item["changeId"] == change_id)
    match = match_change(snapshot, adapter.statuses())
    if match is None:
        return LatestTextResult("", "", "当前工作区无此文件变化")
    if match.newPath and match.status != "missing" and not (adapter.root / match.newPath).is_file():
        raise VcsError(f"当前文件已不可读，请刷新：{match.newPath}")
    before = normalize_newlines(decode_text(adapter.base_bytes(match))[0])
    after = normalize_newlines(decode_text(adapter.current_bytes(match))[0])
    label = match.newPath or match.oldPath
    if match.changeType == "renamed":
        label = f"{match.oldPath} → {match.newPath}"
    return LatestTextResult(before, after, label, match.oldPath or match.newPath, match.newPath)
