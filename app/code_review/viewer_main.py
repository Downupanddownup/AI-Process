from pathlib import Path
import sys
import traceback


def enable_system_dpi():
    """Opt in before Tk creates any HWND. Leave DPI-aware hosts alone."""
    if sys.platform == "win32":
        import ctypes
        user32 = ctypes.windll.user32
        if not user32.IsProcessDPIAware():
            user32.SetProcessDPIAware()


def set_app_identity():
    if sys.platform == "win32":
        import ctypes
        try:
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("AIProcess.CodeReview.Viewer")
        except (AttributeError, OSError):
            pass  # Window grouping is optional.


def main():
    report_root = Path(__file__).resolve().parent.parent
    try:
        set_app_identity()
        enable_system_dpi()
        from .report_view import ReportViewer
        window = ReportViewer(report_root)
        if "--smoke" in sys.argv:
            window.after(1200, window._close)
        window.mainloop()
        return 0
    except Exception:
        error = traceback.format_exc()
        try:
            log_path = report_root / "state" / "launch-error.log"
            log_path.parent.mkdir(parents=True, exist_ok=True)
            log_path.write_text(error, encoding="utf-8")
        except OSError:
            pass
        if "--smoke" not in sys.argv:
            try:
                import tkinter as tk
                from tkinter import messagebox
                root = tk.Tk()
                root.withdraw()
                messagebox.showerror("Code Review 启动失败", error)
                root.destroy()
            except Exception:
                pass
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
