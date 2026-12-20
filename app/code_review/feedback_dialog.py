from __future__ import annotations

import sys
import tkinter as tk
from tkinter import messagebox, ttk

from .review_feedback import FeedbackError, append_feedback, resolve_reply_target
from .viewer_theme import COLORS as C, theme


def open_feedback(parent, report_root, reference):
    try:
        target = resolve_reply_target(report_root)
    except FeedbackError as exc:
        messagebox.showerror("无法追加审阅意见", str(exc), parent=parent)
        return None
    return FeedbackDialog(parent, report_root, reference, target)


def _ime_composing():
    if sys.platform != "win32":
        return False
    try:
        import ctypes
        from ctypes import wintypes
        user32 = ctypes.windll.user32
        imm32 = ctypes.windll.imm32
        user32.GetFocus.restype = wintypes.HWND
        imm32.ImmGetContext.argtypes = [wintypes.HWND]
        imm32.ImmGetContext.restype = wintypes.HANDLE
        imm32.ImmGetCompositionStringW.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPVOID, wintypes.DWORD]
        imm32.ImmGetCompositionStringW.restype = wintypes.LONG
        imm32.ImmReleaseContext.argtypes = [wintypes.HWND, wintypes.HANDLE]
        window = user32.GetFocus()
        context = imm32.ImmGetContext(window)
        if not context:
            return False
        try:
            return imm32.ImmGetCompositionStringW(context, 0x0001, None, 0) > 0
        finally:
            imm32.ImmReleaseContext(window, context)
    except (AttributeError, OSError, ValueError):
        return False


class FeedbackDialog(tk.Toplevel):
    def __init__(self, parent, report_root, reference, target):
        super().__init__(parent)
        self.report_root = report_root
        self.reference = reference
        self.target = target
        self.submitting = False
        self.close_timer = None
        self.look = theme(self)
        self.title("引用并追加审阅意见")
        self.configure(bg=C["window"])
        self.look.size_window(self, 820, 680, minimum=(620, 500))
        self.transient(parent)
        pad = self.look.metrics["page_x"]
        gap = self.look.metrics["section_gap"]
        container = tk.Frame(self, bg=C["window"])
        container.pack(fill="both", expand=True, padx=pad, pady=gap)
        self.source_label = tk.Label(
            container, text=reference.header().splitlines()[0], anchor="w", justify="left",
            bg=C["window"], fg=C["muted"], font=self.look.small,
        )
        self.source_label.pack(fill="x")
        target_label = tk.Label(
            container, text=f"追加到：{target.path}", anchor="w", justify="left",
            bg=C["window"], fg=C["text"],
        )
        target_label.pack(fill="x", pady=(gap, gap))
        for label in (self.source_label, target_label):
            label.bind("<Configure>", lambda event, widget=label: widget.configure(
                wraplength=max(100, event.width)))
        self.preview = self._text(container, height=17, read_only=True)
        self.preview.pack(fill="both", expand=True)
        self._set_preview(self._preview_text())
        tk.Label(container, text="审阅意见", anchor="w", bg=C["window"], fg=C["text"],
                 font=self.look.bold).pack(fill="x", pady=(gap, 0))
        self.opinion = self._text(container, height=6)
        self.opinion.pack(fill="x", pady=(gap // 2, 0))
        self.opinion.bind("<Return>", self._return_key)
        self.opinion.bind("<KP_Enter>", self._return_key)
        self.opinion.bind("<Shift-Return>", lambda event: None)
        self.opinion.bind("<Shift-KP_Enter>", lambda event: None)
        self.status = tk.StringVar(value="若回复文件正在其他编辑器中修改，请先保存并重新加载，避免未保存内容覆盖外部追加。")
        status_label = tk.Label(container, textvariable=self.status, anchor="w", justify="left",
                                bg=C["window"], fg=C["muted"], font=self.look.small)
        status_label.pack(fill="x", pady=(gap, 0))
        buttons = tk.Frame(container, bg=C["window"])
        buttons.pack(fill="x", pady=(gap, 0))
        self.submit_button = ttk.Button(buttons, text="追加意见（Enter）", command=self.submit,
                                        style="Action.TButton")
        self.submit_button.pack(side="right")
        ttk.Button(buttons, text="取消（Esc）", command=self.destroy).pack(side="right", padx=(0, gap))
        self.bind("<Escape>", lambda event: self.destroy())
        self.bind("<Destroy>", self._destroyed)
        self.protocol("WM_DELETE_WINDOW", self.destroy)
        self.opinion.focus_set()

    def _text(self, parent, height, read_only=False):
        text = tk.Text(
            parent, height=height, wrap="char", font=self.look.code,
            bg=C["code"], fg=C["text"], insertbackground=C["text"],
            selectbackground=C["selection"], selectforeground=C["selected_text"],
            relief="flat", highlightthickness=1, highlightbackground=C["line"],
            highlightcolor=C["accent"], padx=8, pady=8, undo=not read_only,
        )
        if read_only:
            text.configure(state="disabled", takefocus=False)
        return text

    def _preview_text(self):
        text = self.reference.header()
        if len(text) <= 4000:
            return text
        return text[:4000] + "\n…\n预览已缩略，实际追加会保留完整选区。"

    def _set_preview(self, content):
        self.preview.configure(state="normal")
        self.preview.delete("1.0", "end")
        self.preview.insert("1.0", content)
        self.preview.configure(state="disabled")

    def _return_key(self, event):
        if _ime_composing():
            return "break"
        if event.state & 0x0001:
            return None
        self.submit()
        return "break"

    def submit(self):
        if self.submitting:
            return
        opinion = self.opinion.get("1.0", "end-1c")
        if not opinion.strip():
            self.status.set("请先填写审阅意见。")
            self.opinion.focus_set()
            return
        self.submitting = True
        self.submit_button.configure(state="disabled")
        block = self.reference.render(opinion)
        try:
            target = append_feedback(self.report_root, self.target, block)
        except FeedbackError as exc:
            self.submitting = False
            self.submit_button.configure(state="normal")
            self._set_preview(block)
            self.status.set("追加失败，完整引用与意见已保留在上方，可复制保存。")
            messagebox.showerror("追加审阅意见失败", str(exc), parent=self)
            return
        self.status.set(f"已追加到 {target.path.name}，正在关闭…")
        self.opinion.configure(state="disabled")
        self.close_timer = self.after(700, self._success_close)

    def _success_close(self):
        self.close_timer = None
        self.destroy()

    def _destroyed(self, event):
        if event.widget is not self or self.close_timer is None:
            return
        try:
            self.after_cancel(self.close_timer)
        except tk.TclError:
            pass
        self.close_timer = None
