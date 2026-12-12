"""Behavioral controls for release refusal, reuse, isolation and index retries."""

from __future__ import annotations

import json
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release_consumer as consumer
import release_workflow as release


class GateFixture:
    """A throwaway repository with a stub verify recipe and stub guards."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="keiro-release-control-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Release control")
        self.git("config", "user.email", "release-control@example.invalid")
        (self.root / "scripts").mkdir()
        (self.root / "justfile").write_text(
            '_verify:\n    @echo correctness >> calls\n    @test ! -f refuse-correctness\n'
            '_release-verify: _verify\n')
        bench = self.root / "scripts/bench-regression.sh"
        bench.write_text('#!/bin/sh\necho "$1" >> calls\ntest ! -f "refuse-$1"\n')
        bench.chmod(0o755)
        (self.root / "baseline.csv").write_text("accepted baseline\n")
        self.git("add", ".")
        self.git("commit", "-qm", "test: seed release control")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def inputs(self):
        return {"source": release.source_identity(self.root), "plan": "fixed", "toolchain": "fixed", "environment": "fixed"}

    def gate(self, inputs=None, fresh=False):
        return release.Gate(self.root, inputs or self.inputs(), fresh)

    def calls(self):
        path = self.root / "calls"
        return path.read_text().splitlines() if path.exists() else []


class GateControls(GateFixture, unittest.TestCase):
    def test_tampered_measurement_artifacts_refuse_stage_reuse(self):
        command = ["sh", "-c", 'mkdir -p "$KEIRO_BENCH_OUTPUT_DIRECTORY"; echo proof > "$KEIRO_BENCH_OUTPUT_DIRECTORY/values.csv"; echo measured >> calls']
        first = self.gate()
        self.assertEqual(first.stage("outbox", command), 0)
        reference = first.manifest["stages"]["outbox"]
        receipt = json.loads((self.root / reference["receipt"]).read_text())
        artifact = next(iter(receipt["artifacts"]))
        (self.root / artifact).write_text("tampered")
        second = self.gate()
        self.assertEqual(second.stage("outbox", command), 0)
        self.assertFalse(second.manifest["stages"]["outbox"]["reused"])
        self.assertEqual(self.calls(), ["measured", "measured"])

    def test_failed_correctness_starts_no_benchmark(self):
        (self.root / "refuse-correctness").touch()
        gate = self.gate()
        self.assertEqual(gate.execute(), 1)
        self.assertEqual(self.calls(), ["correctness"])
        self.assertFalse(json.loads(gate.path.read_text())["accepted"])

    def test_retry_runs_only_the_failed_guard(self):
        refusal = self.root / "refuse-inbox"
        refusal.touch()
        first = self.gate()
        self.assertEqual(first.execute(), 1)
        self.assertEqual(self.calls(), ["correctness", *release.GUARDS])
        refusal.unlink()
        second = self.gate()
        self.assertEqual(second.execute(), 0)
        self.assertEqual(self.calls(), ["correctness", *release.GUARDS, "inbox"])
        self.assertTrue(second.manifest["stages"]["correctness"]["reused"])
        self.assertFalse(second.manifest["stages"]["inbox"]["reused"])
        self.assertNotEqual(first.path, second.path)

    def test_fresh_forces_every_stage(self):
        self.assertEqual(self.gate().execute(), 0)
        self.assertEqual(self.gate(fresh=True).execute(), 0)
        stages = ["correctness", *release.GUARDS]
        self.assertIn("workflow", stages)
        self.assertEqual(self.calls(), stages * 2)

    def test_changed_inputs_invalidate_correctness(self):
        self.assertEqual(self.gate().execute(), 0)
        for key in ("plan", "toolchain", "environment"):
            inputs = self.inputs()
            inputs[key] = "changed-" + key
            gate = self.gate(inputs)
            self.assertEqual(gate.execute(), 0)
            self.assertFalse(gate.manifest["stages"]["correctness"]["reused"])
        (self.root / "baseline.csv").write_text("different baseline\n")
        changed = self.gate()
        self.assertEqual(changed.execute(), 0)
        self.assertFalse(changed.manifest["stages"]["correctness"]["reused"])

    def test_tampered_log_is_not_reused(self):
        first = self.gate()
        self.assertEqual(first.execute(), 0)
        receipt = json.loads((self.root / first.manifest["stages"]["correctness"]["receipt"]).read_text())
        (self.root / receipt["log"]).write_text("forged pass\n")
        second = self.gate()
        self.assertEqual(second.execute(), 0)
        self.assertFalse(second.manifest["stages"]["correctness"]["reused"])

    def test_interrupted_latest_attempt_supersedes_old_pass(self):
        first = self.gate()
        self.assertEqual(first.execute(), 0)
        receipt = json.loads((self.root / first.manifest["stages"]["correctness"]["receipt"]).read_text())
        receipt.update(status=None, started=time.time() + 1)
        release.atomic_json(first.directory / "interrupted-correctness.json", receipt)
        second = self.gate()
        self.assertEqual(second.execute(), 0)
        self.assertFalse(second.manifest["stages"]["correctness"]["reused"])

    def test_new_failure_cannot_fall_back_to_old_pass(self):
        self.assertEqual(self.gate().execute(), 0)
        (self.root / "refuse-correctness").touch()
        self.assertEqual(self.gate(fresh=True).execute(), 1)
        self.assertEqual(self.gate().execute(), 1)

    def test_expired_missing_and_schema_mismatched_receipts_refuse(self):
        gate = self.gate()
        self.assertEqual(gate.execute(), 0)
        receipt = json.loads((self.root / gate.manifest["stages"]["correctness"]["receipt"]).read_text())
        expected = receipt["identity"]
        self.assertTrue(release.reusable(receipt, expected, self.root))
        self.assertFalse(release.reusable(receipt, expected, self.root, receipt["finished"] + release.MAX_AGE + 1))
        self.assertFalse(release.reusable({**receipt, "schema": -1}, expected, self.root))
        self.assertFalse(release.reusable({**receipt, "log": "missing.log"}, expected, self.root))
        self.assertFalse(release.reusable({}, expected, self.root))

    def test_evidence_and_plan_notes_preserve_source_identity(self):
        initial = release.source_identity(self.root)
        for name in ("docs/plans/999-next-release.md", "docs/masterplans/999-next-initiative.md"):
            path = self.root / name
            path.parent.mkdir(parents=True)
            path.write_text("execution notes\n")
            self.git("add", name)
            self.assertEqual(initial, release.source_identity(self.root))
        evidence = self.root / release.EVIDENCE / "result.json"
        evidence.parent.mkdir(parents=True)
        evidence.write_text("{}\n")
        self.git("add", str(evidence.relative_to(self.root)))
        self.assertEqual(initial, release.source_identity(self.root))

    def test_policy_documents_and_code_inside_plan_directories_are_inputs(self):
        initial = release.source_identity(self.root)
        for name in ("docs/adr/policy.md", "docs/plans/fixture.hs"):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("material input\n")
            self.git("add", name)
            self.assertNotEqual(initial, release.source_identity(self.root))
            self.git("reset", "-q", "HEAD", "--", name)

    def test_interrupted_gate_has_an_unaccepted_manifest(self):
        gate = self.gate()
        manifest = json.loads(gate.path.read_text())
        self.assertFalse(manifest.get("accepted", False))
        with self.assertRaisesRegex(RuntimeError, "not accepted"):
            release.check_manifest(gate.path, self.inputs(), self.root)

    def test_uncommitted_candidate_refuses(self):
        (self.root / "baseline.csv").write_text("uncommitted change\n")
        with self.assertRaisesRegex(RuntimeError, "Commit the candidate"):
            release.require_clean(self.root)

    def test_dirty_corpus_refuses_before_any_compilation(self):
        corpus = self.root / "keiro-dsl/test/Main.hs"
        corpus.parent.mkdir(parents=True)
        corpus.write_text("uncommitted edit\n")
        with patch.object(release, "run") as command, patch.object(release, "version", return_value="0.22.0.0"):
            with self.assertRaisesRegex(RuntimeError, "before compiling"):
                release.prepare(self.root)
            command.assert_not_called()

    def test_blueprint_on_feature_branch_does_not_count_as_published(self):
        blueprint = self.root / "blueprints/example/blueprint.dhall"
        blueprint.parent.mkdir(parents=True)
        blueprint.write_text("published payload\n")
        self.git("add", str(blueprint.relative_to(self.root)))
        self.git("commit", "-qm", "test: publish blueprint")
        origin = self.root / ".git/control-origin.git"
        self.git("init", "--bare", "-q", str(origin))
        self.git("--git-dir", str(origin), "symbolic-ref", "HEAD", "refs/heads/published")
        self.git("remote", "add", "origin", str(origin))
        self.git("push", "-q", "origin", "HEAD:published")
        release.published_blueprint(self.root, "blueprints/example")
        blueprint.write_text("feature-only payload\n")
        self.git("add", str(blueprint.relative_to(self.root)))
        self.git("commit", "-qm", "test: feature-only prerequisite")
        self.git("push", "-q", "origin", "HEAD:feature")
        with self.assertRaisesRegex(RuntimeError, "published default branch"):
            release.published_blueprint(self.root, "blueprints/example")

    def test_concurrent_writer_refuses(self):
        script = Path(release.__file__).resolve()
        code = (f"import sys; sys.path.insert(0, {str(script.parent)!r}); "
                f"from release_workflow import workspace_lock; from pathlib import Path; "
                f"lock=workspace_lock(Path({str(self.root)!r})); lock.__enter__()")
        with release.workspace_lock(self.root):
            result = subprocess.run([sys.executable, "-c", code], text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Another release/build writer", result.stderr)
        with release.workspace_lock(self.root):
            pass

    def test_manifest_refuses_later_failed_attempt(self):
        first = self.gate()
        self.assertEqual(first.execute(), 0)
        release.check_manifest(first.path, self.inputs(), self.root)
        (self.root / "refuse-correctness").touch()
        self.assertEqual(self.gate(fresh=True).execute(), 1)
        with self.assertRaisesRegex(RuntimeError, "later correctness attempt"):
            release.check_manifest(first.path, self.inputs(), self.root)

    def test_mutation_during_successful_command_refuses_acceptance(self):
        (self.root / "justfile").write_text('_verify:\n    @echo mutated >> baseline.csv\n_release-verify: _verify\n')
        gate = self.gate()
        self.assertEqual(gate.execute(), 1)
        self.assertEqual(gate.manifest["stages"]["correctness"]["status"], 1)

    def test_runtime_flags_and_database_url_invalidate_identity_but_nix_scratch_does_not(self):
        config = self.root / "cabal.config"
        config.write_text("repository hackage.haskell.org\n")
        def tool_output(args, root):
            return str(config) if args[:2] == ["cabal", "path"] else "fixed-tool-output"
        with patch.object(release, "output", side_effect=tool_output):
            # Exercise real config/environment hashing without toolchain probes.
            with patch.object(release, "source_identity", return_value="fixed-source"):
                original = release.identity(self.root, {"install-plan": []})
                for key in ("CFLAGS", "DATABASE_URL", "KEIRO_RETENTION_REPORT_ONLY", "GHC_OPTIONS"):
                    with self.subTest(key=key), patch.dict(os.environ, {key: "changed"}):
                        self.assertNotEqual(original, release.identity(self.root, {"install-plan": []}))
                with patch.dict(os.environ, {"NIX_BUILD_TOP": "/new/scratch", "NIX_LOG_FD": "99"}):
                    self.assertEqual(original, release.identity(self.root, {"install-plan": []}))


class RerunAttribution(GateFixture, unittest.TestCase):
    """A rejected candidate is rerun only after its failure is attributed."""

    def setUp(self):
        super().setUp()
        bench = self.root / "scripts/bench-regression.sh"
        # A refused guard also writes the guard's result, as bench_guard does.
        bench.write_text(
            '#!/bin/sh\necho "$1" >> calls\n'
            'if [ -f "refuse-$1" ]; then mkdir -p "$KEIRO_BENCH_OUTPUT_DIRECTORY"; '
            'printf \'{"group": "%s", "status": "%s"}\' "$1" "$(cat refuse-$1)" '
            '> "$KEIRO_BENCH_OUTPUT_DIRECTORY/result.json"; exit 1; fi\n')
        self.git("commit", "-qam", "test: guards write their result")

    def rejected(self, guard="inbox", result="regression"):
        (self.root / f"refuse-{guard}").write_text(result)
        gate = self.gate()
        self.assertEqual(gate.execute(), 1)
        (self.root / f"refuse-{guard}").unlink()
        return gate

    def attribute(self, gate, stages, manifest_sha256=None):
        record = {"manifest": str(gate.path.relative_to(self.root)),
                  "manifest_sha256": manifest_sha256 or release.file_digest(gate.path), "stages": stages}
        path = gate.path.with_name(gate.path.name.removesuffix("-manifest.json") + "-attribution.json")
        release.atomic_json(path, record)
        return path

    def evidence(self, name, value):
        path = self.root / release.EVIDENCE / name
        release.atomic_json(path, value)
        return str(path.relative_to(self.root))

    def entry(self, classification="flaky-test", evidence=None):
        return {"classification": classification, "statement": "The inbox case timed out on a loaded machine.",
                "evidence": evidence or [self.evidence("inbox-note.json", {"load": "high"})]}

    def test_a_rerun_of_a_rejected_candidate_requires_an_attribution(self):
        gate = self.rejected()
        with self.assertRaisesRegex(RuntimeError, gate.path.name.removesuffix("-manifest.json") + "-attribution.json"):
            release.attribution_supersedes(self.root, self.inputs())

    def test_an_interrupted_run_needs_no_attribution(self):
        gate = self.gate()
        self.assertEqual(gate.stage("correctness", release.CORRECTNESS), 0)
        self.assertNotIn("accepted", json.loads(gate.path.read_text()))
        self.assertEqual(release.attribution_supersedes(self.root, self.inputs()), [])

    def test_a_changed_candidate_needs_no_attribution(self):
        self.rejected()
        (self.root / "baseline.csv").write_text("fixed candidate\n")
        self.git("commit", "-qam", "fix: the candidate")
        self.assertEqual(release.attribution_supersedes(self.root, self.inputs()), [])

    def test_matching_is_on_source_not_on_the_whole_identity(self):
        self.rejected()
        inputs = self.inputs()
        inputs["environment"] = "after a reboot"
        with self.assertRaisesRegex(RuntimeError, "attribution.json"):
            release.attribution_supersedes(self.root, inputs)

    def test_an_attribution_must_cover_every_failed_stage_with_evidence(self):
        gate = self.rejected()
        cases = [
            ({}, "failed stage inbox has no entry"),
            ({"inbox": {**self.entry(), "classification": "bad luck"}}, "classification must be one of"),
            ({"inbox": {**self.entry(), "statement": ""}}, "statement must be one sentence"),
            ({"inbox": {**self.entry(), "evidence": []}}, "evidence must list at least one path"),
            ({"inbox": {**self.entry(), "evidence": ["baseline.csv"]}}, "does not exist under"),
        ]
        for stages, message in cases:
            with self.subTest(message=message):
                self.attribute(gate, stages)
                with self.assertRaisesRegex(RuntimeError, message):
                    release.attribution_supersedes(self.root, self.inputs())
        self.attribute(gate, {"inbox": self.entry()}, manifest_sha256="0" * 64)
        with self.assertRaisesRegex(RuntimeError, "manifest_sha256"):
            release.attribution_supersedes(self.root, self.inputs())

    def test_a_confirmed_regression_is_environmental_only_with_a_same_source_control(self):
        gate = self.rejected(result="regression")
        commit = gate.manifest["commit"]
        self.attribute(gate, {"inbox": self.entry("environmental")})
        with self.assertRaisesRegex(RuntimeError, "same-source control"):
            release.attribution_supersedes(self.root, self.inputs())
        other = self.evidence("control-other/result.json", {
            "group": "inbox", "candidate_commit": commit, "reference_source": "f" * 40, "candidate_clean": True})
        self.attribute(gate, {"inbox": self.entry("environmental", [other])})
        with self.assertRaisesRegex(RuntimeError, "same-source control"):
            release.attribution_supersedes(self.root, self.inputs())
        control = self.evidence("control-same/result.json", {
            "group": "inbox", "candidate_commit": commit, "reference_source": commit, "candidate_clean": True})
        self.attribute(gate, {"inbox": self.entry("environmental", [str(Path(control).parent)])})
        self.assertEqual(len(release.attribution_supersedes(self.root, self.inputs())), 1)

    def test_an_inconclusive_guard_may_be_environmental_without_a_control(self):
        gate = self.rejected(result="inconclusive")
        self.attribute(gate, {"inbox": self.entry("environmental")})
        self.assertEqual(len(release.attribution_supersedes(self.root, self.inputs())), 1)

    def test_an_attributed_rerun_records_what_it_supersedes(self):
        gate = self.rejected()
        attribution = self.attribute(gate, {"inbox": self.entry()})
        supersedes = release.attribution_supersedes(self.root, self.inputs())
        rerun = release.Gate(self.root, self.inputs(), supersedes=supersedes)
        self.assertEqual(rerun.execute(), 0)
        self.assertEqual(rerun.manifest["supersedes"], [{
            "manifest": str(gate.path.relative_to(self.root)), "manifest_sha256": release.file_digest(gate.path),
            "attribution": str(attribution.relative_to(self.root)),
            "attribution_sha256": release.file_digest(attribution)}])
        release.check_manifest(rerun.path, self.inputs(), self.root)
        record = json.loads(attribution.read_text())
        record["stages"]["inbox"]["statement"] = "Rewritten after the fact."
        release.atomic_json(attribution, record)
        with self.assertRaisesRegex(RuntimeError, "Superseded attribution changed"):
            release.check_manifest(rerun.path, self.inputs(), self.root)

    def test_the_manifest_binds_the_commit_it_measured(self):
        inputs = self.inputs()
        gate = self.gate(inputs)
        self.assertEqual(gate.execute(), 0)
        notes = self.root / "docs/plans/1-note.md"
        notes.parent.mkdir(parents=True)
        notes.write_text("Recorded the gate.\n")
        self.git("add", "docs")
        self.git("commit", "-qm", "docs: record the gate")
        release.check_manifest(gate.path, inputs, self.root)
        (self.root / "README").write_text("changed after the gate\n")
        self.git("add", "README")
        self.git("commit", "-qm", "docs: change after the gate")
        with self.assertRaisesRegex(RuntimeError, "changes tested source since the gate's commit .*README"):
            release.check_manifest(gate.path, inputs, self.root)
        self.git("reset", "-q", "--hard", gate.manifest["commit"] + "~1")
        with self.assertRaisesRegex(RuntimeError, "is not an ancestor of HEAD"):
            release.check_manifest(gate.path, inputs, self.root)

    def test_the_stage_count_follows_the_guards(self):
        gate = self.gate()
        self.assertEqual(gate.execute(), 0)
        manifest = json.loads(gate.path.read_text())
        del manifest["stages"]["inbox"]
        release.atomic_json(gate.path, manifest)
        with self.assertRaisesRegex(RuntimeError, f"all {len(release.GUARDS) + 1} stages"):
            release.check_manifest(gate.path, self.inputs(), self.root)


class ConsumerControls(unittest.TestCase):
    def test_truncated_metadata_is_refetched_not_accepted_as_partial_json(self):
        # Even a partial body containing valid JSON must be fetched again.
        truncated = release.http.client.IncompleteRead(b'{"1.0":"normal"}')
        with patch.object(release.urllib.request, "urlopen", side_effect=[truncated, io.BytesIO(b'{"1.0":"normal"}')]) as request:
            with patch.object(release.time, "sleep") as sleep:
                release.check_publication(("example", "1.0"))
            self.assertEqual(request.call_count, 2)
            sleep.assert_called_once_with(1)

    def test_metadata_transport_retries_are_bounded(self):
        with patch.object(release.urllib.request, "urlopen", side_effect=release.http.client.IncompleteRead(b"partial")) as request:
            with patch.object(release.time, "sleep") as sleep:
                with self.assertRaisesRegex(RuntimeError, "example after 3 attempts"):
                    release.check_publication(("example", "1.0"))
            self.assertEqual(request.call_count, 3)
            self.assertEqual([c.args[0] for c in sleep.call_args_list], [1, 2])

    def test_missing_or_unpreferred_release_is_not_retried(self):
        missing = release.urllib.error.HTTPError("https://hackage.haskell.org/package/example.json", 404, "missing", {}, None)
        for response in (missing, io.BytesIO(b'{"1.0":"unpreferred"}')):
            with patch.object(release.urllib.request, "urlopen", side_effect=[response]) as request:
                with patch.object(release.time, "sleep") as sleep:
                    with self.assertRaises(RuntimeError):
                        release.check_publication(("example", "1.0"))
                self.assertEqual(request.call_count, 1)
                sleep.assert_not_called()

    def test_database_is_removed_when_migration_fails(self):
        failure = subprocess.CalledProcessError(1, ["migrator"])
        with tempfile.TemporaryDirectory() as scratch, patch.object(consumer.subprocess, "run", side_effect=[None, failure, None]) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                consumer.health_check("server", "migrator", Path(scratch), Path(scratch), io.StringIO())
            created = run.call_args_list[0].args[0]
            dropped = run.call_args_list[-1].args[0]
            self.assertEqual(created[0], "createdb")
            self.assertEqual(dropped[0], "dropdb")
            self.assertEqual(created[-1], dropped[-1])
            self.assertTrue(created[-1].startswith("keiro_release_"))

    def test_health_check_reads_readiness_and_compares_it_exactly(self):
        class Server:
            def __init__(self):
                self.stdout = io.StringIO("4321\n")

            def poll(self):
                return None

            def send_signal(self, _signal):
                pass

            def wait(self, timeout=None):
                return 0

        for body, accepted in (({"status": "ok", "schema_drift": [], "mutations_enabled": False}, True),
                               ({"status": "ok", "mutations_enabled": False}, False)):
            with tempfile.TemporaryDirectory() as scratch, \
                    patch.object(consumer.subprocess, "run"), \
                    patch.object(consumer.subprocess, "Popen", return_value=Server()), \
                    patch.object(consumer.select, "select", side_effect=lambda readers, *_: (readers, [], [])), \
                    patch.object(consumer.urllib.request, "urlopen",
                                 return_value=io.BytesIO(json.dumps(body).encode())) as request:
                if accepted:
                    self.assertEqual(consumer.health_check("server", "migrator", Path(scratch), Path(scratch), io.StringIO()), body)
                else:
                    with self.assertRaises(RuntimeError):
                        consumer.health_check("server", "migrator", Path(scratch), Path(scratch), io.StringIO())
                self.assertEqual(request.call_args.args[0], "http://127.0.0.1:4321/keiro/ready")

    def test_default_dependency_closure_ignores_unreachable_git_pins(self):
        units = [
            {"id": "root", "pkg-name": "keiro", "type": "configured", "component-name": "lib", "depends": ["dep"]},
            {"id": "dep", "pkg-name": "published", "pkg-version": "1.0", "type": "configured",
             "pkg-src": {"type": "repo-tar", "repo": {"uri": "https://hackage.haskell.org/"}}},
            {"id": "manual-off", "pkg-name": "codd", "pkg-version": "1.0", "type": "configured",
             "pkg-src": {"type": "source-repo"}},
        ]
        self.assertEqual(release.published_dependencies({"install-plan": units}), {("published", "1.0")})
        units[0]["depends"].append("manual-off")
        with self.assertRaisesRegex(RuntimeError, "not a Hackage release"):
            release.published_dependencies({"install-plan": units})

    def plan(self, mode="published"):
        return {"install-plan": [{"type": "configured", "pkg-name": p, "pkg-version": "0.22.0.0",
                                 "pkg-src": {"type": "repo-tar" if mode == "published" else "local-tar",
                                             "repo": {"uri": "https://hackage.haskell.org/"}}}
                                for p in release.PACKAGES]}

    def test_exact_cohort_and_expected_sources_required(self):
        for mode in ("published", "staged"):
            consumer.validate_plan(self.plan(mode), "0.22.0.0", mode)
        for change in ("wrong-version", "local-checkout", "omitted-package", "http-mirror"):
            plan = self.plan()
            if change == "wrong-version":
                plan["install-plan"][0]["pkg-version"] = "0.21.0.0"
            elif change == "local-checkout":
                plan["install-plan"][0]["pkg-src"]["type"] = "local"
            elif change == "omitted-package":
                plan["install-plan"].pop()
            else:
                plan["install-plan"][0]["pkg-src"]["repo"]["uri"] = "http://hackage.haskell.org/"
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                consumer.validate_plan(plan, "0.22.0.0", "published")

    def test_retries_index_solving_with_a_bound(self):
        calls = []
        sleeps = []
        def fail(command, check=True):
            calls.append(command)
            return 1 if "--dry-run" in command else 0
        # The bound and delay are the module's constants, so widening the
        # index-lag window does not silently invalidate this test.
        with self.assertRaisesRegex(RuntimeError, f"after {consumer.ATTEMPTS} attempt"):
            consumer.solve(["cabal"], Path("proof"), "published", fail, sleeps.append)
        self.assertEqual(len(calls), 2 * consumer.ATTEMPTS)
        self.assertEqual(sleeps, [consumer.INDEX_DELAY] * (consumer.ATTEMPTS - 1))
        self.assertTrue(all("--dry-run" in c for c in calls if "build" in c))

    def test_staged_solve_is_not_retried(self):
        calls = []
        def fail(command, check=True):
            calls.append(command)
            return 1 if "--dry-run" in command else 0
        with self.assertRaisesRegex(RuntimeError, "after 1 attempt"):
            consumer.solve(["cabal"], Path("proof"), "staged", fail, lambda _: self.fail("unexpected sleep"))
        self.assertEqual(len(calls), 2)

    def test_https_config_replaces_global_configuration(self):
        config = consumer.cabal_config(Path("/tmp/isolated-release"))
        self.assertIn("url: https://hackage.haskell.org/", config)
        self.assertIn("secure: True", config)
        self.assertIn("remote-repo-cache: /tmp/isolated-release/package-cache", config)
        self.assertNotIn("http://", config)


if __name__ == "__main__":
    unittest.main()
