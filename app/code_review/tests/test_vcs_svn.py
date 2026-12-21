from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from app.code_review.refresh_service import latest_texts, refresh_report
from app.code_review.models import write_json_atomic
import subprocess

from app.code_review.tests.helpers import run, start_svn, stop_process
from app.code_review.vcs.svn import SvnWorkingCopy


class SvnWorkingCopyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.process, url = start_svn(self.root / "service")
        self.wc = self.root / "wc"
        run(["svn", "checkout", url, self.wc])
        (self.wc / "src").mkdir()
        (self.wc / "src" / "app.py").write_text("value = 'old'\n", encoding="utf-8")
        (self.wc / "src" / "move.txt").write_text("move\n", encoding="utf-8")
        run(["svn", "add", "--parents", self.wc / "src" / "app.py"])
        run(["svn", "add", self.wc / "src" / "move.txt"])
        run(["svn", "commit", self.wc, "-m", "initial"])
        self.adapter = SvnWorkingCopy(self.wc)

    def tearDown(self):
        stop_process(self.process)
        self.temp.cleanup()

    def test_base_current_and_commit_empty(self):
        (self.wc / "src" / "app.py").write_text("value = 'new'\n", encoding="utf-8")
        change = self.adapter.changes()[0]
        self.assertIn(b"old", self.adapter.base_bytes(change))
        self.assertIn(b"new", self.adapter.current_bytes(change))
        self.assertIn(b"new", self.adapter.current_diff(change))
        run(["svn", "commit", self.wc, "-m", "second"])
        self.assertEqual([], self.adapter.changes())

    def test_rename_is_one_change(self):
        run(["svn", "move", self.wc / "src" / "move.txt", self.wc / "src" / "renamed.txt"])
        changes = self.adapter.changes()
        self.assertEqual(1, len(changes))
        renamed = next(item for item in changes if item.changeType == "renamed")
        self.assertEqual("src/move.txt", renamed.oldPath)
        self.assertEqual("src/renamed.txt", renamed.newPath)

    def test_binary_has_no_text_hunks(self):
        path = self.wc / "src" / "binary.dat"
        path.write_bytes(b"\x00\x01")
        run(["svn", "add", path])
        run(["svn", "propset", "svn:mime-type", "application/octet-stream", path])
        run(["svn", "commit", self.wc, "-m", "binary"])
        path.write_bytes(b"\x00\x02")
        change = next(item for item in self.adapter.changes() if item.newPath == "src/binary.dat")
        self.assertTrue(change.binary)
        self.assertNotIn(b"@@", self.adapter.current_diff(change))

    def test_unversioned_directory_expands_to_files(self):
        nested = self.wc / "src" / "新建目录" / "nested"
        nested.mkdir(parents=True)
        (nested / "main.py").write_text("print('new')\n", encoding="utf-8")
        (nested / "empty.txt").write_bytes(b"")

        changes = self.adapter.statuses()

        self.assertEqual([
            "src/新建目录/nested/empty.txt",
            "src/新建目录/nested/main.py",
        ], sorted(change.newPath for change in changes))
        self.assertTrue(all(change.changeType == "added" for change in changes))
        self.assertTrue(all(change.status == "unversioned" for change in changes))

    def test_status_and_latest_have_constant_command_count(self):
        (self.wc / "src/app.py").write_text("changed", encoding="utf-8")
        snapshot = self.adapter.statuses()[0].to_dict()
        report = {"repository": {"projectPath": str(self.wc), "vcs": "svn"},
                  "reportId": "sample", "snapshots": [dict(snapshot, afterSha256="old")]}
        write_json_atomic(self.root / "data/report.json", report)
        for count in (11, 50):
            for i in range(count - 1):
                (self.wc / f"{i}.txt").write_text("new", encoding="utf-8")
            with patch("subprocess.run", wraps=subprocess.run) as commands:
                self.assertEqual(count, refresh_report(self.root)["currentChangeCount"])
                self.assertEqual(2, commands.call_count)
                commands.reset_mock()
                before, after, label = latest_texts(self.root, snapshot["changeId"])
                self.assertIn("old", before)
                self.assertEqual(("changed", "src/app.py"), (after, label))
                self.assertEqual(3, commands.call_count)
                for call in commands.call_args_list:
                    self.assertEqual(getattr(subprocess, "CREATE_NO_WINDOW", 0), call.kwargs["creationflags"])
