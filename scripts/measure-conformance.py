#!/usr/bin/env python3
"""Time the DSL conformance gate's phases and record where compilation repeats.

Run from the repository root inside `nix develop`. Each scenario runs a fixed,
ordered list of phases `--runs` times. Every command's exit status, monotonic
elapsed time, and full output are kept under a run-specific directory beneath
dist-conformance/reports/, and the versioned JSON report written to `--output`
summarizes them. A failed phase fails the measurement; expected negative proofs
are judged by the proof scripts themselves, never by this tool.

Phases that edit tracked files run through `release_workflow.py locked`, one
phase at a time, so they cannot race another writer. The optional `--gate`
measurement runs `just verify` exactly as a maintainer would; this tool holds no
lock around it. See docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "dist-conformance" / "reports"
SCHEMA = 1
HEARTBEAT_SECONDS = 30
LOCKED = ["python3", "scripts/release_workflow.py", "locked", "--"]
SERVICE_EXAMPLE = "keeps Expectations fixed and turns the generated target red for a changed workflow fact"
BEHAVIOR_EXAMPLE = "keeps the default run free of witness evaluation and gates every witness only under --behavior-complete (plan 337)"
NO_AGGREGATES_EXAMPLE = "passes both runner modes for a service with no aggregates and rejects unknown options (plan 337)"

# Persistent build areas whose freshly written object files count as compilation.
BUILD_ROOTS = ("dist-newstyle", "dist-conformance/hydration", "dist-conformance/service-package")

COMPILE_LINE = re.compile(r"^\[\s*\d+ of \d+\] Compiling ")
LINK_LINE = re.compile(r"^\[\s*\d+ of \d+\] Linking |^Linking ")
UNIT_LINE = re.compile(r"^Building (library|test suite|executable|benchmark|foreign library)")
CONFIGURE_LINE = re.compile(r"^Configuring ")
PROFILE_LINE = re.compile(r"^Build profile: (.*)$")


def phase(name, command, *, role="target", overlaps=None, locked=False, note=None):
    return {
        "name": name,
        "command": (LOCKED + command) if locked else command,
        "role": role,
        "overlaps": overlaps,
        "note": note,
    }


def hspec_example(name, example):
    return phase(
        name,
        ["cabal", "test", "keiro-dsl:test:keiro-dsl-test", "--test-show-details=direct",
         "--test-options=--match \"" + example + "\""],
        role="timed",
        overlaps="dsl-test",
    )


COMMON_TIMED = [
    phase("initial-hole-proof", ["bash", "keiro-dsl/test/history-dependent-holes-mutation-test.sh"],
          role="timed", locked=True),
    phase("mapped-structural-enum-equality-proof",
          ["bash", "keiro-dsl/test/mapped-structural-enum-equality-mutation-test.sh"], role="timed", locked=True),
    phase("consumer-enum-literal-proof", ["bash", "keiro-dsl/test/consumer-enum-literal-sampling-test.sh"],
          role="timed", locked=True),
    phase("mapped-register-construction-proof",
          ["bash", "keiro-dsl/test/mapped-register-construction-mutation-test.sh"], role="timed", locked=True),
    phase("natural-wrapper-writes-proof",
          ["bash", "keiro-dsl/test/natural-wrapper-writes-mutation-test.sh"], role="timed", locked=True),
]


def cabal_phases(service_package):
    phases = [
        phase("dsl-build", ["cabal", "build", "keiro-dsl:tests"]),
        phase("dsl-test", ["cabal", "test", "keiro-dsl:tests"],
              note="includes every Hspec example timed separately below"),
        phase("corpus-check", ["scripts/check-conformance-corpus.sh"]),
        phase("process-mutation", ["bash", "keiro-dsl/test/process-reaction-mutation-test.sh"], locked=True),
        phase("hydration", ["bash", "keiro-dsl/test/process-hydration-test.sh"], locked=True),
        service_package,
        phase("checked-mapping-adoption", ["bash", "keiro-dsl/test/checked-mapping-adoption-test.sh"], locked=True),
        hspec_example("hspec-behavior-complete", BEHAVIOR_EXAMPLE),
        hspec_example("hspec-no-aggregates", NO_AGGREGATES_EXAMPLE),
    ]
    return phases + COMMON_TIMED


def scenarios():
    baseline_service = hspec_example("service-package", SERVICE_EXAMPLE)
    baseline_service["role"] = "target"
    reuse_service = phase("service-package", ["python3", "scripts/check-service-package-mutation.py"])
    return {
        "baseline": cabal_phases(baseline_service),
        "reuse": cabal_phases(reuse_service),
        "pilot": pilot_phases(),
    }


PILOT = ["python3", "scripts/run-buck2-conformance.py"]
PILOT_CASES = ("cold", "warm", "fixture", "runtime", "provenance")


def pilot_phases():
    """Cabal and Buck2 (per component, then per module) on the same five components.

    Each case is prepare (setup), build, test, restore (setup); a case's
    end-to-end time is its build plus its test. Selecting a Buck2 granularity
    regenerates the Buck2 files when it changes and is timed as generation.
    """
    phases = []
    for backend in ("cabal", "buck2-component", "buck2-module"):
        if backend != "cabal":
            granularity = backend.split("-", 1)[1]
            phases.append(phase(f"{backend}-generate", PILOT + ["prepare", "--granularity", granularity],
                                role="generation"))
        for case in PILOT_CASES:
            for stage in ("prepare", "build", "test", "restore"):
                if case in ("cold", "warm") and stage == "restore":
                    continue
                if case == "warm" and stage == "prepare":
                    continue
                phases.append(phase(f"{backend}-{case}-{stage}",
                                    PILOT + ["compare", "--backend", backend, "--case", case, "--stage", stage],
                                    role="target" if stage in ("build", "test") else "setup"))
    return phases


def capture(args):
    try:
        completed = subprocess.run(args, cwd=ROOT, text=True, capture_output=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as error:
        return f"unavailable: {error}"
    text = (completed.stdout or completed.stderr).strip()
    return text if completed.returncode == 0 else f"exit {completed.returncode}: {text}"


def cabal_jobs():
    config = capture(["cabal", "path", "--config-file"])
    try:
        for line in Path(config).read_text().splitlines():
            if re.match(r"^\s*jobs\s*:", line):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return "default"


def count_files(pattern_root, suffix, needle=None):
    total = 0
    for path in (ROOT / pattern_root).rglob("*" + suffix):
        if needle is None:
            total += 1
            continue
        try:
            with path.open(errors="replace") as handle:
                if needle in handle.read(4096):
                    total += 1
        except OSError:
            pass
    return total


def inventory():
    cabal_text = (ROOT / "keiro-dsl" / "keiro-dsl.cabal").read_text()
    suites = re.findall(r"^test-suite\s+(\S+)", cabal_text, re.MULTILINE)
    return {
        "dsl_test_suites": len(suites),
        "dsl_conformance_suites": sum("conformance" in suite for suite in suites),
        "generated_haskell_files": count_files("keiro-dsl/test", ".hs", "-- @generated by keiro-dsl"),
        "mutation_scripts": len(list((ROOT / "keiro-dsl" / "test").glob("*mutation*.sh"))),
        "dsl_rtsopts_N_mentions": len(re.findall(r"-with-rtsopts=[^\n]*-N", cabal_text)),
    }


def redacted_environment():
    keys = ("PGHOST", "PGPORT", "PGUSER", "PGDATABASE", "PGDATA")
    values = {key: os.environ[key] for key in keys if key in os.environ}
    for key in ("DATABASE_URL", "PG_CONNECTION_STRING", "PGPASSWORD"):
        if key in os.environ:
            values[key] = "<redacted>"
    return values


def metadata():
    status = capture(["git", "status", "--porcelain"])
    return {
        "commit": capture(["git", "rev-parse", "HEAD"]),
        "dirty_paths": [line for line in status.splitlines() if line.strip()],
        "ghc": capture(["ghc", "--numeric-version"]),
        "ghc_path": shutil.which("ghc"),
        "cabal": capture(["cabal", "--numeric-version"]),
        "cabal_jobs": cabal_jobs(),
        "platform": platform.platform(),
        "machine": platform.machine(),
        "cpu_count": os.cpu_count(),
        "python": platform.python_version(),
        "postgres": capture(["postgres", "--version"]),
        "postgres_environment": redacted_environment(),
        "postgres_provisioning": "ephemeral clusters created by keiro-test-support (EphemeralPg)",
        "in_nix_shell": os.environ.get("IN_NIX_SHELL"),
        "inventory": inventory(),
    }


def objects_written_since(start_wall):
    """Object files in persistent build areas modified after start_wall."""
    counts = {}
    for relative in BUILD_ROOTS:
        root = ROOT / relative
        if not root.exists():
            continue
        written = 0
        for directory, _subdirs, files in os.walk(root):
            for name in files:
                if name.endswith(".o"):
                    try:
                        if os.stat(os.path.join(directory, name)).st_mtime >= start_wall:
                            written += 1
                    except OSError:
                        pass
        counts[relative] = written
    return counts


def log_evidence(log_path):
    evidence = {"compiled_modules": 0, "link_steps": 0, "built_units": 0, "configured_units": 0,
                "build_profiles": []}
    with log_path.open(errors="replace") as handle:
        for raw in handle:
            line = raw.strip()
            if COMPILE_LINE.match(line):
                evidence["compiled_modules"] += 1
            elif LINK_LINE.match(line):
                evidence["link_steps"] += 1
            elif UNIT_LINE.match(line):
                evidence["built_units"] += 1
            elif CONFIGURE_LINE.match(line):
                evidence["configured_units"] += 1
            match = PROFILE_LINE.match(line)
            if match and match.group(1) not in evidence["build_profiles"]:
                evidence["build_profiles"].append(match.group(1))
    return evidence


def run_command(label, command, log_path):
    log_path.parent.mkdir(parents=True, exist_ok=True)
    print(f"==> {label}: {' '.join(command)}", flush=True)
    start_wall = time.time()
    start = time.monotonic()
    last_line = [""]
    with log_path.open("w") as log:
        process = subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, errors="replace")
        done = threading.Event()

        def heartbeat():
            while not done.wait(HEARTBEAT_SECONDS):
                elapsed = time.monotonic() - start
                print(f"    {label}: {elapsed:7.0f}s elapsed; last output: {last_line[0][:120]}", flush=True)

        thread = threading.Thread(target=heartbeat, daemon=True)
        thread.start()
        try:
            for line in process.stdout:
                log.write(line)
                if line.strip():
                    last_line[0] = line.strip()
            exit_code = process.wait()
        except KeyboardInterrupt:
            process.terminate()
            process.wait()
            raise
        finally:
            done.set()
    elapsed = time.monotonic() - start
    outcome = "pass" if exit_code == 0 else "fail"
    print(f"<== {label}: {outcome} (exit {exit_code}) in {elapsed:.1f}s; log {log_path.relative_to(ROOT)}",
          flush=True)
    return start_wall, elapsed, exit_code


def summarize(records, phases):
    summary = {}
    for spec in phases:
        rows = [row for row in records if row["phase"] == spec["name"]]
        times = [row["elapsed_seconds"] for row in rows if row["exit_code"] == 0]
        summary[spec["name"]] = {
            "role": spec["role"],
            "overlaps": spec["overlaps"],
            "runs": len(rows),
            "passed": len(times),
            "unexpected_failures": len(rows) - len(times),
            "median_seconds": round(statistics.median(times), 3) if times else None,
            "min_seconds": round(min(times), 3) if times else None,
            "max_seconds": round(max(times), 3) if times else None,
            "compiled_modules_per_run": [row["evidence"]["compiled_modules"] for row in rows],
            "objects_written_per_run": [sum(row["objects_written"].values()) for row in rows],
        }
    # Overlapping phases are reported, never added: dsl-test already contains them.
    independent = [s for s in phases if s["overlaps"] is None and s["role"] in ("target", "timed")]
    per_run = {}
    for row in records:
        if any(row["phase"] == spec["name"] for spec in independent):
            per_run.setdefault(row["run"], 0.0)
            per_run[row["run"]] += row["elapsed_seconds"]
    return summary, {str(run): round(total, 3) for run, total in sorted(per_run.items())}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenario", choices=sorted(scenarios()))
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--phases", help="comma-separated subset of phase names, in scenario order")
    parser.add_argument("--gate", action="store_true", help="also time one `just verify` after the runs")
    parser.add_argument("--list", action="store_true", help="print the scenario's phases and exit")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    phases = scenarios()[args.scenario]
    if args.phases:
        wanted = args.phases.split(",")
        unknown = sorted(set(wanted) - {spec["name"] for spec in phases})
        if unknown:
            parser.error("unknown phases: " + ", ".join(unknown))
        phases = [spec for spec in phases if spec["name"] in wanted]
    if args.list:
        for spec in phases:
            print(f"{spec['name']:40} {spec['role']:7} {' '.join(spec['command'])}")
        return 0
    if not os.environ.get("IN_NIX_SHELL"):
        parser.error("run inside the Nix development shell: nix develop -c python3 scripts/measure-conformance.py …")
    os.chdir(ROOT)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_root = REPORTS / f"{args.scenario}-{stamp}"
    report = {
        "schema": SCHEMA,
        "scenario": args.scenario,
        "started_at": stamp,
        "runs_requested": args.runs,
        "log_root": str(run_root.relative_to(ROOT)),
        "metadata": metadata(),
        "phases": [{key: spec[key] for key in ("name", "role", "overlaps", "note", "command")} for spec in phases],
        "records": [],
    }
    initial_status = capture(["git", "status", "--porcelain"])
    failed = False
    aborted = None
    try:
        for run in range(1, args.runs + 1):
            for spec in phases:
                log_path = run_root / f"run-{run}" / f"{spec['name']}.log"
                start_wall, elapsed, exit_code = run_command(f"run {run} {spec['name']}", spec["command"], log_path)
                record = {
                    "scenario": args.scenario,
                    "run": run,
                    "phase": spec["name"],
                    "command": spec["command"],
                    "elapsed_seconds": round(elapsed, 3),
                    "exit_code": exit_code,
                    "log_path": str(log_path.relative_to(ROOT)),
                    "evidence": log_evidence(log_path),
                    "objects_written": objects_written_since(start_wall),
                }
                report["records"].append(record)
                failed = failed or exit_code != 0
                if capture(["git", "status", "--porcelain"]) != initial_status:
                    aborted = f"the working tree changed during {spec['name']} in run {run}"
                    raise RuntimeError(aborted)
        if args.gate:
            log_path = run_root / "gate.log"
            start_wall, elapsed, exit_code = run_command("gate just verify", ["just", "verify"], log_path)
            report["gate"] = {"command": ["just", "verify"], "elapsed_seconds": round(elapsed, 3),
                              "exit_code": exit_code, "log_path": str(log_path.relative_to(ROOT)),
                              "evidence": log_evidence(log_path), "objects_written": objects_written_since(start_wall)}
            failed = failed or exit_code != 0
    except RuntimeError as error:
        failed = True
        print(f"measure: {error}; stopping", file=sys.stderr)
    except KeyboardInterrupt:
        failed = True
        aborted = "interrupted"
        print("measure: interrupted; the partial report is still written", file=sys.stderr)
    finally:
        report["aborted"] = aborted
        report["summary"], report["independent_phase_totals_per_run"] = summarize(report["records"], phases)
        report["failed"] = failed
        args.output.parent.mkdir(parents=True, exist_ok=True)
        temporary = args.output.with_suffix(args.output.suffix + ".tmp")
        temporary.write_text(json.dumps(report, indent=2) + "\n")
        temporary.replace(args.output)
        (run_root / "report.json").parent.mkdir(parents=True, exist_ok=True)
        (run_root / "report.json").write_text(json.dumps(report, indent=2) + "\n")
        print(f"measure: report written to {args.output}")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
