from pathlib import Path
import tempfile
import unittest

from app.code_review.tests.helpers import git_repo, run
from app.code_review.vcs.git import GitWorkingCopy


class GitWorkingCopyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = git_repo(Path(self.temp.name) / "repo")
        self.adapter = GitWorkingCopy(self.root)

    def tearDown(self):
        self.temp.cleanup()

    def test_head_current_and_commit_empty(self):
        change = self.adapter.changes()[0]
        self.assertIn("你好", self.adapter.base_bytes(change).decode())
        self.assertIn("审查", self.adapter.current_bytes(change).decode())
        self.assertIn(b"audit", self.adapter.current_diff(change))
        run(["git", "add", "-A"], self.root)
        run(["git", "commit", "-m", "second"], self.root)
        self.assertEqual([], self.adapter.changes())

    def test_untracked_and_staged_are_distinct(self):
        (self.root / "untracked.txt").write_text("new", encoding="utf-8")
        (self.root / "src" / "staged.py").write_text("value = 2\n", encoding="utf-8")
        run(["git", "add", "src/staged.py"], self.root)
        (self.root / "src" / "staged.py").write_text("value = 3\n", encoding="utf-8")
        changes = self.adapter.changes()
        untracked = next(item for item in changes if item.newPath == "untracked.txt")
        staged = next(item for item in changes if item.newPath == "src/staged.py")
        self.assertIn(b"new", self.adapter.current_diff(untracked))
        self.assertTrue(staged.staged)
        self.assertTrue(staged.unstaged)

    def test_rename_is_one_change(self):
        run(["git", "mv", "src/staged.py", "src/renamed.py"], self.root)
        change = next(item for item in self.adapter.changes() if item.changeType == "renamed")
        self.assertEqual("src/staged.py", change.oldPath)
        self.assertEqual("src/renamed.py", change.newPath)
