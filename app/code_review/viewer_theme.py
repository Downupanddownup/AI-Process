"""Dark 1.0: one palette per independent viewer, sizes in 96-DPI pixels."""
import sys
import tkinter as tk
from tkinter import font, ttk

VERSION = "Dark 1.0"
COLORS = {
    "window": "#21252B",
    "surface": "#282C34",
    "panel": "#30343C",
    "line": "#474E5A",
    "text": "#E1E5EB",
    "muted": "#ADB6C4",
    "disabled": "#8892A2",
    "accent": "#79B8FF",
    "hover": "#383F4B",
    "pressed": "#242933",
    "selected": "#354260",
    "selected_text": "#F2F6FF",
    "action": "#28598C",
    "action_hover": "#326BA3",
    "action_pressed": "#214A75",
    "track": "#20242A",
    "thumb": "#545F70",
    "thumb_hover": "#707D91",
    "warning": "#F4C574",
    "danger": "#FFABA8",
    "danger_bg": "#502F38",
    "success": "#8AD4AB",
    "code": "#263238",
    "number": "#A6B6BF",
    "insert": "#244839",
    "delete": "#51323B",
    "replace": "#48402F",
    "inline_old": "#773C46",
    "inline_new": "#296049",
    "block": "#FFDB70",
    "selection": "#365B83"
}
FONTS = {
    "ui": "Microsoft YaHei UI",
    "ui_pt": 10,
    "secondary_pt": 9,
    "tab_pt": 10,
    "code": "Consolas",
    "code_pt": 11
}
METRICS_96DPI = {
    "page_x": 12,
    "section_gap": 8,
    "control_gap": 6,
    "group_gap": 16,
    "button_pad": [
        12,
        6
    ],
    "tab_pad": [
        18,
        8
    ],
    "tab_min_height": 38,
    "tab_indicator": 3,
    "header_height": 32,
    "row_height": 29,
    "notes_pad": [
        12,
        8
    ],
    "scrollbar_width": 12,
    "border": 1,
    "focus": 2
}

def theme(widget):
    root = widget._root()
    if not hasattr(root, "viewer_theme"):
        root.viewer_theme = ViewerTheme(root)
    return root.viewer_theme


def _work_area(window):
    """Primary work area and outer frame overhead for a resizable Tk window."""
    if sys.platform == "win32":
        import ctypes
        from ctypes.wintypes import RECT
        user32 = ctypes.windll.user32
        work, frame = RECT(), RECT()
        # SPI_GETWORKAREA excludes the taskbar. WS_OVERLAPPEDWINDOW includes the caption.
        if (user32.SystemParametersInfoW(0x0030, 0, ctypes.byref(work), 0)
                and user32.AdjustWindowRect(ctypes.byref(frame), 0x00CF0000, False)):
            return (work.left, work.top, work.right - work.left, work.bottom - work.top,
                    frame.right - frame.left, frame.bottom - frame.top)
    return 0, 0, window.winfo_screenwidth(), window.winfo_screenheight(), 0, 0


class ViewerTheme:
    def __init__(self, root):
        # Tk derives pixels/inch from rounded millimetres (e.g. 143.86 for 144).
        self.scale = round(root.winfo_fpixels("1i")) / 96
        self.metrics = {key: tuple(self.px(n) for n in value) if isinstance(value, list) else self.px(value)
                        for key, value in METRICS_96DPI.items()}
        families = set(font.families(root))
        ui = FONTS["ui"] if FONTS["ui"] in families else font.nametofont("TkDefaultFont", root).actual("family")
        code = FONTS["code"] if FONTS["code"] in families else font.nametofont("TkFixedFont", root).actual("family")
        self.ui = font.Font(root, family=ui, size=FONTS["ui_pt"])
        self.bold = font.Font(root, family=ui, size=FONTS["tab_pt"], weight="bold")
        self.small = font.Font(root, family=ui, size=FONTS["secondary_pt"])
        self.code = font.Font(root, family=code, size=FONTS["code_pt"])
        c = COLORS
        root.configure(bg=c["window"])
        for key, value in {"background": c["window"], "foreground": c["text"], "font": self.ui,
                           "selectBackground": c["selection"], "selectForeground": c["selected_text"],
                           "highlightBackground": c["line"], "highlightColor": c["accent"]}.items():
            root.option_add("*" + key, value)
        self.style = ttk.Style(root)
        self.style.theme_use("clam")
        self.style.configure(".", background=c["window"], foreground=c["text"], font=self.ui,
                             bordercolor=c["line"], lightcolor=c["window"], darkcolor=c["window"],
                             focuscolor=c["accent"])
        self._buttons()
        self._tabs(root)
        self._tables()

    def px(self, n):
        return max(1, round(n * self.scale))

    def size_window(self, window, width, height, minimum=None):
        x, y, work_w, work_h, frame_w, frame_h = _work_area(window)
        room_w, room_h = max(1, work_w - frame_w), max(1, work_h - frame_h)
        w, h = min(self.px(width), room_w), min(self.px(height), room_h)
        if minimum:
            window.minsize(min(self.px(minimum[0]), w), min(self.px(minimum[1]), h))
        window.geometry(f"{w}x{h}+{x + (room_w - w) // 2}+{y + (room_h - h) // 2}")

    def _buttons(self):
        c, m, style = COLORS, self.metrics, self.style
        for name, bg, fg, hover, down in (
            ("TButton", "panel", "text", "hover", "pressed"),
            ("Action.TButton", "action", "selected_text", "action_hover", "action_pressed"),
            ("Filter.TButton", "selected", "selected_text", "selected", "pressed"),
            ("Reviewed.TButton", "panel", "success", "hover", "pressed"),
        ):
            edge = c["accent"] if name == "Filter.TButton" else c["line"]
            style.configure(name, padding=m["button_pad"], width=0, anchor="center", relief="flat",
                            borderwidth=m["border"], bordercolor=edge, background=c[bg], foreground=c[fg],
                            lightcolor=c[bg], darkcolor=c[bg], focusthickness=m["focus"])
            fills = [("disabled", c["window"]), ("pressed", c[down]), ("active", c[hover])]
            style.map(name, background=fills, lightcolor=fills, darkcolor=fills,
                      bordercolor=[("disabled", c["window"]), ("focus", c["accent"]), ("!focus", edge)],
                      foreground=[("disabled", c["disabled"]), ("pressed", c[fg]), ("active", c["selected_text"])],
                      relief=[("pressed", "flat")])

    def _tabs(self, root):
        c, m, style = COLORS, self.metrics, self.style
        # Stretch the centre only, leaving the selected underline and tab gaps intact.
        stripe = m["tab_indicator"]
        def tile(color, selected=False):
            size = stripe + 5
            image = tk.PhotoImage(master=root, width=size, height=size)
            image.put(c[color], to=(0, 0, size - 2, size))
            if selected:
                image.put(c["accent"], to=(0, size - stripe, size - 2, size))
            return image

        self.tab_images = tile("panel"), tile("selected", True), tile("hover")
        normal, selected, active = self.tab_images
        style.element_create("Review.tab", "image", normal, ("selected", selected), ("active", active),
                             border=(1, 1, 3, stripe), sticky="nswe")
        layout = style.layout("TNotebook.Tab")
        style.layout("TNotebook.Tab", [("Review.tab", layout[0][1])])
        x, y = m["tab_pad"]
        y = max(y, (m["tab_min_height"] - self.bold.metrics("linespace") + 1) // 2)
        style.configure("TNotebook", background=c["window"], borderwidth=0, tabmargins=0)
        style.configure("TNotebook.Tab", padding=(x, y), foreground=c["muted"], font=self.ui)
        style.map("TNotebook.Tab", padding=[("selected", (x, y))],
                  background=[("selected", c["selected"]), ("active", c["hover"]), ("!selected", c["panel"])],
                  expand=[("selected", (0, 0, 0, 0))],
                  font=[("selected", self.bold)], foreground=[("selected", c["selected_text"]), ("active", c["text"])])

    def _tables(self):
        c, m, style = COLORS, self.metrics, self.style
        height = self.bold.metrics("linespace")
        style.configure("Treeview", background=c["surface"], fieldbackground=c["surface"],
                        foreground=c["text"], rowheight=max(m["row_height"], height + self.px(8)),
                        borderwidth=0, indent=self.px(18))
        style.map("Treeview", background=[("selected", c["selected"])],
                  foreground=[("selected", c["selected_text"])])
        style.configure("Treeview.Heading", background=c["panel"], foreground=c["text"], font=self.bold,
                        padding=(4, max(2, (m["header_height"] - height) // 2)), relief="flat",
                        lightcolor=c["panel"], darkcolor=c["panel"])
        style.map("Treeview.Heading", background=[("active", c["panel"])], relief=[("active", "flat")])
        for axis in ("Horizontal", "Vertical"):
            name = axis + ".TScrollbar"
            style.configure(name, background=c["thumb"], troughcolor=c["track"], bordercolor=c["track"],
                            lightcolor=c["thumb"], darkcolor=c["thumb"], arrowcolor=c["muted"],
                            arrowsize=m["scrollbar_width"], width=m["scrollbar_width"])
            style.map(name, background=[("active", c["thumb_hover"])],
                      arrowcolor=[("disabled", c["disabled"])])

    def tree_tags(self, tree):
        c = COLORS
        tree.tag_configure("drift", background=c["danger_bg"], foreground=c["danger"])
        tree.tag_configure("finding", foreground=c["warning"])
        tree.tag_configure("reviewed", foreground=c["muted"])
        tree.tag_configure("group", background=c["panel"], foreground=c["text"], font=self.bold)
        tree.tag_configure("directory", foreground=c["muted"])


def file_change_icons(parent, look):
    size = look.px(14)
    icons = {}
    for kind, color in (("added", COLORS["success"]), ("deleted", COLORS["danger"])):
        icon = tk.PhotoImage(master=parent, width=size, height=size)
        mid, stroke = size // 2, max(1, look.px(1))
        icon.put(color, to=(1, mid-stroke, size-1, mid+stroke))
        if kind == "added":
            icon.put(color, to=(mid-stroke, 1, mid+stroke, size-1))
        icons[kind] = icon
    return icons


class Toolbar(tk.Frame):
    """Wrap controls using their measured sizes, including translated labels."""
    def __init__(self, parent):
        super().__init__(parent)
        self.controls = []
        self.metrics = theme(parent).metrics
        self.bind("<Configure>", self._flow)

    def add(self, control, group=False):
        self.controls.append((control, group))
        control.bind("<Configure>", self._flow, add="+")
        self._flow()
        return control

    def _flow(self, event=None):
        width = self.winfo_width()
        x = y = height = 0
        m = self.metrics
        for i, (child, group) in enumerate(self.controls):
            gap = m["group_gap" if group else "control_gap"] if x else 0
            size = child.winfo_reqwidth()
            # Prefer keeping related buttons on the same row.
            required = size
            if group:
                for other, starts_group in self.controls[i+1:]:
                    if starts_group:
                        break
                    required += other.winfo_reqwidth() + m["control_gap"]
            if width > 1 and x and x + gap + required > width:
                y += height + m["control_gap"]
                x = height = gap = 0
            x += gap
            height = max(height, child.winfo_reqheight())
            child.place(x=x, y=y + (height - child.winfo_reqheight()) // 2)
            x += size
        self.configure(height=y + height)
