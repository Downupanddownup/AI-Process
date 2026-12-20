from __future__ import annotations

import gzip
from pathlib import Path

from .models import safe_relative_path
from .vcs.working_copy import content_hash


class SnapshotError(RuntimeError):
    pass


def decode_text(data: bytes, declared_binary=False) -> tuple[str, str]:
    if declared_binary or b"\x00" in data[:8192]:
        raise SnapshotError("二进制内容不支持内置文本对比")
    candidates = []
    if data.startswith(b"\xef\xbb\xbf"):
        candidates = [("utf-8-sig", data)]
    elif data.startswith((b"\xff\xfe", b"\xfe\xff")):
        candidates = [("utf-16", data)]
    else:
        candidates = [("utf-8", data), ("gb18030", data)]
    for encoding, raw in candidates:
        try:
            return raw.decode(encoding), encoding
        except UnicodeDecodeError:
            continue
    raise SnapshotError("无法可靠解码文本")


def normalize_newlines(value: str) -> str:
    return value.replace("\r\n", "\n").replace("\r", "\n")


def newline_style(data: bytes) -> str:
    if b"\r\n" in data:
        return "CRLF"
    if b"\n" in data:
        return "LF"
    if b"\r" in data:
        return "CR"
    return "none"


def write_snapshot(report_root: Path, change_id_value: str, before: bytes, after: bytes, binary=False) -> dict:
    target = report_root / "data" / "snapshots" / change_id_value
    target.mkdir(parents=True, exist_ok=True)
    result = {"changeId": change_id_value, "binary": binary}
    for side, data in [("before", before), ("after", after)]:
        compression = "gzip" if len(data) >= 4096 else "none"
        suffix = ".txt.gz" if compression == "gzip" else ".txt"
        relative = f"data/snapshots/{change_id_value}/{side}{suffix}"
        path = safe_relative_path(report_root, relative)
        path.write_bytes(gzip.compress(data) if compression == "gzip" else data)
        encoding = None
        if not binary:
            try:
                _, encoding = decode_text(data)
            except SnapshotError:
                result["binary"] = True
        result[f"{side}Snapshot"] = relative
        result[f"{side}Sha256"] = content_hash(data)
        result[f"{side}Encoding"] = encoding
        result[f"{side}Newline"] = newline_style(data)
    return result


def read_snapshot(report_root: Path, record: dict, side: str) -> bytes:
    path = safe_relative_path(report_root, record[f"{side}Snapshot"])
    data = path.read_bytes()
    if path.suffix == ".gz":
        data = gzip.decompress(data)
    if content_hash(data) != record[f"{side}Sha256"]:
        raise SnapshotError(f"快照指纹不匹配：{record['changeId']} {side}")
    return data


def snapshot_text(report_root: Path, record: dict, side: str) -> str:
    data = read_snapshot(report_root, record, side)
    text, _ = decode_text(data, record.get("binary", False))
    return normalize_newlines(text)
