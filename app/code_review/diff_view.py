from __future__ import annotations

import tkinter as tk
from tkinter import messagebox, ttk

from .viewer_theme import COLORS as C, Toolbar, theme

from .diff_explanation_view import DiffExplanationView
from .diff_engine import difference_blocks, prepare_alignment
from .feedback_dialog import open_feedback
from .review_feedback import CodeReference
from .review_page import ReviewPage


def source_selection(text, rows, side):
    selected = text.tag_ranges("sel")
    if not selected:
        raise ValueError("请先在代码区域选中要引用的内容。")
    start_line, start_column = map(int, text.index(selected[0]).split("."))
    end_line, end_column = map(int, text.index(selected[1]).split("."))
    if (start_line, start_column) == (end_line, end_column):
        raise ValueError("选区为空，请重新选择代码。")
    value_key = "right" if side == "after" else "left"
    number_key = "rightNumber" if side == "after" else "leftNumber"
    if end_column == 0 and end_line > start_line:
        end_line -= 1
        end_column = 8 + len(rows[end_line - 1].get(value_key) or "")
    segments = []
    for display_line in range(start_line, end_line + 1):
        if display_line < 1 or display_line > len(rows):
            continue
        row = rows[display_line - 1]
        value = row.get(value_key)
        line_number = row.get(number_key)
        if value is None or line_number is None:
            continue
        first = 8 if display_line > start_line else max(8, start_column)
        last = 8 + len(value) if display_line < end_line else min(end_column, 8 + len(value))
        if first > last:
            continue
        if first == last and value:
            continue
        if first == last and not value and start_line == end_line:
            continue
        if display_line == end_line and end_column <= 8 and end_line != start_line:
            continue
        segments.append((line_number, value[first - 8:last - 8]))
    if not segments:
        raise ValueError("选区只包含行号或差异对齐占位，请选中实际代码。")
    return "\n".join(value for _, value in segments), segments[0][0], segments[-1][0]


class DiffWindow(tk.Toplevel):
    def __init__(self, parent, title, before, after, file_path="", comparison="", stale=False, details="", alignment=None,
                 file_id=None, context=None, current_mode=False, navigate=None, review=None,
                 report_root=None, report_id=None, source_paths=None, explanation=None, findings_text=""):
        super().__init__(parent)
        self.caption = title
        self.context = context
        self.current_mode = current_mode
        self.report_root = report_root
        self.report_id = report_id
        self.loading = False
        self.look = theme(self)
        self.look.size_window(self, 1400, 800)
        m = self.look.metrics
        pad, gap = m["page_x"], m["section_gap"]
        self.configure(bg=C["window"])
        identity = tk.Frame(self, bg=C["panel"])
        identity.pack(fill="x")
        self.identity = tk.Label(identity, anchor="w", bg=C["panel"], fg=C["text"],
                                 padx=pad, pady=gap, font=self.look.bold)
        self.identity.pack(side="left", fill="x", expand=True)
        self.identity.bind("<Configure>", lambda e: self.identity.configure(wraplength=max(50, e.width - 2 * pad - 6)))
        self.warning = tk.Label(identity, text="快照后已变化 · 正在查看旧内容",
                                bg=C["danger_bg"], fg=C["danger"], padx=pad, pady=gap)
        toolbar = Toolbar(self)
        toolbar.pack(fill="x", padx=pad, pady=gap)
        self.page = ReviewPage(self, toolbar, "当轮 AI 说明" if details else "", details)
        self.page.pack(fill="both", expand=True, padx=pad, pady=(0, gap))
        if navigate and review:
            self.previous_button = toolbar.add(ttk.Button(toolbar, text="上一文件", command=lambda: navigate(self, -1)), group=True)
            self.file_position = toolbar.add(tk.Label(toolbar, fg=C["muted"]))
            self.next_button = toolbar.add(ttk.Button(toolbar, text="下一文件", command=lambda: navigate(self, 1)))
            self.review_button = toolbar.add(ttk.Button(toolbar, command=lambda: review(self.file_id)), group=True)
        toolbar.add(ttk.Button(toolbar, text="上一差异块", command=lambda: self.jump(-1)), group=True)
        toolbar.add(ttk.Button(toolbar, text="下一差异块", command=lambda: self.jump(1)))
        self.position = toolbar.add(tk.Label(toolbar, fg=C["muted"], font=self.look.small), group=True)
        body = self.page.body
        self.left = self._text(body, "修改前")
        self.right = self._text(body, "修改后", after=True)
        self.left.pack(side="left", fill="both", expand=True, padx=(0, m["border"]))
        self.right.pack(side="left", fill="both", expand=True)
        self.explanation_view = DiffExplanationView(
            self, toolbar, self.left.text, self.right.text,
            self.select_block, report_root, report_id)
        self.explanation_view.bind_overview(self.page.notes)
        self.bind("<Escape>", lambda event: self.explanation_view.close(), add="+")
        self._connect_scrolling()
        for text in (self.left.text, self.right.text):
            text.bind("<MouseWheel>", self._wheel)
            text.bind("<Button-3>", lambda event, target=text: self._quote_popup(event, target))
            for sequence in ("<Up>", "<Down>", "<Prior>", "<Next>"):
                text.bind(sequence, self._key_scroll)
        self.display_file(before, after, file_path, comparison, stale, details, alignment, file_id, source_paths, explanation, findings_text)

    def set_navigation(self, previous, following, position, reviewed):
        self.previous_button.configure(state="normal" if previous and not self.loading else "disabled")
        self.next_button.configure(state="normal" if following and not self.loading else "disabled")
        self.file_position.configure(text="读取中…" if self.loading else position)
        self.review_button.configure(style="Reviewed.TButton" if reviewed else "TButton",
                                     text="撤销已审" if reviewed else "标记当轮已审",
                                     state="disabled" if self.loading else "normal")

    def display_file(self, before, after, file_path, comparison, stale, details, alignment, file_id, source_paths=None, explanation=None, findings_text=""):
        alignment = alignment or prepare_alignment(before, after)
        self.source_paths = source_paths or {"before": file_path, "after": file_path}
        self.rows = self._plain_rows(before, after) if alignment["downgraded"] else alignment["rows"]
        self.blocks = difference_blocks(self.rows)
        self.diff_rows = [i for i, row in enumerate(self.rows) if row["kind"] != "equal"]
        self.current = -1
        for text in (self.left.text, self.right.text):
            text.configure(state="normal")
            text.delete("1.0", "end")
        self._populate()
        self.file_id = file_id
        self.title(f"{self.caption} · {file_path}" if file_path else self.caption)
        self.identity.configure(text=" · ".join(filter(None, (file_path, comparison))))
        if stale:
            self.warning.pack(side="right", fill="x", before=self.identity)
        else:
            self.warning.pack_forget()
        item = {} if self.current_mode else (explanation or {})
        if not self.explanation_view.load(item, self.rows, self.blocks, file_path):
            details += "\n差异位置无法核对，已停用跳转。\n" + "\n".join(
                f"{n['id']} {n['text']}" for n in item["diffExplanations"])
        self.page.set_text(details, self.explanation_view.append_overview, findings_text)
        self.page.canvas.yview_moveto(0)
        label = "无文本差异"
        if alignment["downgraded"]:
            label = "自动对齐已降级：" + alignment["reason"]
        self.position.configure(text=label)
        for text in (self.left.text, self.right.text):
            text.xview_moveto(0)
            text.yview_moveto(0)
        self.select_block(0, reveal=not item.get("diffExplanations"))

    def _quote_popup(self, event, text):
        side = "after" if text is self.right.text else "before"
        try:
            code, first_line, last_line = source_selection(text, self.rows, side)
        except ValueError as exc:
            messagebox.showinfo("无法引用代码", str(exc), parent=self)
            return "break"
        path = self.source_paths.get(side)
        if not path or not self.report_root or not self.report_id:
            messagebox.showinfo("无法引用代码", "当前内容没有可引用的源文件路径。", parent=self)
            return "break"
        mode = "当前差异" if self.current_mode else "当轮快照"
        comparison = mode + ("·修改后" if side == "after" else "·修改前")
        reference = CodeReference(self.report_id, comparison, path, first_line, last_line, code)
        menu = tk.Menu(self, tearoff=False)
        menu.add_command(label="引用选中代码并追加审阅意见",
                         command=lambda: open_feedback(self, self.report_root, reference))
        menu.post(event.x_root, event.y_root)
        return "break"

    def _plain_rows(self, before, after):
        left, right = before.splitlines(), after.splitlines()
        return [{"leftNumber": i + 1 if i < len(left) else None, "left": left[i] if i < len(left) else None,
                 "rightNumber": i + 1 if i < len(right) else None, "right": right[i] if i < len(right) else None,
                 "kind": "equal"} for i in range(max(len(left), len(right)))]

    def _text(self, parent, title, after=False):
        frame = tk.Frame(parent)
        tk.Label(frame, text=title, anchor="w", font=self.look.bold, fg=C["muted"],
                 padx=self.look.metrics["page_x"], pady=self.look.px(5)).pack(fill="x")
        text = tk.Text(frame, wrap="none", width=1, font=self.look.code, bg=C["code"], fg=C["text"],
                       relief="flat", highlightthickness=0, borderwidth=0, pady=4)
        ybar = ttk.Scrollbar(frame, orient="vertical")
        xbar = ttk.Scrollbar(frame, orient="horizontal", command=text.xview)
        text.configure(xscrollcommand=xbar.set)
        ybar.pack(side="right", fill="y")
        xbar.pack(side="bottom", fill="x")
        text.pack(fill="both", expand=True)
        for kind in ("equal", "replace", "delete", "insert"):
            text.tag_configure(kind, background=C["code" if kind == "equal" else kind])
        text.tag_configure("number", foreground=C["number"])
        text.tag_configure("intraline", background=C["inline_new" if after else "inline_old"],
                           foreground=C["selected_text"])
        text.tag_configure("active_block", foreground=C["block"], underline=True)
        text.tag_raise("sel")
        frame.text = text
        frame.ybar = ybar
        return frame

    def _connect_scrolling(self):
        left, right = self.left.text, self.right.text
        self.left.ybar.configure(command=lambda *args: self._scrollbar(left, right, *args))
        self.right.ybar.configure(command=lambda *args: self._scrollbar(right, left, *args))
        left.configure(yscrollcommand=lambda first, last: self._yview_changed(left, right, self.left.ybar, first, last))
        right.configure(yscrollcommand=lambda first, last: self._yview_changed(right, left, self.right.ybar, first, last))

    def _scrollbar(self, source, other, *args):
        source.yview(*args)
        other.yview_moveto(source.yview()[0])

    def _yview_changed(self, source, other, scrollbar, first, last):
        scrollbar.set(first, last)
        self.explanation_view.schedule()
        if abs(other.yview()[0] - float(first)) > 0.0001:
            other.yview_moveto(first)

    def _populate(self):
        for number, row in enumerate(self.rows, 1):
            self._insert(self.left.text, number, row["leftNumber"], row["left"], row["kind"])
            self._insert(self.right.text, number, row["rightNumber"], row["right"], row["kind"])
            if row["left"] is not None and row["right"] is not None and row["kind"] == "replace":
                for tag, i1, i2, j1, j2 in row.get("highlights", []):
                    if i1 != i2:
                        self.left.text.tag_add("intraline", f"{number}.{8+i1}", f"{number}.{8+i2}")
                    if j1 != j2:
                        self.right.text.tag_add("intraline", f"{number}.{8+i1}", f"{number}.{8+i2}")
        for text in [self.left.text, self.right.text]:
            text.configure(state="disabled")

    def _insert(self, text, number, line, value, kind):
        prefix = f"{line:>5} │ " if line is not None else "      │ "
        text.insert(f"{number}.0", prefix + (value or "") + "\n")
        text.tag_add(kind, f"{number}.0", f"{number}.end")
        text.tag_add("number", f"{number}.0", f"{number}.8")

    def _wheel(self, event):
        self.left.text.yview_scroll(int(-event.delta / 120), "units")
        self.right.text.yview_moveto(self.left.text.yview()[0])
        return "break"

    def _key_scroll(self, event):
        amount = {"Up": -1, "Down": 1, "Prior": -10, "Next": 10}.get(event.keysym, 0)
        self.left.text.yview_scroll(amount, "units")
        self.right.text.yview_moveto(self.left.text.yview()[0])
        return "break"

    def jump(self, direction):
        if not self.blocks:
            return
        self.explanation_view.close()
        self.select_block((self.current + direction) % len(self.blocks))

    def select_block(self, index, *, reveal=True, scroll=True):
        if not self.blocks:
            return
        self.current = index
        if reveal and self.page.bar.winfo_ismapped():
            self.page.canvas.yview_moveto(1)
        start, end = self.blocks[self.current]
        for text in (self.left.text, self.right.text):
            text.tag_remove("active_block", "1.0", "end")
            for line in range(start + 1, end + 1):
                text.tag_add("active_block", f"{line}.0", f"{line}.8")
            if scroll:
                text.yview(f"{max(1, start - 2)}.0")
        self.position.configure(text=f"差异点 {self.current + 1}/{len(self.blocks)} · {len(self.diff_rows)} 个非相同对齐行")
