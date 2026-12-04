#!/usr/bin/env python3
"""Repository proof that a changed workflow fact turns a service package red.

The fixture keiro-dsl/test/conformance-service-package holds a generated runtime
library, which exposes one conformance facade, and a separate generated test
package whose application-owned Expectations.hs is created once and never
rewritten (ADR-20). This proof copies the fixture into a persistent, locked
workspace and runs three steps against the copy:

  1. the pristine package builds and its conformance runner passes;
  2. renaming the workflow fact `workspace-proof-workflow` to
     `workspace-proof-workflow-v2` and re-scaffolding leaves Expectations.hs
     untouched, still compiles, and fails at run time with the exact
     expected-versus-actual line for that fact;
  3. restoring the authored inputs and re-scaffolding makes it pass again.

Only a runtime failure with that line is an acceptable negative result; a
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
import time

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "keiro-dsl" / "test" / "conformance-service-package"
PACKAGE_DIRECTORY = "runtime/src/keiro-dsl-conformance.workspace.workspace-proof"
EXPECTATIONS = PACKAGE_DIRECTORY + "/src/KeiroConformance/Expectations.hs"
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

    def scaffold(self):
        code, output = run([str(self.dsl), "scaffold", str(self.copied / "service.keiro-workspace"),
                            "--out", str(self.copied / "runtime" / "src")], self.log)
        if code != 0:
            raise ProofFailure("scaffold failed\n" + output)

    def conformance(self):
        return run(["cabal", "test", f"--project-file={self.project}", f"--builddir={self.workspace.build}",
                    "--test-show-details=direct", TARGET], self.log)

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
        self.restore()
        write_if_changed(self.project, project_text(self.workspace.path, plan))
        self.scaffold()
        compiled = self.require_pass("baseline")
        units = self.check_solution(plan)
        print(f"service-package proof: baseline pass ({compiled} modules compiled; {units} external units "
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
