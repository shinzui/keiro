from __future__ import annotations

import importlib.util
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "compatibility_retirement", ROOT / "scripts/check-compatibility-retirement.py"
)
assert SPEC and SPEC.loader
CHECKER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECKER)
MANIFEST = ROOT / "docs/maintenance/pre-1.0-compatibility-retirement.json"


class CompatibilityRetirementTest(unittest.TestCase):
    def setUp(self):
        self.manifest = json.loads(MANIFEST.read_text())

    def errors(self, phase="deprecation"):
        return CHECKER.validate(self.manifest, ROOT, phase)

    def test_deprecation_inventory_matches_working_tree(self):
        self.assertEqual(self.errors(), [])

    def test_old_source_without_mapping_is_refused(self):
        mapping = next(iter(self.manifest["sourceInventory"].values()))
        mapping["coverageMappings"] = ["absent-test"]
        self.assertTrue(any("missing coverage mapping for " in error for error in self.errors()))

    def test_verified_replacement_must_use_language_6_and_name_a_real_test(self):
        key = "frontend"
        row = self.manifest["coverageMappings"][key]
        row["status"] = "verified"
        row["replacement"] = {
            "kind": "language-6",
            "test": "keiro-dsl/test/Main.hs",
            "assertion": "a nonexistent example",
            "sources": ["keiro-dsl/test/fixtures/readmodel.keiro"],
        }
        row["evidence"] = {"result": "pass", "revision": "baseline", "command": "example"}
        errors = self.errors()
        self.assertIn(f"replacement assertion missing: {key}", errors)
        self.assertTrue(any("replacement source does not select Language 6" in error for error in errors))

    def test_clearing_prior_retention_disposition_is_refused(self):
        for entry in self.manifest["implementations"]:
            entry.pop("checkedMapping", None)
        self.assertEqual(sum(error.startswith("unclassified checked-mapping reader:") for error in self.errors()), 8)

    def test_removal_refuses_residual_old_invocations_and_unpublished_deprecation(self):
        self.manifest["phase"] = "removal"
        publication = self.manifest["releases"]["deprecation"]
        self.manifest["releases"]["deprecation"] = {"plannedVersion": publication["plannedVersion"]}
        errors = self.errors("removal")
        self.assertTrue(any(error.startswith("retired invocation ") for error in errors))
        self.assertTrue(any(error.startswith("planned coverage mapping:") for error in errors))
        self.assertIn("D publication, release gate, and cutoff evidence are required", errors)


if __name__ == "__main__":
    unittest.main()
