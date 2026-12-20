from __future__ import annotations

import tkinter as tk

from .diff_engine import difference_blocks, prepare_alignment
from .review_page import ReviewPage


class DiffWindow(tk.Toplevel):
    def __init__(self, parent, title, before, after, file_path="", comparison="", stale=False, details="", alignment=None,
                 file_id=None, context=None, current_mode=False, navigate=None, review=None):
        super().__init__(parent)
        self.caption = title
        self.context = context
        self.current_mode = current_mode
        self.loading = False
        self.geometry("1400x800")
        self.configure(bg="#182126")
        identity = tk.Frame(self, bg="#243138")
        identity.pack(fill="x")
        self.identity = tk.Label(identity, anchor="w", bg="#243138", fg="#d6dee2", padx=8, pady=5)
        self.identity.pack(side="left", fill="x", expand=True)
        self.warning = tk.Label(identity, text="快照后已变化 · 正在查看旧内容",
                                bg="#6b2525", fg="white", padx=10, pady=5)
        toolbar = tk.Frame(self, bg="#243138")
        toolbar.pack(fill="x")
        self.page = ReviewPage(self, toolbar, "当轮 AI 说明", details)
        self.page.pack(fill="both", expand=True)
        if not details:
            self.page.toggle()
            self.page.toggle_button.pack_forget()
        if navigate and review:
            self.previous_button = tk.Button(toolbar, text="上一文件", command=lambda: navigate(self, -1))
            self.file_position = tk.Label(toolbar, bg="#243138", fg="white")
            self.next_button = tk.Button(toolbar, text="下一文件", command=lambda: navigate(self, 1))
            self.review_button = tk.Button(toolbar, command=lambda: review(self.file_id))
            for widget in (self.previous_button, self.file_position, self.next_button, self.review_button):
                widget.pack(side="left", padx=4)
        tk.Button(toolbar, text="上一差异块", command=lambda: self.jump(-1)).pack(side="left", padx=4, pady=4)
        tk.Button(toolbar, text="下一差异块", command=lambda: self.jump(1)).pack(side="left", padx=4, pady=4)
        self.position = tk.Label(toolbar, bg="#243138", fg="#d6dee2")
        self.position.pack(side="right", padx=10)
        body = self.page.body
        self.left = self._text(body, "修改前")
        self.right = self._text(body, "修改后")
        self.left.pack(side="left", fill="both", expand=True)
        self.right.pack(side="left", fill="both", expand=True)
        self._connect_scrolling()
        for text in (self.left.text, self.right.text):
            text.bind("<MouseWheel>", self._wheel)
            for sequence in ("<Up>", "<Down>", "<Prior>", "<Next>"):
                text.bind(sequence, self._key_scroll)
        self.display_file(before, after, file_path, comparison, stale, details, alignment, file_id)

    def set_navigation(self, previous, following, position, reviewed):
        self.previous_button.configure(state="normal" if previous and not self.loading else "disabled")
        self.next_button.configure(state="normal" if following and not self.loading else "disabled")
        self.file_position.configure(text="读取中…" if self.loading else position)
        self.review_button.configure(text="撤销已审" if reviewed else "标记当轮已审",
                                     state="disabled" if self.loading else "normal")

    def display_file(self, before, after, file_path, comparison, stale, details, alignment, file_id):
        alignment = alignment or prepare_alignment(before, after)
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
            self.warning.pack(side="right", fill="x")
        else:
            self.warning.pack_forget()
        self.page.set_text(details)
        self.page.canvas.yview_moveto(0)
        label = "无文本差异"
        if alignment["downgraded"]:
            label = "自动对齐已降级：" + alignment["reason"]
        self.position.configure(text=label)
        for text in (self.left.text, self.right.text):
            text.xview_moveto(0)
            text.yview_moveto(0)
        self.jump(1)

    def _plain_rows(self, before, after):
        left, right = before.splitlines(), after.splitlines()
        return [{"leftNumber": i + 1 if i < len(left) else None, "left": left[i] if i < len(left) else None,
                 "rightNumber": i + 1 if i < len(right) else None, "right": right[i] if i < len(right) else None,
                 "kind": "equal"} for i in range(max(len(left), len(right)))]

    def _text(self, parent, title):
        frame = tk.Frame(parent)
        tk.Label(frame, text=title, anchor="w").pack(fill="x")
        text = tk.Text(frame, wrap="none", width=1, font=("Consolas", 11), bg="#1d292f", fg="#d6dee2")
        ybar = tk.Scrollbar(frame, orient="vertical")
        xbar = tk.Scrollbar(frame, orient="horizontal", command=text.xview)
        text.configure(xscrollcommand=xbar.set)
        ybar.pack(side="right", fill="y")
        xbar.pack(side="bottom", fill="x")
        text.pack(fill="both", expand=True)
        for kind, color in [("equal", "#1d292f"), ("replace", "#503c32"), ("delete", "#552f36"), ("insert", "#254d3b")]:
            text.tag_configure(kind, background=color)
        text.tag_configure("intraline", background="#8b4c42", foreground="white")
        text.tag_configure("active_block", foreground="#ffdb70", underline=True)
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
        self.current = (self.current + direction) % len(self.blocks)
        if self.page.bar.winfo_ismapped():
            self.page.canvas.yview_moveto(1)
        start, end = self.blocks[self.current]
        for text in (self.left.text, self.right.text):
            text.tag_remove("active_block", "1.0", "end")
            for line in range(start + 1, end + 1):
                text.tag_add("active_block", f"{line}.0", f"{line}.8")
            text.yview(f"{max(1, start - 2)}.0")
        self.position.configure(text=f"第 {self.current + 1}/{len(self.blocks)} 块 · {len(self.diff_rows)} 个非相同对齐行")
