from __future__ import annotations

from datetime import datetime
import json
from pathlib import Path
import shutil

from . import REPORT_SCHEMA_VERSION, VIEWER_VERSION
from .detect_vcs import open_working_copy
from .models import facts_fingerprint, read_json, write_json_atomic
from .report_validator import validate_report
from .review_state import ReviewStateStore
from .diff_points import enumerate_diff_points
from .diff_explanation_validation import snapshot_explanation_errors
from .snapshot_store import write_snapshot


class ReportBuildError(RuntimeError):
    pass


def export_facts(project: str | Path, vcs: str | None = None) -> dict:
    adapter = open_working_copy(project, vcs)
    return fact_record(adapter, adapter.changes())


def fact_record(adapter, records) -> dict:
    changes = [change.to_dict() for change in records]
    return {
        "projectPath": str(adapter.root),
        "vcs": adapter.vcs,
        "changes": changes,
        "factsFingerprint": facts_fingerprint(changes),
    }


def _report_id(theme: Path) -> str:
    base = "CodeReview_" + datetime.now().strftime("%Y%m%d_%H%M%S")
    candidate = base
    number = 2
    while (theme / candidate).exists() or (theme / f".{candidate}.building").exists():
        candidate = f"{base}_{number:02d}"
        number += 1
    return candidate


def _copy_template(package_root: Path, viewer_root: Path) -> None:
    manifest = json.loads((package_root / "template_manifest.json").read_text(encoding="utf-8"))
    for relative in manifest["files"]:
        source = package_root / relative
        target = viewer_root / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)


def _launcher() -> str:
    return "@echo off\r\nsetlocal\r\npushd \"%~dp0\"\r\nwhere pythonw >nul 2>nul\r\nif errorlevel 1 (\r\n  echo Code Review report failed to start: pythonw.exe was not found.\r\n  pause\r\n  exit /b 1\r\n)\r\nstart \"Code Review\" /D \"%~dp0\" pythonw -m viewer.viewer_main %*\r\nif errorlevel 1 (\r\n  echo.\r\n  echo Code Review report failed to start.\r\n  pause\r\n)\r\npopd\r\n"


def build_report(project: str | Path, theme: str | Path, vcs: str, analysis_path: str | Path | dict,
                 expected_facts_fingerprint: str | None = None, *, prepared=None) -> dict:
    adapter = open_working_copy(project, vcs)
    records = adapter.changes()
    facts = fact_record(adapter, records)
    if prepared is not None:
        if Path(prepared["projectPath"]) != adapter.root or prepared["vcs"] != adapter.vcs:
            raise ReportBuildError("工作副本已变化，请重新准备")
        expected_facts_fingerprint = prepared["factsFingerprint"]
    if expected_facts_fingerprint and facts["factsFingerprint"] != expected_facts_fingerprint:
        if prepared is not None:
            old = {x["changeId"]: x for x in prepared["changes"]}
            new = {x["changeId"]: x for x in facts["changes"]}
            paths = [x["newPath"] or x["oldPath"] for k, x in (old | new).items() if old.get(k) != new.get(k)]
            raise ReportBuildError("请重新准备并复核变化：" + "、".join(paths or ["清单顺序变化"]))
        raise ReportBuildError("VCS 事实已经变化，请重新导出并核对 AI 分析")
    analysis = analysis_path if isinstance(analysis_path, dict) else read_json(Path(analysis_path))
    explanations = analysis.get("fileExplanations", [])
    fact_ids = {item["changeId"] for item in facts["changes"]}
    explained_ids = {item.get("changeId") for item in explanations}
    unknown_references = sorted(value for value in explained_ids if value not in fact_ids)
    if unknown_references:
        raise ReportBuildError(f"AI 分析引用不存在的 changeId：{unknown_references}")
    for item in explanations:
        if item.get("origin") not in ("ai", "preexisting", "mixed", "unknown"):
            raise ReportBuildError(f"非法 origin：{item.get('origin')}")
    unclassified = sorted(fact_ids - explained_ids)
    analysis.setdefault("unresolved", []).extend(
        {"changeId": value, "reason": "VCS 变化未纳入 AI 分类"} for value in unclassified
    )
    for change in facts["changes"]:
        if change["changeId"] in unclassified:
            explanations.append({"changeId": change["changeId"], "origin": "unknown", "summary": "VCS 变化未纳入 AI 分类", "functions": []})
    analysis["fileExplanations"] = explanations
    theme_root = Path(theme).resolve()
    theme_root.mkdir(parents=True, exist_ok=True)
    report_id = _report_id(theme_root)
    building = theme_root / f".{report_id}.building"
    final = theme_root / report_id
    package_root = Path(__file__).resolve().parent
    try:
        building.mkdir()
        _copy_template(package_root, building / "viewer")
        origin_by_id = {item["changeId"]: item["origin"] for item in explanations}
        by_file = {item["changeId"]: item for item in explanations}
        snapshots = []
        explanation_number = 0
        for change in records:
            change_id_value = change.changeId
            if origin_by_id.get(change_id_value) not in ("ai", "mixed"):
                continue
            before = adapter.base_bytes(change)
            after = adapter.current_bytes(change)
            snapshot = write_snapshot(building, change_id_value, before, after, change.binary)
            snapshot.update({
                "oldPath": change.oldPath, "newPath": change.newPath,
                "beforePath": change.oldPath, "afterPath": change.newPath,
                "changeType": change.changeType,
                "mixedDifference": origin_by_id[change_id_value] == "mixed",
            })
            item = by_file[change_id_value]
            if item.get("diffExplanations", []) != []:
                points, reason = enumerate_diff_points(snapshot, before, after)
                errors = snapshot_explanation_errors(item, points, analysis.get("qualityFindings", []),
                                                     change.newPath or change.oldPath, reason, building=True)
                if errors:
                    raise ReportBuildError("；".join(errors))
                notes = item["diffExplanations"]
                notes.sort(key=lambda n: int(n["primaryPointId"][1:]))
                for note in notes:
                    explanation_number += 1
                    note["id"] = f"N{explanation_number:02}"
            snapshots.append(snapshot)
        report = {
            "schemaVersion": REPORT_SCHEMA_VERSION,
            "reportId": report_id,
            "viewerVersion": VIEWER_VERSION,
            "generatedAt": datetime.now().isoformat(timespec="seconds"),
            "repository": {"projectPath": str(adapter.root), "vcs": adapter.vcs},
            "facts": facts,
            "analysis": analysis,
            "snapshots": snapshots,
        }
        write_json_atomic(building / "data" / "report.json", report)
        included = sorted(item["changeId"] for item in explanations if item["origin"] in ("ai", "mixed"))
        state_store = ReviewStateStore(building, report_id)
        state_store.save(state_store.initial(included))
        (building / "启动报告.bat").write_text(_launcher(), encoding="utf-8")
        validation = validate_report(building)
        if not validation["valid"]:
            raise ReportBuildError("报告校验失败：" + "；".join(validation["errors"]))
        building.replace(final)
    except Exception:
        if building.exists():
            shutil.rmtree(building)
        raise
    return {"reportRoot": str(final), "reportId": report_id, "validation": validation,
            "unclassified": unclassified}
