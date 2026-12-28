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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Pinned binaries lack new smoke behavior. Define comparable rounds, cache validation and fallback."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Use matched legacy-compatible rounds and retain calibrated reuse only where it saves time and detects slowdowns."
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
- [ ] M2. A measured trial accepts safe reuse per family or retains fresh comparisons.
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
same-process ceiling. The prerequisite smoke runner in `scripts/perf.py` resolves a candidate
and verifies the selected test inventory. Its single observations cannot establish
variability.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. Fresh comparisons expose uncertainty and escalate suspicious results

Implement `just perf-dev *families` in `Justfile` and `dev` in `scripts/perf.py`. Add
`scripts/perf_compare.py`. Reuse smoke orchestration and inventory checks. Pinned source
revisions predate any development flags. Use the ordinary Tasty entry with `--stdev Infinity`
on both sides, each in its own `keiro/` directory. Preserve in-run comparisons and projection
settings. Test command and projection as well as workflow before expanding. A nonzero child
exit blocks a clean verdict even if a CSV exists. Never patch a pinned source to accept a
flag. Require every historical name on both sides. Check extra cases against the reviewed
inventory for each revision and report them separately without invented ratios.

Resolve the pinned executable with `reference_binary` using a private development build root.
Build once per source and verify identities outside sampling. Run three serial pairs of
whole-family processes, alternating candidate-first and reference-first by round. Divide each
candidate time by the same case's positive reference time in that round. Only the processes
are adjacent. The range is the smallest through largest ratio. Retain raw samples, ratios,
median and range. Include controls required by `confirmation_pattern` and every functional
assertion. Use a 30-second warm measurement budget for workflow and a 90-second default for
other selections, reporting build time separately and in the total. Use a clock unaffected by
system time changes and one deadline across setup, calibration, retries and cleanup for all
selected families after builds. Stop scheduling at expiry, safely reap any owned process and
report every unfinished case and unstarted family as incomplete. Always finish cleanup. Do not
truncate workload size to meet a target.

### M2. Measure calibration cost and reject unsafe or unhelpful reuse

Under `dist-perf/references/` key by family, reference binary and dependency plan, workload
and harness definitions, settings, compiler, machine, PostgreSQL version and durability,
backend, build flags and RTS arguments. Include both effective dependency configurations,
family filters and controls. Only edits confined to runtime implementation files with
unchanged workload inputs may reuse samples. A changed harness, missing control or unknown
input invalidates reuse. Verify the live candidate digest separately at both ends of every
run. Store the reference samples, checksums, completion time and a sentinel distribution from
a short fixed case on the reference. For workflow use `All.workflow.replay.steps-16` and check
its row invariant. Pick a stable budgeted case with its controls for each other family, or
keep that family fresh. Collect three identically filtered reference observations on creation
and three on lookup. Measure that cost before building persistent reuse. If three checks cost
as much as three full reference rounds, stop and retain fresh pairs for that family. Start
with a 30-minute lifetime. Refuse drift above 10% in median or a range wider than 20% of
median, a changed context or any incomplete record. Compare three fresh candidate rounds to
the cached median and label these rounds unpaired. Force fresh pairs on a suspicious hit within
the remaining budget and expose `--fresh`. Never average away a suspicious observation.
Compare five matched warm hits with fresh runs including calibration cost, unchanged controls
and a deliberate 40% slowdown. Enable reuse per family only if the median improves, no
injected regression is missed and failed calibration always falls back or marks the result
incomplete. A fresh-only decision with the measurements is a valid outcome.

### M3. Every family routes to an honest advisory result

Expand to the seven CSV families, separating names with no budget. For producer consume the
existing 15-pair estimator once per transaction shape. Until the direct path is verified,
use the producer smoke invocation and check both embedded pair records and all ten cases.
Do not start the lengthy precision run inside the advisory budget. Use the direct path
only if it preserves the paired results and functional checks. Never store those pairs
as a machine reference.

For CSV cases with a historical budget, flag any ratio above 1.25 as suspect and a
range wider than 20% of the median as inconclusive. Preserve both flags.
Producer uses the existing median rule at 1.10 for each shape. Retain the original alarm on a
subsequent clean run. Mark missing data or a noisy sentinel inconclusive unless a fresh
comparison resolves the cause. Print the exact `just bench-regression <family>` command and
offer `--confirm` to launch it after releasing the dev lock. Keep confirmation separate from
development storage and timing. Report both exits and propagate the most severe outcome, with
errors ahead of suspect or incomplete results and those ahead of a clean result. Document the
modes and exits in `keiro/bench/REGRESSION.md`.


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

Expect the first line for a fresh run. The second applies only when calibration succeeds and
reuse is enabled.

```text
mode=dev family=workflow reference=fresh paired=true
mode=dev family=workflow reference=calibrated paired=false
```


## Validation and Acceptance

Cover fake clocks, corrupt samples, drift, interrupted writes, unknown cases, deliberately
slowed workloads and assertion failures in `scripts/tests/test_perf_compare.py`. Demonstrate a
real miss. For a viable cache demonstrate a trial hit after a runtime-only edit and forced
refresh after a workload edit. Otherwise exercise the same decisions with controlled inputs.
Reject duplicate names, zero or nonfinite measurements, partial rounds, a mid-run edit and a
deadline reached during fallback. Report an explicit reason for a fresh-only family. Return 0
for a complete comparison with no signal, 2 for suspect, inconclusive or incomplete and 1 for
execution or assertion errors. Ensure a dev hit cannot satisfy `valid_cache` or `Gate.stage`.
Publish timing, misses and false alarms alongside full-guard decisions.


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
Until then the Cabal pair is the default. Accept an ordered list of families from the
selection layer. Until it lands, default to all eight and keep explicit requests exact.


Revision 2026-12-27 — Use matched legacy-compatible rounds and retain calibrated reuse only
where it saves time and detects slowdowns.
