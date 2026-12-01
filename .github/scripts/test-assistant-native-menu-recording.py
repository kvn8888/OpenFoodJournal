#!/usr/bin/env python3
"""Offline contract for the hosted simulator discovery path."""

import importlib.util
from pathlib import Path
import subprocess
import unittest

spec = importlib.util.spec_from_file_location("record", Path(__file__).with_name("record-assistant-native-menus.py"))
record = importlib.util.module_from_spec(spec)
spec.loader.exec_module(record)
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"


class SimulatorSelectionTests(unittest.TestCase):
    def test_reasoning_only_is_independent_from_full_capture(self):
        reasoning = record.selected_tests("reasoning")
        full = record.selected_tests("all")
        self.assertEqual(len(reasoning), 4)
        self.assertTrue(all(name.startswith("testReasoning") for name in reasoning))
        self.assertTrue(set(reasoning).isdisjoint(full))
        with self.assertRaisesRegex(ValueError, "Unknown"):
            record.selected_tests("invalid")

    def select(self, devices, types, create, boot=lambda _id, _name: None):
        return record.select_simulator(RUNTIME, {"devices": {RUNTIME: devices}}, {"devicetypes": types}, create, boot)

    def test_exact_installed_device(self):
        self.assertEqual(self.select([{"name": "iPhone 18 Pro", "udid": "exact"}], [], self.fail), ("exact", "iPhone 18 Pro"))

    def test_suffixed_device_name(self):
        self.assertEqual(self.select([{"name": "iPhone 18 Pro (A20 Pro)", "udid": "suffix"}], [], self.fail),
                         ("suffix", "iPhone 18 Pro (A20 Pro)"))

    def test_absent_device_creates_supported_type(self):
        self.assertEqual(self.select([], [{"name": "iPhone 18 Pro (A20 Pro)", "identifier": "device-type"}],
                                     lambda type_id: f"created-{type_id}"), ("created-device-type", "iPhone 18 Pro (A20 Pro)"))

    def test_alternative_installed_phone_prevents_creation(self):
        self.assertEqual(self.select([{"name": "iPhone 17", "udid": "alternate"}],
                                     [{"name": "iPhone 18 Pro", "identifier": "device-type"}], self.fail),
                         ("alternate", "iPhone 17"))

    def test_booted_installed_device_is_preferred(self):
        self.assertEqual(self.select([
            {"name": "iPhone 18 Pro", "udid": "preferred", "state": "Shutdown"},
            {"name": "iPhone 17", "udid": "ready", "state": "Booted"},
        ], [], self.fail), ("ready", "iPhone 17"))

    def test_failed_boot_retries_next_installed_phone_without_creation(self):
        attempts = []
        def boot(identifier, name):
            attempts.append(identifier)
            if identifier == "first":
                raise subprocess.TimeoutExpired("bootstatus", 240)
        self.assertEqual(self.select([
            {"name": "iPhone 18 Pro", "udid": "first"},
            {"name": "iPhone 18 Pro Max", "udid": "second"},
        ], [{"name": "iPhone 18 Pro", "identifier": "device-type"}], self.fail, boot),
                         ("second", "iPhone 18 Pro Max"))
        self.assertEqual(attempts, ["first", "second"])

    def test_failed_boot_reports_all_attempts(self):
        def boot(identifier, name):
            raise subprocess.CalledProcessError(1, "bootstatus")
        with self.assertRaisesRegex(RuntimeError, "No installed iPhone booted"):
            self.select([{"name": "iPhone 18 Pro", "udid": "first"}], [], self.fail, boot)

    def test_absence_fails_clearly(self):
        with self.assertRaisesRegex(RuntimeError, "No iPhone simulator"):
            self.select([{"name": "iPad", "udid": "tablet"}], [], self.fail)


if __name__ == "__main__":
    unittest.main()
