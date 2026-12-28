---
id: 374
slug: run-smoke-checks-with-isolated-on-demand-benchmark-fixtures
title: "Run smoke checks with isolated on-demand benchmark fixtures"
kind: exec-plan
created_at: 2026-12-28T01:08:37Z
intention: "intention_01max316nweceabjdtm3htvab0"
master_plan: "docs/masterplans/50-accelerate-performance-feedback-while-preserving-release-evidence.md"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-28T01:08:37Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Prevent development options or changed fixture boundaries from reaching release implicitly."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Isolate the smoke entry, verify actual work and bound the template experiment by measured setup cost."
---

# Run smoke checks with isolated on-demand benchmark fixtures

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Run `just perf-smoke workflow` and see all four workflow cases exercise real commits, replay
and suspension, with no unrelated store opened. The warm workflow target is 3–10 seconds. A
single observation supplies no performance verdict.


## Progress

- [ ] M1. A workflow smoke run checks all four cases and reports missing work.
- [ ] M2. Only selected stores open and every selected action retains its assertions.
- [ ] M3. A measured decision settles whether retaining a migrated template helps.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Acquire only selected fixtures before considering longer-lived database reuse.
Start in development mode so the existing comparison stays available as a control.


## Outcomes & Retrospective


## Context and Orientation

`ordinaryMain` in `keiro/bench/Main.hs` opens seven stores before `defaultMain` selects cases.
Workflow then opens its own stores in `keiro/bench/WorkflowBench.hs`. `selectedBracket` in
`keiro/bench/BenchSetup.hs` already adapts scoped resources to Tasty's setup and cleanup.
`withMigratedBenchmarkSuite` and `withFreshResourceStore` in
`keiro-test-support/src/Keiro/Test/Postgres.hs` create a durable PostgreSQL template and fresh
clones. A clone is a new database copied from the migrated template.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. A workflow smoke run checks all four cases and reports missing work

Add `perf-smoke *families` to `Justfile` and `smoke` in `scripts/perf.py`. Resolve
`keiro:bench:keiro-bench` once per invocation with Cabal build and list-bin. Run in `keiro/`
under `workspace_lock`. Start with workflow. Use a dedicated development entry selected
explicitly by the runner, with
`-j1 --time-mode wall --hide-progress --stdev Infinity +RTS -N2 -RTS` to execute one measured
action after normal preparation. Validate actual case names against the expected inventory and
save CSV and logs under `dist-perf/runs/<id>/`. Use `scripts/release_workflow.py`'s `GUARDS`
for order and `scripts/bench_guard.py`'s `GROUPS` for CSV membership. Match the actual Tasty
patterns, including nested matches. For the seven CSV families check the historical rows plus
a reviewed list of additional cases against both the filtered listing and the CSV. For
producer check all ten original names. Save the reviewed inventory from the unmodified
executable so a dropped case cannot disappear from both expectations and results. Reject
duplicates before converting to a dictionary. Reject empty filters, missing rows, nonzero
exits and alternate probes, including inherited Tasty filters and
`KEIRO_GUARDED_CATALOG_EVIDENCE`. Prove a replay that appends a row fails.

### M2. Only selected stores open and every selected action retains its assertions

In the development entry move eager resources behind selected brackets for each owning group.
Use lazy patterns like `selectedTracingBenchmarks` so listing never evaluates a store.
Preserve one shared read-model setup across its three branches, and keep delegated inbox
resources distinct. Leave the ordinary entry and its defaults usable as the control. Share the
action definitions between both entries. Keep static test names, group sharing, per-case
checkpoints, growth counters, trace cleanup, metrics and the dedicated probe branches. Add
acquisition and release markers under `KEIRO_BENCH_SETUP_TRACE=1`. Use the full family
patterns from `scripts/bench-regression.sh` including extra cases without historical budgets.
Keep producer pair setup once per shape and the projection-only `KEIRO_READ_MODEL_P95=1` check
from `keiro/bench/ReadModelBench.hs`. One Tasty iteration still runs setup and warm-ups.
Preserve all functional checks. Only the explicit smoke entry may report one-shot
`bcompareWithin` ratios as diagnostics. Require an explicit command argument for smoke. The
ordinary path must ignore ambient development overrides. Use the ordinary comparison settings
on both sides of development pairs. Never suppress a failing exit by filtering log text. Test
filtered and full inventories before broadening to all eight groups.

### M3. A measured decision settles whether retaining a migrated template helps

Measure five workflow starts after lazy acquisition. The default `withMigratedBenchmarkSuite`
owns an ephemeral server per process. If the median avoidable setup is under one second,
record that upper bound and stop here. Otherwise compare five alternating starts with and
without template reuse on the same privately owned disposable server in development mode only.
Charge creation and teardown separately. Reject an inherited `KEIRO_GUARDED_CATALOG_PG_ADMIN`
for this trial. Key the template by server identity, settings, migrations, embedded schema,
setup code and fixture version. Keep an exclusive lease and create a clean clone per use.
Demonstrate invalidation with a migration edit, stale lease, interrupted setup and dirty
clone. Keep reuse only if it removes at least one second from median workflow startup with
identical counts and reliable owner-scoped cleanup. Otherwise retain per-process setup and
document the result in `keiro/bench/REGRESSION.md`. Never reuse an application database or
change durability.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c env KEIRO_BENCH_SETUP_TRACE=1 just perf-smoke workflow
nix develop -c just perf-smoke inbox command
nix develop -c just perf-smoke
nix develop -c just bench-regression workflow
```

The proposed command output should include these lines across the scenarios.

```text
PERF_SMOKE(workflow)=OK cases=4
release_evidence=false
```


## Validation and Acceptance

Add `scripts/tests/test_perf_smoke.py`. No arguments selects every family. Test unknown names,
interruption, zero tests, setup failure and input drift. Use trace counts to prove no
producer, inbox or read-model acquisition for workflow, and no store clones while listing.
Check cleanup on success and exception. Compare name lists with the pre-change binary,
including command controls. Run one filtered and one complete control with the same
actions and assert matching stored counts for equal iterations. Verify that ordinary
invocations still enforce a deliberately failing in-run ratio and that development
settings cannot relax a guard. Exercise an actual count mismatch in a disposable copy. Report
timing against the baseline even if the target is missed.


## Idempotence and Recovery

On interruption join fixture workers, release the lock and invalidate partial output. An owned
template must have explicit teardown and automatic expiry. Restrict cleanup to names created
by the harness. Disable template reuse on any identity mismatch and start fresh.


## Interfaces and Dependencies

Begin after
[docs/plans/373-measure-benchmark-build-and-execution-costs-separately.md](373-measure-benchmark-build-and-execution-costs-separately.md)
is complete.

Use the accepted phase recorder and baseline. Expose `resolve_candidate()` and `run_family` to
the comparison runner. Default to Cabal. For the optional connection with
[docs/plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md](380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md),
own a development-only JSON descriptor. Require `schema=1`, `backend`, `role` (candidate or
reference), `source` (current or a full pinned commit), `manifest_sha256`, `toolchain`,
`plan_sha256`, `optimization`, `linking`, `parity`, `cwd`, `executable` and `binary_sha256`.
Resolve paths inside the corresponding owned workspace and confirm the package directory and
binary against the actual build report. Reject arbitrary input paths. Hold the release
workspace lock once before any mirror locks in sorted path order. Recheck the manifest and
binary under that lease before and after running. A stale descriptor is unusable. The later
implementer must test workflow through both backends.


Revision 2026-12-27 — Isolate the smoke entry, verify actual work and bound the template
experiment by measured setup cost.
