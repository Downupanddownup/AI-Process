from pathlib import Path
import tempfile
import unittest

from app.code_review.snapshot_store import decode_text, read_snapshot, snapshot_text, write_snapshot


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def test_roundtrip_raw_bytes_and_newlines(self):
        before = "你好\r\nold\r\n".encode("utf-8")
        after = "你好\r\nnew\r\n".encode("utf-8")
        record = write_snapshot(self.root, "chg-test", before, after)
        self.assertEqual(before, read_snapshot(self.root, record, "before"))
        self.assertEqual("你好\nnew\n", snapshot_text(self.root, record, "after"))
        self.assertEqual("CRLF", record["afterNewline"])

    def test_compression_roundtrip(self):
        data = ("中文内容\n" * 2000).encode("utf-8")
        record = write_snapshot(self.root, "chg-large", b"", data)
        self.assertTrue(record["afterSnapshot"].endswith(".gz"))
        self.assertEqual(data, read_snapshot(self.root, record, "after"))

    def test_tampering_is_detected(self):
        record = write_snapshot(self.root, "chg-test", b"a", b"b")
        (self.root / record["afterSnapshot"]).write_bytes(b"bad")
        with self.assertRaises(RuntimeError):
            read_snapshot(self.root, record, "after")

    def test_binary_is_rejected_for_text(self):
        with self.assertRaises(RuntimeError):
            decode_text(b"\x00\x01")

    def test_gb18030(self):
        text, encoding = decode_text("中文".encode("gb18030"))
        self.assertEqual("中文", text)
        self.assertEqual("gb18030", encoding)
