from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import stat
import tempfile
import unittest

from app.code_review.review_feedback import (
    CodeReference,
    FeedbackError,
    QualityReference,
    append_feedback,
    resolve_reply_target,
)


class ReplyTargetTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.theme = Path(self.temp.name) / "theme"
        self.report = self.theme / "CodeReview_20261220_153357"
        self.report.mkdir(parents=True)
        (self.theme / "v9.md").write_text("v9", encoding="utf-8")
        (self.theme / "v10.md").write_text("v10", encoding="utf-8")
        (self.theme / "对v9的回复.txt").write_text("旧回复", encoding="utf-8")

    def tearDown(self):
        self.temp.cleanup()

    def test_latest_reply_is_required_and_never_created_or_replaced_by_old_version(self):
        with self.assertRaises(FeedbackError) as caught:
            resolve_reply_target(self.report)
        self.assertIn("对v10的回复.txt", str(caught.exception))
        target_path = self.theme / "对v10的回复.txt"
        self.assertFalse(target_path.exists())
        target_path.write_text("", encoding="utf-8")
        target = resolve_reply_target(self.report)
        self.assertEqual(10, target.version)
        append_feedback(self.report, target, "引用：测试\n我：新意见")
        self.assertEqual("引用：测试\n我：新意见\n\n", target_path.read_text(encoding="utf-8"))
        self.assertEqual("旧回复", (self.theme / "对v9的回复.txt").read_text(encoding="utf-8"))

    def test_version_or_identity_change_preserves_opinion_and_original(self):
        path = self.theme / "对v10的回复.txt"
        path.write_text("原文", encoding="utf-8")
        target = resolve_reply_target(self.report)
        (self.theme / "v11.md").write_text("v11", encoding="utf-8")
        (self.theme / "对v11的回复.txt").write_text("新版", encoding="utf-8")
        with self.assertRaises(FeedbackError):
            append_feedback(self.report, target, "不应写入")
        self.assertEqual("原文", path.read_text(encoding="utf-8"))

    def test_replaced_or_read_only_target_fails_without_writing(self):
        path = self.theme / "对v10的回复.txt"
        path.write_text("第一身份", encoding="utf-8")
        target = resolve_reply_target(self.report)
        path.unlink()
        path.write_text("第二身份", encoding="utf-8")
        with self.assertRaises(FeedbackError):
            append_feedback(self.report, target, "不应写入")
        self.assertEqual("第二身份", path.read_text(encoding="utf-8"))
        target = resolve_reply_target(self.report)
        path.chmod(stat.S_IREAD)
        try:
            with self.assertRaises(FeedbackError):
                append_feedback(self.report, target, "只读不应写入")
            self.assertEqual("第二身份", path.read_text(encoding="utf-8"))
        finally:
            path.chmod(stat.S_IWRITE)

    def test_bom_original_newline_and_concurrent_appends_are_preserved(self):
        path = self.theme / "对v10的回复.txt"
        path.write_bytes(b"\xef\xbb\xbf\xe5\x8e\x9f\xe6\x96\x87")
        target = resolve_reply_target(self.report)
        append_feedback(self.report, target, "第一块")
        data = path.read_bytes()
        self.assertTrue(data.startswith(b"\xef\xbb\xbf"))
        self.assertIn("原文\n\n第一块\n", data.decode("utf-8-sig"))
        target = resolve_reply_target(self.report)
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda value: append_feedback(self.report, target, f"意见{value}"), (1, 2)))
        text = path.read_text(encoding="utf-8-sig")
        self.assertEqual(1, text.count("意见1"))
        self.assertEqual(1, text.count("意见2"))

    def test_concurrent_appends_to_empty_file_keep_blank_line_between_blocks(self):
        path = self.theme / "对v10的回复.txt"
        path.write_text("", encoding="utf-8")
        target = resolve_reply_target(self.report)
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda value: append_feedback(self.report, target, f"意见{value}"), (1, 2)))
        blocks = [value for value in path.read_text(encoding="utf-8").split("\n\n") if value]
        self.assertEqual({"意见1", "意见2"}, set(blocks))

    def test_non_utf8_file_is_rejected_without_modification(self):
        path = self.theme / "对v10的回复.txt"
        path.write_bytes(b"\xff\xfe\x00")
        target = resolve_reply_target(self.report)
        with self.assertRaises(FeedbackError):
            append_feedback(self.report, target, "不应写入")
        self.assertEqual(b"\xff\xfe\x00", path.read_bytes())


class ReferenceTests(unittest.TestCase):
    def test_code_reference_keeps_complete_selection_and_real_line_range(self):
        code = "    first\n\tsecond\n\nlast"
        reference = CodeReference("CodeReview_1", "当轮快照·修改后", "D:\\repo\\a.py", 10, 13, code)
        block = reference.render("  请核实  ")
        self.assertIn("第 10–13 行", block)
        self.assertIn(code, block)
        self.assertTrue(block.endswith("我：请核实"))

    def test_quality_reference_uses_complete_evidence_and_omits_missing_location(self):
        reference = QualityReference("CodeReview_2", "F-002", "inference", "app/a.py", "", "完整依据", "完整后果")
        block = reference.render("先验证")
        self.assertIn("F-002｜待验证", block)
        self.assertIn("位置：app/a.py", block)
        self.assertIn("依据：完整依据\n后果：完整后果\n我：先验证", block)


if __name__ == "__main__":
    unittest.main()
