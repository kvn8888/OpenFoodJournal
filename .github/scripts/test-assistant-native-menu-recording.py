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
    def select(self, devices, types, create):
        return record.select_simulator(RUNTIME, {"devices": {RUNTIME: devices}}, {"devicetypes": types}, create)

    def test_exact_installed_device(self):
        self.assertEqual(self.select([{"name": "iPhone 17 Pro", "udid": "exact"}], [], self.fail), ("exact", "iPhone 17 Pro"))

    def test_suffixed_device_name(self):
        self.assertEqual(self.select([{"name": "iPhone 17 Pro (A19 Pro)", "udid": "suffix"}], [], self.fail),
                         ("suffix", "iPhone 17 Pro (A19 Pro)"))

    def test_absent_device_creates_supported_type(self):
        self.assertEqual(self.select([], [{"name": "iPhone 17 Pro (A19 Pro)", "identifier": "device-type"}],
                                     lambda type_id: f"created-{type_id}"), ("created-device-type", "iPhone 17 Pro (A19 Pro)"))

    def test_alternative_installed_phone_when_creation_fails(self):
        def fail_create(_):
            raise subprocess.CalledProcessError(1, "simctl")
        self.assertEqual(self.select([{"name": "iPhone Duo", "udid": "alternate"}],
                                     [{"name": "iPhone 17 Pro", "identifier": "device-type"}], fail_create),
                         ("alternate", "iPhone Duo"))

    def test_absence_fails_clearly(self):
        with self.assertRaisesRegex(RuntimeError, "No iPhone simulator"):
            self.select([{"name": "iPad", "udid": "tablet"}], [], self.fail)


if __name__ == "__main__":
    unittest.main()
