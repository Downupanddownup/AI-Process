from __future__ import annotations

import json
import zlib
from pathlib import Path

from . import REPORT_SCHEMA_VERSION
from .diff_points import enumerate_diff_points
from .diff_explanation_validation import snapshot_explanation_errors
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
    changes = {item["changeId"]: item for item in report.get("facts", {}).get("changes", [])}
    explanations = report.get("analysis", {}).get("fileExplanations", [])
    included = {item["changeId"] for item in explanations if item.get("origin") in ("ai", "mixed")}
    for item in explanations:
        if item.get("changeId") not in changes:
            errors.append(f"AI 分析引用不存在的 changeId：{item.get('changeId')}")
        if item.get("origin") not in ("ai", "preexisting", "mixed", "unknown"):
            errors.append(f"未知 origin：{item.get('origin')}")
    known = {item["changeId"] for item in explanations}
    missing = sorted(changes.keys() - known)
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
    def location(key):
        fact = changes.get(key, {})
        return fact.get("newPath") or fact.get("oldPath") or str(key)

    by_file = {item["changeId"]: item for item in explanations}
    if len(by_file) != len(explanations):
        errors.append("文件说明重复")
    note_ids = set()
    for item in explanations:
        if item.get("diffExplanations", []) != [] and item.get("origin") not in ("ai", "mixed"):
            errors.append(f"{location(item['changeId'])} 未纳入本轮，不能挂差异说明")
    seen = set()
    for snapshot in report.get("snapshots", []):
        key = snapshot.get("changeId")
        if key in seen:
            errors.append(f"重复快照：{location(key)}")
            continue
        seen.add(key)
        if key not in included or key not in changes:
            errors.append(f"多余快照：{location(key)}")
            continue
        fact = changes[key]
        for field in ("oldPath", "newPath", "changeType"):
            if snapshot.get(field) != fact.get(field):
                errors.append(f"快照 {field} 与采集记录不一致：{location(key)}")
        for side, field in (("before", "baseSha256"), ("after", "currentSha256")):
            if not fact.get(field) or snapshot.get(side + "Sha256") != fact[field]:
                errors.append(f"快照 {side} 与采集内容不一致：{location(key)}")
        try:
            before = read_snapshot(root, snapshot, "before")
            after = read_snapshot(root, snapshot, "after")
            item = by_file[key]
            if item.get("diffExplanations", []) != []:
                points, reason = enumerate_diff_points(snapshot, before, after)
                problems = snapshot_explanation_errors(item, points, report["analysis"].get("qualityFindings", []),
                                                       location(key), reason)
                errors.extend(problems)
                if not problems:
                    for note in item["diffExplanations"]:
                        identity = note.get("id")
                        if not isinstance(identity, str) or not identity.strip() or identity in note_ids:
                            errors.append(f"{location(key)} 差异说明编号缺失或重复：{identity}")
                        else:
                            note_ids.add(identity)
        except (OSError, ValueError, RuntimeError, KeyError, EOFError, zlib.error) as exc:
            errors.append(f"{location(key)}：{exc}")
    for key in sorted(included - seen):
        errors.append(f"缺少快照：{location(key)}")
    try:
        ReviewStateStore(root, report["reportId"]).load()
    except (OSError, RuntimeError) as exc:
        errors.append(str(exc))
    if not (root / "启动报告.bat").exists():
        errors.append("缺少启动报告.bat")
    if not (root / "viewer" / "viewer_main.py").exists():
        errors.append("缺少独立查看器入口")
    return {"valid": not errors, "reportId": report.get("reportId"), "errors": errors, "warnings": warnings,
            "requiresAttention": bool(warnings) or any(item.get("origin") == "unknown" for item in explanations)}
