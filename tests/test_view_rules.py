"""The rules of the file viewer (view.py) that need no server, no tmux and no window: where the window goes, when it shows, what shows it.
What the server, the tmux hooks and a window do with them: test_viewer.zsh."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.realpath(__file__))))      # isolated Python omits it
import view  # noqa: E402

SCREEN = [(0, 25, 1728, 1050)]
WINDOW = (100, 50, 1010, 638)                 # 202 x 61 cells of 5 x 10 points under a 28 point title bar
PANE = (101, 10, 100, 51, 202, 61)            # a tab in its right half


class PlaceRect(unittest.TestCase):
    def table(self, rows):
        for want, args, full, why in rows:
            with self.subTest(why):
                self.assertEqual(view.place_rect(*args, full=full), want)

    def test_over_the_tab(self):
        self.table([
            ((605, 178, 560, 640), ("tab", WINDOW, PANE, SCREEN), (), "narrow tab: minimum size from its top-left"),
            ((0, 53, 1283, 1022), ("tab", (0, 25, 1728, 1050), (0, 0, 150, 61, 202, 61), SCREEN), (), "the tab rectangle, below the title bar"),
            ((100, 50, 1010, 640), ("window", WINDOW, PANE, SCREEN), (), "whole Terminal window (minimum height)"),
            ((1168, 435, 560, 640), ("tab", (900, 500, 828, 575), (100, 30, 102, 31, 202, 61), SCREEN), (), "pushed back inside the screen"),
            ((0, 25, 500, 400), ("tab", (0, 25, 500, 400), (0, 0, 202, 61, 202, 61), [(0, 25, 500, 400)]), (), "never larger than the screen"),
            ((2000, 128, 560, 672), ("tab", (2000, 100, 1000, 700), (0, 0, 101, 61, 202, 61), SCREEN + [(1728, 0, 1920, 1080)]), (), "stays on the second screen"),
            ((605, 178, 560, 640), ("tab", WINDOW, PANE, []), (), "no screen known: no clamp"),
        ])

    def test_on_a_full_screen_terminal(self):
        # 144 x 60 cells of 10 x 15 points when the window is the whole screen: no title bar to step over
        scr, full, whole = [(0, 25, 1440, 875)], [(0, 0, 1440, 900)], (0, 0, 1440, 900)
        self.table([
            ((720, 260, 720, 640), ("tab", whole, (72, 20, 72, 40, 144, 60), scr), full, "no title-bar offset, bottom row reaches the screen edge"),
            ((0, 0, 720, 900), ("tab", whole, (0, 0, 72, 60, 144, 60), scr), full, "the whole height is usable (no menu bar)"),
            ((0, 0, 1440, 900), ("window", whole, (0, 0, 72, 60, 144, 60), scr), full, "window mode: the whole screen"),
            ((0, 53, 720, 847), ("tab", (0, 25, 1440, 875), (0, 0, 72, 60, 144, 60), scr), full, "a normal window that fills the desktop keeps its title bar"),
            ((2400, 0, 960, 1080), ("tab", (1440, 0, 1920, 1080), (96, 0, 96, 60, 192, 60), scr + [(1440, 25, 1920, 1055)]), full + [(1440, 0, 1920, 1080)], "full screen on the second display"),
        ])


class ShowAndHide(unittest.TestCase):
    def test_decision(self):
        for show, state, live, selected, on_screen, want, why in [
            ("tab", "pending", 0, 1, 1, "show", "its tab is selected: the waiting window shows"),
            ("tab", "pending", 0, 0, 1, None, "another tab of the board: it waits"),
            ("tab", "shown", 1, 0, 1, "park", "the owner leaves the tab: hidden"),
            ("tab", "shown", 1, 0, 0, "park", "another board: hidden"),
            ("tab", "parked", 0, 1, 1, "show", "back on the tab: shown again"),
            ("tab", "shown", 1, 1, 1, None, "already there: nothing (no bounce when Terminal gets the focus back)"),
            ("tab", "closed", 0, 1, 1, None, "closed by the owner: stays closed"),
            ("board", "pending", 0, 0, 1, "show", "board: any tab of the board on screen"),
            ("board", "shown", 1, 0, 0, "park", "board: hidden with its board"),
            ("always", "pending", 0, 0, 0, "show", "always"),
            ("always", "shown", 1, 0, 0, None, "always: never hidden"),
        ]:
            with self.subTest(why):
                self.assertEqual(view.decide(show, state, bool(live), bool(selected), bool(on_screen)), want)


class PickBrowser(unittest.TestCase):
    def test_choice(self):
        for setting, app, chrome, want, why in [
            ("auto", 1, 1, "native", "auto: the native viewer when it is installed"),
            ("auto", 0, 1, "chrome", "auto: else its own Chrome"),
            ("auto", 0, 0, "default", "auto: else the default browser"),
            ("native", 0, 1, "chrome", "native asked, not installed: Chrome"),
            ("chrome", 1, 1, "chrome", "chrome asked"),
            ("chrome", 1, 0, "default", "chrome asked, not installed"),
            ("default", 1, 1, "default", "default asked"),
            ("nonsense", 1, 1, "native", "unknown value = auto"),
        ]:
            with self.subTest(why):
                self.assertEqual(view.pick_browser(setting, bool(app), bool(chrome)), want)


if __name__ == "__main__":
    unittest.main()
