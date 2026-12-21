from pathlib import Path
import tempfile
import unittest

from app.code_review.models import read_json, write_json_atomic
from app.code_review.refresh_service import latest_texts, refresh_report
from app.code_review.report_builder import build_report, export_facts
from app.code_review.snapshot_store import snapshot_text
from app.code_review.tests.helpers import analysis_for, run
from app.code_review.vcs.svn import SvnWorkingCopy


class SvnReviewBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.config = self.root / "cfg"
        self.config.mkdir()

    def tearDown(self):
        self.temp.cleanup()

    def svn(self, *args):
        return run(["svn", "--config-dir", self.config, *args])

    def make_work_copy(self, name, wc_name="wc"):
        repo = self.root / f"{name}-repo"
        wc = self.root / wc_name
        run(["svnadmin", "create", repo])
        self.svn("mkdir", repo.as_uri() + "/proj", repo.as_uri() + "/ext", "-m", "initial")
        self.svn("checkout", repo.as_uri() + "/proj", wc)
        return repo, wc

    def write(self, root, relative, content):
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return path

    def build(self, wc):
        facts = export_facts(wc, "svn")
        analysis = self.root / f"{wc.name}-analysis.json"
        write_json_atomic(analysis, analysis_for(facts))
        result = build_report(wc, self.root / f"{wc.name}-theme", "svn", analysis,
                              facts["factsFingerprint"])
        return facts, Path(result["reportRoot"])

    def test_external_placeholder_and_contents_are_excluded(self):
        repo, wc = self.make_work_copy("external")
        self.svn("propset", "svn:externals", "^/ext dep", wc)
        self.svn("commit", wc, "-m", "external")
        self.svn("update", wc)
        self.write(wc, "dep/new/foo.txt", b"external")
        self.write(wc, "control.txt", b"control")

        statuses = SvnWorkingCopy(wc, self.config).statuses()
        facts = export_facts(wc, "svn")["changes"]

        self.assertEqual(["control.txt"], [change.newPath for change in statuses])
        self.assertEqual(["control.txt"], [change["newPath"] for change in facts])

    def test_missing_file_exports_and_has_correct_snapshot_drift(self):
        _, wc = self.make_work_copy("missing")
        old = self.write(wc, "old.txt", b"hello")
        self.svn("add", old)
        self.svn("commit", wc, "-m", "base")
        old.unlink()
        self.write(wc, "control.txt", b"control")
        empty = self.write(wc, "new-empty.txt", b"")

        adapter = SvnWorkingCopy(wc, self.config)
        missing = next(change for change in adapter.changes() if change.oldPath == "old.txt")
        self.assertEqual("missing", missing.status)
        self.assertEqual("modified", missing.changeType)
        self.assertEqual(b"hello", adapter.base_bytes(missing))
        self.assertEqual(b"", adapter.current_bytes(missing))

        facts, report_root = self.build(wc)
        self.assertEqual(3, len(facts["changes"]))
        report = read_json(report_root / "data/report.json")
        snapshot = next(item for item in report["snapshots"] if item["oldPath"] == "old.txt")
        self.assertEqual("hello", snapshot_text(report_root, snapshot, "before"))
        self.assertEqual("", snapshot_text(report_root, snapshot, "after"))
        self.assertTrue(refresh_report(report_root)["consistent"])
        self.assertEqual("", latest_texts(report_root, snapshot["changeId"]).after)

        empty.unlink()
        refreshed = refresh_report(report_root)
        self.assertFalse(refreshed["consistent"])
        self.assertEqual(["new-empty.txt"], [item["path"] for item in refreshed["snapshotDrift"]])

    def test_at_paths_work_for_status_property_base_and_diff(self):
        _, wc = self.make_work_copy("at", "wc@2")
        parent = wc / "test@2"
        tracked = self.write(wc, "test@2/tracked.txt", b"base")
        binary = self.write(wc, "test@2/binary.dat", b"\x00base")
        self.svn("add", str(parent) + "@")
        self.svn("propset", "svn:global-ignores", "node_modules", str(wc) + "@")
        self.svn("commit", str(wc) + "@", "-m", "base")
        tracked.write_bytes(b"current")
        binary.write_bytes(b"\x00current")
        self.write(wc, "test@2/new/a.txt", b"new")
        self.write(wc, "test@2/new/node_modules/ignored.txt", b"ignored")
        self.write(wc, "control.txt", b"control")

        adapter = SvnWorkingCopy(wc, self.config)
        changes = adapter.changes()
        by_path = {change.newPath or change.oldPath: change for change in changes}

        self.assertEqual({"control.txt", "test@2/new/a.txt", "test@2/tracked.txt", "test@2/binary.dat"}, set(by_path))
        self.assertNotIn("test@2/new/node_modules/ignored.txt", by_path)
        self.assertEqual(b"base", adapter.base_bytes(by_path["test@2/tracked.txt"]))
        self.assertEqual(b"current", adapter.current_bytes(by_path["test@2/tracked.txt"]))
        self.assertIn(b"current", adapter.current_diff(by_path["test@2/tracked.txt"]))
        self.assertNotIn(b"@@", adapter.current_diff(by_path["test@2/binary.dat"]))
        self.assertEqual(b"new", adapter.current_bytes(by_path["test@2/new/a.txt"]))


if __name__ == "__main__":
    unittest.main()
