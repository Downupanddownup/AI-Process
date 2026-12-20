from pathlib import Path
from types import SimpleNamespace
import tempfile
import time
import tkinter as tk
from tkinter import font as tkfont
import unittest
from unittest.mock import patch

from app.code_review.diff_view import DiffWindow
from app.code_review.review_navigation import next_unread, scope_text
from app.code_review.models import read_json, write_json_atomic
from app.code_review.report_builder import build_report, export_facts
from app.code_review.report_view import ReportViewer, ellipsize
from app.code_review.tests.helpers import analysis_for, git_repo


class ViewerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = tk.Tk()
        cls.root.withdraw()

    @classmethod
    def tearDownClass(cls):
        cls.root.destroy()

    def test_block_navigation_highlights_both_sides(self):
        window = DiffWindow(self.root, "test", "a\nb\nkeep\nc", "x\ny\nkeep\nz", details="说明")
        try:
            window.update()
            self.assertEqual([(0, 2), (3, 4)], window.blocks)
            window.jump(1)
            for pane in (window.left, window.right):
                self.assertEqual("4.0", str(pane.text.tag_ranges("active_block")[0]))
            window.jump(-1)
            self.assertEqual(0, window.current)
        finally:
            window.destroy()

    def test_real_diff_window_and_highlight(self):
        window = DiffWindow(self.root, "test", "你好\nold\n", "你好，审查\nnew\n")
        window.update()
        self.assertTrue(window.left.text.tag_ranges("intraline"))
        self.assertEqual(window.left.text.yview(), window.right.text.yview())
        window.destroy()

    def test_diff_scrollbars_and_keyboard_stay_synchronized(self):
        before = "\n".join(f"line {number}" for number in range(200))
        after = before.replace("line 100", "changed line 100")
        window = DiffWindow(
            self.root,
            "当轮快照差异",
            before,
            after,
            file_path="src/app.py",
            comparison="当轮快照 A → B",
            stale=True,
        )
        window.update()
        window.left.text.yview_moveto(0.5)
        window.update()
        self.assertEqual(window.left.text.yview(), window.right.text.yview())
        window._scrollbar(window.right.text, window.left.text, "moveto", 0.25)
        window.update()
        self.assertEqual(window.left.text.yview(), window.right.text.yview())
        window._key_scroll(SimpleNamespace(keysym="Next"))
        window.update()
        self.assertEqual(window.left.text.yview(), window.right.text.yview())
        self.assertIn("src/app.py", window.title())
        window.destroy()

    def test_long_notes_reflow_and_keep_current_block(self):
        d = DiffWindow(self.root, "test", "old\nsame\nold", "new\nsame\nnew", details="完整说明" * 120)
        try:
            d.geometry("1000x650")
            d.update()
            wide = d.page.notes.winfo_height()
            d.geometry("500x650")
            d.update()
            self.assertGreater(d.page.notes.winfo_height(), wide)
            self.assertEqual((0.0, 1.0), d.page.notes.yview())
            d.page.set_text("超长说明\n" * 90)
            d.update()
            self.assertTrue(d.page.bar.winfo_ismapped())
            self.assertEqual((0.0, 1.0), d.page.notes.yview())
            d.jump(1)
            d.page.toggle()
            d.update()
            self.assertFalse(d.page.bar.winfo_ismapped())
            d.page.toggle()
            d.update()
            self.assertEqual(1, d.current)
        finally:
            d.destroy()

    def test_scope_dedup_and_next_unread(self):
        analysis = {"fileExplanations": [{"changeId": "x", "origin": "preexisting"}],
                    "exclusions": [{"path": "config.ini", "reason": "原有"}]}
        result = scope_text(analysis, {"x": "config.ini"}, ["new.py", "new.py"])
        self.assertEqual(1, result.count("config.ini"))
        self.assertEqual(1, result.count("new.py"))
        self.assertEqual("a", next_unread(("a", "b", "c"), "b", {"a", "b", "c"}, {"b", "c"}))
        self.assertIsNone(next_unread(("a", "b"), "a", {"a"}, set()))

    def test_ellipsize_preserves_short_text_and_limits_long_text(self):
        font = tkfont.nametofont("TkDefaultFont")
        self.assertEqual("短文本", ellipsize("短文本", font, 500))
        shortened = ellipsize("很长的路径/" * 30, font, 100)
        self.assertTrue(shortened.endswith("…"))
        self.assertLessEqual(font.measure(shortened), 100)

    def test_report_viewer_summary_quality_drift_and_review_state(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            repo = git_repo(root / "repo")
            (repo / "src" / "staged.py").write_text("value = 2\n", encoding="utf-8")
            facts = export_facts(repo, "git")
            analysis = analysis_for(facts)
            analysis["businessGroups"].append({"id": "audit", "title": "审计支撑", "fileIds": [facts["changes"][0]["changeId"]]})
            analysis_path = root / "analysis.json"
            write_json_atomic(analysis_path, analysis)
            result = build_report(repo, root / "theme", "git", analysis_path, facts["factsFingerprint"])
            with patch.object(ReportViewer, "refresh", lambda self: None):
                window = ReportViewer(result["reportRoot"])
            try:
                window.update()
                self.assertEqual(
                    ("summary", "change", "content", "findings", "reviewed"),
                    window.business["columns"],
                )
                self.assertFalse(hasattr(window, "feedback"))
                self.assertEqual(2, len(window.included_ids))
                self.assertEqual(1, len(window.quality.get_children()))
                business_group = window.business.get_children()[0]
                common_directory = window.business.get_children(business_group)[0]
                self.assertEqual("src/", window.business.item(common_directory, "text"))
                for (tree, item), file_id in window.item_files.items():
                    self.assertTrue(tree.item(item, "values")[0])
                first_id = facts["changes"][0]["changeId"]
                self.assertTrue(any("跨业务" in value for value in window.display_names.values()))
                current_changes = [item.to_dict() if hasattr(item, "to_dict") else item for item in facts["changes"]]
                window._refreshed({
                    "snapshotDrift": [{"changeId": first_id, "currentSha256": "changed"}],
                    "currentChanges": current_changes,
                    "currentChangeCount": len(current_changes),
                })
                drift_items = [(tree, item) for (tree, item), file_id in window.item_files.items() if file_id == first_id]
                for tree, item in drift_items:
                    self.assertEqual("快照后已修改", tree.item(item, "values")[2])
                self.assertIn("快照后变化 1", window.sync_status.get())
                window._select_file_in_views(first_id)
                window.toggle_reviewed()
                self.assertTrue(window.state["files"][first_id]["reviewed"])
                quality_item = window.quality.get_children()[0]
                window.quality.selection_set(quality_item)
                window._open_quality()
                self.assertEqual(first_id, window.selected_file)
                self.assertTrue(window.page.expanded)
                self.assertIn("验证问候业务", window.page.notes.get("1.0", "end"))
                window.page.toggle()
                window._fill_scope()
                self.assertFalse(window.page.expanded)
                self.assertIn("当前工作区 2 项", window.workspace.get())
                window.open_latest()
                window.open_latest()
                self.assertEqual(1, len(window.pending))
                window.selected_file = facts["changes"][1]["changeId"]
                deadline = time.monotonic() + 5
                while window.pending and time.monotonic() < deadline:
                    window.update()
                    time.sleep(.005)
                self.assertFalse(window.pending)
                latest = next(child for child in window.winfo_children()
                              if isinstance(child, DiffWindow) and "当前最新差异" in child.title())
                self.assertIn("src/app.py", latest.title())
                self.assertIn("audit", latest.right.text.get("1.0", "end"))
                second_id = facts["changes"][1]["changeId"]
                window._select_file_in_views(first_id, 0)
                window.toggle_reviewed()
                self.assertFalse(window.state["files"][first_id]["reviewed"])
                window._select_file_in_views(second_id)
                with patch.object(window.state_store, "set_reviewed", side_effect=OSError("拒绝写入")), \
                        patch("app.code_review.report_view.messagebox.showerror") as error:
                    latest.advance_button.invoke()
                    error.assert_called_once()
                    self.assertTrue(latest.winfo_exists())
                    self.assertFalse(window.state["files"][first_id]["reviewed"])
                latest.advance_button.invoke()
                window.update()
                self.assertTrue(window.state["files"][first_id]["reviewed"])
                self.assertFalse(window.state["files"][second_id]["reviewed"])
                self.assertTrue(any(isinstance(c, DiffWindow) and "staged.py" in c.title()
                                    for c in window.winfo_children()))
                window.toggle_unread_filter()
                self.assertEqual({second_id}, set(window.item_files.values()))
                window.toggle_drift_filter()
                self.assertFalse(window.item_files)
                self.assertIsNone(window.selected_file)
                window.toggle_unread_filter()
                self.assertEqual({first_id}, set(window.item_files.values()))
                window._select_file_in_views(first_id, 1)
                self.assertEqual((1, (first_id,)), window._review_order(first_id))
                window._refresh_error("仓库不可用")
                self.assertEqual("检测失败", window.content_status[first_id])
                self.assertIn("仓库不可用", window.sync_status.get())
            finally:
                window._close()


if __name__ == "__main__":
    unittest.main()
