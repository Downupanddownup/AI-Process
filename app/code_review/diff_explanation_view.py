"""Snapshot-only navigation, markers and quotations for diff explanations."""
import tkinter as tk
from tkinter import ttk
from collections import defaultdict

from .diff_points import block_ranges, POINT_RULE_VERSION
from .feedback_dialog import open_feedback
from .review_feedback import DiffExplanationReference
from .viewer_theme import COLORS as C, theme, Toolbar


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
        for index, note in enumerate(self.notes):
            for key in [note["primaryPointId"], *note.get("relatedPointIds", [])]:
                line = blocks[self.positions[key]][0] + 1
                self.markers[line].append((index, key))
        self.next_button.configure(text=f"下一条说明（共 {len(self.notes)} 条）")
        self.next_button.pack()
        self.canvas.pack(side="left", fill="y", before=self.right.master)
        self.schedule()
        return True

    def schedule(self, event=None):
        if self.notes and not self.pending:
            self.pending = self.canvas.after_idle(self.draw)

    def draw(self):
        self.pending = None
        self.canvas.delete("all")
        top = int(self.left.index("@0,0").split(".")[0])
        bottom = int(self.left.index(f"@0,{self.left.winfo_height()}").split(".")[0])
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
            self.canvas.create_oval(x-radius, y-radius, x+radius, y+radius, fill=color, outline="", tags=tags)
            label = str(len(entries)) if len(entries)>1 else ("…" if primary else "↗")
            self.canvas.create_text(x, y, text=label, fill=C["window"], font=self.look.small, tags=tags)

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
            self.index = (self.index+1) % len(self.notes)
            note = self.notes[self.index]
            self.jump(self.positions[note["primaryPointId"]])
            self.next_button.configure(text=f"下一条说明（{self.index+1}/{len(self.notes)}）")

    def close(self):
        if self.popup is not None:
            self.popup.destroy()
            self.popup = None

    def show(self, index, key):
        self.close()
        self.index = index
        note = self.notes[index]
        self.next_button.configure(text=f"下一条说明（{index+1}/{len(self.notes)}）")
        win = self.popup = tk.Toplevel(self.parent)
        win.transient(self.parent)
        win.configure(bg=C["panel"])
        win.title(f"差异说明 {note['id']} · {self.path}")
        win.protocol("WM_DELETE_WINDOW", self.close)
        win.bind("<Escape>", lambda e: self.close())
        links = Toolbar(win)
        links.pack(fill="x")
        points = [note["primaryPointId"], *note.get("relatedPointIds", [])]
        locations = []
        for n, point in enumerate(points):
            label = ("关联 " if n else "主位置 ") + point_location(point, self.ranges)
            locations.append(label)
            links.add(ttk.Button(links, text=label, command=lambda p=point: self.jump(self.positions[p])))
        actions = tk.Frame(win, bg=C["panel"])
        actions.pack(side="bottom", fill="x")
        body = tk.Text(win, wrap="word", width=48, height=8, padx=12, pady=10, relief="flat",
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
        win.update_idletasks()
        width, height = win.winfo_reqwidth(), win.winfo_reqheight()
        x = self.left.winfo_rootx() if self.ranges[key]["after"] else self.right.winfo_rootx()
        y = self.left.winfo_rooty() + self.left.winfo_height()//3
        win.geometry(f"+{max(0,min(x,win.winfo_screenwidth()-width))}+{max(0,min(y,win.winfo_screenheight()-height-50))}")
        body.focus_set()
