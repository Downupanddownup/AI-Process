from __future__ import annotations

import hashlib
from pathlib import Path

from .detect_vcs import open_working_copy
from .models import read_json
from .vcs.working_copy import unified_diff


def _adapter(report_root: Path):
    report = read_json(report_root / "data" / "report.json")
    repository = report["repository"]
    return report, open_working_copy(repository["projectPath"], repository["vcs"])


def refresh_report(report_root: str | Path) -> dict:
    root = Path(report_root)
    report, adapter = _adapter(root)
    current = adapter.changes()
    drift = []
    for snapshot in report.get("snapshots", []):
        path = snapshot.get("afterPath") or snapshot.get("newPath")
        if not path:
            continue
        target = adapter.root / path
        exists = target.exists() and target.is_file()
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


def latest_texts(report_root: str | Path, change_id: str) -> tuple[str, str, str]:
    root = Path(report_root)
    report, adapter = _adapter(root)
    snapshot = next(item for item in report.get("snapshots", []) if item["changeId"] == change_id)
    path = snapshot.get("afterPath") or snapshot.get("newPath")
    old_path = snapshot.get("beforePath") or snapshot.get("oldPath")
    match = next((item for item in adapter.changes() if path in (item.newPath, item.oldPath) or old_path in (item.oldPath, item.newPath)), None)
    if not match:
        return "", "", "当前工作区无此文件变化"
    from .snapshot_store import decode_text, normalize_newlines
    before = normalize_newlines(decode_text(adapter.base_bytes(match), match.binary)[0])
    after = normalize_newlines(decode_text(adapter.current_bytes(match), match.binary)[0])
    return before, after, adapter.current_diff(match).decode("utf-8", "replace")
