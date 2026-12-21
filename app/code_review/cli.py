from __future__ import annotations

import argparse
import json
from pathlib import Path
from subprocess import Popen
import sys

from .detect_vcs import detection_result
from .models import read_json, write_json_atomic
from .report_builder import build_report, export_facts
from .report_validator import validate_report
from .workflow import prepare, deliver


def _emit(value):
    print(json.dumps(value, ensure_ascii=False, indent=2))


def _launch(result):
    result["launched"] = False
    if not result["validation"]["valid"]:
        return
    try:
        Popen(["cmd", "/d", "/c", "启动报告.bat"], cwd=result["reportRoot"])
        result["launched"] = True
    except OSError as exc:
        result["launchError"] = str(exc)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="code-review")
    commands = parser.add_subparsers(dest="command", required=True)
    start = commands.add_parser("prepare")
    start.add_argument("--project", required=True)
    start.add_argument("--vcs", choices=["git", "svn"])
    finish = commands.add_parser("deliver")
    finish.add_argument("--work", required=True)
    finish.add_argument("--theme", required=True)
    finish.add_argument("--open", action="store_true")
    detect = commands.add_parser("detect-vcs")
    detect.add_argument("--project", required=True)
    facts = commands.add_parser("export-facts")
    facts.add_argument("--project", required=True)
    facts.add_argument("--vcs", choices=["git", "svn"])
    facts.add_argument("--out")
    build = commands.add_parser("build-report")
    build.add_argument("--project", required=True)
    build.add_argument("--theme", required=True)
    build.add_argument("--vcs", choices=["git", "svn"], required=True)
    build.add_argument("--analysis", required=True)
    build.add_argument("--expected-facts-fingerprint")
    validate = commands.add_parser("validate-report")
    validate.add_argument("--report", required=True)
    open_command = commands.add_parser("open-report")
    open_command.add_argument("--report", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "prepare":
            result = prepare(args.project, args.vcs)
            print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
            return 2 if result.get("requiresChoice") else 0
        elif args.command == "deliver":
            result = deliver(args.work, args.theme)
            if args.open:
                _launch(result)
            _emit(result)
            return int(not result["validation"]["valid"] or "launchError" in result)
        elif args.command == "detect-vcs":
            _emit(detection_result(args.project))
        elif args.command == "export-facts":
            result = export_facts(args.project, args.vcs)
            if args.out:
                write_json_atomic(Path(args.out), result)
            _emit(result)
        elif args.command == "build-report":
            _emit(build_report(args.project, args.theme, args.vcs, args.analysis, args.expected_facts_fingerprint))
        elif args.command == "validate-report":
            result = validate_report(args.report)
            _emit(result)
            if not result["valid"]:
                return 1
        elif args.command == "open-report":
            root = Path(args.report).resolve()
            validation = validate_report(root)
            if not validation["valid"]:
                _emit(validation)
                return 1
            result = {"reportRoot": str(root), "validation": validation}
            _launch(result)
            _emit(result)
            return int(not result["launched"])
        return 0
    except Exception as exc:
        print(json.dumps({"error": str(exc), "type": type(exc).__name__}, ensure_ascii=False), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
