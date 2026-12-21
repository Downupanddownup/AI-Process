"""Validate references in either batch notation or snapshot notation."""
from collections import Counter

from .diff_points import POINT_RULE_VERSION, referenced_ranges


def explanation_errors(item, points, findings, label, reason=""):
    notes = item.get("diffExplanations", [])
    if not isinstance(notes, list):
        return [f"{label} diffExplanations 应为数组"]
    if not notes:
        return []
    if item.get("origin") not in ("ai", "mixed"):
        return [f"{label} 未纳入本轮，不可添加差异说明"]
    errors = []
    ids = Counter(f["id"] for f in findings if isinstance(f.get("id"), str))
    allowed = {f["id"] for f in findings if f.get("changeId") == item["changeId"]
               and isinstance(f.get("id"), str) and f["id"] and ids[f["id"]] == 1}
    choices = (f"{next(iter(points))} 至 {next(reversed(points))}" if points
               else f"无可用差异点，{reason}，请使用文件说明")
    for i, note in enumerate(notes, 1):
        at = f"{label} 第{i}条差异说明"
        if not isinstance(note, dict):
            errors.append(f"{at} 应为对象")
            continue
        if not isinstance(note.get("text"), str) or not note["text"].strip():
            errors.append(f"{at} text 不能为空")
        primary = note.get("primaryPointId")
        if not isinstance(primary, str) or primary not in points:
            errors.append(f"{at} primaryPointId {primary} 不存在，可选 {choices}")
        for field, available in (("relatedPointIds", points), ("findingIds", allowed)):
            values = note.get(field, [])
            if not isinstance(values, list):
                errors.append(f"{at} {field} 应为数组")
                continue
            seen = set()
            for value in values:
                if not isinstance(value, str) or value not in available:
                    options = choices if field == "relatedPointIds" else sorted(allowed)
                    errors.append(f"{at} {field} {value} 无效，可选 {options}")
                elif value in seen or (field == "relatedPointIds" and value == primary):
                    errors.append(f"{at} {field} 重复引用 {value}")
                else:
                    seen.add(value)
    return errors


def expand_point_references(item, entry, key, findings):
    points = entry["points"]
    errors = explanation_errors(item, points, findings, f"{key} {entry['path']}", entry["reason"])
    if errors:
        return errors + ["请重读 diff_points.json，修正 analysis.json 后在原批次重试 deliver"]
    notes = item["diffExplanations"]
    ranges = referenced_ranges(notes, points)
    prefix = key + "-"
    item["pointRanges"] = {k.removeprefix(prefix): v for k, v in ranges.items()}
    item["pointRuleVersion"] = POINT_RULE_VERSION
    for note in notes:
        note["primaryPointId"] = note["primaryPointId"].removeprefix(prefix)
        note["relatedPointIds"] = [v.removeprefix(prefix) for v in note.get("relatedPointIds", [])]
    return []


def snapshot_explanation_errors(item, points, findings, label, reason, *, building=False):
    errors = explanation_errors(item, points, findings, label, reason)
    if errors or not item.get("diffExplanations"):
        return errors
    ranges = referenced_ranges(item["diffExplanations"], points)
    if building:
        item.setdefault("pointRanges", ranges)
        item.setdefault("pointRuleVersion", POINT_RULE_VERSION)
    if item.get("pointRuleVersion") != POINT_RULE_VERSION or item.get("pointRanges") != ranges:
        errors.append(f"{label} 差异点范围或规则已变化，请重新 prepare 并复核")
    return errors
