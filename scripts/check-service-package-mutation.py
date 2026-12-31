#!/usr/bin/env python3
"""Build a frozen service, require real workflow and mapped fact failures, and
prove only explicit acceptance changes the application-owned expectations.

The historical 0.28/0.29 baseline must pass unchanged. In a separate disposable
copy we add and retire a consumer of a shared type, check both runner modes,
and compare the accepted source byte for byte. Finally restore the fixture and
require the original passing target again.

Only a runtime failure with the expected evidence is an acceptable negative result; a
compiler, solver, or missing-library error fails the proof. The copy, its Cabal
project, and its build directory live under
dist-conformance/service-package/<configuration>/ and are reused, so a repeat
run recompiles only what changed. The project builds the sibling keiro and
keiro-core sources with every external package pinned to the repository's
active install plan, and fails if the proof solved a different external unit.

See docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "keiro-dsl" / "test" / "conformance-service-package"
PACKAGE_DIRECTORY = "runtime/src/keiro-dsl-conformance.workspace.workspace-proof"
EXPECTATIONS = PACKAGE_DIRECTORY + "/src/KeiroConformance/Expectations.hs"
# Both release tags contain the same Expectations.hs (Git blob 485810c3).
FROZEN = "96750b4c0da26da9e0ed82cd57f0bcd3f883a7ad761a43e6057039da8cae05d5"
SPECIFICATION = "domain/evidence.keiro"
ORIGINAL_FACT = 'name "workspace-proof-workflow"'
MUTATED_FACT = 'name "workspace-proof-workflow-v2"'
EXPECTED_FAILURE = (
    'FAIL  workflow/WorkspaceProofWorkflow/name expected="workspace-proof-workflow" '
    'actual="workspace-proof-workflow-v2"'
)
TARGET = "keiro-workspace-proof-conformance"
LOCAL_SOURCES = ("keiro", "keiro-core")
COMMAND_TIMEOUT = 3600
COMPILE_LINE = re.compile(r"^\[\s*\d+ of \d+\] Compiling ", re.MULTILINE)


def load_workspace_helper():
    spec = importlib.util.spec_from_file_location("conformance_workspace", ROOT / "scripts" / "conformance-workspace.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules["conformance_workspace"] = module
    spec.loader.exec_module(module)
    return module


class ProofFailure(RuntimeError):
    pass


def run(command, log, *, cwd=ROOT):
    """Run an argument list, append its output to log, and return (code, output)."""
    started = time.monotonic()
    try:
        completed = subprocess.run(command, cwd=cwd, text=True, capture_output=True, timeout=COMMAND_TIMEOUT)
    except subprocess.TimeoutExpired as error:
        raise ProofFailure(f"timed out after {COMMAND_TIMEOUT}s: {' '.join(command)}") from error
    output = (completed.stdout or "") + (completed.stderr or "")
    with log.open("a") as handle:
        handle.write(f"$ {' '.join(command)}\n{output}\n[exit {completed.returncode} after "
                     f"{time.monotonic() - started:.1f}s]\n\n")
    return completed.returncode, output


def resolve_dsl_executable(explicit, log):
    if explicit:
        path = Path(explicit).resolve()
        if not path.is_file():
            raise ProofFailure(f"--dsl-executable {path} does not exist")
        return path
    code, output = run(["cabal", "build", "-v1", "keiro-dsl:exe:keiro-dsl"], log)
    if code != 0:
        raise ProofFailure("could not build keiro-dsl:exe:keiro-dsl\n" + output)
    code, output = run(["cabal", "list-bin", "-v0", "keiro-dsl:exe:keiro-dsl"], log)
    if code != 0:
        raise ProofFailure("could not resolve keiro-dsl:exe:keiro-dsl\n" + output)
    return Path(output.strip().splitlines()[-1])


def active_plan(log):
    """The repository's install plan, refreshed when its inputs are newer."""
    plan = ROOT / "dist-newstyle" / "cache" / "plan.json"
    inputs = [ROOT / "cabal.project"] + [ROOT / name / f"{name}.cabal" for name in LOCAL_SOURCES]
    if not plan.exists() or any(path.stat().st_mtime > plan.stat().st_mtime for path in inputs):
        code, output = run(["cabal", "build", "all", "--dry-run"], log)
        if code != 0:
            raise ProofFailure("could not refresh the active install plan\n" + output)
    return json.loads(plan.read_text())


def external_units(plan):
    return {unit["id"]: unit for unit in plan["install-plan"] if unit.get("style") != "local"}


def project_policy():
    """cabal.project without its packages field: flags, constraints, and source policy."""
    kept, skipping = [], False
    for line in (ROOT / "cabal.project").read_text().splitlines():
        if re.match(r"^packages\s*:", line):
            skipping = True
            continue
        if skipping and (line.startswith((" ", "\t")) or not line.strip()):
            continue
        skipping = False
        kept.append(line)
    return "\n".join(kept).strip()


def project_text(workspace_path, plan):
    copied = workspace_path / "fixture"
    packages = [ROOT / name for name in LOCAL_SOURCES] + [copied / "runtime", copied / PACKAGE_DIRECTORY]
    seen = {}
    for unit in external_units(plan).values():
        seen.setdefault(unit["pkg-name"], set()).add(
            (unit["pkg-version"], json.dumps(unit.get("flags") or {}, sort_keys=True)))
    constraints = []
    # A package solved at two versions (for example a setup dependency) cannot
    # take one `any.` pin; the external-unit comparison still covers it.
    for name, choices in sorted(seen.items()):
        if len(choices) != 1:
            continue
        version, flags = next(iter(choices))
        flags = json.loads(flags)
        constraints.append(f"any.{name} =={version}")
        if flags:
            constraints.append(f"any.{name} " + " ".join(("+" if on else "-") + flag
                                                         for flag, on in sorted(flags.items())))
    return "\n".join(
        ["-- Generated by scripts/check-service-package-mutation.py; do not edit.", "packages:"]
        + [f"  {path}" for path in packages]
        + [""]
        # Cabal's solver enables the test and benchmark stanzas of local
        # packages when it can. Those of keiro and keiro-core need
        # keiro-test-support and keiro-migrations, which this project does not
        # list, so the solver would take them from Hackage. The proof builds
        # only the runtime libraries, so their stanzas stay off.
        + [line for name in LOCAL_SOURCES
           for line in (f"package {name}", "  tests: False", "  benchmarks: False", "")]
        + ["-- Policy copied from the repository's cabal.project.", project_policy(), "",
           "-- Every external unit pinned to the repository's active install plan.", "constraints:"]
        + [f"  {line}," for line in constraints[:-1]] + [f"  {constraints[-1]}", ""]
    )


def write_if_changed(path, text):
    if path.exists() and path.read_text() == text:
        return
    path.write_text(text)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class Proof:
    def __init__(self, helper, workspace, dsl, log):
        self.helper = helper
        self.workspace = workspace
        self.copied = workspace.path / "fixture"
        self.manifest = workspace.path / "fixture.manifest.json"
        self.project = workspace.path / "service-package.project"
        self.dsl = dsl
        self.log = log

    def restore(self):
        report = self.helper.sync_owned_tree(FIXTURE, self.copied, self.manifest)
        with self.log.open("a") as handle:
            handle.write(f"fixture sync: {report.summary()}; copied {list(report.copied)}\n\n")
        return report

    def scaffold(self, *, force=False, out="runtime/src"):
        command = [str(self.dsl), "scaffold", "service.keiro-workspace", "--out", str(out)]
        if force:
            command.append("--force-generated-overwrite")
        code, output = run(command, self.log, cwd=self.copied)
        if code:
            raise ProofFailure("scaffold failed\n" + output)

    def conformance(self, full=False):
        command = ["cabal", "test", f"--project-file={self.project}", f"--builddir={self.workspace.build}",
                   "--test-show-details=direct", TARGET]
        if full:
            command.append("--test-options=--behavior-complete")
        baseline = self.baseline_state()
        result = run(command, self.log)
        if baseline != self.baseline_state():
            raise ProofFailure("the runner wrote Expectations.hs")
        return result

    def baseline_state(self):
        path = self.copied / EXPECTATIONS
        return path.read_bytes(), path.stat().st_mtime_ns

    def accept(self, expected):
        def snapshot():
            return {p: (sha256(p), p.stat().st_mtime_ns) for p in self.copied.rglob("*")
                    if p.is_file() and p != self.copied / EXPECTATIONS}

        original, others = self.baseline_state(), snapshot()
        code, output = run([str(self.dsl), "accept-conformance", "service.keiro-workspace",
                            "--out", "runtime/src"], self.log, cwd=self.copied)
        if code or expected not in output or EXPECTATIONS not in output:
            raise ProofFailure(f"expected acceptance {expected!r}\n" + output)
        if others != snapshot():
            raise ProofFailure("acceptance touched files outside the baseline")
        if expected == "unchanged" and original != self.baseline_state():
            raise ProofFailure("no-op acceptance wrote the baseline")

    def require_delta(self, sign, full=False):
        code, output = self.conformance(full)
        expected = ["FAIL  mapped-surface/PropertyValues",
                    f"  {sign} consequence consumer-build:Gamma",
                    f"  {sign} consequence snapshot-hydration:Gamma"]
        expected += [f"  {sign} path snapshot-register/Gamma/Gamma register slot{i} : PropertyValues"
                     for i in range(1, 9)]
        report = [line for line in output.splitlines()
                  if line.startswith(("FAIL  mapped-surface/", "  + ", "  - ", "  ~ "))]
        if not code or report != expected or "consumer-build:Alpha" in output:
            raise ProofFailure("expected exactly one mapped runtime delta\n" + output)
        if full:
            for key in ("Alpha/behavior/missing/", "Alpha/behavior/stale/", "Beta/behavior/pending/"):
                if "FAIL  aggregate/" + key not in output:
                    raise ProofFailure("full mode lost " + key + "\n" + output)

    def reconcile(self):
        # Keep the fixture's private support modules in addition to the
        # scaffold inventory, including when the new consumer is retired.
        fragment = self.copied / "runtime/src/keiro-dsl-cabal-fragment.workspace.workspace-proof.txt"
        cabal = self.copied / "runtime/keiro-dsl-conformance-service-runtime.cabal"
        private = fragment.read_text().split("other-modules:\n")[1].split("\n\n")[0].split()
        private.extend(["Proof.WorkspaceProof.AssignmentDomain", "Proof.WorkspaceProof.AssignmentSupport"])
        text = cabal.read_text()
        start = text.index("  other-modules:\n") + len("  other-modules:\n")
        end = text.index("  build-depends:", start)
        write_if_changed(cabal, text[:start] + "".join(f"    {name}\n" for name in private) + text[end:])

    def require_exact_failures(self):
        # Give each association error a fresh copy of the accepted list.
        path = self.copied / EXPECTATIONS
        original = path.read_text()
        assignment = "Assignment register values : PropertyValues"
        cases = [
            (original.replace("/Assignment/PropertyValues/", "/Wrong/PropertyValues/"),
             [f"- path snapshot-register/Wrong/{assignment}", f"+ path snapshot-register/Assignment/{assignment}"]),
            (original.replace('  ]', '  , ("workflow/obsolete", "old")\n  ]'),
             ['FAIL  workflow/obsolete expected="old" actual=<missing>']),
            (original.replace('snapshot-hydration:Assignment"', 'snapshot-hydration:Assignment;projection-operation:old"'),
             [f'~ path snapshot-register/Assignment/{assignment} expected=";projection-operation:old" actual=""']),
        ]
        for changed, diagnostics in cases:
            try:
                path.write_text(changed)
                code, output = self.conformance()
                if not code or not all(message in output for message in diagnostics):
                    raise ProofFailure(f"expected runtime evidence {diagnostics}\n" + output)
            finally:
                self.restore()
        print("service-package proof: wrong consumer, stale key and operation-only changes failed", flush=True)

    def shared_type(self, scratch, plan):
        self.restore()
        write_if_changed(self.project, project_text(scratch, plan))
        for name in ("alpha", "beta"):
            spec = self.copied / f"domain/{name}.keiro"
            slots = "".join(f"    slot{i} PropertyValues = initial\n" for i in range(1, 9))
            spec.write_text(spec.read_text().replace("  regs\n", "  regs\n" + slots))
        self.scaffold(out=scratch / "initial")
        fresh = scratch / "initial" / Path(EXPECTATIONS).relative_to("runtime/src")
        baseline = self.copied / EXPECTATIONS
        original = b"-- Reviewed by the workspace owner\n" + fresh.read_bytes() + b"\n-- End reviewed facts\n"
        saved = scratch / "reviewed.hs"
        saved.write_bytes(original)
        baseline.write_bytes(original)
        self.scaffold()
        self.reconcile()
        self.require_pass("17 accepted paths")
        manifest = self.copied / "service.keiro-workspace"
        source = manifest.read_text()
        gamma = self.copied / "domain/gamma.keiro"
        gamma.write_text((self.copied / "domain/beta.keiro").read_text().replace("Beta", "Gamma"))
        manifest.write_text(source + "spec domain/gamma.keiro\n")
        for force in (False, True):
            self.scaffold(force=force)
            if baseline.read_bytes() != original:
                raise ProofFailure(f"scaffold (force={force}) changed reviewed facts")
            self.reconcile()
            self.require_delta("+")
        self.require_delta("+", full=True)
        print("service-package proof: normal and forced scaffolds stayed red, both modes reported +8 paths", flush=True)
        self.accept("added=8 changed=17 removed=0")
        code, diff = run(["git", "diff", "--no-index", "--", str(saved), str(baseline)], self.log, cwd=scratch)
        if code != 1:
            raise ProofFailure("missing baseline diff\n" + diff)
        # Independently construct only the intended key/value substitutions
        # and insertions. The rest, including punctuation, must be identical.
        def value(names):
            return ",".join(f"{kind}:{name}" for kind in ("consumer-build", "snapshot-hydration") for name in names)
        owners = ["Alpha", "Assignment", "Beta"]
        old = value(owners)
        new = value(owners + ["Gamma"])
        expected = original.decode()
        if expected.count(f'"{old}"') != 17:
            raise ProofFailure("expected exactly 17 shared paths in the accepted input")
        expected = expected.replace(f'"{old}"', f'"{new}"')
        first_router = expected.index('  , ("router/')
        additions = "".join(f'  , ("mapped-surface/snapshot-register/Gamma/PropertyValues/'
                            f'Gamma register slot{i} : PropertyValues", "{new}")\n' for i in range(1, 9))
        expected = (expected[:first_router] + additions + expected[first_router:]).encode()
        if baseline.read_bytes() != expected:
            raise ProofFailure("unexpected edits to reviewed facts\n" + diff)
        self.require_pass("accepted 25 paths")
        self.accept("unchanged")
        self.check_solution(plan)
        print("service-package proof: +8 paths, 17 changed values, exact diff, accepted pass and no-op", flush=True)
        manifest.write_text(source)
        self.scaffold()
        self.reconcile()
        if baseline.read_bytes() != expected:
            raise ProofFailure("reverse scaffold changed reviewed facts")
        self.require_delta("-")
        self.accept("added=0 changed=17 removed=8")
        if baseline.read_bytes() != original:
            raise ProofFailure("reverse acceptance did not recover the reviewed bytes")
        self.require_pass("retired Gamma")
        print("service-package proof: -8 paths failed as expected, reverse acceptance recovered original bytes", flush=True)

    def require_pass(self, label):
        code, output = self.conformance()
        if code != 0:
            raise ProofFailure(f"{label}: the conformance runner did not pass\n" + output)
        return len(COMPILE_LINE.findall(output))

    def check_solution(self, plan):
        proof_plan = json.loads((self.workspace.build / "cache" / "plan.json").read_text())
        active = external_units(plan)
        foreign = sorted(set(external_units(proof_plan)) - set(active))
        if foreign:
            raise ProofFailure("the proof solved external units that the active plan does not use:\n  "
                               + "\n  ".join(foreign))
        return len(external_units(proof_plan))

    def mutate(self):
        path = self.copied / SPECIFICATION
        text = path.read_text()
        if text.count(ORIGINAL_FACT) != 1:
            raise ProofFailure(f"expected exactly one {ORIGINAL_FACT!r} in {SPECIFICATION}; the mutation no longer applies")
        path.write_text(text.replace(ORIGINAL_FACT, MUTATED_FACT))
        if path.read_text() == text:
            raise ProofFailure("the mutation did not change the specification")

    def execute(self, plan):
        if sha256(FIXTURE / EXPECTATIONS) != FROZEN:
            raise ProofFailure("the shared 0.28.0.0 and 0.29.0.0 upgrade input changed")
        self.restore()
        write_if_changed(self.project, project_text(self.workspace.path, plan))
        self.scaffold()
        if sha256(self.copied / EXPECTATIONS) != FROZEN:
            raise ProofFailure("upgrade scaffold changed the historical baseline")
        compiled = self.require_pass("baseline")
        self.accept("unchanged")
        units = self.check_solution(plan)
        print(f"service-package proof: 0.28/0.29 baseline pass and no-op ({compiled} modules compiled; {units} external units "
              f"match the active plan)", flush=True)
        accepted = sha256(self.copied / EXPECTATIONS)
        try:
            self.mutate()
            self.scaffold()
            if sha256(self.copied / EXPECTATIONS) != accepted:
                raise ProofFailure("scaffold rewrote the accepted Expectations.hs")
            code, output = self.conformance()
            if code == 0:
                raise ProofFailure("the mutated package passed; a changed workflow fact went unnoticed\n" + output)
            if EXPECTED_FAILURE not in output:
                raise ProofFailure("the mutated package failed without the expected runtime diagnostic "
                                   f"{EXPECTED_FAILURE!r}\n" + output)
            print(f"service-package proof: expected workflow-name mutation failure "
                  f"({len(COMPILE_LINE.findall(output))} modules compiled)", flush=True)
        finally:
            self.restore()
            if sha256(self.copied / EXPECTATIONS) != accepted:
                raise ProofFailure("restoration did not reproduce the accepted Expectations.hs")
        self.require_exact_failures()
        # A sync manifest cannot clean up files it never owned. Keep the
        # extra generated modules and separate project inside the scratch copy.
        with tempfile.TemporaryDirectory(dir=self.workspace.path) as directory:
            scratch = Path(directory)
            probe = Proof(self.helper, self.workspace, self.dsl, self.log)
            probe.copied = scratch / "fixture"
            probe.manifest = scratch / "fixture.manifest.json"
            probe.project = scratch / "service-package.project"
            try:
                probe.shared_type(scratch, plan)
            finally:
                probe.restore()
                self.restore()
        self.scaffold()
        compiled = self.require_pass("restored baseline")
        print(f"service-package proof: restored baseline pass ({compiled} modules compiled)", flush=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dsl-executable", help="an already built keiro-dsl executable to scaffold with")
    parser.add_argument("--no-wait", action="store_true", help="fail instead of waiting for a running proof")
    args = parser.parse_args(argv)
    helper = load_workspace_helper()
    try:
        metadata = helper.tool_metadata(["variant=service-package", "profiling=off"])
        with helper.locked_workspace(helper.DEFAULT_ROOT, "service-package", metadata, wait=not args.no_wait,
                                     announce=lambda message: print(message, file=sys.stderr, flush=True)) as area:
            log = area.logs / "proof.log"
            print(f"service-package proof: workspace {area.path.relative_to(ROOT)}; log {log.relative_to(ROOT)}",
                  flush=True)
            try:
                dsl = resolve_dsl_executable(args.dsl_executable, log)
                Proof(helper, area, dsl, log).execute(active_plan(log))
            except ProofFailure as failure:
                print(f"service-package proof: FAIL: {failure}", file=sys.stderr)
                print(f"service-package proof: full log {log}", file=sys.stderr)
                return 1
    except (helper.WorkspaceBusy, helper.ContainmentError, RuntimeError, OSError) as error:
        print(f"service-package proof: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("service-package proof: interrupted; the next run restores the fixture copy", file=sys.stderr)
        return 130
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
