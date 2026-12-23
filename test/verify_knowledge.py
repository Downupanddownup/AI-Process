"""Run on Windows with AutoHotkey v2. All writes target a temporary app copy."""
import json
import shutil
import subprocess
import tempfile
from pathlib import Path


def snapshot(root):
    return {p.relative_to(root).as_posix(): p.read_bytes()
            for p in root.rglob("*") if p.is_file()}


def verify(root):
    app = Path(__file__).resolve().parents[1] / "app"
    for folder in ("cli/Knowledge", "modules/knowledge", "lib"):
        shutil.copytree(app / folder, root / folder)
    cli = root / "cli/Knowledge"
    module = root / "modules/knowledge"
    data = module / "data"
    key = "isolation_fixture"
    assert not (data / key).exists()

    def call(name, payload, changes=(), error=""):
        before = snapshot(data)
        args = payload
        if isinstance(payload, dict):
            request = root / "request.json"
            request.write_text(json.dumps({"key": key, **payload}, ensure_ascii=False), encoding="utf8")
            args = ["--request", str(request)]
        out = root / "result.txt"
        out.unlink(missing_ok=True)
        command = [str(cli / name / (name + ".bat")), *args, "--out", str(out)]
        result = subprocess.run(command, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        message = out.read_text(encoding="utf-8-sig") if out.exists() else "no output"
        assert (result.returncode != 0) == bool(error) and error in message, (name, message)
        after = snapshot(data)
        changed = {p for p in before.keys() | after.keys() if before.get(p) != after.get(p)}
        assert changed == {key + "/" + p for p in changes}, (name, changed, message)
        return message

    ref = dict(id="shared", name="检查", purpose="验证", body="内容")
    item = dict(name="测试", purpose="隔离", domain="通用", kind="技能",
                body="{{ref:shared}}", references=[ref])
    paths = ["references/shared/meta.json", "references/shared/body.md"]
    call("Create", {**item, "references": []}, error="引用不存在")
    call("Create", item, ["meta.json", "body.txt", *paths])
    call("Create", item, error="已存在")
    maintenance = dict(scene="maintenance", body="标题\n{{ref:shared}}\n\n{{ref:shared}}")
    call("Update", maintenance, ["maintenance.txt"])
    assert "| 1 | 2、4 |" in call("ReferenceUsage", [key, "--id", "shared"])
    call("Update", dict(body="只改使用"), ["body.txt"])
    call("DeleteReference", dict(id="shared"), error="maintenance.txt:2")
    call("Update", item, error="不支持字段")
    call("Update", dict(body="正文", maintenance="旧格式"), error="不支持字段")
    call("Update", dict(body=" \r\n"), error="非空")
    call("Update", dict(body="x", scene="unknown"), error="scene")
    call("Update", dict(body="{{ref:absent}}"), error="引用不存在")
    call("UpdateMeta", dict(name="换名"), ["meta.json"])
    call("CreateReference", ref, error="已存在")
    call("UpdateReference", {**ref, "body": "{{ref:shared}}"}, error="不得再写")
    call("UpdateReference", {**ref, "name": "新", "body": "新内容"}, paths)
    call("RemoveMaintenance", {}, ["maintenance.txt"])
    assert "没有变化" in call("RemoveMaintenance", {})
    assert "未引用" in call("ReferenceUsage", [key])
    call("DeleteReference", dict(id="shared"), paths)
    call("CreateReference", ref, paths)
    call("Update", maintenance, ["maintenance.txt"])
    call("Update", dict(scene="maintenance", body="变更"), ["maintenance.txt"])
    call("Update", dict(key="../other", body="非法"), error="格式无效")
    call("SetStatus", dict(status="disabled"), ["meta.json"])
    call("SetStatus", dict(status="enabled"), ["meta.json"])
    assert "maintenance" in call("History", ["--key", key])

    # Simulate a historical source pointing at this fixture. Preserve the original data outside the test.
    source = data / "legacy_source"
    source.mkdir()
    (source / "meta.json").write_text(json.dumps(dict(name="legacy", purpose="origin", status="disabled",
                                                     mergedInto=key, domain="test", kind="test")), encoding="utf8")
    (source / "body.txt").write_text("{{ref:shared}}", encoding="utf8")
    call("SetStatus", dict(status="disabled"), ["meta.json"])
    call("Delete", {}, error="合并来源")
    call("SetStatus", dict(status="enabled"), ["meta.json"])
    assert "未引用" in call("ReferenceUsage", [key])
    (data / key / "maintenance.txt").write_text("{{ref:missing}}", encoding="utf8")
    assert "缺失" in call("ReferenceUsage", [key])
    call("Update", maintenance, ["maintenance.txt"])

    # Inject exceptions in the isolated script only. Both candidate and published files are checked.
    for name, needle in [("KnowledgeMaintenance", "this.WriteMeta(refDir, meta)"),
                         ("KnowledgeChange", "this.Check(key, live)")]:
        script = module / "maintenance" / (name + ".ahk")
        original = script.read_bytes()
        assert original.count(needle.encode()) == 1
        script.write_bytes(original.replace(needle.encode(), needle.encode() + b'\n            throw Error("fault")'))
        call("UpdateReference", {**ref, "name": "改", "body": "改"}, error="fault")
        script.write_bytes(original)
    assert not list(module.glob(".knowledge-*"))
    log = module / "logs/maintenance.jsonl"
    log.rename(log.with_suffix(".backup"))
    log.mkdir()
    assert "日志失败" in call("Update", dict(body="已生效"), ["body.txt"])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        verify(Path(folder))
    print("Knowledge CLI isolation OK")
