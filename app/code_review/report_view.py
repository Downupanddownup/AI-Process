from __future__ import annotations

from collections import Counter
from datetime import datetime
import os
from pathlib import Path, PurePosixPath
import tkinter as tk
from tkinter import font as tkfont, messagebox, ttk

from tkinter.scrolledtext import ScrolledText

from .diff_engine import prepare_alignment
from .diff_view import DiffWindow
from .models import read_json
from .refresh_controller import RefreshController
from .refresh_service import latest_texts
from .review_state import ReviewStateStore
from .snapshot_store import snapshot_text

CHANGE_LABELS = {
    "added": "新增",
    "modified": "修改",
    "deleted": "删除",
    "renamed": "重命名",
    "unknown": "未知",
}
ORIGIN_LABELS = {
    "ai": "本次 AI 改动",
    "preexisting": "原有改动已排除",
    "mixed": "混合改动",
    "unknown": "归属待核实",
}


def load_latest(request):
    root, file_id = request
    before, after, label = latest_texts(root, file_id)
    return before, after, label, prepare_alignment(before, after)


def ellipsize(text: str, font, width: int) -> str:
    if not text or font.measure(text) <= width:
        return text
    ellipsis = "…"
    if width <= font.measure(ellipsis):
        return ""
    low, high = 0, len(text)
    while low < high:
        middle = (low + high + 1) // 2
        if font.measure(text[:middle] + ellipsis) <= width:
            low = middle
        else:
            high = middle - 1
    return text[:low] + ellipsis


def normalized_parts(path: str) -> tuple[str, ...]:
    return PurePosixPath((path or "").replace("\\", "/")).parts


class HoverTooltip:
    def __init__(self, widget):
        self.widget = widget
        self.window = None
        self.after_id = None

    def schedule(self, text, x_root, y_root):
        self.hide()
        if text:
            self.after_id = self.widget.after(450, lambda: self._show(text, x_root, y_root))

    def _show(self, text, x_root, y_root):
        self.after_id = None
        self.window = tk.Toplevel(self.widget)
        self.window.wm_overrideredirect(True)
        self.window.attributes("-topmost", True)
        tk.Label(
            self.window,
            text=text,
            justify="left",
            wraplength=900,
            bg="#fff8dc",
            relief="solid",
            borderwidth=1,
            padx=7,
            pady=5,
        ).pack()
        self.window.geometry(f"+{x_root + 14}+{y_root + 18}")

    def hide(self):
        if self.after_id is not None:
            self.widget.after_cancel(self.after_id)
            self.after_id = None
        if self.window is not None:
            self.window.destroy()
            self.window = None


class ReportViewer(tk.Tk):
    def __init__(self, report_root):
        super().__init__()
        self.report_root = Path(report_root)
        self.report = read_json(self.report_root / "data" / "report.json")
        self.title(f"Code Review · {self.report['reportId']}")
        self.geometry("1500x900")
        self.minsize(1050, 650)
        self.state_store = ReviewStateStore(self.report_root, self.report["reportId"])
        self.state = self.state_store.load()
        self.explanations = {item["changeId"]: item for item in self.report["analysis"].get("fileExplanations", [])}
        self.facts = {item["changeId"]: item for item in self.report["facts"].get("changes", [])}
        self.snapshots = {item["changeId"]: item for item in self.report.get("snapshots", [])}
        self.findings = self.report["analysis"].get("qualityFindings", [])
        self.findings_by_file = {}
        for finding in self.findings:
            self.findings_by_file.setdefault(finding.get("changeId"), []).append(finding)
        self.file_groups = {}
        for group in self.report["analysis"].get("businessGroups", []):
            for file_id in group.get("fileIds", []):
                self.file_groups.setdefault(file_id, []).append(group.get("title", group.get("id")))
        self.included_ids = {
            file_id for file_id, item in self.explanations.items() if item.get("origin") in ("ai", "mixed")
        }
        self.item_files = {}
        self.display_names = {}
        self.quality_items = {}
        self.selected_file = None
        self.content_status = {}
        self.drift = {}
        self.current_changes = []
        self.only_drift = False
        self.last_refresh_success = None
        self.pending = {}
        self.tooltip = HoverTooltip(self)
        self._build()
        self.refresh_controller = RefreshController(self, self.report_root, self._refreshed, self._refresh_error)
        self.protocol("WM_DELETE_WINDOW", self._close)
        self.auto_refresh = self.after(100, self.refresh)

    def _build(self):
        self.workspace = tk.StringVar(value="当前工作区 · 等待刷新")
        tk.Label(self, textvariable=self.workspace, anchor="w", padx=8, pady=5,
                 background="#203949", foreground="white").pack(fill="x")
        self.overview = tk.StringVar()
        self.sync_status = tk.StringVar(value="等待自动刷新")
        self._update_overview()
        tk.Label(self, textvariable=self.overview, anchor="w", justify="left", padx=8, pady=6).pack(fill="x")
        tk.Label(self, textvariable=self.sync_status, anchor="w", padx=8, fg="#304ffe").pack(fill="x")
        toolbar = tk.Frame(self)
        toolbar.pack(fill="x", pady=4)
        self.refresh_button = tk.Button(toolbar, text="刷新当前状态", command=self.refresh)
        self.refresh_button.pack(side="left", padx=4)
        tk.Button(toolbar, text="展开 / 收起范围", command=self.show_scope).pack(side="left", padx=4)
        self.drift_button = tk.Button(toolbar, text="只看快照后变化", command=self.toggle_drift_filter)
        self.drift_button.pack(side="left", padx=4)
        tk.Label(toolbar, text="双击：当轮快照　右键：文件操作　空格：切换审阅", fg="#555555").pack(side="right", padx=8)

        tk.Button(toolbar, text="查看全部变化", command=lambda: self.notebook.select(self.current.master)).pack(side="left")
        self.loading = tk.StringVar()
        tk.Label(toolbar, textvariable=self.loading, fg="#304ffe").pack(side="left", padx=6)
        self.scope_is_summary = False
        self.scope = ScrolledText(self, height=6, wrap="word", padx=8)
        self.notebook = ttk.Notebook(self)
        self.notebook.pack(fill="both", expand=True, padx=6, pady=4)
        self.business = self._tree(self.notebook, "业务审查")
        self.directory = self._tree(self.notebook, "工程目录")
        self.quality = self._quality_tree(self.notebook)
        self.current = self._current_tree(self.notebook)
        self._populate_files()
        self._populate_quality()

    def _tree(self, parent, title):
        frame = tk.Frame(parent)
        parent.add(frame, text=title)
        columns = ("summary", "change", "content", "findings", "reviewed")
        tree = ttk.Treeview(frame, columns=columns, show="tree headings", selectmode="browse")
        tree.heading("#0", text="文件／目录")
        tree.column("#0", width=360, minwidth=180, stretch=False)
        for column, text, width in [
            ("summary", "修改说明", 500),
            ("change", "变化", 70),
            ("content", "内容状态", 130),
            ("findings", "建议", 60),
            ("reviewed", "审阅", 70),
        ]:
            tree.heading(column, text=text)
            tree.column(column, width=width, minwidth=50, stretch=column == "summary")
        scrollbar = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        tree.pack(fill="both", expand=True)
        tree.tab = frame
        tree.tag_configure("drift", background="#ffdddd", foreground="#9b0000")
        tree.tag_configure("finding", foreground="#8a4b00")
        tree.tag_configure("reviewed", foreground="#56735a")
        tree.bind("<<TreeviewSelect>>", self._select)
        tree.bind("<Double-1>", self._double_click)
        tree.bind("<Button-3>", lambda event, target=tree: self._popup(event, target))
        tree.bind("<space>", self._review_key)
        tree.bind("<Return>", self._open_key)
        tree.bind("<Motion>", lambda event, target=tree: self._hover(event, target))
        tree.bind("<Leave>", lambda event: self.tooltip.hide())
        tree.bind("<Configure>", lambda event, target=tree: self.after_idle(lambda: self._resize_tree(target)))
        return tree

    def _quality_tree(self, parent):
        frame = tk.Frame(parent)
        parent.add(frame, text=f"质量建议（{len(self.findings)}）")
        columns = ("file", "group", "status", "basis", "consequence")
        tree = ttk.Treeview(frame, columns=columns, show="tree headings", selectmode="browse")
        tree.heading("#0", text="编号")
        tree.column("#0", width=90, stretch=False)
        for column, text, width in [
            ("file", "关联文件", 280),
            ("group", "业务组", 170),
            ("status", "验证状态", 110),
            ("basis", "依据", 400),
            ("consequence", "可能后果", 330),
        ]:
            tree.heading(column, text=text)
            tree.column(column, width=width)
        scrollbar = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        tree.pack(fill="both", expand=True)
        tree.tab = frame
        tree.bind("<Double-1>", self._open_quality)
        tree.bind("<Return>", self._open_quality)
        return tree

    def _current_tree(self, parent):
        frame = tk.Frame(parent)
        parent.add(frame, text="当前工作区变化")
        tree = ttk.Treeview(frame, columns=("change", "relation"), show="tree headings")
        tree.heading("#0", text="完整路径")
        tree.column("#0", width=850)
        tree.heading("change", text="变化")
        tree.column("change", width=100)
        tree.heading("relation", text="与本次报告的关系")
        tree.column("relation", width=260)
        scrollbar = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        tree.pack(fill="both", expand=True)
        return tree

    def _update_overview(self):
        reviewed = sum(1 for file_id in self.included_ids if self.state["files"].get(file_id, {}).get("reviewed"))
        mixed = sum(1 for file_id in self.included_ids if self.explanations[file_id].get("origin") == "mixed")
        unknown = sum(1 for item in self.explanations.values() if item.get("origin") == "unknown")
        preexisting = sum(1 for item in self.explanations.values() if item.get("origin") == "preexisting")
        self.overview.set(
            f"{self.report['analysis'].get('taskSummary', '')}\n"
            f"当轮快照 {len(self.included_ids)} 个文件 · 已审 {reviewed} · 未审 {len(self.included_ids)-reviewed} · 混合 {mixed} · 待核实 {unknown} · "
            f"原有排除 {preexisting} · 质量建议 {len(self.findings)} 条"
        )

    def _populate_files(self):
        selected = self.selected_file
        for tree in (self.business, self.directory):
            for item in tree.get_children():
                tree.delete(item)
        self.item_files.clear()
        self.display_names.clear()
        file_ids = self.included_ids
        if self.only_drift:
            file_ids = set(self.drift)
        for group in self.report["analysis"].get("businessGroups", []):
            ids = [file_id for file_id in group.get("fileIds", []) if file_id in file_ids]
            if not ids:
                continue
            finding_count = sum(len(self.findings_by_file.get(file_id, [])) for file_id in set(ids))
            title = group.get("title", group.get("id"))
            if finding_count:
                title += f"　[建议 {finding_count}]"
            parent = self.business.insert("", "end", text=title, open=True, values=("", "", "", "", ""))
            self._insert_path_hierarchy(self.business, parent, ids)
        self._insert_path_hierarchy(self.directory, "", sorted(file_ids, key=self._path))
        if selected:
            self._select_file_in_views(selected)

    def _insert_path_hierarchy(self, tree, parent, file_ids):
        if not file_ids:
            return
        if len(file_ids) == 1:
            file_id = file_ids[0]
            self._insert_file(tree, parent, file_id, self._path(file_id))
            return
        parts_by_id = {file_id: normalized_parts(self._path(file_id)) for file_id in file_ids}
        common = list(next(iter(parts_by_id.values()))[:-1])
        for parts in list(parts_by_id.values())[1:]:
            directories = parts[:-1]
            length = 0
            for left, right in zip(common, directories):
                if left != right:
                    break
                length += 1
            common = common[:length]
        hierarchy_parent = parent
        if common:
            hierarchy_parent = tree.insert(
                parent,
                "end",
                text="/".join(common) + "/",
                open=True,
                values=("", "", "", "", ""),
            )
        hierarchy = {"directories": {}, "files": []}
        for file_id in file_ids:
            relative = parts_by_id[file_id][len(common):]
            node = hierarchy
            for part in relative[:-1]:
                node = node["directories"].setdefault(part, {"directories": {}, "files": []})
            node["files"].append((relative[-1], file_id))
        self._insert_hierarchy_nodes(tree, hierarchy_parent, hierarchy)

    def _insert_hierarchy_nodes(self, tree, parent, node):
        for name, child in sorted(node["directories"].items()):
            directory = tree.insert(parent, "end", text=name + "/", open=True, values=("", "", "", "", ""))
            self._insert_hierarchy_nodes(tree, directory, child)
        for name, file_id in sorted(node["files"], key=lambda value: value[0]):
            self._insert_file(tree, parent, file_id, name)

    def _insert_file(self, tree, parent, file_id, display_name):
        fact = self.facts[file_id]
        explanation = self.explanations[file_id]
        badges = []
        if explanation.get("origin") in ("mixed", "unknown"):
            badges.append(ORIGIN_LABELS[explanation["origin"]])
        if len(self.file_groups.get(file_id, [])) > 1:
            badges.append(f"跨业务 × {len(self.file_groups[file_id])}")
        display = f"[{'／'.join(badges)}] {display_name}" if badges else display_name
        finding_count = len(self.findings_by_file.get(file_id, []))
        tags = []
        if file_id in self.drift:
            tags.append("drift")
        if finding_count:
            tags.append("finding")
        if self.state["files"].get(file_id, {}).get("reviewed"):
            tags.append("reviewed")
        item = tree.insert(
            parent,
            "end",
            text=display,
            values=(
                explanation.get("summary", ""),
                CHANGE_LABELS.get(fact.get("changeType"), fact.get("changeType", "未知")),
                self.content_status.get(file_id, "等待刷新"),
                str(finding_count) if finding_count else "",
                "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审",
            ),
            tags=tags,
        )
        self.item_files[(tree, item)] = file_id
        self.display_names[(tree, item)] = display

    def _populate_quality(self):
        for finding in self.findings:
            file_id = finding.get("changeId")
            status = "已验证问题" if finding.get("status") == "verified" else "代码阅读推断"
            item = self.quality.insert(
                "",
                "end",
                text=finding.get("id", ""),
                values=(
                    self._path(file_id),
                    "／".join(self.file_groups.get(file_id, [])),
                    status,
                    finding.get("basis", ""),
                    finding.get("consequence", ""),
                ),
            )
            self.quality_items[item] = finding

    def _populate_current(self):
        for item in self.current.get_children():
            self.current.delete(item)
        counts = Counter()
        for change in self.current_changes:
            file_id = change.get("changeId")
            explanation = self.explanations.get(file_id)
            if explanation is None:
                relation = "快照清单外"
            elif explanation.get("origin") in ("ai", "mixed"):
                relation = "本次报告已纳入"
            elif explanation.get("origin") == "preexisting":
                relation = "原有改动已排除"
            else:
                relation = "归属待核实"
            counts[relation] += 1
            self.current.insert(
                "",
                "end",
                text=change.get("newPath") or change.get("oldPath") or "",
                values=(CHANGE_LABELS.get(change.get("changeType"), change.get("changeType", "未知")), relation),
            )

        parts = "  +  ".join(f"{key} {value}" for key, value in counts.items())
        self.last_summary = f"当前工作区 {len(self.current_changes)} 项  ·  {self.last_refresh_success:%H:%M:%S}    {parts}"
        self.workspace.set(self.last_summary)
        if self.scope.frame.winfo_manager() and self.scope_is_summary:
            self._fill_scope()

    def _refresh_file_views(self):
        for (tree, item), file_id in self.item_files.items():
            values = list(tree.item(item, "values"))
            values[2] = self.content_status.get(file_id, "等待刷新")
            values[4] = "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审"
            tags = []
            if file_id in self.drift:
                tags.append("drift")
            if self.findings_by_file.get(file_id):
                tags.append("finding")
            if self.state["files"].get(file_id, {}).get("reviewed"):
                tags.append("reviewed")
            tree.item(item, values=values, tags=tags)
        self._update_overview()

    def _resize_tree(self, tree):
        if not tree.winfo_exists():
            return
        default_font = tkfont.nametofont("TkDefaultFont")
        path_width = max(60, tree.column("#0", "width") - 45)
        summary_width = max(60, tree.column("summary", "width") - 12)
        for (target, item), file_id in self.item_files.items():
            if target != tree:
                continue
            tree.item(item, text=ellipsize(self.display_names[(tree, item)], default_font, path_width))
            values = list(tree.item(item, "values"))
            values[0] = ellipsize(self.explanations[file_id].get("summary", ""), default_font, summary_width)
            tree.item(item, values=values)

    def _hover(self, event, tree):
        item = tree.identify_row(event.y)
        file_id = self.item_files.get((tree, item))
        if not file_id:
            self.tooltip.hide()
            return
        column = tree.identify_column(event.x)
        text = self._path(file_id) if column == "#0" else self.explanations[file_id].get("summary", "") if column == "#1" else ""
        self.tooltip.schedule(text, event.x_root, event.y_root)

    def _select(self, event):
        tree = event.widget
        selection = tree.selection()
        self.selected_file = self.item_files.get((tree, selection[0])) if selection else None

    def _select_file_in_views(self, file_id):
        for (tree, item), candidate in self.item_files.items():
            if candidate == file_id:
                tree.selection_set(item)
                tree.focus(item)
                tree.see(item)
                if tree == self.business:
                    break
        self.selected_file = file_id

    def _double_click(self, event):
        tree = event.widget
        item = tree.identify_row(event.y)
        if (tree, item) in self.item_files:
            tree.selection_set(item)
            self.selected_file = self.item_files[(tree, item)]
            self.open_snapshot()
            return "break"
        return None

    def _open_key(self, event):
        self.open_snapshot()
        return "break"

    def _review_key(self, event):
        self.toggle_reviewed()
        return "break"

    def _popup(self, event, tree):
        item = tree.identify_row(event.y)
        file_id = self.item_files.get((tree, item))
        if not file_id:
            return
        tree.selection_set(item)
        tree.focus(item)
        self.selected_file = file_id
        menu = tk.Menu(self, tearoff=False)
        menu.add_command(label="查看说明与当轮快照差异", command=self.open_snapshot)
        menu.add_command(label="查看当前最新差异", command=self.open_latest)
        menu.add_command(
            label=f"查看关联质量建议（{len(self.findings_by_file.get(file_id, []))}）",
            command=self.show_file_findings,
            state="normal" if self.findings_by_file.get(file_id) else "disabled",
        )
        menu.add_separator()
        menu.add_command(label="切换已审／未审", command=self.toggle_reviewed)
        menu.add_command(label="复制完整路径", command=self.copy_path)
        menu.add_command(label="打开所在目录", command=self.open_containing_directory)
        menu.post(event.x_root, event.y_root)

    def _path(self, file_id):
        fact = self.facts.get(file_id, {})
        return fact.get("newPath") or fact.get("oldPath") or ""

    def toggle_reviewed(self):
        if not self.selected_file:
            return
        try:
            current = self.state["files"][self.selected_file]["reviewed"]
            self.state = self.state_store.set_reviewed(self.selected_file, not current)
            self._refresh_file_views()
        except Exception as exc:
            messagebox.showerror("审阅状态保存失败", str(exc))

    def open_snapshot(self):
        if not self.selected_file or self.selected_file not in self.snapshots:
            messagebox.showinfo("Code Review", "该文件没有可显示的快照，可复制完整路径后使用外部工具")
            return
        try:
            record = self.snapshots[self.selected_file]
            before = snapshot_text(self.report_root, record, "before")
            after = snapshot_text(self.report_root, record, "after")
            DiffWindow(
                self,
                "当轮快照差异",
                before,
                after,
                file_path=self._path(self.selected_file),
                comparison="当轮快照 A → B",
                stale=self.selected_file in self.drift,
                details=self._details(self.selected_file),
            )
        except Exception as exc:
            self.scope_is_summary = False
            self._inline([str(exc), self._details(self.selected_file)])
            self.scope.pack(fill="x", before=self.notebook, padx=6)

    def open_latest(self):
        file_id = self.selected_file
        if not file_id or file_id in self.pending:
            return
        job = RefreshController(self, (self.report_root, file_id),
                                lambda result: self._latest_ready(file_id, result),
                                lambda error: self._latest_error(file_id, error), work=load_latest)
        self.pending[file_id] = job
        self._loading_status()
        job.start()

    def _loading_status(self):
        self.loading.set(f"正在读取最新差异（{len(self.pending)}）…" if self.pending else "")

    def _latest_error(self, file_id, error):
        self.pending.pop(file_id, None)
        self._loading_status()
        messagebox.showerror("当前差异不可用", f"{self._path(file_id)}\n{error}")

    def _latest_ready(self, file_id, result):
        self.pending.pop(file_id)
        self._loading_status()
        before, after, label, alignment = result
        if not before and not after:
            messagebox.showinfo("当前最新差异", f"{self._path(file_id)}\n{label} · 无文本差异")
            return
        DiffWindow(self, "当前最新差异", before, after, file_path=label,
                   comparison="当前 H → C · 下方为当轮 AI 说明", alignment=alignment,
                   details=self._details(file_id))

    def _details(self, file_id):
        explanation = self.explanations[file_id]
        lines = [
            explanation.get("summary", ""),
            f"完整路径：{self._path(file_id)}",
            f"归属：{ORIGIN_LABELS.get(explanation.get('origin'), explanation.get('origin', ''))}",
            f"业务组：{'／'.join(self.file_groups.get(file_id, []))}",
            f"内容状态：{self.content_status.get(file_id, '等待刷新')}",
            "",
            "函数变化：",
        ]
        for function in explanation.get("functions", []):
            lines.append(f"• {function.get('name', '')}：{function.get('summary', '')}")
        findings = self.findings_by_file.get(file_id, [])
        if findings:
            lines.extend(["", "质量建议："])
            for finding in findings:
                status = "已验证问题" if finding.get("status") == "verified" else "代码阅读推断"
                lines.extend([
                    f"[{finding.get('id')}] {status}",
                    f"依据：{finding.get('basis', '')}",
                    f"后果：{finding.get('consequence', '')}",
                ])
        return "\n".join(lines)

    def show_scope(self):
        if self.scope.frame.winfo_manager():
            self.scope.pack_forget()
        else:
            self._fill_scope()
            self.scope.pack(fill="x", before=self.notebook, padx=6)

    def _fill_scope(self):
        self.scope_is_summary = True
        lines = [self.report["analysis"].get("taskSummary", ""), ""]
        for origin in ("mixed", "unknown", "preexisting"):
            ids = [file_id for file_id, item in self.explanations.items() if item.get("origin") == origin]
            lines.append(f"{ORIGIN_LABELS[origin]}：{len(ids)}")
            for file_id in ids:
                lines.append(f"• {self._path(file_id)}：{self.explanations[file_id].get('summary', '')}")
            lines.append("")
        exclusions = self.report["analysis"].get("exclusions", [])
        if exclusions:
            lines.append("补充排除说明：")
            for item in exclusions:
                if isinstance(item, dict):
                    lines.append(f"• {item.get('path') or self._path(item.get('changeId'))}：{item.get('reason', '')}")
                else:
                    lines.append(f"• {item}")
        unresolved = self.report["analysis"].get("unresolved", [])
        if unresolved:
            lines.extend(["", "待核实事项："])
            for item in unresolved:
                lines.append(f"• {item.get('reason', item) if isinstance(item, dict) else item}")
        for change in self.current_changes:
            if change["changeId"] not in self.facts:
                lines.append(f"快照清单外 · {change.get('newPath') or change.get('oldPath')}")
        self._inline(lines)

    def _inline(self, lines):
        self.scope.configure(state="normal")
        self.scope.delete("1.0", "end")
        self.scope.insert("1.0", "\n".join(lines))
        self.scope.configure(state="disabled")

    def _open_quality(self, event=None):
        selection = self.quality.selection()
        if not selection:
            return
        finding = self.quality_items.get(selection[0])
        if not finding:
            return
        file_id = finding.get("changeId")
        if file_id not in self.item_files.values():
            if self.only_drift:
                self.only_drift = False
                self.drift_button.configure(text="只看快照后变化")
                self._populate_files()
        self.notebook.select(self.business.tab)
        self._select_file_in_views(file_id)
        self.open_snapshot()

    def show_file_findings(self):
        if not self.selected_file:
            return
        self.notebook.select(self.quality.tab)
        for item, finding in self.quality_items.items():
            if finding.get("changeId") == self.selected_file:
                self.quality.selection_set(item)
                self.quality.focus(item)
                self.quality.see(item)
                break

    def copy_path(self):
        if self.selected_file:
            self.clipboard_clear()
            self.clipboard_append(self._path(self.selected_file))
            self.sync_status.set("完整路径已复制")

    def open_containing_directory(self):
        if not self.selected_file:
            return
        target = Path(self.report["repository"]["projectPath"]) / self._path(self.selected_file)
        try:
            os.startfile(target.parent)
        except OSError as exc:
            messagebox.showerror("无法打开目录", str(exc))

    def toggle_drift_filter(self):
        self.only_drift = not self.only_drift
        self.drift_button.configure(text="显示全部文件" if self.only_drift else "只看快照后变化")
        self._populate_files()

    def refresh(self):
        if self.refresh_controller.start():
            self.refresh_button.configure(state="disabled")
            self.sync_status.set("正在后台刷新…")

    def _refreshed(self, result):
        self.refresh_button.configure(state="normal")
        self.last_refresh_success = datetime.now()
        self.drift = {item["changeId"]: item for item in result.get("snapshotDrift", [])}
        self.current_changes = result.get("currentChanges", [])
        for file_id in self.included_ids:
            if file_id not in self.drift:
                self.content_status[file_id] = "与快照一致"
            elif self.drift[file_id].get("currentSha256") is None:
                self.content_status[file_id] = "快照后已删除"
            else:
                self.content_status[file_id] = "快照后已修改"
        self.sync_status.set(
            f"快照后变化 {len(self.drift)} · 按文件内容核对，包含已提交的变化"
        )
        self._populate_files()
        self._populate_current()

    def _refresh_error(self, error):
        self.refresh_button.configure(state="normal")
        for file_id in self.included_ids:
            self.content_status[file_id] = "检测失败"
        self._refresh_file_views()
        last = self.last_refresh_success.strftime("%H:%M:%S") if self.last_refresh_success else "尚无成功刷新"
        self.workspace.set("刷新失败 · 上次成功结果 " + self.last_summary
                           if self.last_refresh_success else "刷新失败 · 暂无工作区数据")
        self.sync_status.set(f"刷新失败 · 最近成功 {last} · {error}")

    def _close(self):
        self.tooltip.hide()
        self.after_cancel(self.auto_refresh)
        for job in self.pending.values():
            job.close()
        self.refresh_controller.close()
        self.destroy()
