from __future__ import annotations

import json
from pathlib import Path

from . import REPORT_SCHEMA_VERSION
from .models import read_json
from .review_state import ReviewStateStore
from .snapshot_store import read_snapshot


def validate_report(report_root: str | Path) -> dict:
    root = Path(report_root)
    errors = []
    warnings = []
    try:
        report = read_json(root / "data" / "report.json")
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        return {"valid": False, "errors": [f"无法读取报告：{exc}"], "warnings": warnings}
    if report.get("schemaVersion") != REPORT_SCHEMA_VERSION:
        errors.append("报告 schemaVersion 不受支持")
    changes = {item["changeId"] for item in report.get("facts", {}).get("changes", [])}
    explanations = report.get("analysis", {}).get("fileExplanations", [])
    included = {item["changeId"] for item in explanations if item.get("origin") in ("ai", "mixed")}
    for item in explanations:
        if item.get("changeId") not in changes:
            errors.append(f"AI 分析引用不存在的 changeId：{item.get('changeId')}")
        if item.get("origin") not in ("ai", "preexisting", "mixed", "unknown"):
            errors.append(f"未知 origin：{item.get('origin')}")
    known = {item["changeId"] for item in explanations}
    missing = sorted(changes - known)
    unresolved = report.get("analysis", {}).get("unresolved", [])
    if missing or unresolved:
        warnings.append(f"存在未分类 VCS 变化：{len(set(missing) | {item.get('changeId') for item in unresolved})} 项")
    for group in report.get("analysis", {}).get("businessGroups", []):
        for file_id in group.get("fileIds", []):
            if file_id not in included:
                errors.append(f"业务组 {group.get('id')} 引用了未纳入文件 {file_id}")
    for finding in report.get("analysis", {}).get("qualityFindings", []):
        if finding.get("changeId") not in changes:
            errors.append(f"质量建议 {finding.get('id')} 引用未知变化")
    for snapshot in report.get("snapshots", []):
        try:
            read_snapshot(root, snapshot, "before")
            read_snapshot(root, snapshot, "after")
        except (OSError, ValueError, RuntimeError) as exc:
            errors.append(str(exc))
    try:
        ReviewStateStore(root, report["reportId"]).load()
    except (OSError, RuntimeError) as exc:
        errors.append(str(exc))
    if not (root / "启动报告.bat").exists():
        errors.append("缺少启动报告.bat")
    if not (root / "viewer" / "viewer_main.py").exists():
        errors.append("缺少独立查看器入口")
    return {"valid": not errors, "reportId": report.get("reportId"), "errors": errors, "warnings": warnings,
            "requiresAttention": bool(missing) or any(item.get("origin") == "unknown" for item in explanations)}
