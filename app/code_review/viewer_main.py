from pathlib import Path
import sys
import traceback


def main():
    report_root = Path(__file__).resolve().parent.parent
    try:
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
