from __future__ import annotations

import configparser
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import shutil
import subprocess


class SourceEditorError(RuntimeError):
    pass


def source_editor_settings_path() -> Path:
    local = os.environ.get("LOCALAPPDATA")
    root = Path(local) if local else Path.home() / "AppData" / "Local"
    return root / "CodeReviewViewer" / "settings.ini"


def load_source_editor(settings_path: str | Path | None = None) -> str:
    path = Path(settings_path) if settings_path else source_editor_settings_path()
    if not path.exists():
        return ""
    config = configparser.ConfigParser(interpolation=None)
    try:
        with path.open("r", encoding="utf-8-sig") as handle:
            config.read_file(handle)
    except (OSError, configparser.Error) as exc:
        raise SourceEditorError(f"无法读取源码编辑器配置：{path}\n{exc}") from exc
    return config.get("SourceEditor", "Executable", fallback="").strip()


def save_source_editor(executable: str | Path, settings_path: str | Path | None = None) -> Path:
    editor = _validate_editor(executable)
    path = Path(settings_path) if settings_path else source_editor_settings_path()
    config = configparser.ConfigParser(interpolation=None)
    config["SourceEditor"] = {"Executable": str(editor)}
    temporary = path.with_name(path.name + ".tmp")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with temporary.open("w", encoding="utf-8", newline="\n") as handle:
            config.write(handle)
        temporary.replace(path)
    except OSError as exc:
        try:
            temporary.unlink()
        except OSError:
            pass
        raise SourceEditorError(f"无法保存源码编辑器配置：{path}\n{exc}") from exc
    return path


def source_editor_candidate() -> str:
    return shutil.which("idea64.exe") or shutil.which("idea64") or ""


def resolve_source_path(project_path: str | Path, change: dict) -> Path:
    relative = change.get("newPath")
    if change.get("changeType") == "deleted" or not relative:
        raise SourceEditorError("当前变更没有可打开的工作区新文件，已删除文件不能查看当前源码。")
    windows = PureWindowsPath(relative)
    if windows.is_absolute() or windows.drive or PurePosixPath(relative.replace("\\", "/")).is_absolute():
        raise SourceEditorError(f"报告中的源码路径不是仓库相对路径：{relative}")
    parts = PurePosixPath(relative.replace("\\", "/")).parts
    if not parts or any(part in ("..", "") for part in parts):
        raise SourceEditorError(f"报告中的源码路径无效或越界：{relative}")
    root = Path(project_path)
    try:
        resolved_root = root.resolve(strict=True)
    except OSError as exc:
        raise SourceEditorError(f"工作区仓库不可用：{root}\n{exc}") from exc
    if not resolved_root.is_dir():
        raise SourceEditorError(f"工作区仓库不是目录：{resolved_root}")
    candidate = resolved_root.joinpath(*parts)
    try:
        resolved = candidate.resolve(strict=True)
    except OSError as exc:
        raise SourceEditorError(f"当前源码不存在或不可访问：{candidate}\n{exc}") from exc
    if resolved == resolved_root or resolved_root not in resolved.parents:
        raise SourceEditorError(f"源码路径越出工作区仓库，已拒绝打开：{candidate}")
    if not resolved.is_file():
        raise SourceEditorError(f"当前源码不是普通文件：{resolved}")
    return resolved


def launch_source_editor(executable: str | Path, source: str | Path):
    editor = _validate_editor(executable)
    target = Path(source)
    if not target.is_file():
        raise SourceEditorError(f"当前源码不存在：{target}")
    try:
        return subprocess.Popen([str(editor), str(target)], shell=False)
    except OSError as exc:
        raise SourceEditorError(f"无法启动源码编辑器：{editor}\n{exc}") from exc


def _validate_editor(executable: str | Path) -> Path:
    editor = Path(executable)
    if not editor.is_absolute() or not editor.is_file():
        raise SourceEditorError(f"源码编辑器程序无效或已失效：{editor}")
    return editor
