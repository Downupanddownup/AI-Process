from __future__ import annotations

from pathlib import Path
import tkinter as tk
from tkinter import messagebox, ttk

from .diff_view import DiffWindow
from .models import read_json
from .refresh_controller import RefreshController
from .refresh_service import latest_texts
from .review_state import ReviewStateStore
from .snapshot_store import snapshot_text


class ReportViewer(tk.Tk):
    def __init__(self, report_root):
        super().__init__()
        self.report_root = Path(report_root)
        self.report = read_json(self.report_root / "data" / "report.json")
        self.title(f"Code Review · {self.report['reportId']}")
        self.geometry("1400x850")
        self.state_store = ReviewStateStore(self.report_root, self.report["reportId"])
        self.state = self.state_store.load()
        self.explanations = {item["changeId"]: item for item in self.report["analysis"].get("fileExplanations", [])}
        self.facts = {item["changeId"]: item for item in self.report["facts"].get("changes", [])}
        self.snapshots = {item["changeId"]: item for item in self.report.get("snapshots", [])}
        self.findings = self.report["analysis"].get("qualityFindings", [])
        self.item_files = {}
        self.selected_file = None
        self._build()
        self.refresh_controller = RefreshController(self, self.report_root, self._refreshed, self._refresh_error)
        self.protocol("WM_DELETE_WINDOW", self._close)
        self.after(100, self.refresh)

    def _build(self):
        self.overview = tk.StringVar(value=self._overview_text())
        tk.Label(self, textvariable=self.overview, anchor="w", justify="left", padx=8, pady=8).pack(fill="x")
        toolbar = tk.Frame(self)
        toolbar.pack(fill="x")
        self.refresh_button = tk.Button(toolbar, text="刷新当前状态", command=self.refresh)
        self.refresh_button.pack(side="left", padx=4)
        self.refresh_status = tk.StringVar(value="等待自动刷新")
        tk.Label(toolbar, textvariable=self.refresh_status).pack(side="left", padx=8)
        self.notebook = ttk.Notebook(self)
        self.notebook.pack(fill="both", expand=True, padx=6, pady=6)
        self.business = self._tree(self.notebook, "业务视图")
        self.directory = self._tree(self.notebook, "工程目录")
        self.current = self._tree(self.notebook, "当前变化")
        self._populate_files()
        detail_frame = tk.Frame(self)
        detail_frame.pack(fill="x", padx=6, pady=4)
        self.detail = tk.Text(detail_frame, height=8, wrap="word")
        self.detail.pack(fill="x")
        self.feedback = tk.Entry(detail_frame)
        self.feedback.pack(fill="x", pady=3)
        buttons = tk.Frame(detail_frame)
        buttons.pack(fill="x")
        tk.Button(buttons, text="切换已审／未审", command=self.toggle_reviewed).pack(side="left")
        tk.Button(buttons, text="查看当轮快照差异", command=self.open_snapshot).pack(side="left", padx=4)
        tk.Button(buttons, text="查看当前最新差异", command=self.open_latest).pack(side="left", padx=4)
        tk.Button(buttons, text="保存修改反馈", command=self.save_feedback).pack(side="left", padx=4)

    def _tree(self, parent, title):
        frame = tk.Frame(parent)
        parent.add(frame, text=title)
        tree = ttk.Treeview(frame, columns=("path", "change", "origin", "reviewed"), show="tree headings")
        for column, text, width in [("path", "文件路径", 650), ("change", "变化", 90), ("origin", "归属", 100), ("reviewed", "审阅", 90)]:
            tree.heading(column, text=text)
            tree.column(column, width=width)
        tree.pack(fill="both", expand=True)
        tree.bind("<<TreeviewSelect>>", self._select)
        return tree

    def _overview_text(self):
        included = [item for item in self.explanations.values() if item.get("origin") in ("ai", "mixed")]
        reviewed = sum(1 for item in included if self.state["files"].get(item["changeId"], {}).get("reviewed"))
        unknown = sum(1 for item in self.explanations.values() if item.get("origin") == "unknown")
        return f"{self.report['analysis'].get('taskSummary', '')}\n本次审阅 {len(included)} 个文件 · 已审 {reviewed} · 待核实 {unknown} · 质量建议 {len(self.findings)} 条"

    def _populate_files(self):
        groups = self.report["analysis"].get("businessGroups", [])
        for group in groups:
            parent = self.business.insert("", "end", text=group.get("title", group.get("id")), open=True)
            for file_id in group.get("fileIds", []):
                self._insert_file(self.business, parent, file_id)
        by_directory = {}
        for file_id, item in self.explanations.items():
            if item.get("origin") not in ("ai", "mixed"):
                continue
            fact = self.facts[file_id]
            path = fact.get("newPath") or fact.get("oldPath") or ""
            by_directory.setdefault(str(Path(path).parent), []).append(file_id)
        for directory, file_ids in sorted(by_directory.items()):
            parent = self.directory.insert("", "end", text=directory, open=True)
            for file_id in file_ids:
                self._insert_file(self.directory, parent, file_id)

    def _insert_file(self, tree, parent, file_id):
        fact = self.facts[file_id]
        explanation = self.explanations[file_id]
        item = tree.insert(parent, "end", text="", values=(
            fact.get("newPath") or fact.get("oldPath"), fact.get("changeType"), explanation.get("origin"),
            "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审",
        ))
        self.item_files[(tree, item)] = file_id

    def _select(self, event):
        tree = event.widget
        selection = tree.selection()
        if not selection or (tree, selection[0]) not in self.item_files:
            return
        self.selected_file = self.item_files[(tree, selection[0])]
        fact = self.facts[self.selected_file]
        explanation = self.explanations[self.selected_file]
        related = [item for item in self.findings if item.get("changeId") == self.selected_file]
        text = f"{fact.get('newPath') or fact.get('oldPath')}\n{explanation.get('summary', '')}\n"
        for function in explanation.get("functions", []):
            text += f"\n{function.get('name', '')}：{function.get('summary', '')}"
        for finding in related:
            text += f"\n[{finding.get('id')}] {finding.get('basis')}；后果：{finding.get('consequence')}"
        self.detail.configure(state="normal")
        self.detail.delete("1.0", "end")
        self.detail.insert("1.0", text)
        self.detail.configure(state="disabled")
        self.feedback.delete(0, "end")
        self.feedback.insert(0, self.state["files"].get(self.selected_file, {}).get("feedback", ""))

    def toggle_reviewed(self):
        if not self.selected_file:
            return
        current = self.state["files"][self.selected_file]["reviewed"]
        self.state = self.state_store.set_reviewed(self.selected_file, not current)
        self._refresh_file_views()
        self.overview.set(self._overview_text())

    def _refresh_file_views(self):
        for (tree, item), file_id in self.item_files.items():
            values = list(tree.item(item, "values"))
            values[3] = "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审"
            tree.item(item, values=values)

    def save_feedback(self):
        if self.selected_file:
            self.state = self.state_store.set_feedback(self.selected_file, self.feedback.get())
            self.refresh_status.set("修改反馈已保存")

    def open_snapshot(self):
        if not self.selected_file or self.selected_file not in self.snapshots:
            return messagebox.showinfo("Code Review", "该文件没有可显示的快照")
        try:
            record = self.snapshots[self.selected_file]
            before = snapshot_text(self.report_root, record, "before")
            after = snapshot_text(self.report_root, record, "after")
            DiffWindow(self, "当轮快照差异", before, after)
        except Exception as exc:
            messagebox.showerror("快照不可用", str(exc))

    def open_latest(self):
        if not self.selected_file:
            return
        try:
            before, after, raw = latest_texts(self.report_root, self.selected_file)
            if not before and not after:
                messagebox.showinfo("当前最新差异", raw or "当前工作区无此文件变化")
            else:
                DiffWindow(self, "当前最新差异", before, after)
        except Exception as exc:
            messagebox.showerror("当前差异不可用", str(exc))

    def refresh(self):
        if self.refresh_controller.start():
            self.refresh_button.configure(state="disabled")
            self.refresh_status.set("正在后台刷新…")

    def _refreshed(self, result):
        self.refresh_button.configure(state="normal")
        self.refresh_status.set(f"快照{'一致' if result['consistent'] else '后有变化'} · 当前 {result['currentChangeCount']} 个变化")
        for item in self.current.get_children():
            self.current.delete(item)
        for change in result["currentChanges"]:
            self.current.insert("", "end", values=(change.get("newPath") or change.get("oldPath"), change.get("changeType"), "current", ""))

    def _refresh_error(self, error):
        self.refresh_button.configure(state="normal")
        self.refresh_status.set("刷新失败：" + error)

    def _close(self):
        self.refresh_controller.close()
        self.destroy()
