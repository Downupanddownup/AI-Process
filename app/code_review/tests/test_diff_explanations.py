import tempfile
import tkinter as tk
import unittest
from pathlib import Path
from unittest.mock import patch

from app.code_review.diff_explanation_view import append_note, draw_marker
from app.code_review.viewer_theme import theme
from app.code_review.diff_points import enumerate_diff_points
from app.code_review.diff_view import DiffWindow
from app.code_review.models import read_json, write_json_atomic
from app.code_review.report_builder import build_report, ReportBuildError
from app.code_review.report_view import ReportViewer
from app.code_review.report_validator import validate_report
from app.code_review.snapshot_store import snapshot_text
from app.code_review.tests.helpers import git_repo, run
from app.code_review.workflow import prepare, deliver


class ExplanationTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        base = Path(folder.name)
        self.theme = base / "theme"
        self.repo = git_repo(base / "repo")
        path = self.repo / "src/app.py"
        lines = [f"line{i}" for i in range(160)]
        path.write_text("\n".join(lines))
        run(["git", "add", "."], self.repo)
        run(["git", "commit", "-m", "baseline"], self.repo)
        for i in (5, 45, 85):
            lines[i] = f"changed{i}"
        del lines[125]
        path.write_text("\n".join(lines))
        with patch("tempfile.tempdir", str(base)):
            self.work = Path(prepare(self.repo, "git")["work"])
        self.path = self.work / "analysis.json"
        self.draft = read_json(self.path)
        self.notes = [dict(primaryPointId="F1-D02", relatedPointIds=["F1-D03"], text="设定上限，再判断退出。"),
                      dict(primaryPointId="F1-D04", text="删除旧检查")]
        self.draft["fileExplanations"][0].update(origin="ai", summary="test", diffExplanations=self.notes)
        self.draft.update(taskSummary="test", businessGroups=[dict(id="G", title="test", fileIds=["F1"])])

    def report(self):
        write_json_atomic(self.path, self.draft)
        root = Path(deliver(self.work, self.theme)["reportRoot"])
        return root, read_json(root / "data/report.json")

    def test_invalid_draft_retry_and_snapshot(self):
        self.notes.append(dict(primaryPointId="F1-D99", relatedPointIds=["F2-D01", "F1-D02", "F1-D02"],
                               findingIds=["bad"], text="bad"))
        with self.assertRaises(ValueError) as error:
            self.report()
        for word in ("D99", "F2-D01", "重复", "findingIds", "src/app.py", "deliver"):
            self.assertIn(word, str(error.exception))
        self.assertEqual(read_json(self.path), self.draft)
        self.assertFalse(self.theme.exists())
        self.notes.pop()
        root, data = self.report()
        item = data["analysis"]["fileExplanations"][0]
        self.assertEqual(item["pointRanges"]["D04"], {"before": [126,126], "after": None})
        self.assertEqual([n["id"] for n in item["diffExplanations"]], ["N01", "N02"])
        item["pointRanges"]["D04"]["before"] = [125,125]
        write_json_atomic(root / "data/report.json", data)
        self.assertFalse(validate_report(root)["valid"])
        item["diffExplanations"][0]["primaryPointId"] = "D99"
        with self.assertRaisesRegex(ReportBuildError, "D99"):
            build_report(self.repo, self.theme, "git", data["analysis"])

    def test_optional_labels_and_marker_targets(self):
        parent = tk.Tk()
        self.addCleanup(parent.destroy)
        parent.attributes("-alpha", 0)
        look = theme(parent)
        text = tk.Text(parent, width=5, wrap="char")
        text.pack()
        for raw, expected in [
            ("改了什么　旧值\n为什么改　原因", ["改了什么", "为什么改"]),
            ("改了什么: A\n为什么改：B", ["改了什么", "为什么改"]),
            ("旧的一段为什么改 原因\n为什么改 说明", ["为什么改"]),
            ("改了什么样的代码\n没有固定标题", []),
        ]:
            text.delete("1.0", "end")
            append_note(text, raw, look)
            parent.update()
            ranges = iter(text.tag_ranges("note_label"))
            self.assertEqual([text.get(a, b) for a, b in zip(ranges, ranges)], expected)
            self.assertEqual(text.get("1.0", "end-1c"), raw)
        canvas = tk.Canvas(parent, width=60, height=60)
        canvas.pack()
        parent.update()
        for primary, count in [(True, 1), (False, 1), (True, 2)]:
            canvas.delete("all")
            draw_marker(canvas, 30, 30, 12, primary, count, False, ("line1", "marker"), look)
            canvas.event_generate("<Motion>", x=25, y=25)
            self.assertIn("marker", canvas.gettags("current"))
            if count > 1:
                self.assertEqual(canvas.itemcget(canvas.find_all()[-1], "text"), "2")

    def test_snapshot_navigation_and_quote(self):
        explanation = "改了什么　设定上限，再判断退出。\n为什么改　持续失败时任务需要退出。"
        self.notes[0]["text"] = explanation
        root, data = self.report()
        a,b = [snapshot_text(root, data["snapshots"][0], side) for side in ("before","after")]
        parent = tk.Tk()
        parent.withdraw()
        self.addCleanup(parent.destroy)
        item = data["analysis"]["fileExplanations"][0]
        win = DiffWindow(parent, "test", a, b, "app.py", report_root=root,
                         report_id=data["reportId"], explanation=item)
        win.attributes("-alpha", 0)
        view = win.explanation_view
        for width in (920, 1100):
            win.geometry(f"{width}x580")
            parent.update()
            for index in (1,2,1,3):
                win.jump(index-win.current)
                parent.update()
                line = win.blocks[index][0]+1
                bounds = view.canvas.bbox(f"line{line}")
                self.assertIsNotNone(bounds)
                info = win.left.text.dlineinfo(f"{line}.0")
                self.assertAlmostEqual(view.canvas.winfo_rooty()+(bounds[1]+bounds[3])/2,
                                       win.left.text.winfo_rooty()+info[1]+info[3]/2, delta=2)
        win.jump(1-win.current)
        parent.update()
        x1,y1,x2,y2 = view.canvas.bbox("line46")
        for event in ("<Motion>", "<Button-1>", "<ButtonRelease-1>"):
            view.canvas.event_generate(event, x=(x1+x2)//2, y=(y1+y2)//2)
        parent.update()
        self.assertEqual(view.index, 0)
        self.assertIsNotNone(view.popup)
        buttons = [action.cget("text") for child in view.popup.winfo_children()
                   for action in child.winfo_children() if action.winfo_class() in ("Button", "TButton")]
        self.assertCountEqual(buttons, ["×", "引用整条说明"])
        with patch("app.code_review.diff_explanation_view.open_feedback") as feedback:
            for child in view.popup.winfo_children():
                for action in child.winfo_children():
                    if action.winfo_class() == "TButton" and action.cget("text") == "引用整条说明":
                        action.invoke()
            ref = feedback.call_args.args[-1]
            for token in ("N01", "D02", "D03", "设定上限"):
                self.assertIn(token, ref.header())
        body = next(widget for widget in view.popup.winfo_children() if isinstance(widget, tk.Text))
        self.assertIn(explanation, win.page.notes.get("1.0", "end"))
        self.assertEqual(explanation, body.get("1.0", "end-1c"))
        self.assertIn(explanation, ref.header())
        for widget in (win.page.notes, body):
            self.assertEqual(len(widget.tag_ranges("note_label")), 4)
            self.assertTrue(widget.tag_ranges("reason_gap"))
        self.assertEqual((root / "viewer/review.ico").read_bytes(),
                         (Path(__file__).parents[1] / "review.ico").read_bytes())
        body.tag_add("sel", "1.5", "1.9")
        with patch("tkinter.Menu.tk_popup", autospec=True) as menu, \
                patch("app.code_review.diff_explanation_view.open_feedback") as feedback:
            body.event_generate("<Button-3>", x=5, y=5)
            menu.call_args.args[0].invoke(0)
            self.assertEqual(feedback.call_args.args[-1].excerpt, "设定上限")
        view.next_note()
        self.assertEqual(win.current, 3)
        for _ in range(8):
            win.left.text.yview_scroll(-1, "units")
            parent.update()
        self.assertEqual(win.left.text.index("@0,0"), win.right.text.index("@0,0"))
        self.assertIsNotNone(view.canvas.bbox("line126"))
        win.current_mode = True
        win.display_file(a,b,"app.py","",False,"",None,"app",explanation=item)
        self.assertFalse(view.notes)
        win.display_file("a","b","other","",False,"",None,"other")
        parent.update()
        self.assertFalse(view.canvas.winfo_ismapped())
        self.assertIsNone(view.popup)

    def test_overview_links_and_bubble_tracking(self):
        root, data = self.report()
        a, b = [snapshot_text(root, data["snapshots"][0], side) for side in ("before", "after")]
        parent = tk.Tk()
        parent.withdraw()
        self.addCleanup(parent.destroy)
        item = data["analysis"]["fileExplanations"][0]
        item["diffExplanations"][1]["text"] = "长说明" * 350
        win = DiffWindow(parent, "test", a, b, "app.py", details="总览", explanation=item)
        win.attributes("-alpha", 0)
        win.geometry("1050x720")
        parent.update()
        view = win.explanation_view
        page = win.page
        win.display_file(a, b, "app.py", "", False, "总览\n" * 45, None, "app", explanation=item)
        parent.update()
        self.assertEqual(page.canvas.yview()[0], 0)
        self.assertTrue(page.bar.winfo_ismapped())
        self.assertEqual(page.notes.get("1.0", "end").count("设定上限"), 1)
        for start, (_, key) in view.links.items():
            x, y, _, _ = page.notes.bbox(start)
            for event in ("<Motion>", "<Button-1>", "<ButtonRelease-1>"):
                page.notes.event_generate(event, x=x+2, y=y+2)
            parent.update()
            self.assertEqual(win.current, view.positions[key])
            self.assertIsNone(view.popup)
            self.assertAlmostEqual(page.canvas.yview()[1], 1.0, places=2)
        view.show(1, "D04")
        parent.update()
        self.assertTrue(view.body.winfo_ismapped())
        self.assertLess(view.body.yview()[1], 1)
        view.body.yview_scroll(3, "units")
        self.assertGreater(view.body.yview()[0], 0)
        page.toggle()
        parent.update()
        win.jump(1-win.current)
        view.show(0, "D02")
        parent.update()
        self.assertIsInstance(view.popup, tk.Frame)
        self.assertLess(view.popup.winfo_height(), view.canvas.winfo_height())
        start_y = view.popup.winfo_y()
        win.left.text.yview_scroll(-7, "units")
        parent.update()
        self.assertGreater(view.popup.winfo_y(), start_y)
        win.jump(1)
        self.assertIsNone(view.popup)
        parent.update()
        before = win.left.text.yview()
        view.show(0, "D03")
        parent.update()
        self.assertEqual(before, win.left.text.yview())
        self.assertEqual(win.current, 2)
        self.assertEqual(view.anchor_key, "D03")
        win.geometry("900x620")
        parent.update()
        self.assertTrue(view.popup.winfo_ismapped())
        win.left.text.yview_moveto(0)
        parent.update()
        self.assertIsNone(view.popup)
        win.jump(0)
        parent.update()
        self.assertIsNone(view.popup)
        view.show(0, "D03")
        parent.update()
        view.show(0, "D03")
        self.assertIsNone(view.popup)
        page.toggle()
        parent.update()
        self.assertEqual(page.canvas.yview()[0], 0)

    def test_exclusions_collapse_without_hiding_warnings(self):
        self.draft["exclusions"] = [dict(path=f"cache/{i}.pyc", reason="缓存") for i in range(18)]
        self.draft["unresolved"] = [dict(path="pending.py", reason="归属未知")]
        self.draft["fileExplanations"][0]["origin"] = "mixed"
        root, _ = self.report()
        with patch.object(ReportViewer, "refresh", lambda self: None):
            viewer = ReportViewer(root)
        self.addCleanup(viewer._close)
        viewer.attributes("-alpha", 0)
        viewer.update()
        notes = viewer.page.notes
        for expanded in (False, True, False):
            viewer._fill_scope()
            viewer.update()
            value = notes.get("1.0", "end")
            self.assertEqual("cache/17.pyc" in value, expanded)
            self.assertIn("排除明细（18 项）", value)
            self.assertIn("pending.py", value)
            self.assertIn("累计差异", value)
            x, y, _, _ = notes.bbox(notes.tag_ranges("exclusion_link")[0])
            for event in ("<Motion>", "<Button-1>", "<ButtonRelease-1>"):
                notes.event_generate(event, x=x+1, y=y+1)

    def test_icons_and_finding_coexist(self):
        (self.repo / "src/staged.py").unlink()
        (self.repo / "new.py").write_text("hello")
        with patch("tempfile.tempdir", str(self.repo.parent)):
            work = Path(prepare(self.repo, "git")["work"])
        draft = read_json(work / "analysis.json")
        files = read_json(work / "diff_points.json")["files"]
        deleted = next(key for key, f in files.items() if f["path"] == "src/staged.py")
        for item in draft["fileExplanations"]:
            item.update(origin="ai", summary="example")
        draft.update(taskSummary="icons", businessGroups=[dict(id="G", title="test", fileIds=list(files))],
                     qualityFindings=[dict(id="Q1", changeId=deleted, basis="test", consequence="test",
                                           status="inference")])
        write_json_atomic(work / "analysis.json", draft)
        viewer = ReportViewer(Path(deliver(work, self.theme)["reportRoot"]))
        self.addCleanup(viewer._close)
        viewer.withdraw()
        for tree in (viewer.business, viewer.directory):
            seen = set()
            for (owner, row), key in viewer.item_files.items():
                if tree is not owner:
                    continue
                kind = viewer.facts[key]["changeType"]
                seen.add(kind)
                if kind == "modified":
                    self.assertFalse(tree.item(row, "image"))
                else:
                    self.assertIn(str(viewer.change_icons[kind]), tree.item(row, "image"))
                if kind == "deleted":
                    self.assertIn("finding", tree.item(row, "tags"))
            self.assertEqual(seen, {"added", "modified", "deleted"})

    def test_point_boundaries(self):
        fact = {"changeType":"modified", "binary":False}
        for before, after in [(b"a\n",b"a\r\n"), (b"\0", b"x"), (b"x", b"x\n"*50001)]:
            points, reason = enumerate_diff_points(fact, before, after)
            self.assertFalse(points)
            self.assertTrue(reason)
        points, _ = enumerate_diff_points(fact, b"a\nb\nc", b"x\nb\ny")
        self.assertEqual(list(points), ["D01", "D02"])
