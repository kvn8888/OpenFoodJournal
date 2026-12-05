"""Offline contract tests; all CKTool calls use fixture schemas."""
import json
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import schema_gate as gate


class SchemaGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.canonical = gate.SCHEMA.read_bytes()
        cls.records = gate.parse_schema(cls.canonical)

    def test_expected_types_and_fields(self):
        self.assertGreaterEqual(len(self.records), 19)
        fields = self.records["CD_SavedFood"][0]
        self.assertEqual(fields["CD_iconGenerationID"][0], "STRING")
        for name in ("CD_iconReferenceData", "CD_pendingIconReferenceData"):
            self.assertEqual(fields[name][0], "BYTES")
            self.assertEqual(fields[name + "_ckAsset"][0], "ASSET")
        gate.check_contract()

    def test_empty_container_is_not_compatible(self):
        users = {"Users": self.records["Users"]}
        self.assertEqual(len(gate.differences(self.records, users)), len(self.records) - 1)

    def test_missing_field_shadow_index_type_and_permissions(self):
        for name in (b"CD_iconReferenceData_ckAsset", b"CD_iconGenerationID", b"CD_pendingIconReferenceData"):
            with self.subTest(field=name):
                actual = gate.parse_schema(re.sub(rb"(?m)^ *" + name + rb" +[^\n]+\n", b"", self.canonical))
                self.assertTrue(gate.differences(self.records, actual))
        wrong = re.sub(rb"(CD_iconGenerationID +)STRING", rb"\g<1>INT64", self.canonical)
        self.assertTrue(gate.differences(self.records, gate.parse_schema(wrong)))
        permission = self.canonical.replace(b'GRANT READ TO "_world"', b'GRANT READ TO "_icloud"', 1)
        self.assertTrue(gate.differences(self.records, gate.parse_schema(permission)))

    def test_production_superset_allowed_but_dev_import_must_not_remove(self):
        newer = self.canonical.replace(b"        CD_id                                 STRING", b"        CD_futureField                        STRING,\n        CD_id                                 STRING", 1)
        live = gate.parse_schema(newer)
        self.assertEqual(gate.differences(self.records, live), [])
        self.assertTrue(gate.differences(live, self.records))

    def test_empty_and_malformed_export_block(self):
        for contents in (b"", b"DEFINE SCHEMA", b"DEFINE SCHEMA garbage", self.canonical + b"UNKNOWN"):
            with self.subTest(contents=contents[:30]):
                with self.assertRaises(gate.GateError):
                    gate.parse_schema(contents)

    def test_unreviewed_model_change_blocks(self):
        sources, entities = gate.model_sources()
        sources["OpenFoodJournal/Models/SavedFood.swift"] = "changed"
        with patch.object(gate, "model_sources", return_value=(sources, entities)):
            with self.assertRaisesRegex(gate.GateError, "contract changed"):
                gate.check_contract()

    def test_credential_missing_blocks_before_apple(self):
        with patch.dict(os.environ, {"CLOUDKIT_MANAGEMENT_TOKEN": ""}), patch("subprocess.run") as run:
            with self.assertRaisesRegex(gate.GateError, "AUTH"):
                gate.run_cktool("export-schema", "team", "container", "production", Path("unused"))
            run.assert_not_called()

    def test_production_mutation_rejected_before_tool_call(self):
        with patch("subprocess.run") as run:
            with self.assertRaisesRegex(gate.GateError, "read-only Production"):
                gate.run_cktool("import-schema", "team", "container", "production", Path("unused"))
            run.assert_not_called()

    def test_recheck_production_no_mutation_and_evidence(self):
        calls = []
        def fake(command, team, container, environment, path):
            calls.append((command, container, environment))
            self.assertEqual(command, "export-schema")
            path.write_bytes(self.canonical)
        with tempfile.TemporaryDirectory() as td, patch.object(gate, "run_cktool", fake):
            output = Path(td) / "evidence.json"
            gate.live_check("preview", output, prepare=True)
            expected_calls = [
                ("export-schema", "iCloud.k3vnc.OpenFoodJournal.dev", "development"),
                ("export-schema", "iCloud.k3vnc.OpenFoodJournal.preview", "development"),
                ("export-schema", "iCloud.k3vnc.OpenFoodJournal.preview", "production"),
            ]
            self.assertEqual(calls, expected_calls)
            evidence = json.loads(output.read_text())
            self.assertEqual(evidence["schemaSHA256"], gate.sha(self.canonical))
            self.assertEqual(evidence["container"], "iCloud.k3vnc.OpenFoodJournal.preview")
            self.assertEqual(evidence["result"], "compatible")

    def test_development_import_additive_only_and_production_gate(self):
        old = re.sub(rb"(?m)^ *CD_iconReferenceData_ckAsset +[^\n]+\n", b"", self.canonical)
        configs = {"development": old, "production": old}
        calls = []
        def fake(command, team, container, environment, path):
            self.assertEqual(container, "iCloud.k3vnc.OpenFoodJournal")
            calls.append((command, environment))
            if command == "export-schema":
                path.write_bytes(configs[environment])
            else:
                self.assertEqual(environment, "development")
                if command == "import-schema":
                    configs[environment] = path.read_bytes()
        with tempfile.TemporaryDirectory() as td, patch.object(gate, "run_cktool", fake):
            output = Path(td) / "evidence.json"
            with self.assertRaisesRegex(gate.GateError, "SCHEMA:"):
                gate.live_check("production", output, prepare=True)
            self.assertFalse(output.exists())
            self.assertEqual(calls, [
                ("export-schema", "development"), ("validate-schema", "development"),
                ("import-schema", "development"), ("export-schema", "development"),
                ("export-schema", "production"),
            ])

    def test_development_extra_fields_block_import(self):
        newer = self.canonical.replace(b"        CD_id                                 STRING", b"        CD_futureField                        STRING,\n        CD_id                                 STRING", 1)
        def fake(command, team, container, environment, path):
            self.assertEqual(command, "export-schema")
            path.write_bytes(newer)
        with tempfile.TemporaryDirectory() as td, patch.object(gate, "run_cktool", fake):
            with self.assertRaisesRegex(gate.GateError, "Development import blocked"):
                gate.live_check("production", Path(td) / "evidence.json", True)


if __name__ == "__main__":
    unittest.main()
