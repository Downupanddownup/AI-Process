from __future__ import annotations

from collections import Counter
from datetime import datetime
import os
from pathlib import Path, PurePosixPath
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

from .viewer_theme import COLORS as C, Toolbar, theme, file_change_icons
from .review_page import ReviewPage
from .review_navigation import file_neighbors, scope_sections

from .diff_engine import prepare_alignment
from .diff_view import DiffWindow
from .feedback_dialog import open_feedback
from .models import read_json
from .refresh_controller import RefreshController
from .refresh_service import LatestTextResult, latest_texts
from .review_feedback import QualityReference
from .review_state import ReviewStateStore
from .snapshot_store import snapshot_text
from .source_editor import (
    SourceEditorError,
    launch_source_editor,
    load_source_editor,
    resolve_source_path,
    save_source_editor,
    source_editor_candidate,
)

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
    result = latest_texts(root, file_id)
    before, after, label = result
    paths = ({"before": result.before_path, "after": result.after_path}
             if isinstance(result, LatestTextResult) else {"before": None, "after": None})
    return before, after, label, paths, prepare_alignment(before, after)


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
            bg=C["window"], fg=C["text"], highlightbackground=C["line"], highlightthickness=1,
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
        if self.tk.call("tk", "windowingsystem") == "win32":
            try:
                self.iconbitmap(default=str(Path(__file__).with_name("review.ico")))
            except tk.TclError:
                pass  # A missing icon must not prevent reviewing the snapshot.
        self.look = theme(self)
        self.change_icons = file_change_icons(self, self.look)
        self.report_root = Path(report_root)
        self.report = read_json(self.report_root / "data" / "report.json")
        self.title(f"Code Review · {self.report['reportId']}")
        self.look.size_window(self, 1500, 900, minimum=(1050, 650))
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
        self.only_unread = False
        self.row_groups = {}
        self.last_refresh_success = None
        self.pending = {}
        self.tooltip = HoverTooltip(self)
        self._build()
        self.refresh_controller = RefreshController(self, self.report_root, self._refreshed, self._refresh_error)
        self.protocol("WM_DELETE_WINDOW", self._close)
        self.auto_refresh = self.after(100, self.refresh)

    def _build(self):
        m = self.look.metrics
        pad = m["page_x"]
        gap = m["section_gap"]
        self.workspace = tk.StringVar(value="当前工作区 · 等待刷新")
        tk.Label(self, textvariable=self.workspace, anchor="w", padx=pad, pady=gap,
                 font=self.look.bold, background=C["panel"]).pack(fill="x")
        self.overview = tk.StringVar()
        self.sync_status = tk.StringVar(value="等待自动刷新")
        self._update_overview()
        tk.Label(self, textvariable=self.overview, anchor="w", padx=pad).pack(fill="x", pady=(gap, 0))
        self.sync_label = tk.Label(self, textvariable=self.sync_status, anchor="w", padx=pad,
                                   font=self.look.small, fg=C["muted"])
        self.sync_label.pack(fill="x")
        toolbar = Toolbar(self)
        toolbar.pack(fill="x", padx=pad, pady=gap)
        self.refresh_button = toolbar.add(ttk.Button(toolbar, text="刷新当前状态", command=self.refresh))
        self.page = ReviewPage(self, toolbar, "审阅范围")
        self.exclusions_expanded = False
        notes = self.page.notes
        notes.tag_configure("exclusion_link", foreground=C["accent"], underline=True)
        notes.tag_bind("exclusion_link", "<Button-1>", self._toggle_exclusions)
        notes.tag_bind("exclusion_link", "<Enter>", lambda event: notes.configure(cursor="hand2"))
        notes.tag_bind("exclusion_link", "<Leave>", lambda event: notes.configure(cursor=""))
        self.unread_button = toolbar.add(ttk.Button(toolbar, text="只看未审", command=self.toggle_unread_filter), group=True)
        self.drift_button = toolbar.add(ttk.Button(toolbar, text="只看快照后变化", command=self.toggle_drift_filter))
        toolbar.add(ttk.Button(toolbar, text="查看全部变化", command=lambda: self.notebook.select(self.current.master)))
        self.loading = tk.StringVar()
        toolbar.add(tk.Label(toolbar, textvariable=self.loading, fg=C["accent"]))
        actions = Toolbar(self)
        actions.pack(fill="x", padx=pad, pady=(0, gap))
        self.snapshot_button = actions.add(ttk.Button(actions, text="查看当轮快照", command=self.open_snapshot,
                                                      style="Action.TButton", state="disabled"))
        self.latest_button = actions.add(ttk.Button(actions, text="查看当前差异", command=self.open_latest, state="disabled"))
        self.visible_count = tk.StringVar()
        actions.add(tk.Label(actions, textvariable=self.visible_count), group=True)
        hint = actions.add(tk.Label(actions, fg=C["muted"], font=self.look.small), group=True)
        actions.bind("<Configure>", lambda e: hint.configure(
            text="双击快照 · 右键操作 · 空格标记" if e.width < self.look.px(1000)
            else "双击查看当轮快照    右键文件操作    空格切换审阅"), add="+")
        self.page.pack(fill="both", expand=True, padx=pad, pady=(0, gap))
        self._fill_scope()
        self.notebook = ttk.Notebook(self.page.body)
        self.notebook.bind("<<NotebookTabChanged>>", self._tab_changed)
        self.notebook.pack(fill="both", expand=True, pady=(gap, 0))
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
        tree.column("#0", width=self.look.px(360), minwidth=self.look.px(180), stretch=False)
        for column, text, width in [
            ("summary", "修改说明", 180),
            ("change", "变化", 70),
            ("content", "内容状态", 130),
            ("findings", "建议", 60),
            ("reviewed", "审阅", 70),
        ]:
            tree.heading(column, text=text)
            minimum = self.look.ui.measure("快照后已修改" if column == "content" else text) + self.look.px(14)
            tree.column(column, width=max(minimum, self.look.px(width)), minwidth=minimum, stretch=column == "summary",
                        anchor="w" if column == "summary" else "center")
        scrollbar = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        tree.pack(fill="both", expand=True)
        tree.tab = frame
        self.look.tree_tags(tree)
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
        tree.column("#0", width=self.look.px(90), stretch=False)
        for column, text, width in [
            ("file", "关联文件", 160),
            ("group", "业务组", 120),
            ("status", "验证状态", 145),
            ("basis", "依据", 210),
            ("consequence", "可能后果", 190),
        ]:
            tree.heading(column, text=text)
            tree.column(column, width=self.look.px(width))
        scrollbar = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        tree.pack(fill="both", expand=True)
        tree.tab = frame
        tree.bind("<Double-1>", self._open_quality)
        tree.bind("<Return>", self._open_quality)
        tree.bind("<Button-3>", self._quality_popup)
        return tree

    def _current_tree(self, parent):
        frame = tk.Frame(parent)
        parent.add(frame, text="当前工作区变化")
        tree = ttk.Treeview(frame, columns=("change", "relation"), show="tree headings")
        tree.heading("#0", text="完整路径")
        tree.column("#0", width=self.look.px(450))
        tree.heading("change", text="变化")
        tree.column("change", width=self.look.px(100), stretch=False, anchor="center")
        tree.heading("relation", text="与本次报告的关系")
        tree.column("relation", width=self.look.px(260), stretch=False, anchor="center")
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
            f"当轮快照 {len(self.included_ids)} 个文件 · 已审 {reviewed} · 未审 {len(self.included_ids)-reviewed} · 混合 {mixed} · 待核实 {unknown} · "
            f"原有排除 {preexisting} · 质量建议 {len(self.findings)} 条"
        )

    def _eligible(self):
        ids = self.included_ids & set(self.drift) if self.only_drift else self.included_ids
        if self.only_unread:
            ids = {key for key in ids if not self.state["files"][key]["reviewed"]}
        return ids

    def _populate_files(self):
        selected = self.selected_file
        group = self._selected_group()
        self.row_groups.clear()
        for tree in (self.business, self.directory):
            for item in tree.get_children():
                tree.delete(item)
        self.item_files.clear()
        self.display_names.clear()
        self.unread_button.configure(style="Filter.TButton" if self.only_unread else "TButton")
        self.drift_button.configure(style="Filter.TButton" if self.only_drift else "TButton")
        file_ids = self._eligible()
        self.visible_count.set(f"筛选后 {len(file_ids)} / {len(self.included_ids)} 个文件")
        for index, group_data in enumerate(self.report["analysis"].get("businessGroups", [])):
            ids = list(dict.fromkeys(key for key in group_data.get("fileIds", []) if key in file_ids))
            if not ids:
                continue
            finding_count = sum(len(self.findings_by_file.get(file_id, [])) for file_id in set(ids))
            title = f"{group_data.get('title', group_data.get('id'))}（共 {len(ids)} 个文件）"
            if finding_count:
                title += f"　[建议 {finding_count}]"
            parent = self.business.insert("", "end", text=title, open=True, tags=("group",), values=("", "", "", "", ""))
            self.row_groups[parent] = index
            self._insert_business_paths(parent, ids)
        self._insert_path_hierarchy(self.directory, "", sorted(file_ids, key=self._path))
        self._number_directory_files()
        for tree in (self.business, self.directory):
            self._resize_tree(tree)
        self._select_file_in_views(selected, group)
        self._update_overview()
        self._sync_windows()

    def _insert_business_paths(self, parent, file_ids):
        chain = []
        for number, file_id in enumerate(file_ids, 1):
            parts = normalized_parts(self._path(file_id))
            directories = parts[:-1]
            common = 0
            for (stored_part, _), part in zip(chain, directories):
                if stored_part != part:
                    break
                common += 1
            chain = chain[:common]
            directory_parent = chain[-1][1] if chain else parent
            for part in directories[common:]:
                item = self.business.insert(
                    directory_parent, "end", text=part + "/", open=True,
                    tags=("directory",), values=("", "", "", "", ""),
                )
                chain.append((part, item))
                directory_parent = item
            self._insert_file(self.business, directory_parent, file_id, f"{number}. {parts[-1]}")

    def _number_directory_files(self):
        items = [key for key in self.item_files if key[0] is self.directory]
        for number, key in enumerate(items, 1):
            self.display_names[key] = f"{number}. {self.display_names[key]}"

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
                text="/".join(common) + "/", tags=("directory",),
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
            directory = tree.insert(parent, "end", text=name + "/", open=True, tags=("directory",), values=("", "", "", "", ""))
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
        item = tree.insert(
            parent,
            "end",
            text=display,
            image=self.change_icons.get(fact["changeType"], ""),
            values=(
                explanation.get("summary", ""),
                CHANGE_LABELS.get(fact.get("changeType"), fact.get("changeType", "未知")),
                self.content_status.get(file_id, "等待刷新"),
                str(finding_count) if finding_count else "",
                "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审",
            ),
            tags=self._file_tags(file_id),
        )
        self.item_files[(tree, item)] = file_id
        self.display_names[(tree, item)] = display

    def _populate_quality(self):
        for number, finding in enumerate(self.findings, 1):
            file_id = finding.get("changeId")
            status = "已验证问题" if finding.get("status") == "verified" else "待验证风险"
            item = self.quality.insert(
                "",
                "end",
                text=f"{number}. {finding.get('id', '')}",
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
        for number, change in enumerate(self.current_changes, 1):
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
                text=f"{number}. {change.get('newPath') or change.get('oldPath') or ''}",
                values=(CHANGE_LABELS.get(change.get("changeType"), change.get("changeType", "未知")), relation),
            )

        parts = "  +  ".join(f"{key} {value}" for key, value in counts.items())
        self.last_summary = f"当前工作区 {len(self.current_changes)} 项  ·  {self.last_refresh_success:%H:%M:%S}    {parts}"
        self.workspace.set(self.last_summary)
        self._fill_scope()

    def _file_tags(self, file_id):
        # Use a single colour tag so Tcl tag registration order cannot mask a warning.
        if file_id in self.drift or self.content_status.get(file_id) == "检测失败":
            return ("drift",)
        if self.findings_by_file.get(file_id):
            return ("finding",)
        if self.state["files"].get(file_id, {}).get("reviewed"):
            return ("reviewed",)
        return ()

    def _refresh_file_views(self):
        for (tree, item), file_id in self.item_files.items():
            values = list(tree.item(item, "values"))
            values[2] = self.content_status.get(file_id, "等待刷新")
            values[4] = "已审" if self.state["files"].get(file_id, {}).get("reviewed") else "未审"
            tree.item(item, values=values, tags=self._file_tags(file_id))
        self._update_overview()

    def _resize_tree(self, tree):
        if not tree.winfo_exists():
            return
        default_font = self.look.ui
        path_width = tree.column("#0", "width")
        summary_width = max(60, tree.column("summary", "width") - 12)
        for (target, item), file_id in self.item_files.items():
            if target != tree:
                continue
            depth = 1
            parent = tree.parent(item)
            while parent:
                depth += 1
                parent = tree.parent(parent)
            available = max(60, path_width - self.look.px(18 * depth + 8))
            if tree.item(item, "image"):
                available -= self.look.px(18)
            tree.item(item, text=ellipsize(self.display_names[(tree, item)], default_font, available))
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

    def _active_tree(self):
        tab = self.notebook.select()
        return next((t for t in (self.business, self.directory) if str(t.tab) == tab), None)

    def _tab_changed(self, event):
        tree = self._active_tree()
        if not tree:
            self._set_selected(None)
            return
        selected = tree.selection()
        key = self.item_files.get((tree, selected[0])) if selected else None
        if self.selected_file and self.selected_file != key:
            self._select_file_in_views(self.selected_file)
        else:
            self._set_selected(key)

    def _set_selected(self, key):
        self.selected_file = key
        for button in (self.snapshot_button, self.latest_button):
            button.configure(state="normal" if key else "disabled")

    def _select(self, event):
        tree = event.widget
        if tree is self._active_tree():
            selection = tree.selection()
            self._set_selected(self.item_files.get((tree, selection[0])) if selection else None)

    def _group(self, tree, item):
        if tree is self.directory:
            return None
        while tree.parent(item):
            item = tree.parent(item)
        return self.row_groups.get(item)

    def _selected_group(self):
        tree = self._active_tree()
        if tree and tree.selection():
            return self._group(tree, tree.selection()[0])
        return None

    def _select_file_in_views(self, file_id, group=None):
        active = self._active_tree()
        for (tree, item), candidate in self.item_files.items():
            if tree is active and candidate == file_id and (group is None or self._group(tree, item) == group):
                tree.selection_set(item)
                tree.focus(item)
                tree.see(item)
                self._set_selected(file_id)
                return
        self._set_selected(None)

    def _review_order(self, file_id):
        tree = self._active_tree()
        group = self._selected_group()
        order = []
        for (target, item), key in self.item_files.items():
            if target is not tree or self._group(tree, item) != group:
                continue
            parent = tree.parent(item)
            while parent and tree.item(parent, "open"):
                parent = tree.parent(parent)
            if not parent:
                order.append(key)
        return group, tuple(dict.fromkeys(order or [file_id]))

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
        menu.add_command(label="查看源码（当前文件）", command=lambda: self.view_source(file_id))
        menu.add_command(label="设置源码编辑器…", command=self.configure_source_editor)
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

    def _save_review(self, file_id, reviewed):
        try:
            self.state = self.state_store.set_reviewed(file_id, reviewed)
        except Exception as exc:
            messagebox.showerror("审阅状态保存失败", str(exc), parent=self)
            return False
        if self.only_unread:
            self._populate_files()
        else:
            self._refresh_file_views()
            self._sync_windows()
        return True

    def toggle_reviewed(self):
        if self.selected_file:
            self._toggle_file(self.selected_file)

    def _toggle_file(self, key):
        self._save_review(key, not self.state["files"][key]["reviewed"])

    def _sync_windows(self):
        for window in self.winfo_children():
            if isinstance(window, DiffWindow) and window.context:
                self._sync_navigation(window)

    def _sync_navigation(self, window):
        _, order = window.context
        previous, following, position = file_neighbors(order, window.file_id, self._eligible())
        window.set_navigation(previous, following, position, self.state["files"][window.file_id]["reviewed"])
        return previous, following

    def _navigate(self, window, direction):
        if window.loading:
            return
        previous, following = self._sync_navigation(window)
        target = previous if direction < 0 else following
        if not target:
            return
        if window.current_mode:
            self._request_latest(target, window.context, window)
        else:
            self._open_snapshot(target, window.context, window)

    def _display(self, key, context, current, result, window=None):
        before, after, path, source_paths, alignment = result
        if current and not before and not after:
            path = self._path(key) + " · " + path
        repository = Path(self.report["repository"]["projectPath"])
        absolute_paths = {
            side: str(repository / relative) if relative else None
            for side, relative in source_paths.items()
        }
        fields = dict(file_path=path, comparison=self._comparison(key, current),
                      stale=not current and key in self.drift, details=self._details(key, include_findings=False),
                      findings_text=self._finding_details(key),
                      alignment=alignment, file_id=key, source_paths=absolute_paths,
                      explanation=None if current else self.explanations[key])
        if window is None:
            title = "当前最新差异" if current else "当轮快照差异"
            window = DiffWindow(self, title, before, after, context=context, current_mode=current,
                                navigate=self._navigate, review=self._toggle_file,
                                report_root=self.report_root, report_id=self.report["reportId"], **fields)
        else:
            window.display_file(before, after, **fields)
            group, _ = context
            self.notebook.select(self.directory.tab if group is None else self.business.tab)
            self._select_file_in_views(key, group)
        self._sync_navigation(window)

    def _comparison(self, file_id, current=False):
        base = "Git HEAD" if self.report["repository"]["vcs"] == "git" else "SVN BASE"
        label = f"当前 {base} → 当前工作区 · 说明为当轮分析" if current else f"生成报告时的 {base} → 当时工作区"
        if self.explanations[file_id]["origin"] == "mixed":
            label += " · 当轮含此前未提交改动"
        return label

    def open_snapshot(self):
        key = self.selected_file
        if key:
            return self._open_snapshot(key, self._review_order(key))

    def _open_snapshot(self, file_id, context, window=None):
        try:
            record = self.snapshots[file_id]
            before = snapshot_text(self.report_root, record, "before")
            after = snapshot_text(self.report_root, record, "after")
            paths = {"before": record.get("beforePath") or record.get("oldPath"),
                     "after": record.get("afterPath") or record.get("newPath")}
            result = before, after, self._path(file_id), paths, prepare_alignment(before, after)
            self._display(file_id, context, False, result, window)
            return True
        except Exception as exc:
            if window is not None:
                messagebox.showerror("快照不可用", f"{self._path(file_id)}\n{exc}", parent=window)
                return False
            self._fill_scope(f"快照不可用 · {exc}\n{self._details(file_id)}\n\n")
            self.page.canvas.yview_moveto(0)
            if not self.page.expanded:
                self.page.toggle()
            return False

    def open_latest(self):
        file_id = self.selected_file
        if not file_id or file_id in self.pending:
            return
        self._request_latest(file_id, self._review_order(file_id))

    def _request_latest(self, file_id, context, window=None):
        # 首次打开按文件去重，翻页任务属于各自的窗口。
        token = window if window is not None else file_id
        if window is not None:
            window.loading = True
            self._sync_navigation(window)

        def finish(result=None, error=None):
            self.pending.pop(token, None)
            self._loading_status()
            if window is not None:
                if not window.winfo_exists():
                    return
                window.loading = False
                self._sync_navigation(window)
            if error is not None:
                messagebox.showerror("当前差异不可用", f"{self._path(file_id)}\n{error}", parent=window or self)
                return
            self._display(file_id, context, True, result, window)

        job = RefreshController(self, (self.report_root, file_id), finish,
                                lambda error: finish(error=error), work=load_latest)
        self.pending[token] = job
        self._loading_status()
        job.start()

    def _loading_status(self):
        self.loading.set(f"正在读取最新差异（{len(self.pending)}）…" if self.pending else "")

    def _details(self, file_id, include_findings=True):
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
        return "\n".join(lines) + (self._finding_details(file_id) if include_findings else "")

    def _finding_details(self, file_id):
        findings = self.findings_by_file.get(file_id, [])
        lines = []
        if findings:
            lines.extend(["", "", "质量建议："])
            for finding in findings:
                status = "已验证问题" if finding.get("status") == "verified" else "待验证风险"
                lines.extend([
                    f"[{finding.get('id')}] {status}",
                    f"依据：{finding.get('basis', '')}",
                    f"后果：{finding.get('consequence', '')}",
                ])
        return "\n".join(lines)

    def _toggle_exclusions(self, event):
        self.exclusions_expanded = not self.exclusions_expanded
        self._fill_scope()
        self.page.canvas.yview_moveto(0)
        return "break"

    def _fill_scope(self, notice=""):
        paths = {key: self._path(key) for key in self.facts}
        outside = [item.get("newPath") or item.get("oldPath") for item in self.current_changes
                   if item["changeId"] not in self.facts]
        summary, count, details = scope_sections(self.report["analysis"], paths, outside)

        def append_exclusions(text):
            if count:
                action = "收起" if self.exclusions_expanded else "展开"
                if summary:
                    text.insert("end", "\n")
                text.insert("end", f"{action}排除明细（{count} 项）", "exclusion_link")
                if self.exclusions_expanded:
                    text.insert("end", "\n" + details, ())

        self.page.set_text(notice + summary, append_exclusions)

    def toggle_unread_filter(self):
        self.only_unread = not self.only_unread
        self.unread_button.configure(text="取消未审筛选" if self.only_unread else "只看未审")
        self._populate_files()

    def _quality_popup(self, event):
        item = self.quality.identify_row(event.y)
        finding = self.quality_items.get(item)
        if not finding:
            return "break"
        self.quality.selection_set(item)
        self.quality.focus(item)
        reference = QualityReference(
            self.report["reportId"], finding.get("id", ""), finding.get("status", "inference"),
            self._path(finding.get("changeId")), finding.get("location", ""),
            finding.get("basis", ""), finding.get("consequence", ""),
        )
        menu = tk.Menu(self, tearoff=False)
        menu.add_command(label="引用此建议并追加审阅意见",
                         command=lambda: open_feedback(self, self.report_root, reference))
        menu.post(event.x_root, event.y_root)
        return "break"

    def _open_quality(self, event=None):
        selection = self.quality.selection()
        if not selection:
            return
        finding = self.quality_items.get(selection[0])
        if not finding:
            return
        file_id = finding.get("changeId")
        if file_id not in self.item_files.values():
            self.only_unread = self.only_drift = False
            self.unread_button.configure(text="只看未审")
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

    def view_source(self, file_id=None):
        key = file_id or self.selected_file
        if not key:
            return
        try:
            source = resolve_source_path(self.report["repository"]["projectPath"], self.facts[key])
        except SourceEditorError as exc:
            messagebox.showerror("无法查看当前源码", str(exc), parent=self)
            return
        try:
            editor = load_source_editor()
        except SourceEditorError as exc:
            messagebox.showerror("源码编辑器配置不可用", str(exc), parent=self)
            editor = ""
        if not editor or not Path(editor).is_absolute() or not Path(editor).is_file():
            editor, _ = self._choose_source_editor()
            if not editor:
                return
        try:
            launch_source_editor(editor, source)
        except SourceEditorError as exc:
            messagebox.showerror("无法启动源码编辑器", str(exc), parent=self)
            return
        self.sync_status.set(f"已请求源码编辑器打开：{source}")

    def configure_source_editor(self):
        editor, saved = self._choose_source_editor()
        if editor and saved:
            self.sync_status.set(f"源码编辑器已设置：{editor}")

    def _choose_source_editor(self):
        candidate = source_editor_candidate()
        options = {"parent": self, "title": "选择源码编辑器（例如 IDEA 的 idea64.exe）",
                   "filetypes": (("可执行程序", "*.exe"), ("所有文件", "*.*"))}
        if candidate:
            options["initialdir"] = str(Path(candidate).parent)
            options["initialfile"] = Path(candidate).name
        editor = filedialog.askopenfilename(**options)
        if not editor:
            return "", False
        try:
            save_source_editor(editor)
        except SourceEditorError as exc:
            messagebox.showerror(
                "源码编辑器配置保存失败",
                f"{exc}\n\n所选程序仅在本次打开中生效，其他报告仍会使用原配置。",
                parent=self,
            )
            return editor, False
        return editor, True

    def toggle_drift_filter(self):
        self.only_drift = not self.only_drift
        self.drift_button.configure(text="取消变化筛选" if self.only_drift else "只看快照后变化")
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
        self.sync_label.configure(fg=C["warning"] if self.drift else C["muted"])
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
        self.sync_label.configure(fg=C["danger"])
        self.sync_status.set(f"刷新失败 · 最近成功 {last} · {error}")

    def _close(self):
        self.tooltip.hide()
        self.after_cancel(self.auto_refresh)
        for job in self.pending.values():
            job.close()
        self.refresh_controller.close()
        self.destroy()
