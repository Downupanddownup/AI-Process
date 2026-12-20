from __future__ import annotations

import json
from pathlib import Path
import socket
import subprocess
import time


def run(args, cwd=None):
    process = subprocess.run([str(value) for value in args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if process.returncode:
        raise AssertionError(f"{args}: {process.stderr.decode('utf-8', 'replace')}")
    return process


def git_repo(root: Path) -> Path:
    root.mkdir(parents=True)
    run(["git", "init"], root)
    run(["git", "config", "user.name", "Code Review Tests"], root)
    run(["git", "config", "user.email", "tests@example.invalid"], root)
    (root / "src").mkdir()
    (root / "src" / "app.py").write_text("def greet(name):\n    return '你好' + name\n", encoding="utf-8")
    (root / "src" / "staged.py").write_text("value = 1\n", encoding="utf-8")
    run(["git", "add", "-A"], root)
    run(["git", "commit", "-m", "initial"], root)
    (root / "src" / "app.py").write_text("def greet(name):\n    audit(name)\n    return '你好，审查' + name\n", encoding="utf-8")
    return root


def analysis_for(facts: dict) -> dict:
    ids = [item["changeId"] for item in facts["changes"]]
    return {
        "taskSummary": "验证问候业务审查报告",
        "fileExplanations": [{"changeId": value, "origin": "ai", "summary": "调整问候并增加审计", "functions": [{"name": "greet", "summary": "追加 audit 调用"}]} for value in ids],
        "businessGroups": [{"id": "greeting", "title": "问候业务", "fileIds": ids}],
        "qualityFindings": [{"id": "F-001", "changeId": ids[0], "basis": "验证建议关联", "consequence": "无", "status": "inference"}],
    }


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def start_svn(root: Path):
    server_root = root / "server"
    repository = server_root / "repo"
    server_root.mkdir(parents=True)
    run(["svnadmin", "create", repository])
    (repository / "conf" / "svnserve.conf").write_text("[general]\nanon-access = write\nauth-access = write\nrealm = Tests\n", encoding="utf-8")
    port = free_port()
    process = subprocess.Popen(["svnserve", "-d", "--foreground", "--root", str(server_root), "--listen-host", "127.0.0.1", "--listen-port", str(port)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    for _ in range(50):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.1):
                break
        except OSError:
            time.sleep(0.05)
    else:
        raise AssertionError("svnserve 未启动")
    return process, f"svn://127.0.0.1:{port}/repo"


def stop_process(process):
    process.terminate()
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=5)
    if process.stdout:
        process.stdout.close()
    if process.stderr:
        process.stderr.close()
