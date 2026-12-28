---
id: 50
slug: accelerate-performance-feedback-while-preserving-release-evidence
title: "Accelerate performance feedback while preserving release evidence"
kind: master-plan
created_at: 2026-12-28T01:08:28Z
intention: "intention_01max316nweceabjdtm3htvab0"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-28T01:08:28Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Separate advisory fixture changes from release promotion and prioritize measured costs."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Prioritize workflow and producer feedback and require measured parity before changing release behavior."
---

# Accelerate performance feedback while preserving release evidence

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

A developer changing workflow code should be able to check the real PostgreSQL workloads in
seconds and get a comparison while the change is still in mind. Aim for 3–10 seconds for
`just perf-smoke workflow`, 10–30 seconds for `just perf-dev workflow`, and 30–90 seconds for
automatic selection on a representative multi-family change. Aim for 5–10 minutes for all
eight full guards. Measure warm end-to-end medians inside an existing Nix shell, including
build lookup, setup, execution, validation and cleanup. Report shell entry, cold starts, cache
misses, failures and incomplete runs separately. A missed target never changes a verdict.
These goals concern feedback latency. Runtime speedups require separate workload evidence.

The
[December 12 first attempt](../../keiro/bench/results/release-gates/20261212T151748Z-3ce336a0-manifest.json)
spent 1,496 seconds on guards. About 631 went to producer tests, 353 to initial references,
361 to candidates and 122 to confirmations. About 29 seconds remained for builds and other
overhead. Read-model was inconclusive. Preserve this as a comparison of costs, never as a
passing run or a cold-build estimate.

Cover the eight families of `keiro:bench:keiro-bench`. Keep the DSL parser, inspection
interference, worker retention and separate guarded catalog experiments outside this change.
Cabal remains sufficient on its own.
[MasterPlan 51](51-expand-the-optional-buck2-workflow-for-keiro-development.md) can supply
optional development inputs.


## Decomposition Strategy

Measure first. A single-iteration smoke run checks work and assertions. A bounded comparison
gives an advisory signal. The full statistical runner remains the only benchmark path eligible
for release. They share workloads, with different evidence requirements and separate storage.
This lets us improve everyday latency without waiting for a statistically equivalent release
optimization.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
requires serial isolated fixtures, fixed work, machine-matched source references, exact
candidate identity for timing reuse, all confirmations and retained evidence.
[ADR-42](../adr/0042-producer-outbox-identity-is-a-versioned-source-event-contract.md) fixes
producer identity and replay behavior. The producer comparison already uses alternating pairs,
so isolate its cost before changing any dispatch.
[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
keeps optional build tooling out of required verification. Parallel timing on one machine
would confound wall-clock measurements through shared checkpoint and scheduler activity.


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|---|---|---|---|---|
| EP-1 | Measure benchmark build and execution costs separately | [Plan 373](../plans/373-measure-benchmark-build-and-execution-costs-separately.md) | None | None | Not Started |
| EP-2 | Run smoke checks with isolated on-demand benchmark fixtures | [Plan 374](../plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md) | EP-1 | None | Not Started |
| EP-3 | Compare development workloads with calibrated local references | [Plan 375](../plans/375-compare-development-workloads-with-calibrated-local-references.md) | EP-2 | EP-5 | Not Started |
| EP-4 | Select performance families from changed files | [Plan 376](../plans/376-select-performance-families-from-changed-files.md) | EP-3 | None | Not Started |
| EP-5 | Separate producer acceptance pairs from precision diagnostics | [Plan 377](../plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics.md) | EP-1 | EP-2 | Not Started |
| EP-6 | Validate and accelerate the complete benchmark gate | [Plan 378](../plans/378-validate-and-accelerate-the-complete-benchmark-gate.md) | EP-2, EP-5 | EP-3, EP-4 | Not Started |


## Dependency Graph

Start EP-1 to establish comparable evidence. Then EP-2 and EP-5 can proceed independently
using that evidence. Deliver the four-case workflow smoke command and the two direct producer
checks first. If working serially, finish EP-2 then EP-5 before EP-3 so producer comparisons
can use the measured path immediately. EP-3 needs EP-2's selected workload runner and builds
the comparisons that EP-4 selects. EP-5 supplies a faster producer path to EP-3 when
available. Until then use the existing paired check.

EP-6 needs EP-2's isolation tests and EP-5's producer decision. It can validate the full gate
while EP-3 and EP-4 finish. Reconcile development and release isolation once all six are
complete. All hard edges require the entire preceding child. Schedule measurements serially,
even across worktrees. The workspace lock alone cannot ensure a quiet host.

Stop an experiment as soon as the measured upper bound on savings cannot justify it or
a control fails. Record the reason and verify the existing path. This applies to retained
templates, development timing reuse, shared preparation and batching. It never excuses
a missing workload, failed correctness check or incomplete release evidence.


## Integration Points

EP-1 owns phase records in `scripts/perf_report.py` and how times are compared. EP-2 owns
`scripts/perf.py`, its Justfile recipes, Cabal binary resolution, the common workload
selection API and resource lifetime in `keiro/bench/Main.hs` and `keiro/bench/BenchSetup.hs`.
EP-2 also owns the development descriptor format, inventory checks and mode isolation. EP-3
adds the comparison subcommand and owns private development samples. EP-4 supplies the path
map and default selection. EP-2 proves workflow replay in the real runner before EP-3 adds
paired measurements. EP-3 demonstrates a fresh workflow comparison and either a safe trial hit
or a measured decision to keep fresh comparisons before EP-4 expands automatic coverage.

EP-5 owns `keiro/bench/ProducerIdentityBench.hs`, its direct entry point in Main and the two
producer recipes. EP-1 owns opt-in timing hooks and private cache-root support for the
development reference builder in `scripts/bench_guard.py`. EP-2 owns development fixture
changes and EP-6 reviews any change reaching the ordinary benchmark path. Coordinate with EP-2
on one fixture bracket and with EP-3 on consuming both transaction shapes without repeating
the estimator. EP-6 alone switches authoritative dispatch in `scripts/bench-regression.sh`,
`scripts/bench_guard.py` and `scripts/release_workflow.py`. It owns final integration tests
and the release section of `keiro/bench/REGRESSION.md`. Other children document their own
modes there. Keep development output under ignored `dist-perf/`. Only EP-6 may promote a
measured change after comparing against the untouched runner. A change to a measured fixture
boundary invokes ADR-58's attribution and re-recording requirements. Keep the original release
path if those requirements are unmet.

[Plan 380](../plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md) may
supply a verified candidate descriptor to EP-2 and EP-3.
[Plan 382](../plans/382-explain-affected-development-targets-with-the-buck2-graph.md) may add
suggestions to EP-4. EP-4 owns the suggestion format. Use one standard-library Git reader in
`scripts/dev_changes.py` for both selectors, introduced by whichever lands first. Keep
selection identity separate from the build manifest verified by
[Plan 379](../plans/379-build-current-edits-in-a-verified-buck2-workspace.md). Neither Buck2
integration may narrow the Cabal-only selection, alter official caches or issue receipts. The
later implementer of each pair runs a workflow round trip and stale-input refusal. Record
durable changes to evidence eligibility, fixture reuse and estimator policy in ADRs during
implementation. Keep the registry and `mori/agent-plans.dhall` synchronized.


## Progress

Reviewed. EP-1 is ready. EP-2 and EP-5 await its untouched baseline. EP-3 and EP-4 follow the
smoke runner and EP-6 awaits both isolation and producer evidence. The final integration check
must demonstrate smoke, development, full and resumed runs on the same source, with separate
evidence, deliberate regressions rejected and a before/after cost report.


## Surprises & Discoveries

The initial CSV processes alone took 714.3 seconds on December 12, before confirmations. Inbox
accounted for 329.6 of those seconds. The two producer pair arrays sum to 3.89 seconds of
timed actions inside 631.18 seconds of tests. First measure setup and adaptive sampling
separately. Even eliminating all recorded overhead and producer work would leave that attempt
above ten minutes. The
[successful resume](../../keiro/bench/results/release-gates/20261212T163446Z-dd64a1f0-manifest.json)
ran only read-model in 33.3 seconds with a reused reference.


## Decision Log

2026-12-27 — Keep release defaults intact while testing the faster paths. Use the
untouched baseline for all comparisons, including failures. Prefer improving the
measured slow stages over adding persistent state for small potential savings.

2026-12-27 — Separate the two developer commands from release acceptance. A short run cannot
supply the uncertainty estimates or audit trail required for release. Keep producer extraction
independent so it can be measured even if selection work takes longer.


## Outcomes & Retrospective


Revision 2026-12-27 — Prioritize workflow and producer feedback and require measured parity
before changing release behavior.
