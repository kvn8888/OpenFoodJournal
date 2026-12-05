import runpy
import unittest
from pathlib import Path

checks = runpy.run_path(str(Path(__file__).with_name("check-xcode-cloud.py")))


class AppleChecks(unittest.TestCase):
    def setUp(self):
        self.pair = [dict(id=i, head_sha="abc", name=name, app={"id": 117084},
                          status="completed", conclusion="success", html_url="check")
                     for i, name in enumerate(sorted(checks["ACTIONS"]))]

    def test_requires_both_apple_checks_for_this_head(self):
        assess = checks["outcome"]
        self.assertEqual(assess(self.pair, "abc"), "apple")
        self.assertIsNone(assess(self.pair[:1], "abc"))
        self.assertIsNone(assess(self.pair, "old"))
        self.assertIsNone(assess([self.pair[0], dict(self.pair[1], app={"id": 1})], "abc"))

    def test_latest_attempt_controls_the_gate(self):
        newer = dict(self.pair[0], id=8, status="in_progress", conclusion=None)
        self.assertIsNone(checks["outcome"]([newer, *self.pair], "abc"))
        newer.update(status="completed", conclusion="failure")
        with self.assertRaises(RuntimeError):
            checks["outcome"]([newer, *self.pair], "abc")


if __name__ == "__main__":
    unittest.main()
