from pathlib import Path
from types import SimpleNamespace
import tempfile
import sys
import time
import tkinter as tk
from tkinter import font as tkfont
import unittest
from unittest.mock import Mock, patch

from app.code_review.diff_view import DiffWindow, source_selection
from app.code_review.viewer_theme import COLORS, Toolbar, ViewerTheme
from app.code_review.viewer_main import enable_system_dpi
from app.code_review.review_navigation import file_neighbors, scope_text
from app.code_review.models import read_json, write_json_atomic
from app.code_review.report_builder import build_report, export_facts
from app.code_review.report_view import ReportViewer, ellipsize
from app.code_review.tests.helpers import analysis_for, git_repo


class WindowSizingTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "win32", "Windows DPI")
    def test_existing_dpi_mode_is_preserved(self):
        with patch("ctypes.windll.user32") as api:
            api.IsProcessDPIAware.return_value = True
            enable_system_dpi()
            api.SetProcessDPIAware.assert_not_called()
            api.IsProcessDPIAware.return_value = False
            enable_system_dpi()
            api.SetProcessDPIAware.assert_called_once_with()

    def test_work_area_caps_scaled_client_and_minimum(self):
        look = ViewerTheme.__new__(ViewerTheme)
        look.scale = 1.5
        window = Mock()
        with patch("app.code_review.viewer_theme._work_area") as area:
            area.return_value = (0, 0, 2560, 1500, 20, 60)
            look.size_window(window, 1500, 900, (1050, 650))
            window.geometry.assert_called_with("2250x1350+145+45")
            window.minsize.assert_called_with(1575, 975)
            look.size_window(window, 1400, 800)
            window.geometry.assert_called_with("2100x1200+220+120")
            area.return_value = (10, 40, 1440, 900, 20, 60)
            look.size_window(window, 1500, 900, (1050, 650))
            window.geometry.assert_called_with("1420x840+10+40")
            window.minsize.assert_called_with(1420, 840)


class ViewerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = tk.Tk()
        cls.root.withdraw()

    @classmethod
    def tearDownClass(cls):
        cls.root.destroy()

    def test_dark_state_priority(self):
        viewer = SimpleNamespace(drift={"a": True}, content_status={}, findings_by_file={"a": ["risk"]},
                                 state={"files": {"a": {"reviewed": True}}})
        self.assertEqual(("drift",), ReportViewer._file_tags(viewer, "a"))
        viewer.drift.clear()
        viewer.content_status["a"] = "检测失败"
        self.assertEqual(("drift",), ReportViewer._file_tags(viewer, "a"))
        viewer.content_status.clear()
        self.assertEqual(("finding",), ReportViewer._file_tags(viewer, "a"))
        viewer.findings_by_file.clear()
        self.assertEqual(("reviewed",), ReportViewer._file_tags(viewer, "a"))

    def test_source_selection_restores_real_code_and_skips_alignment_rows(self):
        rows = [
            {"leftNumber": 1, "left": "  alpha", "rightNumber": 1, "right": "  alpha"},
            {"leftNumber": None, "left": None, "rightNumber": 2, "right": "\t中文"},
            {"leftNumber": 2, "left": "old", "rightNumber": 3, "right": "last"},
        ]
        text = tk.Text(self.root)
        for number, row in enumerate(rows, 1):
            for side, number_key in (("left", "leftNumber"), ("right", "rightNumber")):
                self.assertIn(number_key, row)
            value = row["right"]
            line = row["rightNumber"]
            prefix = f"{line:>5} │ " if line is not None else "      │ "
            text.insert(f"{number}.0", prefix + (value or "") + "\n")
        text.tag_add("sel", "1.10", "3.12")
        self.assertEqual(("alpha\n\t中文\nlast", 1, 3), source_selection(text, rows, "after"))
        text.tag_remove("sel", "1.0", "end")
        text.tag_add("sel", "1.0", "2.0")
        self.assertEqual(("  alpha", 1, 1), source_selection(text, rows, "after"))
        text.tag_remove("sel", "1.0", "end")
        text.tag_add("sel", "1.0", "1.8")
        with self.assertRaises(ValueError):
            source_selection(text, rows, "after")
        text.tag_remove("sel", "1.0", "end")
        text.tag_add("sel", "1.10", "3.11")
        code, first, last = source_selection(text, rows, "before")
        self.assertEqual("alpha\nold", code)
        self.assertEqual((1, 2), (first, last))
        text.destroy()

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
        for pane, color in ((window.left, "inline_old"), (window.right, "inline_new")):
            self.assertEqual(COLORS[color], pane.text.tag_cget("intraline", "background"))
            self.assertEqual(COLORS["code"], pane.text.cget("background"))
            self.assertEqual("sel", pane.text.tag_names()[-1])
            self.assertTrue(pane.text.tag_ranges("number"))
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

    def test_scope_dedup_and_file_neighbors(self):
        analysis = {"fileExplanations": [{"changeId": "x", "origin": "preexisting"}],
                    "exclusions": [{"path": "config.ini", "reason": "原有"}]}
        result = scope_text(analysis, {"x": "config.ini"}, ["new.py", "new.py"])
        self.assertEqual(1, result.count("config.ini"))
        self.assertEqual(1, result.count("new.py"))
        order = ("a", "b", "c")
        self.assertEqual(("a", "c", "2 / 3"), file_neighbors(order, "b", {"a", "c"}))
        self.assertEqual((None, "c", "1 / 2"), file_neighbors(order, "a", {"a", "c"}))
        self.assertEqual(("a", None, "2 / 2"), file_neighbors(order, "c", {"a", "c"}))

    def _wait_for_reads(self, window):
        deadline = time.monotonic() + 5
        while window.pending and time.monotonic() < deadline:
            window.update()
            time.sleep(.005)
        self.assertFalse(window.pending)

    def test_reuse_snapshot_and_unread_anchor(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            repo = git_repo(root / "repo")
            for name in ("b", "c"):
                (repo / "src" / f"{name}.py").write_text(name, encoding="utf-8")
            facts = export_facts(repo, "git")
            analysis = root / "analysis.json"
            write_json_atomic(analysis, analysis_for(facts))
            report = build_report(repo, root / "theme", "git", analysis, facts["factsFingerprint"])
            w = ReportViewer(report["reportRoot"])
            try:
                w.update()
                w.toggle_unread_filter()
                ids = sorted(w.included_ids, key=w._path)
                w._select_file_in_views(ids[0])
                w.open_snapshot()
                d = next(child for child in w.winfo_children() if isinstance(child, DiffWindow))
                d.geometry("950x580+50+55")
                d.page.toggle()
                d.update()
                original = w.state_store.path.read_bytes()
                for mode in ("normal", "zoomed"):
                    d.state(mode)
                    d.update()
                    identity = d.winfo_id(), d.winfo_geometry(), d.state()
                    for step in (1, 2, 1, 0, 1, 2, 1, 0, 1, 0):
                        (d.next_button if step > ids.index(d.file_id) else d.previous_button).invoke()
                        d.update()
                        self.assertEqual(ids[step], d.file_id)
                        self.assertIn(w._path(ids[step]), d.title())
                        self.assertIn(w._path(ids[step]), d.page.notes.get("1.0", "end"))
                        self.assertEqual(identity, (d.winfo_id(), d.winfo_geometry(), d.state()))
                        self.assertFalse(d.page.expanded)
                self.assertEqual(original, w.state_store.path.read_bytes())
                with patch("app.code_review.report_view.snapshot_text", side_effect=OSError("读失败")), \
                        patch("app.code_review.report_view.messagebox.showerror") as error:
                    d.next_button.invoke()
                    error.assert_called_once()
                    self.assertEqual(ids[0], d.file_id)
                    self.assertIn("audit", d.right.text.get("1.0", "end"))
                d.next_button.invoke()
                w._select_file_in_views(ids[2])
                d.review_button.invoke()
                self.assertEqual(ids[1], d.file_id)
                self.assertNotIn(ids[1], w.item_files.values())
                self.assertTrue(w.state_store.load()["files"][ids[1]]["reviewed"])
                d.review_button.invoke()
                self.assertIn(ids[1], w.item_files.values())
                d.review_button.invoke()
                d.next_button.invoke()
                self.assertEqual(ids[2], d.file_id)
                self.assertTrue(d.next_button.instate(["disabled"]))
                d.previous_button.invoke()
                self.assertEqual(ids[0], d.file_id)
            finally:
                w._close()

    def test_quality_context_menu_uses_right_clicked_finding(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            repo = git_repo(root / "repo")
            facts = export_facts(repo, "git")
            analysis = analysis_for(facts)
            file_id = facts["changes"][0]["changeId"]
            analysis["qualityFindings"] = [
                {"id": "F-A", "changeId": file_id, "basis": "A 依据", "consequence": "A 后果", "status": "inference"},
                {"id": "F-B", "changeId": file_id, "basis": "B 完整依据", "consequence": "B 完整后果", "status": "verified"},
            ]
            analysis_path = root / "analysis.json"
            write_json_atomic(analysis_path, analysis)
            result = build_report(repo, root / "theme", "git", analysis_path, facts["factsFingerprint"])
            with patch.object(ReportViewer, "refresh", lambda self: None):
                window = ReportViewer(result["reportRoot"])
            try:
                items = window.quality.get_children()
                self.assertEqual(["1. F-A", "2. F-B"], [window.quality.item(item, "text") for item in items])
                event = SimpleNamespace(y=20, x_root=10, y_root=10)
                with patch.object(window.quality, "identify_row", return_value=items[1]), \
                        patch("app.code_review.report_view.tk.Menu") as menu_type, \
                        patch("app.code_review.report_view.open_feedback") as feedback:
                    window._quality_popup(event)
                    self.assertEqual((items[1],), window.quality.selection())
                    menu_type.return_value.add_command.call_args.kwargs["command"]()
                reference = feedback.call_args.args[2]
                self.assertEqual("F-B", reference.finding_id)
                self.assertEqual("B 完整依据", reference.basis)
                self.assertEqual("B 完整后果", reference.consequence)
                self.assertEqual("verified", reference.status)
            finally:
                window._close()

    def test_business_order_allows_repeated_directories_and_drives_navigation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            repo = git_repo(root / "repo")
            for relative in ("A/x.py", "B/y.py", "A/z.py"):
                target = repo / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(relative + "\n", encoding="utf-8")
            facts = export_facts(repo, "git")
            analysis = analysis_for(facts)
            by_path = {item["newPath"] or item["oldPath"]: item["changeId"] for item in facts["changes"]}
            ordered = [by_path[path] for path in ("A/x.py", "B/y.py", "A/z.py")]
            analysis["businessGroups"] = [{"id": "ordered", "title": "推荐阅读", "fileIds": ordered}]
            analysis_path = root / "analysis.json"
            write_json_atomic(analysis_path, analysis)
            result = build_report(repo, root / "theme", "git", analysis_path, facts["factsFingerprint"])
            with patch.object(ReportViewer, "refresh", lambda self: None):
                window = ReportViewer(result["reportRoot"])
            try:
                window.notebook.select(window.business.tab)
                group = window.business.get_children()[0]
                self.assertIn("共 3 个文件", window.business.item(group, "text"))
                self.assertEqual(["A/", "B/", "A/"], [window.business.item(item, "text")
                                                        for item in window.business.get_children(group)])
                visible = [file_id for (tree, _), file_id in window.item_files.items() if tree is window.business]
                self.assertEqual(ordered, visible)
                business_names = [value for (tree, _), value in window.display_names.items() if tree is window.business]
                self.assertEqual(["1. x.py", "2. y.py", "3. z.py"], business_names)
                directory_names = [value for (tree, _), value in window.display_names.items() if tree is window.directory]
                self.assertEqual(list(range(1, 5)), [int(value.split(".", 1)[0]) for value in directory_names])
                window._select_file_in_views(ordered[0], 0)
                self.assertEqual((0, tuple(ordered)), window._review_order(ordered[0]))
                window.notebook.select(window.directory.tab)
                window._select_file_in_views(ordered[0])
                _, directory_order = window._review_order(ordered[0])
                directory_paths = [window._path(file_id) for file_id in directory_order]
                self.assertEqual(sorted(directory_paths), directory_paths)
                window.toggle_unread_filter()
                window.toggle_reviewed()
                remaining_names = [value for (tree, _), value in window.display_names.items() if tree is window.business]
                self.assertEqual(["1. y.py", "2. z.py"], remaining_names)
                self.assertIn("共 2 个文件", window.business.item(window.business.get_children()[0], "text"))
            finally:
                window._close()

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
                self.assertEqual(COLORS["panel"], window.page.notes.cget("background"))
                self.assertEqual(COLORS["accent"], window.look.style.lookup("TButton", "bordercolor", ["focus"]))
                self.assertEqual(COLORS["window"], window.look.style.lookup("Action.TButton", "background", ["disabled", "active"]))
                self.assertEqual(COLORS["hover"], window.look.style.lookup("TNotebook.Tab", "background", ["active"]))
                self.assertEqual(COLORS["selected"], window.look.style.lookup("Treeview", "background", ["selected"]))
                self.assertEqual(COLORS["selected"], window.look.style.lookup("TNotebook.Tab", "background", ["selected", "active"]))
                window.geometry("1050x650")
                for tree in (window.directory, window.quality, window.current, window.business):
                    window.notebook.select(tree.master)
                    window.update()
                    self.assertEqual((0.0, 1.0), tree.xview())
                    self.assertGreaterEqual(tree.master.winfo_y(), window.look.metrics["tab_min_height"])
                for bar in window.winfo_children():
                    if isinstance(bar, Toolbar):
                        for control, _ in bar.controls:
                            self.assertLessEqual(control.winfo_x() + control.winfo_reqwidth(), bar.winfo_width())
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
                current_items = window.current.get_children()
                self.assertEqual(["1.", "2."], [window.current.item(item, "text").split()[0] for item in current_items])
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
                    latest.review_button.invoke()
                    error.assert_called_once()
                    self.assertTrue(latest.winfo_exists())
                    self.assertFalse(window.state["files"][first_id]["reviewed"])
                latest.review_button.invoke()
                window.update()
                self.assertTrue(window.state["files"][first_id]["reviewed"])
                self.assertFalse(window.state["files"][second_id]["reviewed"])
                self.assertEqual(first_id, latest.file_id)
                self.assertIn("撤销", latest.review_button.cget("text"))
                latest.next_button.invoke()
                latest.next_button.invoke()
                self.assertEqual(1, len(window.pending))
                self._wait_for_reads(window)
                self.assertEqual(second_id, latest.file_id)
                self.assertIn("当前最新差异", latest.title())
                self.assertIn("value = 2", latest.right.text.get("1.0", "end"))
                with patch("app.code_review.report_view.latest_texts", side_effect=OSError("读取失败")), \
                        patch("app.code_review.report_view.messagebox.showerror") as error:
                    latest.previous_button.invoke()
                    self._wait_for_reads(window)
                    error.assert_called_once()
                    self.assertEqual(second_id, latest.file_id)
                with patch("app.code_review.report_view.latest_texts", return_value=("", "", "当前工作区无此文件变化")):
                    latest.previous_button.invoke()
                    self._wait_for_reads(window)
                    self.assertEqual(first_id, latest.file_id)
                    self.assertIn("无文本差异", latest.position.cget("text"))
                    self.assertEqual("", latest.right.text.get("1.0", "end-1c"))
                    self.assertFalse(latest.right.text.tag_ranges("active_block"))
                latest.next_button.invoke()
                latest.destroy()
                self._wait_for_reads(window)
                window.toggle_unread_filter()
                self.assertEqual({second_id}, set(window.item_files.values()))
                self.assertEqual("Filter.TButton", window.unread_button.cget("style"))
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
