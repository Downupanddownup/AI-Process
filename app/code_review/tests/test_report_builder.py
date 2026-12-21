import json
from pathlib import Path
import tempfile
import unittest

from app.code_review.models import read_json, write_json_atomic
from app.code_review.refresh_service import refresh_report
from app.code_review.report_builder import ReportBuildError, build_report, export_facts
from app.code_review.report_validator import validate_report
from app.code_review.review_state import ReviewStateStore
from app.code_review.snapshot_store import snapshot_text
from app.code_review.tests.helpers import analysis_for, git_repo, run


class ReportBuilderTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.repo = git_repo(self.root / "repo")
        self.theme = self.root / "theme"
        self.facts = export_facts(self.repo, "git")
        self.analysis = self.root / "analysis.json"
        write_json_atomic(self.analysis, analysis_for(self.facts))

    def tearDown(self):
        self.temp.cleanup()

    def build(self):
        return build_report(self.repo, self.theme, "git", self.analysis, self.facts["factsFingerprint"])

    def test_complete_independent_report(self):
        result = self.build()
        root = Path(result["reportRoot"])
        self.assertTrue(validate_report(root)["valid"])
        report = read_json(root / "data" / "report.json")
        snapshot = report["snapshots"][0]
        self.assertIn("audit", snapshot_text(root, snapshot, "after"))
        self.assertEqual("1.8.1", report["viewerVersion"])
        self.assertTrue((root / "viewer" / "vcs" / "svn.py").exists())
        for module in ("review_feedback.py", "feedback_dialog.py", "source_editor.py",
                       "diff_points.py", "diff_explanation_view.py"):
            self.assertTrue((root / "viewer" / module).is_file(), module)
        launcher = (root / "启动报告.bat").read_text(encoding="utf-8")
        self.assertIn("pythonw -m viewer.viewer_main", launcher)
        self.assertIn('start "Code Review"', launcher)
        store = ReviewStateStore(root, report["reportId"])
        store.set_reviewed(snapshot["changeId"], True)
        self.assertTrue(store.load()["files"][snapshot["changeId"]]["reviewed"])
        self.assertTrue(refresh_report(root)["consistent"])
        run(["git", "add", "-A"], self.repo)
        run(["git", "commit", "-m", "second"], self.repo)
        refreshed = refresh_report(root)
        self.assertTrue(refreshed["consistent"])
        self.assertEqual(0, refreshed["currentChangeCount"])

    def test_drift_does_not_rewrite_snapshot(self):
        root = Path(self.build()["reportRoot"])
        report = read_json(root / "data" / "report.json")
        snapshot = report["snapshots"][0]
        (self.repo / "src" / "app.py").write_text("after report\n", encoding="utf-8")
        self.assertFalse(refresh_report(root)["consistent"])
        self.assertIn("audit", snapshot_text(root, snapshot, "after"))

    def test_stale_facts_and_bad_reference_fail_without_partial_report(self):
        with self.assertRaises(ReportBuildError):
            build_report(self.repo, self.theme, "git", self.analysis, "stale")
        write_json_atomic(self.analysis, {"fileExplanations": [{"changeId": "missing", "origin": "ai"}]})
        with self.assertRaises(ReportBuildError):
            self.build()
        self.assertFalse(any(self.theme.glob("*.building")))

    def test_missing_ai_classification_is_visible(self):
        write_json_atomic(self.analysis, {"taskSummary": "漏列", "fileExplanations": [], "businessGroups": []})
        result = self.build()
        self.assertTrue(result["validation"]["requiresAttention"])
        self.assertTrue(result["validation"]["warnings"])
