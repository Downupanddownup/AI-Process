"""可折叠说明和主体共用外层滚动区域，工具栏留在页面外。"""
import tkinter as tk
from tkinter import ttk


class ReviewPage(tk.Frame):
    def __init__(self, parent, toolbar, title, content=""):
        super().__init__(parent)
        self.title = title
        self.expanded = True
        self.toggle_button = ttk.Button(toolbar, text="收起" + title, command=self.toggle)
        self.toggle_button.pack(side="left", padx=4)
        self.canvas = tk.Canvas(self, highlightthickness=0, width=1, height=1)
        self.bar = ttk.Scrollbar(self, command=self.canvas.yview)
        self.canvas.configure(yscrollcommand=self.bar.set)
        self.canvas.pack(side="left", expand=True, fill="both")
        self.notes = tk.Text(self.canvas, wrap="word", font="TkDefaultFont", borderwidth=0,
                             padx=9, pady=6, width=1, height=1, takefocus=False)
        self.body = tk.Frame(self.canvas)
        self.header = self.canvas.create_window(0, 0, window=self.notes, anchor="nw")
        self.main = self.canvas.create_window(0, 0, window=self.body, anchor="nw")
        self.canvas.bind("<Configure>", self._layout)
        self.notes.bind("<Configure>", self._layout)
        self.notes.bind("<MouseWheel>", self._wheel)
        self.canvas.bind("<MouseWheel>", self._wheel)
        self.set_text(content)

    def set_text(self, content):
        self.notes.configure(state="normal")
        self.notes.delete("1.0", "end")
        self.notes.insert("1.0", content)
        self.notes.configure(state="disabled")
        self._layout()

    def _wheel(self, event):
        self.canvas.yview_scroll(-int(event.delta / 120), "units")
        return "break"

    def toggle(self):
        self.expanded = not self.expanded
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
            lines = self.notes.count("1.0", "end-1c", "displaylines")
            self.notes.configure(height=1 + (lines or (0,))[0])
            top = self.notes.winfo_reqheight()
        room = max(180, height - top)
        self.canvas.coords(self.main, 0, top)
        self.canvas.itemconfigure(self.main, width=width, height=room)
        self.canvas.configure(scrollregion=(0, 0, width, top + room))
        if top + room > height:
            self.bar.pack(side="right", fill="y")
        else:
            self.bar.pack_forget()
