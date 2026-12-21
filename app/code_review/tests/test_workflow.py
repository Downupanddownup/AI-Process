from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from app.code_review.cli import main
from app.code_review.models import read_json, write_json_atomic
from app.code_review.report_builder import ReportBuildError
from app.code_review.report_validator import validate_report
from app.code_review.tests.helpers import git_repo, run
from app.code_review.workflow import prepare, deliver


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.repo = git_repo(self.base / "repo")
        self.theme = self.base / "theme"
        mkdir = tempfile.mkdtemp
        dirs = patch("app.code_review.workflow.tempfile.mkdtemp",
                     side_effect=lambda **kw: mkdir(dir=self.base, **kw))
        dirs.start()
        self.addCleanup(dirs.stop)

    def draft(self, repo=None, vcs=None):
        result = prepare(repo or self.repo, vcs)
        self.work = Path(result["work"])
        self.path = self.work / "analysis.json"
        draft = read_json(self.path)
        draft["taskSummary"] = "审查"
        keys = []
        for item in draft["fileExplanations"]:
            item.update(origin="ai", summary="核实改动")
            keys.append(item["changeId"])
        draft["businessGroups"] = [{"id": "g", "title": "业务", "fileIds": keys}]
        write_json_atomic(self.path, draft)
        return draft

    def test_nested_format_errors_are_reported_together_and_draft_can_be_retried(self):
        draft = self.draft()
        file = draft["fileExplanations"][0]
        group = draft["businessGroups"][0]
        file["functions"] = ["retry"]
        group.update(id="G1", fileIds=[{"id": "F1"}])
        write_json_atomic(self.path, draft)
        original = self.path.read_bytes()

        with self.assertRaises(ValueError) as failure:
            deliver(self.work, self.theme)
        messages = str(failure.exception).split("；")
        self.assertEqual(len(messages), 2)
        self.assertIn("F1 functions[0]", messages[0])
        self.assertIn("name", messages[0])
        self.assertIn("summary", messages[0])
        self.assertIn("G1 fileIds[0]", messages[1])
        self.assertIn('"F1"', messages[1])
        self.assertEqual(self.path.read_bytes(), original)
        self.assertFalse(self.theme.exists())

        file["functions"] = [{"name": "greet", "summary": "增加审计"}]
        group["fileIds"] = ["F1"]
        write_json_atomic(self.path, draft)
        result = deliver(self.work, self.theme)
        self.assertTrue(result["validation"]["valid"])
        self.assertEqual(result["counts"], {"ai": 1})

    def test_snapshot_coverage_and_identity(self):
        self.draft()
        root = Path(deliver(self.work, self.theme)["reportRoot"])
        path = root / "data/report.json"
        self.assertTrue(validate_report(root)["valid"])
        original = read_json(path)
        snap = original["snapshots"][0]
        for bad in ([], [snap, snap], [snap, dict(snap, changeId="other")]):
            write_json_atomic(path, dict(original, snapshots=bad))
            self.assertFalse(validate_report(root)["valid"])
        for field in ("baseSha256", "currentSha256"):
            data = read_json(self.work / "facts.json")
            data["changes"][0][field] = "bad"
            write_json_atomic(path, dict(original, facts=data))
            self.assertIn("src/app.py", str(validate_report(root)["errors"]))

    def test_probe_failure_does_not_silently_select(self):
        with patch("app.code_review.workflow.detection_result",
                   return_value={"available": ["svn"], "requiresChoice": False}):
            with self.assertRaisesRegex(ValueError, "git"):
                prepare(self.repo)

    def test_group_and_finding_use_real_id_and_exclude_prior_change(self):
        (self.repo / "src/staged.py").write_text("value = 2")
        draft = self.draft()
        draft["fileExplanations"][1]["origin"] = "preexisting"
        draft["businessGroups"][0]["fileIds"] = ["F1"]
        draft["qualityFindings"] = [{"id": "Q1", "changeId": "F1", "status": "inference",
                                     "basis": "audit", "consequence": "name error"}]
        write_json_atomic(self.path, draft)
        result = deliver(self.work, self.theme)
        report = read_json(Path(result["reportRoot"]) / "data/report.json")
        self.assertEqual(len(report["snapshots"]), 1)
        key = report["snapshots"][0]["changeId"]
        self.assertEqual(report["analysis"]["businessGroups"][0]["fileIds"], [key])
        self.assertEqual(report["analysis"]["qualityFindings"][0]["changeId"], key)
        self.assertEqual(result["attention"], [["preexisting", "src/staged.py"]])

    def test_stale_and_incomplete_keep_draft(self):
        draft = self.draft()
        self.assertIn("audit(name)", (self.work / "changes.diff").read_text(encoding="utf8"))
        for bad in (dict(draft, batch="other"), dict(draft, fileExplanations=[]),
                    dict(draft, fileExplanations=draft["fileExplanations"] * 2),
                    dict(draft, businessGroups=[])):
            write_json_atomic(self.path, bad)
            with self.assertRaises(ValueError):
                deliver(self.work, self.theme)
        write_json_atomic(self.path, draft)
        (self.repo / "src/app.py").write_text("changed")
        with self.assertRaisesRegex(ReportBuildError, "src/app.py"):
            deliver(self.work, self.theme)
        self.assertEqual(draft, read_json(self.path))
        self.assertFalse(self.theme.exists())

    def test_attention_and_retry_open(self):
        (self.repo / "other.txt").write_text("existing")
        draft = self.draft()
        draft["fileExplanations"][0]["origin"] = "mixed"
        draft["fileExplanations"][1]["origin"] = "unknown"
        draft["businessGroups"][0]["fileIds"] = ["F1"]
        write_json_atomic(self.path, draft)
        stdout = io.StringIO()
        with patch("app.code_review.cli.Popen", side_effect=OSError("failed")), redirect_stdout(stdout):
            self.assertEqual(main(["deliver", "--work", str(self.work), "--theme", str(self.theme), "--open"]), 1)
        result = json.loads(stdout.getvalue())
        self.assertTrue(result["validation"]["requiresAttention"])
        self.assertFalse(result["launched"])
        self.assertEqual(result["counts"], {"mixed": 1, "unknown": 1})
        with patch("app.code_review.cli.Popen") as launch, redirect_stdout(io.StringIO()):
            self.assertEqual(main(["open-report", "--report", result["reportRoot"]]), 0)
            launch.assert_called_once()
        self.assertEqual(len(list(self.theme.iterdir())), 1)

    def test_dual_choice_and_nested_file(self):
        repository, wc = self.base / "svnrepo", self.base / "wc"
        run(["svnadmin", "create", repository])
        run(["svn", "checkout", repository.as_uri(), wc])
        run(["svn", "propset", "svn:ignore", ".git", "."], wc)
        run(["svn", "commit", "-m", "init"], wc)
        run(["git", "init"], wc)
        (wc / ".git/info/exclude").write_text(".svn/\n")
        (wc / "newdir").mkdir()
        (wc / "newdir/Nested.py").write_text("x=1")
        with patch("app.code_review.workflow.open_working_copy") as collect:
            choice = prepare(wc)
            self.assertTrue(choice["requiresChoice"])
            self.assertEqual(set(choice["roots"]), {"git", "svn"})
            collect.assert_not_called()
        for vcs in ("git", "svn"):
            self.draft(wc, vcs)
            result = deliver(self.work, self.theme)
            report = read_json(Path(result["reportRoot"]) / "data/report.json")
            self.assertEqual(report["repository"]["vcs"], vcs)
            self.assertEqual([s["newPath"] for s in report["snapshots"]], ["newdir/Nested.py"])
