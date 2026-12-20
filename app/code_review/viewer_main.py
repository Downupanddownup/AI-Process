from pathlib import Path
import sys

from .report_view import ReportViewer


def main():
    report_root = Path(__file__).resolve().parent.parent
    window = ReportViewer(report_root)
    if "--smoke" in sys.argv:
        window.after(1200, window._close)
    window.mainloop()


if __name__ == "__main__":
    main()
