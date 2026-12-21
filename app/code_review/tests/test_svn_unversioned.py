import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

from app.code_review.models import write_json_atomic
from app.code_review.refresh_service import latest_texts, refresh_report
from app.code_review.report_builder import ReportBuildError, build_report, export_facts
from app.code_review.snapshot_store import snapshot_text
from app.code_review.tests.helpers import analysis_for, run
from app.code_review.vcs.svn import SvnWorkingCopy
from app.code_review.vcs.svn_ignore import load_client_global_ignores
import app.code_review.vcs.svn_unversioned as svn_unversioned
from app.code_review.vcs.working_copy import ChangeStatus, VcsError


class SvnUnversionedDirectoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.config = self.root / "cfg"
        self.config.mkdir()
        (self.config / "config").write_text("[miscellany]\nglobal-ignores = *.tmp\n", encoding="utf-8")
        self.repo = self.root / "repo"
        run(["svnadmin", "create", self.repo])
        self.url = self.repo.as_uri()
        self.a = self.root / "A"
        self.b = self.root / "B"
        self.svn("checkout", self.url, self.a)
        (self.a / "ui").mkdir()
        self.svn("add", self.a / "ui")
        self.svn("propset", "svn:ignore", "dist", self.a / "ui")
        self.svn("propset", "svn:global-ignores", "node_modules", self.a)
        self.svn("commit", self.a, "-m", "initial")
        self.svn("checkout", self.url, self.b)
        samples = {
            "ui/dist/root.js": b"root",
            "ui/control.tmp": b"control",
            "ui/node_modules/top.js": b"top",
            "ui/feature/src/main.js": b"main",
            "ui/feature/dist/nested.js": b"nested",
            "ui/feature/empty.txt": b"",
            "ui/feature/node_modules/demo.js": b"demo",
            "ui/feature/src/node_modules/sub.js": b"sub",
            "ui/feature/debug.tmp": b"debug",
            "ui/feature/src/second.tmp": b"second",
        }
        for work_copy in (self.a, self.b):
            for relative, content in samples.items():
                path = work_copy / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
        self.expected = [
            "ui/feature/dist/nested.js",
            "ui/feature/empty.txt",
            "ui/feature/src/main.js",
        ]
        self.adapter_a = SvnWorkingCopy(self.a, self.config)
        self.adapter_b = SvnWorkingCopy(self.b, self.config)

    def tearDown(self):
        self.temp.cleanup()

    def svn(self, *args):
        return run(["svn", "--config-dir", self.config, *args])

    def native_added_files(self):
        self.svn("add", self.b / "ui" / "feature")
        process = self.svn("status", "--xml", self.b / "ui" / "feature")
        xml = ET.fromstring(process.stdout.decode("utf-8", "replace"))
        return sorted(
            (self.b / entry.attrib["path"]).relative_to(self.b).as_posix()
            for entry in xml.findall(".//entry")
            if (self.b / entry.attrib["path"]).is_file()
        )

    def test_unversioned_and_added_match_native_recursive_add(self):
        native = self.native_added_files()
        self.assertEqual(self.expected, native)

        with patch("app.code_review.vcs.svn_unversioned.path_kind", wraps=svn_unversioned.path_kind) as inspected:
            before = self.adapter_a.statuses()
        after = self.adapter_b.statuses()

        self.assertEqual(self.expected, sorted(change.newPath for change in before))
        self.assertEqual(self.expected, sorted(change.newPath for change in after))
        self.assertEqual({"unversioned"}, {change.status for change in before})
        self.assertEqual({"added"}, {change.status for change in after})
        self.assertEqual({"added"}, {change.changeType for change in before + after})
        inspected_paths = {Path(call.args[0]) for call in inspected.call_args_list}
        self.assertNotIn(self.a / "ui/feature/node_modules", inspected_paths)
        self.assertNotIn(self.a / "ui/feature/src/node_modules", inspected_paths)

        facts = self.adapter_a.changes()
        self.assertEqual(3, len(facts))
        self.assertEqual(b"main", self.adapter_a.current_bytes(
            next(change for change in facts if change.newPath == "ui/feature/src/main.js")))
        self.assertEqual(b"", self.adapter_a.base_bytes(facts[0]))

    def test_command_count_does_not_grow_with_nested_file_count(self):
        for count in (11, 50):
            directory = self.a / "ui/feature/src/files"
            directory.mkdir(exist_ok=True)
            for index in range(count):
                (directory / f"{index}.txt").write_text("new", encoding="utf-8")
            with patch("subprocess.run", wraps=subprocess.run) as commands:
                changes = self.adapter_a.statuses()
            self.assertEqual(3 + count, len(changes))
            self.assertEqual(2, commands.call_count)

    def test_controlled_file_matching_client_ignore_remains_modified(self):
        path = self.a / "ui/controlled.tmp"
        path.write_text("before", encoding="utf-8")
        self.svn("add", path)
        self.svn("commit", self.a, "-m", "controlled")
        path.write_text("after", encoding="utf-8")

        change = next(change for change in self.adapter_a.statuses() if change.newPath == "ui/controlled.tmp")

        self.assertEqual("modified", change.changeType)
        self.assertEqual("modified", change.status)

    def test_empty_binary_chinese_and_space_paths_are_files(self):
        paths = {
            "ui/feature/中文 目录/空文件.txt": b"",
            "ui/feature/中文 目录/binary.dat": b"\x00\x01",
            "ui/feature/empty-directory": None,
        }
        for relative, content in paths.items():
            path = self.a / relative
            if content is None:
                path.mkdir()
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)

        changes = self.adapter_a.changes()
        by_path = {change.newPath: change for change in changes}

        self.assertIn("ui/feature/中文 目录/空文件.txt", by_path)
        self.assertIn("ui/feature/中文 目录/binary.dat", by_path)
        self.assertTrue(by_path["ui/feature/中文 目录/binary.dat"].binary)
        self.assertNotIn("ui/feature/empty-directory", by_path)

    def test_nested_working_copy_is_not_entered(self):
        nested = self.a / "ui/feature/nested-wc"
        self.svn("checkout", self.url, nested)
        (nested / "inside.txt").write_text("outside scope", encoding="utf-8")

        paths = [change.newPath for change in self.adapter_a.statuses()]

        self.assertNotIn("ui/feature/nested-wc/inside.txt", paths)

    def test_reparse_point_is_not_followed(self):
        if os.name != "nt":
            self.skipTest("Windows 目录联接样例")
        outside = self.root / "outside"
        outside.mkdir()
        (outside / "secret.txt").write_text("outside", encoding="utf-8")
        link = self.a / "ui/feature/link"
        process = subprocess.run(["cmd", "/c", "mklink", "/J", str(link), str(outside)],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if process.returncode:
            self.skipTest("当前环境不能创建目录联接")

        paths = [change.newPath for change in self.adapter_a.statuses()]

        self.assertNotIn("ui/feature/link/secret.txt", paths)

    def test_scan_failure_reports_relative_path(self):
        target = self.a / "ui/feature/src"
        original = os.scandir

        def fail(path):
            if Path(path) == target:
                raise PermissionError("simulated")
            return original(path)

        with patch("app.code_review.vcs.svn_unversioned.os.scandir", side_effect=fail):
            with self.assertRaisesRegex(VcsError, "ui/feature/src"):
                self.adapter_a.statuses()

    def test_current_read_failure_is_not_empty_content(self):
        change = ChangeStatus("svn", "added", None, "ui/feature/missing.txt", "unversioned")
        with self.assertRaisesRegex(VcsError, "ui/feature/missing.txt"):
            self.adapter_a.current_bytes(change)

    def test_relative_path_cannot_escape_working_copy(self):
        with self.assertRaises(VcsError):
            self.adapter_a._relative(self.root / "outside.txt")

    def test_multilevel_inherited_rules_match_native_add(self):
        self.svn("propset", "svn:global-ignores", "*.ui-ignore", self.a / "ui")
        self.svn("commit", self.a, "-m", "ui inherited ignores")
        self.svn("update", self.b)
        for work_copy in (self.a, self.b):
            ignored = work_copy / "ui/feature/src/deep/ignored.ui-ignore"
            ignored.parent.mkdir(parents=True, exist_ok=True)
            ignored.write_text("ignored", encoding="utf-8")
        native = self.native_added_files()

        actual = sorted(change.newPath for change in self.adapter_a.statuses())

        self.assertEqual(native, actual)
        self.assertNotIn("ui/feature/src/deep/ignored.ui-ignore", actual)

    def test_rule_queries_are_cached_per_versioned_parent(self):
        (self.a / "ui/another").mkdir()
        (self.a / "ui/another/main.js").write_text("another", encoding="utf-8")
        (self.a / "other").mkdir()
        (self.a / "other/new.js").write_text("other", encoding="utf-8")

        with patch("subprocess.run", wraps=subprocess.run) as commands:
            changes = self.adapter_a.statuses()

        self.assertIn("ui/another/main.js", {change.newPath for change in changes})
        self.assertIn("other/new.js", {change.newPath for change in changes})
        self.assertEqual(3, commands.call_count)

    def test_pattern_matching_against_native_add(self):
        self.svn("propset", "svn:global-ignores", "node_modules\nname with space\n[ab].dat\n*.CASE", self.a)
        self.svn("commit", self.a, "-m", "patterns")
        self.svn("update", self.b)
        samples = [
            "ui/feature/name with space/ignored.js",
            "ui/feature/a.dat",
            "ui/feature/b.dat",
            "ui/feature/c.dat",
            "ui/feature/.hidden.tmp",
            "ui/feature/UPPER.TMP",
            "ui/feature/literal.CASE",
            "ui/feature/plain.txt",
        ]
        for work_copy in (self.a, self.b):
            for relative in samples:
                path = work_copy / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(relative, encoding="utf-8")
        native = self.native_added_files()

        actual = sorted(change.newPath for change in self.adapter_a.statuses())

        self.assertEqual(native, actual)
        self.assertIn("ui/feature/c.dat", actual)
        self.assertIn("ui/feature/plain.txt", actual)
        self.assertNotIn("ui/feature/name with space/ignored.js", actual)

    def test_explicit_empty_client_rules_differ_from_defaults(self):
        empty = self.root / "empty-config"
        empty.mkdir()
        (empty / "config").write_text("[miscellany]\nglobal-ignores =\n", encoding="utf-8")
        self.assertEqual((), load_client_global_ignores(empty).patterns)
        self.assertIn("*.pyc", load_client_global_ignores(self.root / "missing").patterns)

    def test_repeated_facts_are_stable_and_stale_analysis_is_rejected(self):
        with patch("app.code_review.report_builder.open_working_copy", return_value=self.adapter_a):
            first = export_facts(self.a, "svn")
            second = export_facts(self.a, "svn")
            self.assertEqual(first, second)
            analysis = self.root / "stale-analysis.json"
            write_json_atomic(analysis, analysis_for(first))
            (self.a / "ui/feature/src/main.js").write_text("changed", encoding="utf-8")
            with self.assertRaises(ReportBuildError):
                build_report(self.a, self.root / "stale-theme", "svn", analysis, first["factsFingerprint"])

    def test_independent_report_uses_packaged_svn_modules(self):
        work_copy = self.root / "report-wc"
        self.svn("checkout", self.url, work_copy)
        for relative, content in {
            "ui/feature/main.js": b"before report",
            "ui/feature/empty.txt": b"",
            "ui/feature/binary.dat": b"\x00\x01",
        }.items():
            path = work_copy / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content)
        facts = export_facts(work_copy, "svn")
        self.assertEqual(3, len(facts["changes"]))
        analysis = self.root / "analysis.json"
        write_json_atomic(analysis, analysis_for(facts))
        result = build_report(work_copy, self.root / "theme", "svn", analysis, facts["factsFingerprint"])
        report_root = Path(result["reportRoot"])
        self.assertTrue((report_root / "viewer/vcs/svn_ignore.py").is_file())
        self.assertTrue((report_root / "viewer/vcs/svn_unversioned.py").is_file())
        report = json.loads((report_root / "data/report.json").read_text(encoding="utf-8"))
        snapshot = next(item for item in report["snapshots"] if item["newPath"] == "ui/feature/main.js")
        original = snapshot_text(report_root, snapshot, "after")

        (work_copy / "ui/feature/main.js").write_text("after report", encoding="utf-8")
        refreshed = refresh_report(report_root)
        self.assertEqual(["ui/feature/main.js"], [item["path"] for item in refreshed["snapshotDrift"]])
        latest = latest_texts(report_root, snapshot["changeId"])
        self.assertEqual("after report", latest.after)
        self.assertEqual(original, snapshot_text(report_root, snapshot, "after"))
        nested = work_copy / "ui/feature/new/nested.js"
        nested.parent.mkdir()
        nested.write_text("new", encoding="utf-8")
        self.assertEqual(4, refresh_report(report_root)["currentChangeCount"])

        code = (
            "import json,sys;from pathlib import Path;"
            "root=Path(sys.argv[1]);sys.path.insert(0,str(root));"
            "from viewer.refresh_service import refresh_report;"
            "import viewer.vcs.svn as svn;"
            "print(json.dumps({'module':svn.__file__,'count':refresh_report(root)['currentChangeCount']}))"
        )
        env = os.environ.copy()
        env.pop("PYTHONPATH", None)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        process = subprocess.run(["python", "-B", "-c", code, str(report_root)], cwd=self.root,
                                 env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(0, process.returncode, process.stderr.decode("utf-8", "replace"))
        independent = json.loads(process.stdout.decode("utf-8"))
        self.assertTrue(Path(independent["module"]).is_relative_to(report_root))
        self.assertEqual(4, independent["count"])


if __name__ == "__main__":
    unittest.main()
