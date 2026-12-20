from pathlib import Path
import tempfile
import tkinter as tk
import unittest
from unittest.mock import patch

from app.code_review.feedback_dialog import FeedbackDialog, open_feedback
from app.code_review.review_feedback import CodeReference, resolve_reply_target


class FeedbackDialogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = tk.Tk()
        cls.root.withdraw()

    @classmethod
    def tearDownClass(cls):
        cls.root.destroy()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.theme = Path(self.temp.name) / "theme"
        self.report = self.theme / "CodeReview_20261220_153357"
        self.report.mkdir(parents=True)
        (self.theme / "v1.md").write_text("v1", encoding="utf-8")
        self.reply = self.theme / "对v1的回复.txt"
        self.reply.write_text("", encoding="utf-8")
        self.reference = CodeReference("CodeReview_20261220_153357", "当轮快照·修改后", "src/a.py", 2, 3, "a\nb")

    def tearDown(self):
        self.temp.cleanup()

    def dialog(self):
        return FeedbackDialog(self.root, self.report, self.reference, resolve_reply_target(self.report))

    def test_submit_appends_once_and_empty_opinion_is_rejected(self):
        dialog = self.dialog()
        try:
            dialog.submit()
            self.assertEqual("", self.reply.read_text(encoding="utf-8"))
            dialog.opinion.insert("1.0", "请核实这处修改")
            dialog.submit()
            dialog.submit()
            text = self.reply.read_text(encoding="utf-8")
            self.assertEqual(1, text.count("我：请核实这处修改"))
            self.assertIn("a\nb", text)
        finally:
            dialog.destroy()

    def test_version_change_keeps_opinion_and_does_not_write(self):
        dialog = self.dialog()
        try:
            dialog.opinion.insert("1.0", "不能丢失的意见")
            (self.theme / "v2.md").write_text("v2", encoding="utf-8")
            (self.theme / "对v2的回复.txt").write_text("", encoding="utf-8")
            with patch("app.code_review.feedback_dialog.messagebox.showerror") as error:
                dialog.submit()
            error.assert_called_once()
            self.assertEqual("", self.reply.read_text(encoding="utf-8"))
            self.assertEqual("不能丢失的意见", dialog.opinion.get("1.0", "end-1c"))
            self.assertIn("不能丢失的意见", dialog.preview.get("1.0", "end-1c"))
            self.assertFalse(dialog.submitting)
        finally:
            dialog.destroy()

    def test_missing_latest_reply_shows_creation_error(self):
        self.reply.unlink()
        with patch("app.code_review.feedback_dialog.messagebox.showerror") as error:
            dialog = open_feedback(self.root, self.report, self.reference)
        self.assertIsNone(dialog)
        self.assertIn("对v1的回复.txt", error.call_args.args[1])


if __name__ == "__main__":
    unittest.main()
