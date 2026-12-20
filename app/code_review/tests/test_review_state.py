import json
from pathlib import Path
import tempfile
import unittest

from app.code_review.review_state import ReviewStateError, ReviewStateStore


class ReviewStateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.store = ReviewStateStore(self.temp.name, "report-1")
        self.store.save(self.store.initial(["f1", "f2"]))

    def tearDown(self):
        self.temp.cleanup()

    def test_review_and_feedback_persist(self):
        self.store.set_reviewed("f1", True)
        self.store.set_feedback("f1", "修改这里")
        state = self.store.load()
        self.assertTrue(state["files"]["f1"]["reviewed"])
        self.assertEqual("修改这里", state["files"]["f1"]["feedback"])
        self.assertFalse(self.store.set_reviewed("f1", False)["files"]["f1"]["reviewed"])

    def test_corrupt_state_is_not_replaced(self):
        self.store.path.write_text("{bad", encoding="utf-8")
        with self.assertRaises(ReviewStateError):
            self.store.load()
        self.assertEqual("{bad", self.store.path.read_text(encoding="utf-8"))

    def test_other_report_is_rejected(self):
        value = self.store.load()
        value["reportId"] = "other"
        self.store.path.write_text(json.dumps(value), encoding="utf-8")
        with self.assertRaises(ReviewStateError):
            self.store.load()
