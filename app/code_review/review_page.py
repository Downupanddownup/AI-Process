"""可折叠说明和主体共用外层滚动区域，工具栏留在页面外。"""
import tkinter as tk
from tkinter import ttk

from .viewer_theme import COLORS, theme


def text_height(text):
    return int(text.tk.call(text, "count", "-update", "-ypixels", "1.0", "end"))


class ReviewPage(tk.Frame):
    def __init__(self, parent, toolbar, title, content=""):
        super().__init__(parent)
        self.title = title
        self.expanded = True
        if title:
            self.toggle_button = toolbar.add(ttk.Button(toolbar, text="收起" + title, command=self.toggle))
        self.canvas = tk.Canvas(self, highlightthickness=0, width=1, height=1)
        self.bar = ttk.Scrollbar(self, command=self.canvas.yview)
        self.canvas.configure(yscrollcommand=self.bar.set)
        self.canvas.pack(side="left", expand=True, fill="both")
        style = theme(parent)
        x, y = style.metrics["notes_pad"]
        self.notes = tk.Text(self.canvas, wrap="word", font=style.ui, borderwidth=0,
                             bg=COLORS["panel"], fg=COLORS["text"], highlightthickness=0,
                             padx=x, pady=y, width=1, height=1, takefocus=False)
        self.body = tk.Frame(self.canvas)
        self.header = self.canvas.create_window(0, 0, window=self.notes, anchor="nw")
        self.main = self.canvas.create_window(0, 0, window=self.body, anchor="nw")
        self.canvas.bind("<Configure>", self._layout)
        self.notes.bind("<Configure>", self._layout)
        self.notes.bind("<MouseWheel>", self._wheel)
        self.canvas.bind("<MouseWheel>", self._wheel)
        self.min_body = style.px(210)
        self.set_text(content)
        if not title:
            self.toggle()

    def set_text(self, content, append_section=None, footer=""):
        self.notes.configure(state="normal")
        self.notes.delete("1.0", "end")
        self.notes.insert("1.0", content)
        if append_section:
            append_section(self.notes)
        if footer:
            self.notes.insert("end", footer, ())
        self.notes.configure(state="disabled")
        self._layout()

    def _wheel(self, event):
        self.canvas.yview_scroll(-int(event.delta / 120), "units")
        return "break"

    def toggle(self):
        self.expanded = not self.expanded
        if self.title:
            self.toggle_button.configure(text=("收起" if self.expanded else "展开") + self.title)
        self.canvas.itemconfigure(self.header, state="normal" if self.expanded else "hidden")
        self.canvas.yview_moveto(0)
        self._layout()

    def _layout(self, event=None):
        width, height = self.canvas.winfo_width(), self.canvas.winfo_height()
        if width < 20 or height < 20:
            return
        self.canvas.itemconfigure(self.header, width=width)
        top = 0
        if self.expanded and self.notes.winfo_width() > 20:
            # Include paragraph spacing and wrapped lines in the scrollable header.
            pixels = text_height(self.notes)
            top = pixels + 2 * int(self.notes.cget("pady"))
            self.canvas.itemconfigure(self.header, height=top)
        room = max(min(height, self.min_body), height - top)
        self.canvas.coords(self.main, 0, top)
        self.canvas.itemconfigure(self.main, width=width, height=room)
        self.canvas.configure(scrollregion=(0, 0, width, top + room))
        if top + room > height:
            self.bar.pack(side="right", fill="y")
        else:
            self.bar.pack_forget()
