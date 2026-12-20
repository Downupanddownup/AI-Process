import unittest

from app.code_review.diff_engine import build_alignment, intraline_changes


class DiffEngineTests(unittest.TestCase):
    def test_alignment_preserves_complete_text(self):
        before = "a\nb\nkeep\nc\n"
        after = "a\nB\nkeep\nx\nc\n"
        result = build_alignment(before, after)
        rows = result["rows"]
        self.assertFalse(result["downgraded"])
        self.assertEqual("a\nb\nkeep\nc", "\n".join(row["left"] for row in rows if row["left"] is not None))
        self.assertEqual("a\nB\nkeep\nx\nc", "\n".join(row["right"] for row in rows if row["right"] is not None))
        self.assertIn("insert", {row["kind"] for row in rows})

    def test_intraline_change(self):
        changes = intraline_changes("你好", "你好，审查")
        self.assertTrue(any(op[0] == "insert" for op in changes))

    def test_large_content_downgrades_without_truncating_input(self):
        result = build_alignment("x" * (2 * 1024 * 1024 + 1), "x")
        self.assertTrue(result["downgraded"])
