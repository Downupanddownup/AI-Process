from __future__ import annotations

import difflib

MAX_DIFF_BYTES = 2 * 1024 * 1024
MAX_DIFF_LINES = 50000
MAX_INTRALINE_CHARS = 20000


def build_alignment(before: str, after: str) -> dict:
    if len(before.encode("utf-8")) > MAX_DIFF_BYTES or len(after.encode("utf-8")) > MAX_DIFF_BYTES:
        return {"downgraded": True, "reason": "单侧文本超过 2 MB", "rows": []}
    left = before.splitlines()
    right = after.splitlines()
    if len(left) > MAX_DIFF_LINES or len(right) > MAX_DIFF_LINES:
        return {"downgraded": True, "reason": "单侧文本超过 50000 行", "rows": []}
    rows = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, left, right).get_opcodes():
        if tag == "equal":
            rows.extend({"leftNumber": i + 1, "left": left[i], "rightNumber": j + 1, "right": right[j], "kind": tag}
                        for i, j in zip(range(i1, i2), range(j1, j2)))
        elif tag == "replace":
            size = max(i2 - i1, j2 - j1)
            for offset in range(size):
                li, rj = i1 + offset, j1 + offset
                rows.append({
                    "leftNumber": li + 1 if li < i2 else None,
                    "left": left[li] if li < i2 else None,
                    "rightNumber": rj + 1 if rj < j2 else None,
                    "right": right[rj] if rj < j2 else None,
                    "kind": tag,
                })
        elif tag == "delete":
            rows.extend({"leftNumber": i + 1, "left": left[i], "rightNumber": None, "right": None, "kind": tag}
                        for i in range(i1, i2))
        elif tag == "insert":
            rows.extend({"leftNumber": None, "left": None, "rightNumber": j + 1, "right": right[j], "kind": tag}
                        for j in range(j1, j2))
    return {"downgraded": False, "reason": None, "rows": rows}


def intraline_changes(left: str, right: str) -> list[tuple[str, int, int, int, int]]:
    if len(left) > MAX_INTRALINE_CHARS or len(right) > MAX_INTRALINE_CHARS:
        return []
    return [op for op in difflib.SequenceMatcher(None, left, right).get_opcodes() if op[0] != "equal"]

def prepare_alignment(before, after):
    alignment = build_alignment(before, after)
    for row in alignment["rows"]:
        if row["kind"] == "replace" and row["left"] is not None and row["right"] is not None:
            row["highlights"] = intraline_changes(row["left"], row["right"])
    return alignment


def difference_blocks(rows):
    blocks = []
    for index, row in enumerate(rows):
        if row["kind"] == "equal":
            continue
        if blocks and blocks[-1][1] == index:
            blocks[-1] = (blocks[-1][0], index + 1)
        else:
            blocks.append((index, index + 1))
    return blocks
