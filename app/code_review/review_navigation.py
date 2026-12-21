"""审阅顺序和范围说明只依赖报告数据。"""


def file_neighbors(order, current, eligible):
    # Keep the displayed file as anchor even if marking it hides its list row.
    visible = [key for key in order if key == current or key in eligible]
    index = visible.index(current)
    previous = visible[index - 1] if index else None
    following = visible[index + 1] if index + 1 < len(visible) else None
    return previous, following, f"{index + 1} / {len(visible)}"


def scope_sections(analysis, paths, outside):
    items = analysis["fileExplanations"]
    mixed = [paths[x["changeId"]] for x in items if x["origin"] == "mixed"]
    lines = [analysis.get("taskSummary", "").strip()]
    if mixed:
        lines.append(f"含此前未提交改动 {len(mixed)} 个，双栏显示累计差异 · " + "、".join(mixed))
    excluded = {}
    pending = {}
    for item in items:
        if item["origin"] in ("preexisting", "unknown"):
            group = excluded if item["origin"] == "preexisting" else pending
            group[paths[item["changeId"]]] = item.get("summary", "")
    for key, group in (("exclusions", excluded), ("unresolved", pending)):
        for entry in analysis.get(key, []):
            if isinstance(entry, dict):
                path = entry.get("path") or paths.get(entry.get("changeId"))
                reason = entry.get("reason", "")
                if path:
                    group[path] = reason or group.get(path, "")
                elif reason:
                    group.setdefault(reason, "")
            else:
                group.setdefault(str(entry), "")
    details = []
    for label, group, target in (("原有排除", excluded, details), ("待核实", pending, lines)):
        by_reason = {}
        for path, reason in group.items():
            by_reason.setdefault(reason, []).append(path)
        for reason, names in by_reason.items():
            target.append(f"{label} {len(names)} 项 · " + "、".join(names) + (f"（{reason}）" if reason else ""))
    if outside:
        lines.append("当前快照清单外 · " + "、".join(dict.fromkeys(outside)))
    return "\n".join(filter(None, lines)), len(excluded), "\n".join(details)


def scope_text(analysis, paths, outside):
    """Full plain-text scope, including excluded paths and reasons."""
    summary, _, details = scope_sections(analysis, paths, outside)
    return "\n".join(filter(None, (summary, details)))
