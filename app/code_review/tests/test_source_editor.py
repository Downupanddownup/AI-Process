from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

from app.code_review.report_view import ReportViewer
from app.code_review.source_editor import (
    SourceEditorError,
    launch_source_editor,
    load_source_editor,
    resolve_source_path,
    save_source_editor,
)


class SourceEditorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name) / "repo"
        self.root.mkdir()
        self.source = self.root / "目录 空格" / "源码 文件.py"
        self.source.parent.mkdir()
        self.source.write_text("value = 1\n", encoding="utf-8")

    def tearDown(self):
        self.temp.cleanup()

    def test_resolves_current_new_path_with_chinese_and_spaces(self):
        change = {"changeType": "modified", "newPath": "目录 空格/源码 文件.py", "oldPath": None}
        self.assertEqual(self.source.resolve(), resolve_source_path(self.root, change))

    def test_deleted_missing_absolute_and_traversal_paths_fail(self):
        cases = (
            {"changeType": "deleted", "newPath": None, "oldPath": "old.py"},
            {"changeType": "modified", "newPath": "missing.py"},
            {"changeType": "modified", "newPath": "../outside.py"},
            {"changeType": "modified", "newPath": str(self.source)},
        )
        for change in cases:
            with self.subTest(change=change), self.assertRaises(SourceEditorError):
                resolve_source_path(self.root, change)

    def test_missing_source_never_opens_editor_picker(self):
        viewer = Mock()
        viewer.report = {"repository": {"projectPath": str(self.root)}}
        viewer.facts = {"missing": {"changeType": "modified", "newPath": "missing.py"}}
        with patch("app.code_review.report_view.filedialog.askopenfilename") as picker, \
                patch("app.code_review.report_view.messagebox.showerror") as error:
            ReportViewer.view_source(viewer, "missing")
        picker.assert_not_called()
        error.assert_called_once()

    def test_settings_roundtrip_and_launch_use_separate_arguments(self):
        editor = Path(self.temp.name) / "工具%空格" / "idea64.exe"
        editor.parent.mkdir()
        editor.write_bytes(b"")
        settings = Path(self.temp.name) / "config" / "settings.ini"
        save_source_editor(editor, settings)
        self.assertEqual(str(editor), load_source_editor(settings))
        with patch("app.code_review.source_editor.subprocess.Popen") as popen:
            launch_source_editor(editor, self.source)
        popen.assert_called_once_with([str(editor), str(self.source)], shell=False)

    def test_invalid_saved_editor_is_rejected(self):
        with self.assertRaises(SourceEditorError):
            save_source_editor("idea64.exe", Path(self.temp.name) / "settings.ini")


if __name__ == "__main__":
    unittest.main()
