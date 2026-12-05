#!/usr/bin/env python3
"""Check that missing, mismatched, or unsafe attachments cannot pass export."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("screenshots", Path(__file__).with_name("generate-screenshots.py"))
screenshots = importlib.util.module_from_spec(spec)
spec.loader.exec_module(screenshots)


class ScreenshotExportTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.exported = self.root / "exported"
        self.output = self.root / "gallery"
        self.exported.mkdir()
        self.output.mkdir()
        # A known 1x1 PNG; image bytes are only fixtures for the export contract.
        import base64
        (self.exported / "image.png").write_bytes(base64.b64decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="))

    def manifest(self, name="ofj--journal--light.png", filename="image.png"):
        (self.exported / "manifest.json").write_text(json.dumps([
            {"attachments": [{"suggestedHumanReadableName": name, "exportedFileName": filename}]}]))

    def test_selects_the_matching_hardware_runtime_without_downgrading_ios(self):
        runtime = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
        duo = {"name": "iPhone Duo", "udid": "duo"}
        available = {runtime: [], runtime + "-iPhone19-4": [duo], "iOS-27-1": [duo]}
        self.assertEqual(screenshots.installed_destination(available, runtime, duo["name"]),
                         (runtime + "-iPhone19-4", duo))
        self.assertEqual(screenshots.installed_destination(available, runtime, "iPhone 18 Pro"),
                         (runtime, None))

    def test_exports_named_png_and_dimensions(self):
        self.manifest()
        result = screenshots.export_images(self.exported, self.output, ["journal"], "light")
        self.assertEqual(result[0]["file"], "journal-light.png")
        self.assertEqual((result[0]["width"], result[0]["height"]), (1, 1))

    def test_exports_add_angle_route(self):
        selected = screenshots.screen_selections("scan-add-angle")
        self.manifest("ofj--scan-add-angle--dark.png")
        result = screenshots.export_images(self.exported, self.output, selected, "dark")
        self.assertEqual(result[0]["file"], "scan-add-angle-dark.png")

    def test_missing_requested_screen_fails(self):
        self.manifest()
        with self.assertRaisesRegex(ValueError, "missing"):
            screenshots.export_images(self.exported, self.output, ["journal", "history"], "light")

    def test_wrong_appearance_fails(self):
        self.manifest("ofj--journal--dark.png")
        with self.assertRaisesRegex(ValueError, "Unexpected"):
            screenshots.export_images(self.exported, self.output, ["journal"], "light")

    def test_path_escape_fails(self):
        self.manifest(filename="../private.png")
        with self.assertRaisesRegex(ValueError, "escaped"):
            screenshots.export_images(self.exported, self.output, ["journal"], "light")

    def test_duplicate_file_fails(self):
        self.manifest()
        screenshots.export_images(self.exported, self.output, ["journal"], "light")
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            screenshots.export_images(self.exported, self.output, ["journal"], "light")

    def test_scope_limits_only_sheet_and_its_art(self):
        sheet = "OpenFoodJournal/Views/Onboarding/WhatsNewSheet.swift"
        self.assertEqual(screenshots.pr_screens([sheet, "docs/screenshots.md"]), "whats-new,whats-new-previous")
        self.assertEqual(screenshots.pr_screens([sheet, "OpenFoodJournal/ContentView.swift"]), "all")
        self.assertEqual(screenshots.pr_screens(["docs/screenshots.md"]), "all")

    def test_journal_interactions_are_explicit_and_exportable(self):
        self.assertEqual(screenshots.screen_selections("all"), list(screenshots.SCREENS))
        self.assertTrue(set(screenshots.INTERACTION_SCREENS).isdisjoint(screenshots.SCREENS))
        for screen in screenshots.INTERACTION_SCREENS:
            self.assertEqual(screenshots.screen_selections(screen), [screen])
            self.manifest(f"ofj--{screen}--dark.png")
            exported = screenshots.export_images(self.exported, self.output, [screen], "dark")
            self.assertEqual(exported[0]["file"], f"{screen}-dark.png")

    def test_temporary_proof_requires_both_dedicated_ui_tests(self):
        self.assertEqual(screenshots.selected_tests(screenshots.screen_selections("all")),
                         (screenshots.GALLERY_TEST,))
        for screen in screenshots.TEMPORARY_ROUTES:
            selected = screenshots.screen_selections(f"assistant,{screen}")
            self.assertEqual(screenshots.selected_tests(selected),
                             (screenshots.GALLERY_TEST, *screenshots.TEMPORARY_TESTS))

    def test_input_selection_rejects_unknown_and_duplicate_values(self):
        for value in ["", "journal,journal", "../secret", "journal; echo nope"]:
            with self.assertRaises(ValueError):
                screenshots.selections(value, screenshots.SCREENS)


if __name__ == "__main__":
    unittest.main()
