from __future__ import annotations

from configparser import ConfigParser, Error as ConfigError
import fnmatch
import os
from pathlib import Path
import xml.etree.ElementTree as ET

from .working_copy import VcsError


DEFAULT_GLOBAL_IGNORES = (
    "*.o", "*.lo", "*.la", "*.al", ".libs", "*.so", "*.so.[0-9]*", "*.a",
    "*.pyc", "*.pyo", "__pycache__", "*.rej", "*~", "#*#", ".#*", ".*.swp", ".DS_Store",
)


class SvnIgnoreRules:
    def __init__(self, patterns=()):
        self.patterns = tuple(dict.fromkeys(pattern for pattern in patterns if pattern))

    def matches_basename(self, name: str) -> bool:
        return any(matches_basename(name, pattern) for pattern in self.patterns)


def matches_basename(name: str, pattern: str) -> bool:
    return fnmatch.fnmatchcase(name, pattern)


def property_patterns(value: str | None):
    if not value:
        return []
    return [line.strip() for line in value.splitlines() if line.strip()]


def client_patterns(value: str | None):
    return value.split() if value else []


def _config_value(path: Path):
    if not path.is_file():
        return None
    parser = ConfigParser(interpolation=None, strict=False)
    try:
        with path.open(encoding="utf-8-sig") as stream:
            parser.read_file(stream)
    except (OSError, UnicodeError, ConfigError) as exc:
        raise VcsError(f"无法读取 SVN 客户端忽略配置 {path}：{exc}") from exc
    if parser.has_option("miscellany", "global-ignores"):
        return parser.get("miscellany", "global-ignores")
    return None


def _registry_value(root, path: str):
    if os.name != "nt":
        return None
    import winreg

    try:
        with winreg.OpenKey(root, path) as key:
            value, _ = winreg.QueryValueEx(key, "global-ignores")
            return str(value)
    except FileNotFoundError:
        return None
    except OSError as exc:
        raise VcsError(f"无法读取 SVN 注册表忽略配置 {path}：{exc}") from exc


def load_client_global_ignores(config_dir: str | Path | None = None) -> SvnIgnoreRules:
    value = None
    if config_dir is not None:
        value = _config_value(Path(config_dir) / "config")
    else:
        candidates = []
        program_data = os.environ.get("PROGRAMDATA")
        all_users = os.environ.get("ALLUSERSPROFILE")
        app_data = os.environ.get("APPDATA")
        if program_data:
            candidates.append(Path(program_data) / "Subversion" / "config")
        if all_users:
            candidates.append(Path(all_users) / "Application Data" / "Subversion" / "config")
        if app_data:
            candidates.append(Path(app_data) / "Subversion" / "config")
        for path in dict.fromkeys(candidates):
            configured = _config_value(path)
            if configured is not None:
                value = configured
        if os.name == "nt":
            import winreg

            registry_path = r"Software\Tigris.org\Subversion\Config\Miscellany"
            for root in (winreg.HKEY_LOCAL_MACHINE, winreg.HKEY_CURRENT_USER):
                configured = _registry_value(root, registry_path)
                if configured is not None:
                    value = configured
    patterns = client_patterns(value) if value is not None else list(DEFAULT_GLOBAL_IGNORES)
    return SvnIgnoreRules(patterns)


def load_descendant_ignore_rules(parent: Path, run_property, client_rules: SvnIgnoreRules) -> SvnIgnoreRules:
    process = run_property([
        "propget", "--xml", "--show-inherited-props", "svn:global-ignores", parent,
    ])
    try:
        root = ET.fromstring(process.stdout.decode("utf-8", "replace"))
    except ET.ParseError as exc:
        raise VcsError(f"无法解析 {parent} 的 SVN 继承忽略规则：{exc}") from exc
    patterns = list(client_rules.patterns)
    for element in root.iter():
        if element.tag in ("property", "inherited_property") and element.attrib.get("name") == "svn:global-ignores":
            patterns.extend(property_patterns(element.text))
    return SvnIgnoreRules(patterns)
