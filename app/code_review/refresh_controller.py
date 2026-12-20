from __future__ import annotations

import queue
import threading

from .refresh_service import refresh_report


class RefreshController:
    def __init__(self, window, report_root, on_success, on_error):
        self.window = window
        self.report_root = report_root
        self.on_success = on_success
        self.on_error = on_error
        self.results = queue.Queue()
        self.running = False
        self.closed = False

    def start(self):
        if self.running or self.closed:
            return False
        self.running = True
        threading.Thread(target=self._worker, daemon=True).start()
        self.window.after(30, self._poll)
        return True

    def _worker(self):
        try:
            self.results.put((True, refresh_report(self.report_root)))
        except Exception as exc:
            self.results.put((False, str(exc)))

    def _poll(self):
        if self.closed:
            return
        try:
            success, value = self.results.get_nowait()
        except queue.Empty:
            self.window.after(30, self._poll)
            return
        self.running = False
        if success:
            self.on_success(value)
        else:
            self.on_error(value)

    def close(self):
        self.closed = True
