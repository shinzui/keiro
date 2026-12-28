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
Removing eager clones benefits all modes while keeping each workload isolated.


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
under `workspace_lock`. Start with workflow. Use
`-j1 --time-mode wall --hide-progress --stdev Infinity +RTS -N2 -RTS` to execute one measured
action after normal preparation. Validate actual case names against the expected inventory and
save CSV and logs under `dist-perf/runs/<id>/`. Reject empty filters, missing rows and
attempts to activate alternate probes. Prove a replay that appends a row fails.

### M2. Only selected stores open and every selected action retains its assertions

Move eager resources behind selected brackets for each owning group. Keep static test names,
group sharing, per-case checkpoints, growth counters, trace cleanup, metrics and the dedicated
probe branches. Add acquisition and release markers under `KEIRO_BENCH_SETUP_TRACE=1`. Use the
full family patterns from `scripts/bench-regression.sh` including extra cases without
historical budgets. Account explicitly for paired producer setup and projection latency
checks. Preserve all functional checks. For smoke only, report volatile single-observation
timing comparisons as diagnostics, separating them from assertions in Haskell where needed.
Never suppress a failing exit by filtering log text. Test filtered and full inventories before
broadening to all eight groups.

### M3. A measured decision settles whether retaining a migrated template helps

Measure five warm starts with and without template reuse on a local disposable server in
development mode only. Key the template by server identity, settings, migrations, embedded
schema, setup code and fixture version. Keep an exclusive lease and create a clean clone per
use. Demonstrate invalidation with a migration edit, stale lease, interrupted setup and dirty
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
including command controls. Exercise an actual count mismatch in a disposable copy. Report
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
accept a development-only JSON descriptor with schema, backend, absolute executable, SHA-256,
source manifest digest, toolchain, plan digest, optimization, linking and parity result.
Recheck the manifest and binary under a lease before and after running. A stale descriptor is
unusable. The later implementer must test workflow through both backends.
