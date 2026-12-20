from __future__ import annotations

import tkinter as tk

from .diff_engine import build_alignment, intraline_changes


class DiffWindow(tk.Toplevel):
    def __init__(self, parent, title, before, after):
        super().__init__(parent)
        self.title(title)
        self.geometry("1400x800")
        self.configure(bg="#182126")
        alignment = build_alignment(before, after)
        self.rows = alignment["rows"]
        if alignment["downgraded"]:
            self.rows = self._plain_rows(before, after)
        self.diff_rows = [index for index, row in enumerate(self.rows) if row["kind"] != "equal"]
        self.current = -1
        toolbar = tk.Frame(self, bg="#243138")
        toolbar.pack(fill="x")
        tk.Button(toolbar, text="上一处差异", command=lambda: self.jump(-1)).pack(side="left", padx=4, pady=4)
        tk.Button(toolbar, text="下一处差异", command=lambda: self.jump(1)).pack(side="left", padx=4, pady=4)
        label = f"{len(self.diff_rows)} 处差异"
        if alignment["downgraded"]:
            label += " · 自动对齐已降级：" + alignment["reason"]
        self.position = tk.Label(toolbar, text=label, bg="#243138", fg="#d6dee2")
        self.position.pack(side="right", padx=10)
        body = tk.Frame(self)
        body.pack(fill="both", expand=True)
        self.left = self._text(body, "修改前")
        self.right = self._text(body, "修改后")
        self.left.pack(side="left", fill="both", expand=True)
        self.right.pack(side="left", fill="both", expand=True)
        self._populate()

    def _plain_rows(self, before, after):
        left, right = before.splitlines(), after.splitlines()
        return [{"leftNumber": i + 1 if i < len(left) else None, "left": left[i] if i < len(left) else None,
                 "rightNumber": i + 1 if i < len(right) else None, "right": right[i] if i < len(right) else None,
                 "kind": "equal"} for i in range(max(len(left), len(right)))]

    def _text(self, parent, title):
        frame = tk.Frame(parent)
        tk.Label(frame, text=title, anchor="w").pack(fill="x")
        text = tk.Text(frame, wrap="none", width=1, font=("Consolas", 11), bg="#1d292f", fg="#d6dee2")
        ybar = tk.Scrollbar(frame, orient="vertical", command=text.yview)
        xbar = tk.Scrollbar(frame, orient="horizontal", command=text.xview)
        text.configure(yscrollcommand=ybar.set, xscrollcommand=xbar.set)
        ybar.pack(side="right", fill="y")
        xbar.pack(side="bottom", fill="x")
        text.pack(fill="both", expand=True)
        for kind, color in [("equal", "#1d292f"), ("replace", "#503c32"), ("delete", "#552f36"), ("insert", "#254d3b")]:
            text.tag_configure(kind, background=color)
        text.tag_configure("intraline", background="#8b4c42", foreground="white")
        frame.text = text
        return frame

    def _populate(self):
        for number, row in enumerate(self.rows, 1):
            self._insert(self.left.text, number, row["leftNumber"], row["left"], row["kind"])
            self._insert(self.right.text, number, row["rightNumber"], row["right"], row["kind"])
            if row["left"] is not None and row["right"] is not None and row["kind"] == "replace":
                for tag, i1, i2, j1, j2 in intraline_changes(row["left"], row["right"]):
                    if i1 != i2:
                        self.left.text.tag_add("intraline", f"{number}.{9+i1}", f"{number}.{9+i2}")
                    if j1 != j2:
                        self.right.text.tag_add("intraline", f"{number}.{9+j1}", f"{number}.{9+j2}")
        for text in [self.left.text, self.right.text]:
            text.configure(state="disabled")
            text.bind("<MouseWheel>", self._wheel)

    def _insert(self, text, number, line, value, kind):
        prefix = f"{line:>5} │ " if line is not None else "      │ "
        text.insert(f"{number}.0", prefix + (value or "") + "\n")
        text.tag_add(kind, f"{number}.0", f"{number}.end")

    def _wheel(self, event):
        self.left.text.yview_scroll(int(-event.delta / 120), "units")
        self.right.text.yview_moveto(self.left.text.yview()[0])
        return "break"

    def jump(self, direction):
        if not self.diff_rows:
            return
        self.current = (self.current + direction) % len(self.diff_rows)
        row = self.diff_rows[self.current] + 1
        self.left.text.see(f"{row}.0")
        self.right.text.yview_moveto(self.left.text.yview()[0])
        self.position.configure(text=f"差异 {self.current + 1}/{len(self.diff_rows)}")
