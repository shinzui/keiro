import importlib.util
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("check_changelog_exports", ROOT / "scripts" / "check-changelog-exports.py")
exports = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = exports
SPEC.loader.exec_module(exports)

API = """module Keiro.Api
  ( -- * Shapes
    Shape (..),
    area,
    module Keiro.Api.Inner,
    Colour (Red, Green),
  )
where

import Keiro.Api.Inner

data Shape
  = Circle Double
  | Square {side :: Double}

data Colour = Red | Green | Blue

-- | The area.
area :: Shape -> Double
area _ = 0
"""

INNER = """module Keiro.Api.Inner (inner) where

inner :: Int
inner = 1
"""

OLD = """module Keiro.Old (old) where

old :: Int
old = 1
"""

CHANGELOG = """# Changelog

## [Unreleased]

## 0.1.0.0 — 2026-01-01

### New Features

- First release.
"""


def cabal(package, version, exposed):
    modules = "\n".join(f"    {module}" for module in exposed)
    other = "\n  other-modules: Keiro.Api.Inner" if package == "keiro-core" else ""
    return f"""cabal-version: 3.4
name: {package}
version: {version}

library
  hs-source-dirs: src
  exposed-modules:
{modules}{other}
"""


class ChangelogExportsTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.git("init", "-q")
        self.write_release("0.1.0.0")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "release")
        self.git("tag", "keiro-0.1.0.0")
        self.set_version("0.2.0.0")

    def tearDown(self):
        self.directory.cleanup()

    def git(self, *args):
        environment = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
                           GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
        subprocess.run(["git", *args], cwd=self.root, check=True, env=environment)

    def write(self, path, text):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def read(self, path):
        return (self.root / path).read_text()

    def edit(self, path, old, new):
        text = self.read(path)
        self.assertIn(old, text)
        self.write(path, text.replace(old, new, 1))

    def write_release(self, version):
        self.write("CHANGELOG.md", CHANGELOG)
        for package in exports.PACKAGES:
            exposed = ["Keiro.Api", "Keiro.Old"] if package == "keiro-core" else []
            self.write(f"{package}/{package}.cabal", cabal(package, version, exposed))
            self.write(f"{package}/CHANGELOG.md", CHANGELOG)
        self.write("keiro-core/src/Keiro/Api.hs", API)
        self.write("keiro-core/src/Keiro/Api/Inner.hs", INNER)
        self.write("keiro-core/src/Keiro/Old.hs", OLD)

    def set_version(self, version):
        for package in exports.PACKAGES:
            path = f"{package}/{package}.cabal"
            text = self.read(path)
            self.write(path, "\n".join(
                f"version: {version}" if line.startswith("version:") else line for line in text.splitlines()
            ) + "\n")

    def unreleased(self, heading, entry, path="keiro-core/CHANGELOG.md"):
        self.edit(path, "## [Unreleased]\n", f"## [Unreleased]\n\n### {heading}\n\n- {entry}\n")

    def errors(self):
        return exports.check(self.root, None)[0]

    def test_an_unchanged_api_passes(self):
        self.assertEqual(self.errors(), [])

    def test_a_removed_module_must_be_named_as_breaking(self):
        self.edit("keiro-core/keiro-core.cabal", "    Keiro.Old\n", "")
        self.assertEqual(
            self.errors(),
            ["keiro-core: Keiro.Old (module removed) is not named under ### Breaking Changes"],
        )
        self.unreleased("New Features", "Removed `Keiro.Old`.")
        self.assertEqual(len(self.errors()), 1, "a removal named outside Breaking Changes does not count")
        self.write("keiro-core/CHANGELOG.md", CHANGELOG)
        self.unreleased("Breaking Changes", "Removed `Keiro.Old`.")
        self.assertEqual(self.errors(), [])

    def test_a_removed_name_must_be_named_as_breaking(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "    area,\n", "")
        self.assertEqual(
            self.errors(),
            ["keiro-core: area (export removed from Keiro.Api) is not named under ### Breaking Changes"],
        )
        self.unreleased("Breaking Changes", "`Keiro.Api.area` is gone.")
        self.assertEqual(self.errors(), [])

    def test_a_narrowed_wildcard_is_a_breaking_change_to_the_type(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "Shape (..),", "Shape,")
        self.assertEqual(
            self.errors(),
            ["keiro-core: Shape (export narrowed in Keiro.Api) is not named under ### Breaking Changes"],
        )

    def test_a_removed_constructor_and_field_under_a_wildcard_are_breaking(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "\n  | Square {side :: Double}", "")
        self.assertEqual(
            self.errors(),
            [
                "keiro-core: Square (Shape constructor or field removed in Keiro.Api) is not named under ### Breaking Changes",
                "keiro-core: side (Shape constructor or field removed in Keiro.Api) is not named under ### Breaking Changes",
            ],
        )

    def test_a_removed_listed_constructor_is_breaking(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "Colour (Red, Green)", "Colour (Red)")
        self.assertEqual(
            self.errors(),
            ["keiro-core: Green (Colour member removed from Keiro.Api) is not named under ### Breaking Changes"],
        )

    def test_a_same_package_module_reexport_is_expanded(self):
        self.edit("keiro-core/src/Keiro/Api/Inner.hs", "(inner)", "()")
        self.assertEqual(
            self.errors(),
            ["keiro-core: inner (export removed from Keiro.Api) is not named under ### Breaking Changes"],
        )

    def test_a_changed_signature_must_be_named_anywhere(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "area :: Shape -> Double", "area ::\n  Shape ->\n  Int")
        self.assertEqual(
            self.errors(),
            ["keiro-core: area (signature changed in Keiro.Api) is not named in the open changelog section"],
        )
        self.unreleased("New Features", "`area` returns an `Int`.")
        self.assertEqual(self.errors(), [])

    def test_reformatting_a_signature_is_not_a_change(self):
        self.edit("keiro-core/src/Keiro/Api.hs", "area :: Shape -> Double", "area ::\n  Shape ->\n  Double")
        self.assertEqual(self.errors(), [])

    def test_an_entry_before_the_first_heading_and_an_unknown_heading_are_refused(self):
        self.edit("CHANGELOG.md", "## [Unreleased]\n", "## [Unreleased]\n\n- stray\n\n### Changes\n\n- other\n")
        self.assertEqual(
            self.errors(),
            [
                "CHANGELOG.md: an entry precedes the first heading in '## [Unreleased]': - stray",
                "CHANGELOG.md: heading 'Changes' in '## [Unreleased]' is not one of Breaking Changes, New Features, Bug Fixes, Other Changes",
            ],
        )

    def test_an_edited_published_section_is_refused(self):
        self.edit("keiro/CHANGELOG.md", "- First release.", "- First release.\n- Added later.")
        self.assertEqual(
            self.errors(),
            ["keiro/CHANGELOG.md: published section '## 0.1.0.0 — 2026-01-01' differs from the tag"],
        )

    def test_a_candidate_may_name_changes_in_its_version_section(self):
        self.edit("keiro-core/keiro-core.cabal", "    Keiro.Old\n", "")
        self.edit(
            "keiro-core/CHANGELOG.md",
            "## [Unreleased]\n",
            "## [Unreleased]\n\n## 0.2.0.0 — 2026-02-01\n\n### Breaking Changes\n\n- Removed `Keiro.Old`.\n",
        )
        self.assertEqual(self.errors(), [])

    def test_a_released_tree_compares_from_its_own_tag(self):
        # Released 0.2.0.0 with the removal recorded in its own section.
        self.edit("keiro-core/keiro-core.cabal", "    Keiro.Old\n", "")
        self.edit(
            "keiro-core/CHANGELOG.md",
            "## [Unreleased]\n",
            "## [Unreleased]\n\n## 0.2.0.0 — 2026-02-01\n\n### Breaking Changes\n\n- Removed `Keiro.Old`.\n",
        )
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "release 0.2")
        self.git("tag", "keiro-0.2.0.0")
        self.assertEqual(self.errors(), [])
        # After the release the version section is published: a later removal
        # belongs in Unreleased, and naming it in the version section is an edit.
        self.edit("keiro-core/src/Keiro/Api.hs", "    area,\n", "")
        self.edit("keiro-core/CHANGELOG.md", "- Removed `Keiro.Old`.\n", "- Removed `Keiro.Old`.\n- Removed `area`.\n")
        self.assertEqual(
            self.errors(),
            [
                "keiro-core/CHANGELOG.md: published section '## 0.2.0.0 — 2026-02-01' differs from the tag",
                "keiro-core: area (export removed from Keiro.Api) is not named under ### Breaking Changes",
            ],
        )

    def test_a_module_without_an_export_list_is_refused(self):
        self.write("keiro-core/src/Keiro/Old.hs", "module Keiro.Old where\n\nold :: Int\nold = 1\n")
        self.assertEqual(
            self.errors(),
            ["keiro-core: Keiro.Old has no export list (add one, or allowlist it with a reason)"],
        )


if __name__ == "__main__":
    unittest.main()
