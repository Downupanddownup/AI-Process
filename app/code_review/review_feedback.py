from __future__ import annotations

from dataclasses import dataclass
import os
from threading import Lock
from pathlib import Path
import re
import stat


_VERSION_FILE = re.compile(r"^v([1-9]\d*)\.md$")


class FeedbackError(RuntimeError):
    pass


class FeedbackWriteError(FeedbackError):
    def __init__(self, message, partial_possible=False):
        super().__init__(message)
        self.partial_possible = partial_possible


@dataclass(frozen=True)
class ReplyTarget:
    directory: Path
    version: int
    path: Path
    device: int
    inode: int


@dataclass(frozen=True)
class CodeReference:
    report_id: str
    comparison: str
    path: str
    first_line: int
    last_line: int
    code: str

    def header(self):
        lines = f"第 {self.first_line} 行" if self.first_line == self.last_line else f"第 {self.first_line}–{self.last_line} 行"
        return "\n".join((
            f"引用：{self.report_id}｜{self.comparison}",
            f"位置：{self.path} {lines}",
            self.code,
        ))

    def render(self, opinion):
        return f"{self.header()}\n我：{opinion.strip()}"


@dataclass(frozen=True)
class DiffExplanationReference:
    report_id: str
    explanation_id: str
    path: str
    locations: str
    excerpt: str

    def header(self):
        return (f"引用：{self.report_id}｜当轮快照·差异说明 {self.explanation_id}\n"
                f"位置：{self.path}｜{self.locations}\n{self.excerpt}")

    def render(self, opinion):
        return f"{self.header()}\n我：{opinion.strip()}"


@dataclass(frozen=True)
class QualityReference:
    report_id: str
    finding_id: str
    status: str
    path: str
    location: str
    basis: str
    consequence: str

    def header(self):
        status = "已验证" if self.status == "verified" else "待验证"
        lines = [f"引用：{self.report_id}｜{self.finding_id}｜{status}"]
        position = " · ".join(value for value in (self.path, self.location) if value)
        if position:
            lines.append(f"位置：{position}")
        lines.extend((f"依据：{self.basis}", f"后果：{self.consequence}"))
        return "\n".join(lines)

    def render(self, opinion):
        return f"{self.header()}\n我：{opinion.strip()}"


def resolve_reply_target(report_root: str | Path) -> ReplyTarget:
    root = Path(report_root).resolve()
    directory = root.parent
    try:
        children = list(directory.iterdir())
    except OSError as exc:
        raise FeedbackError(f"无法读取报告所在主题目录：{directory}\n{exc}") from exc
    versions = []
    for child in children:
        match = _VERSION_FILE.fullmatch(child.name)
        if match and child.is_file() and not child.is_symlink():
            versions.append(int(match.group(1)))
    if not versions:
        raise FeedbackError(f"未找到版本文档 vX.md，无法确定回复文件：{directory}")
    version = max(versions)
    path = directory / f"对v{version}的回复.txt"
    try:
        info = path.lstat()
    except FileNotFoundError as exc:
        raise FeedbackError(f"未找到《{path.name}》，请先在以下目录创建该回复文件：\n{directory}") from exc
    except OSError as exc:
        raise FeedbackError(f"无法检查回复文件：{path}\n{exc}") from exc
    if stat.S_ISLNK(info.st_mode) or not stat.S_ISREG(info.st_mode):
        raise FeedbackError(f"回复目标必须是主题目录内的普通文件，不能是目录或链接：\n{path}")
    return ReplyTarget(directory, version, path, info.st_dev, info.st_ino)


# Windows 的不同文件描述符可同时定位到同一个文件尾。核对和追加必须一起串行执行。
_feedback_append_lock = Lock()


def append_feedback(report_root: str | Path, expected: ReplyTarget, block: str) -> ReplyTarget:
    with _feedback_append_lock:
        return _append_to_verified_reply(report_root, expected, block)


def _append_to_verified_reply(report_root: str | Path, expected: ReplyTarget, block: str) -> ReplyTarget:
    current = resolve_reply_target(report_root)
    if (current.version, current.path, current.device, current.inode) != (
            expected.version, expected.path, expected.device, expected.inode):
        raise FeedbackError("回复文件或最新版本已经变化，意见尚未写入。请重新核对目标后提交。")
    flags = os.O_RDWR | os.O_APPEND | getattr(os, "O_BINARY", 0)
    try:
        descriptor = os.open(current.path, flags)
    except OSError as exc:
        raise FeedbackWriteError(f"无法以追加方式打开已有回复文件：{current.path}\n{exc}") from exc
    try:
        info = os.fstat(descriptor)
        if not stat.S_ISREG(info.st_mode) or (info.st_dev, info.st_ino) != (expected.device, expected.inode):
            raise FeedbackError("回复文件已被替换，意见尚未写入。请重新打开引用弹窗。")
        try:
            os.lseek(descriptor, 0, os.SEEK_SET)
            chunks = []
            while True:
                chunk = os.read(descriptor, 1024 * 1024)
                if not chunk:
                    break
                chunks.append(chunk)
            original = b"".join(chunks)
            text = original[3:] if original.startswith(b"\xef\xbb\xbf") else original
            text.decode("utf-8", "strict")
        except UnicodeDecodeError as exc:
            raise FeedbackWriteError(f"回复文件不是有效 UTF-8，意见尚未写入：{current.path}") from exc
        except OSError as exc:
            raise FeedbackWriteError(f"无法核对回复文件原内容与编码：{current.path}\n{exc}") from exc
        newline = "\r\n" if b"\r\n" in original else "\n"
        prefix = ""
        if original:
            if original.endswith((b"\r\n\r\n", b"\n\n")):
                prefix = ""
            elif original.endswith((b"\r\n", b"\n")):
                prefix = newline
            else:
                prefix = newline * 2
        payload = (prefix + block.strip() + newline * 2).encode("utf-8")
        try:
            os.lseek(descriptor, 0, os.SEEK_END)
            written = os.write(descriptor, payload)
        except OSError as exc:
            raise FeedbackWriteError(
                f"追加意见时发生错误，可能已有部分内容写入。请先检查文件尾部，勿直接重试：{current.path}\n{exc}",
                partial_possible=True,
            ) from exc
        if written != len(payload):
            raise FeedbackWriteError(
                f"回复文件写入不完整，请先检查文件尾部并手工保留意见，勿直接重试：{current.path}",
                partial_possible=True,
            )
        return current
    finally:
        os.close(descriptor)
