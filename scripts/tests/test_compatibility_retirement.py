from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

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

    def errors(self):
        return CHECKER.validate(self.manifest, ROOT)

    def test_removal_inventory_matches_working_tree(self):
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
            "sources": ["keiro-dsl/test/fixtures/language-v1.keiro"],
        }
        row["evidence"] = {"result": "pass", "revision": "baseline", "command": "example"}
        errors = self.errors()
        self.assertIn(f"replacement assertion is not a test label: {key} (a nonexistent example)", errors)
        self.assertTrue(any("replacement source does not select Language 6" in error for error in errors))

    def mapping_for(self, test):
        # Keys are looked up by test path: the checker refuses retired component
        # names written in scripts/.
        return next(
            key for key, row in self.manifest["coverageMappings"].items()
            if row["replacement"].get("test") == test
        )

    def replace_anchors(self, key, test, anchors):
        replacement = self.manifest["coverageMappings"][key]["replacement"]
        replacement["test"] = test
        replacement["assertion"] = anchors[0]
        replacement["additionalAssertions"] = anchors[1:]
        return [error for error in self.errors() if f": {key} " in error]

    def test_an_identifier_anchor_is_refused(self):
        key = self.mapping_for("keiro-dsl/test/conformance-aggregates-language6/import-planning/ImportPlanningProof.hs")
        errors = self.replace_anchors(key, "keiro-dsl/test/conformance-aggregates-language6/import-planning/ImportPlanningProof.hs", ["harnessAssertions"])
        self.assertEqual(errors, [f"replacement assertion is not a test label: {key} (harnessAssertions)"])

    def test_a_label_fragment_is_refused(self):
        key = self.mapping_for("keiro-dsl/test/conformance-keyword-segments/KeywordSegments/ReservationWorkProof.hs")
        errors = self.replace_anchors(key, "keiro-dsl/test/conformance-keyword-segments/KeywordSegments/ReservationWorkProof.hs", ["derived and live queue names agree for"])
        self.assertEqual(errors, [f"replacement assertion is not a test label: {key} (derived and live queue names agree for)"])

    def test_a_file_outside_every_verified_suite_is_refused(self):
        # The benchmark program is compiled by no test suite that _verify runs.
        key = self.mapping_for("keiro-dsl/test/conformance-router-language6/Main.hs")
        errors = self.replace_anchors(key, "keiro/bench/Main.hs", ["workflow"])
        self.assertIn(f"replacement test is not run by verify: {key} (keiro/bench/Main.hs)", errors)

    def test_a_whole_label_and_a_rendered_concatenation_pass(self):
        self.assertEqual(
            self.replace_anchors(
                self.mapping_for("keiro-dsl/test/conformance-mapped-register-construction/Generated/MappedRegisterConstruction/Lifecycle/Harness.hs"),
                "keiro-dsl/test/conformance-mapped-register-construction/Generated/MappedRegisterConstruction/Lifecycle/Harness.hs",
                ["golden round-trip: Created", "forward/replay equality: Create from LifecycleEmpty -- register automatic"],
            ),
            [],
        )

    def test_numeric_predecessor_cannot_be_classified_as_a_header_template(self):
        path = "keiro-dsl/test/Main.hs"
        literal = "language keiro-dsl 1"
        self.manifest["embeddedInventory"][path]["classifications"][literal] = "language-header-template"
        self.assertIn(f"non-6 or unclassified positive input at removal: {path} ({literal})", self.errors())

    def test_positive_retired_fixture_is_refused(self):
        path = "keiro-dsl/test/fixtures/language-v1.keiro"
        self.manifest["sourceInventory"][path]["classification"] = "positive"
        self.assertIn(f"non-6 or unclassified positive input at removal: {path}", self.errors())

    def test_clearing_prior_retention_disposition_is_refused(self):
        for entry in self.manifest["implementations"]:
            entry.pop("checkedMapping", None)
        self.assertEqual(sum(error.startswith("unclassified checked-mapping reader:") for error in self.errors()), 8)

    def test_removal_refuses_residual_old_invocations_and_unpublished_deprecation(self):
        self.manifest["coverageMappings"]["frontend"]["status"] = "planned"
        publication = self.manifest["releases"]["deprecation"]
        self.manifest["releases"]["deprecation"] = {"plannedVersion": publication["plannedVersion"]}
        with tempfile.TemporaryDirectory(prefix="keiro-retirement-test-") as directory:
            root = Path(directory)
            (root / CHECKER.CORPUS).parent.mkdir(parents=True)
            (root / CHECKER.CORPUS).write_text((ROOT / CHECKER.CORPUS).read_text())
            command = self.manifest["retiredInvocations"][0]
            retired = next(
                key for key, row in self.manifest["coverageMappings"].items()
                if row.get("archivedTest", "").endswith("/conformance-router/Main.hs")
            )
            current = retired + "-language6"
            (root / "Justfile").write_text(f"verify:\n    {command}\n    cabal test {retired}\n    cabal test {current}\n")
            with patch.object(CHECKER, "repository_files", return_value=["Justfile"]):
                errors = CHECKER.validate(self.manifest, root)
        self.assertIn(f"retired invocation {command} remains in Justfile", errors)
        self.assertIn(f"retired invocation {retired} remains in Justfile", errors)
        self.assertNotIn(f"retired invocation {current} remains in Justfile", errors)
        self.assertTrue(any(error.startswith("planned coverage mapping:") for error in errors))
        self.assertIn("D publication, release gate, and cutoff evidence are required", errors)


if __name__ == "__main__":
    unittest.main()
