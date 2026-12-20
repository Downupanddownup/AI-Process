from __future__ import annotations

import queue
import threading

from .refresh_service import refresh_report


class RefreshController:
    def __init__(self, window, report_root, on_success, on_error, work=refresh_report):
        self.work = work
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
        threading.Thread(target=self._worker, args=(self.results, self.work, self.report_root), daemon=True).start()
        self.timer = self.window.after(15, self._poll)
        return True

    @staticmethod
    def _worker(results, work, request):
        try:
            results.put((True, work(request)))
        except Exception as exc:
            results.put((False, str(exc)))

    def _poll(self):
        if self.closed:
            return
        try:
            success, value = self.results.get_nowait()
        except queue.Empty:
            self.timer = self.window.after(15, self._poll)
            return
        self.running = False
        if success:
            self.on_success(value)
        else:
            self.on_error(value)

    def close(self):
        self.closed = True
        if self.running:
            self.window.after_cancel(self.timer)
