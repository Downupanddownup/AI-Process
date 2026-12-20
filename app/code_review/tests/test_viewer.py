import tkinter as tk
import unittest

from app.code_review.diff_view import DiffWindow


class ViewerTests(unittest.TestCase):
    def test_real_diff_window_and_highlight(self):
        root = tk.Tk()
        root.withdraw()
        window = DiffWindow(root, "test", "你好\nold\n", "你好，审查\nnew\n")
        window.update()
        self.assertTrue(window.left.text.tag_ranges("intraline"))
        self.assertEqual(window.left.text.yview(), window.right.text.yview())
        window.destroy()
        root.destroy()
