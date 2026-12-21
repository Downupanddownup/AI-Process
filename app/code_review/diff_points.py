"""One numbered point per block visited by the snapshot viewer."""
from .diff_engine import build_alignment, difference_blocks
from .snapshot_store import SnapshotError, decode_text, normalize_newlines

POINT_RULE_VERSION = 1


def block_ranges(rows, start, end):
    ranges = {}
    for side, field in (("before", "leftNumber"), ("after", "rightNumber")):
        lines = [rows[i][field] for i in range(start, end) if rows[i][field] is not None]
        ranges[side] = [lines[0], lines[-1]] if lines else None
    return ranges


def enumerate_diff_points(fact, before, after, *, with_source=False, prefix=""):
    if fact["changeType"] in ("added", "deleted"):
        return {}, "整文件新增或删除，使用文件说明"
    try:
        texts = [normalize_newlines(decode_text(data, fact["binary"])[0]) for data in (before, after)]
    except SnapshotError as exc:
        return {}, str(exc)
    aligned = build_alignment(*texts)
    if aligned["downgraded"]:
        return {}, aligned["reason"]
    rows = aligned["rows"]
    points = {}
    for number, (start, end) in enumerate(difference_blocks(rows), 1):
        point = block_ranges(rows, start, end)
        if with_source:
            point["contextBefore"] = [r["left"] for r in rows[max(0, start-2):start] if r["kind"] == "equal"]
            point["removed"] = [r["left"] for r in rows[start:end] if r["left"] is not None]
            point["inserted"] = [r["right"] for r in rows[start:end] if r["right"] is not None]
            point["contextAfter"] = [r["right"] for r in rows[end:end+2] if r["kind"] == "equal"]
        points[f"{prefix}D{number:02}"] = point
    return points, "" if points else "没有可见行差异"


def referenced_ranges(notes, points):
    return {key: {side: points[key][side] for side in ("before", "after")}
            for note in notes for key in [note["primaryPointId"], *note.get("relatedPointIds", [])]}
