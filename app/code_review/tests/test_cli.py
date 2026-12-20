import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from app.code_review.tests.helpers import git_repo


class CliTests(unittest.TestCase):
    def test_detect_and_export(self):
        with tempfile.TemporaryDirectory() as temp:
            repo = git_repo(Path(temp) / "repo")
            detect = subprocess.run(["python", "-m", "app.code_review.cli", "detect-vcs", "--project", str(repo)], stdout=subprocess.PIPE, check=True)
            self.assertEqual(["git"], json.loads(detect.stdout)["available"])
            output = Path(temp) / "facts.json"
            subprocess.run(["python", "-m", "app.code_review.cli", "export-facts", "--project", str(repo), "--vcs", "git", "--out", str(output)], stdout=subprocess.PIPE, check=True)
            self.assertTrue(json.loads(output.read_text(encoding="utf-8"))["factsFingerprint"])
