"""Prepare local evidence and turn a completed, batch-bound draft into a report."""
from __future__ import annotations

from collections import Counter
import difflib
from pathlib import Path
import shutil
import tempfile
import uuid

from .detect_vcs import detection_result, open_working_copy
from .diff_points import enumerate_diff_points, POINT_RULE_VERSION
from .diff_explanation_validation import expand_point_references
from .models import ORIGINS, facts_fingerprint, read_json, write_json_atomic
from .report_builder import build_report, fact_record
from .snapshot_store import decode_text, SnapshotError
from .vcs.working_copy import make_fact


def _write_diff(output, key, fact, before, after):
    output.write(f"\n### {key} {fact.status} {fact.oldPath or '-'} -> {fact.newPath or '-'}\n")
    try:
        left, right = (decode_text(data, fact.binary)[0] for data in (before, after))
    except SnapshotError:
        output.write("二进制或无法解码，请单独核实\n")
        return
    if left == right:
        output.write("解码后文本相同，请核对路径、状态和编码\n")
        return
    for line in difflib.unified_diff(left.splitlines(True), right.splitlines(True),
                                     fact.oldPath or "/dev/null", fact.newPath or "/dev/null"):
        output.write(line)
        if not line.endswith("\n"):
            output.write("\n\\ No newline at end of file\n")


def prepare(project, vcs=None):
    detection = detection_result(project)
    if not vcs and detection["requiresChoice"]:
        return detection
    if not vcs:
        path = Path(project).resolve()
        for name in ("git", "svn"):
            if name not in detection["available"] and any(
                (parent / ("." + name)).exists() for parent in (path, *path.parents)
            ):
                raise ValueError(f"发现 .{name} 但探测失败，请检查本机命令和工作副本，或明确指定版本系统")
    if not detection["available"] or (vcs and vcs not in detection["available"]):
        raise ValueError(f"未找到指定工作副本，请检查路径与本机命令：{detection}")
    selected = vcs or detection["available"][0]
    adapter = open_working_copy(project, selected)
    if adapter.root != Path(detection["roots"][selected]):
        raise ValueError("检测期间工作副本已变化，请重新准备")
    work = Path(tempfile.mkdtemp(prefix="CodeReview-"))
    try:
        return _prepare_files(adapter, work)
    except Exception:
        shutil.rmtree(work, ignore_errors=True)
        raise


def _prepare_files(adapter, work):
    statuses = adapter.statuses()
    batch = uuid.uuid4().hex
    records, index, catalog = [], [], {}
    draft = {"batch": batch, "taskSummary": "", "fileExplanations": [],
             "businessGroups": [], "qualityFindings": []}
    with (work / "changes.diff").open("w", encoding="utf-8", newline="") as output:
        for n, status in enumerate(statuses, 1):
            before, after = adapter.base_bytes(status), adapter.current_bytes(status)
            fact = make_fact(status.vcs, status.changeType, status.oldPath, status.newPath,
                             status.status, before, after, status.staged, status.unstaged)
            records.append(fact)
            key = f"F{n}"
            path = fact.newPath or fact.oldPath
            if fact.oldPath and fact.newPath and fact.oldPath != fact.newPath:
                path = f"{fact.oldPath} -> {fact.newPath}"
            index.append([key, fact.status, path])
            draft["fileExplanations"].append({"changeId": key, "origin": "", "summary": "", "functions": []})
            points, reason = enumerate_diff_points(fact.to_dict(), before, after, with_source=True, prefix=key+"-")
            catalog[key] = {"changeId": fact.changeId, "path": path, "baseSha256": fact.baseSha256,
                            "currentSha256": fact.currentSha256, "points": points, "reason": reason}
            _write_diff(output, key, fact, before, after)
    facts = fact_record(adapter, records)
    write_json_atomic(work / "facts.json", dict(facts, batch=batch))
    write_json_atomic(work / "analysis.json", draft)
    write_json_atomic(work / "diff_points.json", {"batch": batch, "factsFingerprint": facts["factsFingerprint"],
                      "pointRuleVersion": POINT_RULE_VERSION, "files": catalog})
    return {"diffPoints": str(work / "diff_points.json"), "work": str(work), "vcs": adapter.vcs, "root": str(adapter.root), "files": index}


def _expand(draft, facts, catalog=None):
    if draft.pop("batch", None) != facts["batch"] or facts_fingerprint(facts["changes"]) != facts["factsFingerprint"]:
        raise ValueError("分析批次或采集清单不匹配，请检查工作目录")
    refs = {f"F{i}": item for i, item in enumerate(facts["changes"], 1)}
    errors, seen, included, grouped = [], set(), set(), set()

    def resolve(key):
        if key not in refs:
            errors.append(f"无效编号 {key}")
            return None
        return refs[key]["changeId"]

    def required(item, label, *fields):
        for field in fields:
            if not isinstance(item.get(field), str) or not item[field].strip():
                errors.append(f"{label} 缺少 {field}")

    required(draft, "分析", "taskSummary")
    for section in ("fileExplanations", "businessGroups", "qualityFindings"):
        if not isinstance(draft.get(section), list) or not all(isinstance(i, dict) for i in draft[section]):
            raise ValueError(f"{section} 必须是对象数组")
    for item in draft.get("fileExplanations", []):
        key = item.get("changeId")
        if key in seen:
            errors.append(f"重复文件 {key}")
        seen.add(key)
        if item.get("diffExplanations", []) != [] and key in refs:
            entry = (catalog or {}).get("files", {}).get(key)
            if (not entry or catalog.get("batch") != facts["batch"]
                    or catalog.get("factsFingerprint") != facts["factsFingerprint"]
                    or catalog.get("pointRuleVersion") != POINT_RULE_VERSION
                    or any(entry.get(k) != refs[key][k] for k in ("changeId", "baseSha256", "currentSha256"))
                    or any(not point.startswith(key+"-") for point in entry["points"])):
                errors.append(f"{key} 差异点清单不匹配，请找回配套目录或重新 prepare")
            else:
                errors.extend(expand_point_references(item, entry, key, draft["qualityFindings"]))
        item["changeId"] = resolve(key)
        required(item, key, "summary")
        if item.get("origin") not in ORIGINS:
            errors.append(f"{key} 需填写有效归属")
        elif item["origin"] in ("ai", "mixed"):
            included.add(key)
        if not isinstance(item.get("functions"), list):
            errors.append(f"{key} 缺少 functions 数组")
        else:
            for index, function in enumerate(item["functions"]):
                field = f"{key} functions[{index}]"
                if not isinstance(function, dict):
                    errors.append(f'{field} 应为对象，例如 {{"name":"retry","summary":"限制重试次数"}}')
                    continue
                required(function, field, "name", "summary")
    for key in sorted(refs.keys() - seen):
        errors.append(f"漏填 {key}")
    complete_group_ids = True
    for section in ("businessGroups", "qualityFindings"):
        ids = set()
        for item in draft[section]:
            label = item.get("id")
            if not isinstance(label, str):
                errors.append(f"{section} id 应为字符串")
                continue
            if label in ids:
                errors.append(f"{section} 重复编号 {label}")
            ids.add(label)
            if section == "businessGroups":
                required(item, section, "id", "title")
                keys = item.get("fileIds", [])
                if not isinstance(keys, list) or not keys:
                    errors.append(f"{label} fileIds 应为非空数组")
                    complete_group_ids = False
                    continue
                unique = set()
                resolved = []
                for index, key in enumerate(keys):
                    field = f"{label} fileIds[{index}]"
                    if not isinstance(key, str) or not key.strip():
                        errors.append(f'{field} 应直接填写短编号字符串，例如 "F1"')
                        complete_group_ids = False
                        continue
                    if key in unique:
                        errors.append(f"{field} 重复编号 {key}")
                        continue
                    unique.add(key)
                    resolved.append(resolve(key))
                grouped.update(unique)
                item["fileIds"] = resolved
            else:
                required(item, section, "id", "basis", "consequence")
                if item.get("status") not in ("inference", "verified") or item.get("changeId") not in included:
                    errors.append(f"{label} 建议状态或归属有误")
                item["changeId"] = resolve(item.get("changeId"))
    # 无法解析全部编号时，不能据此断言某个文件漏分组。
    mismatches = included ^ grouped if complete_group_ids else grouped - included
    for key in sorted(mismatches):
        errors.append(f"{key} 纳入范围与业务分组不一致")
    if errors:
        raise ValueError("；".join(errors))
    return draft


def deliver(work, theme):
    work = Path(work)
    facts = read_json(work / "facts.json")
    catalog = work / "diff_points.json"
    analysis = _expand(read_json(work / "analysis.json"), facts, read_json(catalog) if catalog.exists() else None)
    result = build_report(facts["projectPath"], theme, facts["vcs"], analysis, prepared=facts)
    origins = {i["changeId"]: i["origin"] for i in analysis["fileExplanations"]}
    result["counts"] = dict(Counter(origins.values()))
    result["attention"] = [[origins[i["changeId"]], i["newPath"] or i["oldPath"]]
                           for i in facts["changes"] if origins[i["changeId"]] != "ai"]
    result["findings"] = len(analysis["qualityFindings"])
    return result
