"""Snapshot-only navigation, markers and quotations for diff explanations."""
import tkinter as tk
from tkinter import ttk
from collections import defaultdict

from .diff_points import block_ranges, POINT_RULE_VERSION
from .feedback_dialog import open_feedback
from .review_feedback import DiffExplanationReference
from .viewer_theme import COLORS as C, theme


def point_location(point, ranges):
    span = ranges[point]
    side = "修改后" if span["after"] else "修改前"
    first, last = span["after"] or span["before"]
    return f"{point} {side} {first}" + (f"–{last}" if last != first else "") + " 行"


class DiffExplanationView:
    def __init__(self, parent, toolbar, left, right, jump, report_root, report_id):
        self.parent, self.left, self.right = parent, left, right
        self.jump, self.report_root, self.report_id = jump, report_root, report_id
        self.look = theme(parent)
        self.bar = tk.Frame(toolbar, bg=C["window"])
        toolbar.add(self.bar, group=True)
        self.next_button = ttk.Button(self.bar, command=self.next_note)
        self.canvas = tk.Canvas(left.master.master, width=self.look.px(32), bg=C["surface"],
                                bd=0, highlightthickness=0, cursor="hand2")
        self.pending = self.popup = None
        self.container = self.canvas.master
        self.viewport = self.container.master
        self.container.bind("<Configure>", self.schedule, add="+")
        self.container.bind("<Unmap>", lambda event: self.close(), add="+")
        self.viewport.bind("<Configure>", self.schedule, add="+")
        self.notes = []
        left.bind("<Configure>", self.schedule, add="+")
        self.canvas.bind("<Configure>", self.schedule)
        self.canvas.bind("<Destroy>", self.cancel)
        self.canvas.tag_bind("marker", "<Button-1>", self.click_marker)

    def cancel(self, event=None):
        if self.pending:
            self.canvas.after_cancel(self.pending)
            self.pending = None

    def load(self, item, rows, blocks, path):
        self.cancel()
        self.close()
        self.notes = []
        self.index = -1
        self.next_button.pack_forget()
        self.canvas.pack_forget()
        if not item.get("diffExplanations"):
            return True
        self.path, self.ranges = path, item["pointRanges"]
        self.positions = {f"D{i:02}": i-1 for i in range(1, len(blocks)+1)}
        if item["pointRuleVersion"] != POINT_RULE_VERSION or any(
                key not in self.positions or block_ranges(rows, *blocks[self.positions[key]]) != span
                for key, span in self.ranges.items()):
            return False
        self.notes = item["diffExplanations"]
        self.markers = defaultdict(list)
        self.point_lines = {}
        for index, note in enumerate(self.notes):
            for key in [note["primaryPointId"], *note.get("relatedPointIds", [])]:
                line = blocks[self.positions[key]][0] + 1
                self.point_lines[key] = line
                self.markers[line].append((index, key))
        self.next_button.configure(text=f"下一条说明（共 {len(self.notes)} 条）")
        self.next_button.pack()
        self.canvas.pack(side="left", fill="y", before=self.right.master)
        self.schedule()
        return True

    def bind_overview(self, text):
        text.tag_configure("point_link", foreground=C["accent"], underline=True)
        text.tag_configure("note_heading", foreground=C["accent"])
        text.tag_bind("point_link", "<Enter>", lambda e: text.configure(cursor="hand2"))
        text.tag_bind("point_link", "<Leave>", lambda e: text.configure(cursor=""))
        text.tag_bind("point_link", "<Button-1>", self.follow_overview_link)

    def append_overview(self, text):
        self.links = {}
        if not self.notes:
            return
        text.insert("end", f"\n\n差异说明 · {len(self.notes)} 条", "note_heading")
        for index, note in enumerate(self.notes):
            text.insert("end", "\n" + note["id"], "note_heading")
            for n, key in enumerate([note["primaryPointId"], *note.get("relatedPointIds", [])]):
                text.insert("end", "    关联 " if n else "    主位置 ", ())
                self.links[text.index("end-1c")] = (index, key)
                text.insert("end", point_location(key, self.ranges), "point_link")
            if note.get("findingIds"):
                text.insert("end", "    质量建议 " + "、".join(note["findingIds"]), ())
            text.insert("end", "\n" + note["text"], ())

    def follow_overview_link(self, event):
        text = event.widget
        start, _ = text.tag_prevrange("point_link", f"@{event.x},{event.y}+1c")
        index, key = self.links[start]
        self.close()
        self.select_note(index, key)
        return "break"

    def select_note(self, index, key, scroll=True):
        self.index = index
        self.next_button.configure(text=f"下一条说明（{index+1}/{len(self.notes)}）")
        self.jump(self.positions[key], reveal=scroll, scroll=scroll)

    def schedule(self, event=None):
        if self.notes and not self.pending:
            self.pending = self.canvas.after_idle(self.draw)

    def draw(self):
        self.pending = None
        self.canvas.delete("all")
        top = int(self.left.index("@0,0").split(".")[0])
        bottom = int(self.left.index(f"@0,{self.left.winfo_height()}").split(".")[0])
        anchor = None
        for line in range(top, bottom+1):
            entries = self.markers.get(line)
            if not entries:
                continue
            info = self.left.dlineinfo(f"{line}.0")
            if not info:
                continue
            y = self.left.winfo_rooty() - self.canvas.winfo_rooty() + info[1] + info[3]//2
            x = self.canvas.winfo_width()//2
            primary = any(self.notes[i]["primaryPointId"] == key for i, key in entries)
            tags = (f"line{line}", "marker")
            color = C["accent"] if primary else C["muted"]
            radius = max(5, info[3]//2-1)
            if self.popup is not None and line == self.point_lines[self.anchor_key]:
                anchor = (x, y, radius)
                color = C["block"]
            self.canvas.create_oval(x-radius, y-radius, x+radius, y+radius, fill=color, outline="", tags=tags)
            label = str(len(entries)) if len(entries)>1 else ("…" if primary else "↗")
            self.canvas.create_text(x, y, text=label, fill=C["window"], font=self.look.small, tags=tags)

        if self.popup is not None:
            if anchor:
                self.position_bubble(*anchor)
            else:
                self.close()

    def position_bubble(self, x, y, radius):
        # The code panes scroll independently of the outer overview canvas.
        top = max(0, self.viewport.winfo_rooty() - self.canvas.winfo_rooty())
        bottom = min(self.canvas.winfo_height(),
                     self.viewport.winfo_rooty() + self.viewport.winfo_height() - self.canvas.winfo_rooty())
        if y + radius <= top or y - radius >= bottom:
            self.close()
            return
        left_side = bool(self.ranges[self.anchor_key]["after"])
        pane = self.left.master if left_side else self.right.master
        width = min(self.look.px(460), pane.winfo_width() - self.look.px(8))
        if width <= 0:
            return
        height = min(bottom-top, self.popup.winfo_reqheight())
        offset = max(top, min(y-height//2, bottom-height))
        edge = 0 if left_side else self.canvas.winfo_width()
        tip = x-radius if left_side else x+radius
        self.canvas.create_polygon(edge, y-7, tip, y, edge, y+7, fill=C["accent"])
        px = self.canvas.winfo_x() + edge - (width if left_side else 0)
        self.popup.place(x=px, y=self.canvas.winfo_y()+offset, width=width, height=height)
        self.popup.lift()

    def fit_text(self, event):
        # Measure on actual width changes only. An unmapped Text has width 1.
        if event.width < self.look.px(60) or self.text_width == event.width:
            return
        self.text_width = event.width
        lines = self.body.count("1.0", "end-1c", "displaylines")
        self.body.configure(height=min(12, 1 + (lines or (0,))[0]))
        self.schedule()

    def click_marker(self, event):
        line_tag = next(tag for tag in self.canvas.gettags("current") if tag.startswith("line"))
        self.choose(event, self.markers[int(line_tag[4:])])

    def choose(self, event, entries):
        if len(entries) == 1:
            self.show(*entries[0])
            return
        menu = tk.Menu(self.canvas, tearoff=False)
        for index, key in entries:
            note = self.notes[index]
            menu.add_command(label=f"{note['id']} · {note['text'][:32]}",
                             command=lambda i=index, k=key: self.show(i, k))
        menu.tk_popup(event.x_root, event.y_root)

    def next_note(self):
        if self.notes:
            self.close()
            index = (self.index+1) % len(self.notes)
            self.select_note(index, self.notes[index]["primaryPointId"])

    def close(self):
        if self.popup is not None:
            self.popup.destroy()
            self.popup = None
            self.schedule()

    def show(self, index, key):
        if self.popup is not None and index == self.index and key == self.anchor_key:
            self.close()
            return
        self.close()
        self.select_note(index, key, scroll=False)
        self.anchor_key = key
        note = self.notes[index]
        win = self.popup = tk.Frame(self.container, bg=C["panel"], highlightthickness=1,
                                   highlightbackground=C["accent"])
        header = tk.Frame(win, bg=C["panel"])
        header.pack(fill="x", padx=6)
        tk.Label(header, text=f"差异说明 {note['id']}  ·  {key}", font=self.look.bold,
                 fg=C["accent"], bg=C["panel"]).pack(side="left")
        tk.Button(header, text="×", command=self.close, bd=0, cursor="hand2",
                  fg=C["text"], bg=C["panel"], font=self.look.bold).pack(side="right")
        actions = tk.Frame(win, bg=C["panel"])
        actions.pack(side="bottom", fill="x")
        body = self.body = tk.Text(win, wrap="char", width=36, height=2, padx=12, pady=10, relief="flat",
                       bg=C["surface"], fg=C["text"], font=self.look.ui, exportselection=False,
                       selectbackground=C["selection"], selectforeground=C["text"])
        scroll = ttk.Scrollbar(win, command=body.yview)
        body.configure(yscrollcommand=scroll.set)
        scroll.pack(side="right", fill="y")
        body.pack(fill="both", expand=True)
        body.insert("1.0", note["text"])
        body.configure(state="disabled")
        if note.get("findingIds"):
            tk.Label(actions, text="质量建议 " + "、".join(note["findingIds"]),
                     bg=C["panel"], fg=C["warning"]).pack(side="left")

        def quote(value):
            locations = ["主位置 " + point_location(note["primaryPointId"], self.ranges)]
            locations.extend("关联 " + point_location(p, self.ranges) for p in note.get("relatedPointIds", []))
            reference = DiffExplanationReference(self.report_id, note["id"], self.path,
                                                 "；".join(locations), value)
            open_feedback(self.parent, self.report_root, reference)

        def menu_at(event):
            menu = tk.Menu(body, tearoff=False)
            if body.tag_ranges("sel"):
                selected = body.get("sel.first", "sel.last")
                menu.add_command(label="引用选中说明并追加审阅意见", command=lambda: quote(selected))
                menu.add_command(label="复制", command=lambda: body.event_generate("<<Copy>>"))
            menu.add_command(label="引用整条说明", command=lambda: quote(note["text"]))
            menu.tk_popup(event.x_root, event.y_root)
            return "break"

        body.bind("<Button-3>", menu_at)
        ttk.Button(actions, text="引用整条说明", command=lambda: quote(note["text"])).pack(side="right")
        self.text_width = None
        body.bind("<Configure>", self.fit_text)
        # The first placement may precede the header and action row's final sizes.
        win.bind("<Configure>", self.schedule)
        self.schedule()
        body.focus_set()
