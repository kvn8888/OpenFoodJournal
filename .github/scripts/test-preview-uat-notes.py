#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("uat", Path(__file__).with_name("render-preview-test-notes.py"))
uat = importlib.util.module_from_spec(spec)
spec.loader.exec_module(uat)

VALID = """Inline Temporary Chat
Where: Assistant, tap the eye-slash toolbar icon.
Test: Enter a temporary message, exit, and reopen the mode.
Expected: The regular composer stays in place and the temporary message never enters history."""

class PreviewUATTests(unittest.TestCase):
    def test_version_build_and_instructions_are_preserved(self):
        result = uat.render(VALID, "1.6.1", "3")
        self.assertTrue(result.startswith("OFJ Preview 1.6.1 (build 3)"))
        self.assertIn(VALID, result)

    def test_rejects_abstract_commit_subject_or_partial_section(self):
        for bad in ("Fix temporary chat", "Temporary Chat\nWhere: Assistant\nTest: Send a message",
                    VALID + "\n\nAnother feature"):
            with self.assertRaisesRegex(ValueError, "a heading"):
                uat.render(bad, "1.6.1", "3")

    def test_accepts_short_but_nonempty_fields(self):
        self.assertIn("Where: AI", uat.render("Chat\nWhere: AI\nTest: Tap\nExpected: On", "1", "1"))
        with self.assertRaisesRegex(ValueError, "a heading"):
            uat.render("Chat\nWhere:\nTest: Tap\nExpected: On", "1", "1")

    def test_rejects_overlength_apple_notes(self):
        with self.assertRaisesRegex(ValueError, "App Store Connect"):
            uat.render(VALID + " " + "a" * 4000, "1.6.1", "3")

    def test_stale_source_is_detected_for_changed_tree(self):
        with patch.object(uat, "git_quiet_diff", side_effect=[1, 0]):
            with self.assertRaisesRegex(ValueError, "Update metadata"):
                uat.require_fresh_source("previous", Path("metadata/preview/what-to-test.txt"))
        with patch.object(uat, "git_quiet_diff", side_effect=[1, 1]):
            uat.require_fresh_source("previous", Path("metadata/preview/what-to-test.txt"))

    def test_same_tree_retry_can_use_same_exact_notes(self):
        with patch.object(uat, "git_quiet_diff", return_value=0):
            uat.require_fresh_source("previous", Path("metadata/preview/what-to-test.txt"))

if __name__ == "__main__":
    unittest.main()
