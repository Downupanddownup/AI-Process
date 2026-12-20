from __future__ import annotations

import json
from pathlib import Path

from . import STATE_SCHEMA_VERSION
from .models import read_json, write_json_atomic


class ReviewStateError(RuntimeError):
    pass


class ReviewStateStore:
    def __init__(self, report_root: str | Path, report_id: str):
        self.report_root = Path(report_root)
        self.report_id = report_id
        self.path = self.report_root / "state" / "review.json"

    def initial(self, file_ids: list[str]) -> dict:
        return {
            "schemaVersion": STATE_SCHEMA_VERSION,
            "reportId": self.report_id,
            "files": {file_id: {"reviewed": False, "feedback": ""} for file_id in file_ids},
        }

    def load(self) -> dict:
        if not self.path.exists():
            raise ReviewStateError(f"审阅状态文件不存在：{self.path}")
        try:
            state = read_json(self.path)
        except (json.JSONDecodeError, UnicodeError) as exc:
            raise ReviewStateError(f"审阅状态文件损坏，原文件已保留：{self.path}") from exc
        if state.get("reportId") != self.report_id:
            raise ReviewStateError("审阅状态属于另一份报告")
        if state.get("schemaVersion") != STATE_SCHEMA_VERSION or not isinstance(state.get("files"), dict):
            raise ReviewStateError("审阅状态版本或结构不受支持")
        return state

    def save(self, state: dict) -> None:
        if state.get("reportId") != self.report_id:
            raise ReviewStateError("拒绝写入另一份报告的审阅状态")
        write_json_atomic(self.path, state)

    def set_reviewed(self, file_id: str, reviewed: bool) -> dict:
        state = self.load()
        if file_id not in state["files"]:
            raise ReviewStateError(f"未知审阅文件：{file_id}")
        state["files"][file_id]["reviewed"] = bool(reviewed)
        self.save(state)
        return state

    def set_feedback(self, file_id: str, feedback: str) -> dict:
        state = self.load()
        if file_id not in state["files"]:
            raise ReviewStateError(f"未知审阅文件：{file_id}")
        state["files"][file_id]["feedback"] = feedback
        self.save(state)
        return state
