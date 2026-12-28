---
id: 375
slug: compare-development-workloads-with-calibrated-local-references
title: "Compare development workloads with calibrated local references"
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

# Compare development workloads with calibrated local references

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Give a developer a bounded comparison after editing a runtime function.
`just perf-dev workflow` should show which cases changed, how variable the observations were,
whether a reference was reused, and which full guard can investigate. Aim for a warm median
under 30 seconds.


## Progress

- [ ] M1. Fresh comparisons expose uncertainty and escalate suspicious results.
- [ ] M2. Calibrated hits survive a candidate edit and refuse stale data.
- [ ] M3. Every family routes to an honest advisory result.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Permit reuse across edits solely in private development storage with a short
lifetime and a live check of machine drift. The authoritative runner binds its reference
measurements to the candidate binary.


## Outcomes & Retrospective


## Context and Orientation

`scripts/bench_guard.py` maps seven families to three recording commits, verifies reference
binaries and compares CSV means against a 1.25 ceiling. Its timing cache includes the exact
candidate. `scripts/bench-regression.sh` handles producer identity separately with a 1.10
same-process ceiling. The smoke runner in `scripts/perf.py` already resolves a candidate and
verifies the selected test inventory. Its single observations cannot establish variability.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. Fresh comparisons expose uncertainty and escalate suspicious results

Implement `just perf-dev *families` in `Justfile` and `dev` in `scripts/perf.py`. Add
`scripts/perf_compare.py`. Run each round through the smoke runner with one measured
observation per case. The range is the smallest through largest recorded ratio. Use the pinned
reference source and verified executable from `reference_binary`. Start with three adjacent
pairs per selected case, alternating candidate-first and reference-first order by round. Run
whole-family rounds serially to amortize setup. Retain raw samples, ratios, median and range.
Include controls required by `confirmation_pattern` and every functional assertion. Use a
30-second warm measurement budget for workflow and a 90-second default multi-family budget,
reporting build time separately and in the total. A timeout or too few observations yields an
incomplete result. Do not truncate workload size to meet a target.

### M2. Calibrated hits survive a candidate edit and refuse stale data

Under `dist-perf/references/` key by family, reference binary and dependency plan, workload
and harness definitions, settings, compiler, machine, PostgreSQL version and durability,
backend, build flags and RTS arguments. Exclude candidate implementation bytes only. Store the
reference samples, checksums, completion time and a sentinel distribution from a short fixed
case on the reference. Start with a 30-minute lifetime. On a hit rerun the same sentinel three
times. Refuse drift above 10% in median or a range wider than 20% of median, a changed context
or any incomplete record. Compare three fresh candidate rounds to the cached median, clearly
label these unpaired. Force fresh pairs on a suspicious hit and expose `--fresh`. Never
average away a suspicious observation.

### M3. Every family routes to an honest advisory result

Expand to the seven CSV families, separating names with no budget. For producer consume the
existing 15-pair estimator once per transaction shape, using the faster entry when available.
Never store those pairs as a machine reference. Classify a ratio above its ceiling, a spread
crossing the ceiling or inconsistent rounds as suspect. Mark missing data or a noisy sentinel
inconclusive unless a fresh comparison resolves the cause. Print the exact
`just bench-regression <family>` command and offer `--confirm` to launch it after releasing
the dev lock. Preserve the initial advisory result. Document the modes and exits in
`keiro/bench/REGRESSION.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c just perf-dev workflow --fresh
nix develop -c just perf-dev workflow
nix develop -c just perf-dev producer-identity
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_release*.py'
```

The proposed command output should include these lines across the scenarios.

```text
mode=dev family=workflow reference=fresh paired=true
mode=dev family=workflow reference=calibrated paired=false
```


## Validation and Acceptance

Cover fake clocks, corrupt samples, drift, interrupted writes, unknown cases, deliberately
slowed workloads and assertion failures in `scripts/tests/test_perf_compare.py`. Demonstrate
real miss, hit after a runtime-only edit, and forced refresh after a workload edit. Return 0
for no signal, 2 for suspect or incomplete and 1 for execution errors. Ensure a dev hit cannot
satisfy `valid_cache` or `Gate.stage`. Publish timing, misses and false alarms alongside
full-guard decisions.


## Idempotence and Recovery

Commit only complete samples to the development cache atomically under a per-key lock. Ignore
future dates, expired samples and interrupted runs. Fall back to fresh measurement, retaining
the failed calibration. Never read a Buck2 candidate against a Cabal-built reference for a
verdict. If matched references are unavailable use Cabal for both and report the fallback.


## Interfaces and Dependencies

Begin after
[docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md](374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md)
is complete. Optional inputs come from
[docs/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics.md](377-separate-producer-acceptance-pairs-from-precision-diagnostics.md).

Use the accepted smoke runner and its binary descriptor.
[docs/plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md](380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md)
can supply a matching optimized pair of descriptors with separately pinned source identities.
Until then the Cabal pair is the default. Expose an ordered list of families to the selection
layer and keep automatic selection out of explicit requests.
