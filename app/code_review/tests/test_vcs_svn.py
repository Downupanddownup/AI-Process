from pathlib import Path
import tempfile
import unittest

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
