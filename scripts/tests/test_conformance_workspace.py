"""Stale-cache hazards of the conformance proof workspace helper (plan 305)."""

from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "conformance-workspace.py"
SPEC = importlib.util.spec_from_file_location("conformance_workspace", SCRIPT)
workspace = importlib.util.module_from_spec(SPEC)
sys.modules["conformance_workspace"] = workspace
SPEC.loader.exec_module(workspace)

METADATA = {"compiler": "ghc", "compiler_version": "9.12.4", "system": "test", "variant": "probe"}


def holder_program(root, ready, metadata):
    """A child that takes the lock, announces it, and sleeps until killed."""
    return textwrap.dedent(
        f"""
        import importlib.util, sys, time
        spec = importlib.util.spec_from_file_location("cw", {str(SCRIPT)!r})
        cw = importlib.util.module_from_spec(spec)
        sys.modules["cw"] = cw
        spec.loader.exec_module(cw)
        with cw.locked_workspace({str(root)!r}, "proof", {metadata}):
            open({str(ready)!r}, "w").write("locked")
            time.sleep(600)
        """
    )


class WorkspaceTestCase(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.base = Path(self.temporary.name).resolve()
        self.root = self.base / "dist-conformance"
        self.root.mkdir()

    def tearDown(self):
        self.temporary.cleanup()

    def start_holder(self, metadata=repr(METADATA)):
        ready = self.base / "ready"
        process = subprocess.Popen([sys.executable, "-c", holder_program(self.root, ready, metadata)])
        self.addCleanup(lambda: process.poll() is None and process.kill())
        deadline = time.monotonic() + 30
        while not ready.exists():
            if process.poll() is not None or time.monotonic() > deadline:
                self.fail("lock holder did not start")
            time.sleep(0.05)
        return process


class LockTests(WorkspaceTestCase):
    def test_a_killed_holder_releases_the_lock(self):
        process = self.start_holder()
        with self.assertRaises(workspace.WorkspaceBusy):
            with workspace.locked_workspace(self.root, "proof", METADATA, wait=False):
                pass
        process.send_signal(signal.SIGKILL)
        process.wait()
        with workspace.locked_workspace(self.root, "proof", METADATA, wait=False) as area:
            self.assertTrue(area.path.is_dir())

    def test_a_second_user_is_excluded_and_told_who_holds_it(self):
        process = self.start_holder()
        with self.assertRaises(workspace.WorkspaceBusy) as caught:
            with workspace.locked_workspace(self.root, "proof", METADATA, wait=False):
                self.fail("entered a workspace that another process holds")
        self.assertIn(f"pid {process.pid}", str(caught.exception))

    def test_exec_propagates_status_and_refuses_a_held_area_with_no_wait(self):
        if subprocess.run(["which", "ghc"], capture_output=True).returncode != 0:
            self.skipTest("exec derives its key from the shell's ghc")
        marker = self.base / "ran"
        exec_command = [sys.executable, str(SCRIPT), "exec", "--root", str(self.root), "--namespace", "proof"]
        code = (f"import os, sys; open({str(marker)!r}, 'w').write(os.environ['KEIRO_CONFORMANCE_WORKSPACE']);"
                " sys.exit(7)")
        completed = subprocess.run(exec_command + ["--", sys.executable, "-c", code], capture_output=True, text=True)
        self.assertEqual(completed.returncode, 7, completed.stderr)
        self.assertEqual(Path(marker.read_text()).parent, self.root / "proof")
        process = self.start_holder("cw.tool_metadata([])")
        refused = subprocess.run(exec_command + ["--no-wait", "--", sys.executable, "-c", "pass"],
                                 capture_output=True, text=True)
        self.assertEqual(refused.returncode, 1)
        self.assertIn(f"pid {process.pid}", refused.stderr)

    def test_configuration_changes_select_a_different_area_but_sources_do_not_enter_the_key(self):
        same = workspace.configuration_key(dict(METADATA))
        self.assertEqual(same, workspace.configuration_key(dict(reversed(list(METADATA.items())))))
        self.assertNotEqual(same, workspace.configuration_key({**METADATA, "variant": "default"}))
        self.assertTrue(same.startswith("ghc-9.12.4-test-"))


class SyncTests(WorkspaceTestCase):
    def make_source(self, files):
        source = self.base / "source"
        for relative, text in files.items():
            path = source / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        return source

    def test_unchanged_files_keep_their_timestamps(self):
        source = self.make_source({"a.hs": "a", "nested/b.hs": "b"})
        destination = self.root / "copy"
        manifest = self.root / "copy.manifest.json"
        workspace.sync_owned_tree(source, destination, manifest)
        old = time.time() - 3600
        for relative in ("a.hs", "nested/b.hs"):
            os.utime(destination / relative, (old, old))
        report = workspace.sync_owned_tree(source, destination, manifest)
        self.assertEqual(report.copied, ())
        self.assertEqual(sorted(report.unchanged), ["a.hs", "nested/b.hs"])
        self.assertEqual(int((destination / "a.hs").stat().st_mtime), int(old))

    def test_changed_and_locally_mutated_files_are_replaced(self):
        source = self.make_source({"a.hs": "a", "b.hs": "b"})
        destination = self.root / "copy"
        manifest = self.root / "copy.manifest.json"
        workspace.sync_owned_tree(source, destination, manifest)
        (source / "a.hs").write_text("a2")
        (destination / "b.hs").write_text("mutated by a proof")
        report = workspace.sync_owned_tree(source, destination, manifest)
        self.assertEqual(sorted(report.copied), ["a.hs", "b.hs"])
        self.assertEqual((destination / "a.hs").read_text(), "a2")
        self.assertEqual((destination / "b.hs").read_text(), "b")

    def test_only_manifest_owned_obsolete_files_are_removed(self):
        source = self.make_source({"a.hs": "a", "old.hs": "old"})
        destination = self.root / "copy"
        manifest = self.root / "copy.manifest.json"
        workspace.sync_owned_tree(source, destination, manifest)
        (destination / "build-output.o").write_text("not owned")
        (source / "old.hs").unlink()
        report = workspace.sync_owned_tree(source, destination, manifest)
        self.assertEqual(report.removed, ("old.hs",))
        self.assertFalse((destination / "old.hs").exists())
        self.assertTrue((destination / "build-output.o").exists())
        self.assertEqual(json.loads(manifest.read_text())["files"], ["a.hs"])

    def test_restoration_after_a_failing_command(self):
        source = self.make_source({"spec.keiro": "name \"workflow\""})
        destination = self.root / "copy"
        manifest = self.root / "copy.manifest.json"
        workspace.sync_owned_tree(source, destination, manifest)
        try:
            with workspace.locked_workspace(self.root, "proof", METADATA):
                try:
                    (destination / "spec.keiro").write_text("name \"workflow-v2\"")
                    raise RuntimeError("the proof's command failed")
                finally:
                    workspace.sync_owned_tree(source, destination, manifest)
        except RuntimeError:
            pass
        self.assertEqual((destination / "spec.keiro").read_text(), "name \"workflow\"")

    def test_restoration_after_a_hard_interruption_happens_on_the_next_sync(self):
        source = self.make_source({"spec.keiro": "name \"workflow\""})
        destination = self.root / "copy"
        manifest = self.root / "copy.manifest.json"
        workspace.sync_owned_tree(source, destination, manifest)
        # Simulate a process killed after mutating the copy, before its finally block.
        (destination / "spec.keiro").write_text("name \"workflow-v2\"")
        report = workspace.sync_owned_tree(source, destination, manifest)
        self.assertEqual(report.copied, ("spec.keiro",))
        self.assertEqual((destination / "spec.keiro").read_text(), "name \"workflow\"")


class ContainmentTests(WorkspaceTestCase):
    def test_clear_removes_one_namespace_only(self):
        (self.root / "hydration" / "key" / "build").mkdir(parents=True)
        (self.root / "service-package" / "key").mkdir(parents=True)
        self.assertTrue(workspace.clear(self.root, "hydration"))
        self.assertFalse((self.root / "hydration").exists())
        self.assertTrue((self.root / "service-package" / "key").is_dir())

    def test_clear_refuses_a_symlink_that_leaves_the_root(self):
        outside = self.base / "precious"
        outside.mkdir()
        (outside / "keep").write_text("keep")
        (self.root / "escape").symlink_to(outside)
        with self.assertRaises(workspace.ContainmentError):
            workspace.clear(self.root, "escape")
        self.assertTrue((outside / "keep").exists())

    def test_clear_refuses_traversal_and_foreign_roots(self):
        with self.assertRaises(ValueError):
            workspace.clear(self.root, "..")
        with self.assertRaises(ValueError):
            workspace.clear(self.root, "hydration", "../../etc")
        foreign = self.base / "elsewhere"
        foreign.mkdir()
        with self.assertRaises(workspace.ContainmentError):
            workspace.clear(foreign, "hydration")

    def test_sync_refuses_a_manifest_entry_that_escapes(self):
        source = self.base / "source"
        source.mkdir()
        destination = self.root / "copy"
        destination.mkdir()
        victim = self.base / "victim"
        victim.write_text("keep")
        manifest = self.root / "copy.manifest.json"
        manifest.write_text(json.dumps({"schema": 1, "files": ["../../victim"]}))
        with self.assertRaises(workspace.ContainmentError):
            workspace.sync_owned_tree(source, destination, manifest)
        self.assertTrue(victim.exists())


if __name__ == "__main__":
    unittest.main()
