---
type: Architecture Decision Record
title: Benchmark release gates require isolated fixed workloads and attributed baselines
description: Release benchmark evidence uses isolated fixtures, fixed measured work, explicit growth bounds and reproducible baselines whose changes have attributed causes.
timestamp: 2026-12-12T01:25:00Z
docId: ADR-58
status: Accepted
date: 2026-10-21
originatingPlan: docs/plans/316-run-the-benchmark-regression-guards-in-the-release-gate.md
---

# Benchmark release gates require isolated fixed workloads and attributed baselines

## Context

REV-20 found benchmark guards that were red but absent from release preflight. A historical
command CSV could not be reproduced at its own source revision on the current environment.
Removing unrelated delegated-inbox preparation materially changed command timings, while
some order anomalies remained. Those observations justify isolated measurement; they do not
prove that every production path is unchanged. A baseline that silently absorbs fixture
interference cannot distinguish a runtime regression from a different workload.

## Decision

Release candidates run the correctness gate followed by all eight benchmark guards through
`just release-gate`: seven fixed workload families compared with their immutable baseline
sources measured in the current environment, and the producer same-process ratio guard. Retain the manifest, individual stage receipts and original checksum-verified logs,
tested source revision/tree and environment. Release preparation and verification share
a workspace lock; failed preflight or correctness never starts benchmark work.
A failed or inconclusive comparison is not acceptance. Implementation changes after a passing
run require new evidence; committing evidence alone must preserve the identity of the tested
source. This gate supplements the inspection cohort's independent interference and correctness
gates and mandatory plan completions.

Plan 326 replaces the original uninterrupted-log restriction with explicit resumable
stage evidence. Preflight always runs, including registry connectivity, document and
generated-inventory policy, packaging, blueprint entailments and dependency solving.
Correctness and each of the eight guards have separate receipts. Reuse requires identical
tracked source (excluding retained release evidence and Markdown ExecPlan and MasterPlan documents), resolved
dependency plan, toolchain, relevant environment and local Cabal configuration, and the same
PostgreSQL server/settings, within 24 hours. Any other documentation or source edit
conservatively invalidates reuse. A newer red or interrupted attempt supersedes an old pass.
Missing or altered logs and receipts refuse acceptance; the manifest links the original
records rather than representing several attempts as one uninterrupted measurement.
`--fresh` forces all stages. No numerical guard or baseline rule changes.

### Machine-matched regression comparisons

The absolute CSVs recorded on Darwin 27.0 are retained as diagnostics and workload
inventories. They cannot distinguish environment drift from code cost after an OS
or machine change. Exact released 0.24 and candidate 0.25 no-op controls both exceed
that historical threshold on Darwin 27.2 while the candidate/reference ratio is
0.984. This observation concerns that case, not every workload.

For each CSV family, `scripts/bench_guard.py` builds its pinned recording source with
the current Nix compiler and measures those workloads on this machine. The first
five families use `b8695a0d050c5b0db2f251887d43182da2b47eed`. Workflow uses
`cadfa6ab11c8b2e752ca7f7c944ae8bf82d4c7b0`, which added its four workloads before the recorder
changed the runtime library. Retained-sent uses `5b17e7b8b85cea623f58b10eb8547c0bf68e7672`, the commit
that added its two workloads: outbox claims against 200,000 retained `sent` rows, which every
truncating outbox case leaves unmeasured (plan 364 M7). Candidate means are compared with those
reference means at the existing 1.25 ceiling. Historical rows, measured quantities,
RTS settings and in-run ratio assertions remain unchanged. Every required historical
row needs complete candidate and reference estimates in the initial comparison or
both confirmations. New tracing-only cells retain their existing bounded
work/count assertions rather than acquiring an invented historical budget.

A verified reference executable is cached by source and build environment. Reference
measurements are reusable for at most 24 hours and only for the identical candidate
executable and environment; checksums bind their CSV and original log. Thus a new
candidate binary never inherits reference timings measured for another binary.
Over-limit, noisy and initially timed-out cases share two fixed adjacent
confirmations in opposite orders: four processes per family, with at most 240
additional seconds including fixture setup. Batching avoids repeatedly paying
database preparation costs for each flagged case. Both must pass the original mean
ratio ceiling to accept. Both must exceed it beyond the reported uncertainty to
classify a regression; disagreement, insufficient precision or an unfinished pair
is inconclusive and blocks acceptance. No favorable observation erases another. `release-gate --fresh` also bypasses
reference-timing reuse. Standalone guards share the release workspace lock.
Only runs whose failures are all explicitly reported timeouts can supply partial
measurements. Each missing required case must complete both confirmations; a
timeout never supplies a passing observation. Incomplete reference measurements
cannot enter the timing cache. Assertion failures, other execution failures and
timeouts during confirmation block acceptance immediately.
Candidate timeout accounting uses the complete reference inventory, including
cases without historical budgets. Only missing historical rows are recoverable;
timeouts in functional-only additions still block immediately.

Retain all original measurements, confirmation commands/results, source and binary
identities and dependency plans. Release receipts checksum these supplementary
artifacts as well as their stage log; altered measurements refuse reuse/readiness.
The producer's existing 15-pair estimator and 1.10 ceiling are unchanged. This is
source-pinned, same-environment measurement, not a waiver or a baseline re-recording.

Tracing fixture acquisition also follows selection. Bracket-only tracer/store
resources are held by a linked worker through the Tasty environment lifecycle,
with cleanup joining that worker. Acquisition stays outside both timed actions and
the per-test timeout, and the benchmark name tree remains static. Historical-only
filters do not start tracing providers, pools or notifier workers.

Build all source/documentation archives before publication. An isolated consumer with an
explicit secure HTTPS configuration and its own package cache tests those exact source
archives and checks HTTP health against a disposable migrated database. A readiness check
binds accepted stage evidence, source and all sixteen archive checksums to that successful
consumer proof. A second Hackage-only consumer verifies publication; only index/solve lag
has bounded retries. Neither consumer copies credentials or rewrites the global index.


Each benchmark group owns its disposable migrated fixture. The benchmark name/tree is static,
while workload setup and representative database warm-up run only for selected scenarios.
Preparation counters establish isolation; wall time alone is not evidence that work was skipped.
Timed actions measure a stated workload. Irrelevant fixture deletion must not masquerade as
command cost, and fresh identities must not turn intended fresh commands into duplicate probes.
Growth in streams, events or bookkeeping has an explicit bound and stability evidence; exceeding
the bound invalidates the sample rather than producing a truncated successful timing.

Database clones share server-wide checkpoint work. Selected serial benchmark setup finishes
prior checkpoint work outside timing, then performs final representative warm-up. This
settles the fixture boundary without changing command SQL, event counts or durable commit
settings. OS and autovacuum activity remain part of the recorded environment. Retain
maintenance snapshots when investigating cross-scenario effects: logical data isolation alone
cannot establish physical independence. PostgreSQL documents the shared checkpoint I/O and
its WAL/time triggers in its [WAL configuration guide](https://www.postgresql.org/docs/18/wal-configuration.html).

Control comparisons must see nearby retained populations. Placing every legacy case before
every versioned case in a growing store can compare different points in that growth, even
with isolated groups and selected warm-up. Keep corresponding sequential controls adjacent,
retain the alternating sampler for its stated latency/throughput contract, and verify with
probes disabled. Representative statistics describe both stream cardinality and event volume;
many events in one stream do not establish a stream-name lookup population.

Projection rebuild samples reuse one seeded source population and verify the same event count
on repeated runs. New source stream or rebuild group names do not isolate whole-category replay.
Supported target clearing during a rebuild remains part of rebuild cost. Shared reset costs
in ratio comparisons are measured, not assumed to cancel algebraically.

A new CSV uses five serial samples on a quiet machine, with raw CSVs and a README recording
machine, compiler, RTS options, PostgreSQL version/durable settings, fixture/workload bounds,
source revision and aggregation rule. The recording revision must reproduce its own baseline
within the stated ceiling. Re-record each affected workload when its fixture boundary changes,
even if an old, incomparable row happens to pass. Preserve historical samples and state the
attributed reason for replacement. A failing gate alone never justifies baseline movement.

The producer fresh-path guard must be attributed using actual fresh insert work. The locked
lookup in deterministic enqueue is conflict-only; it cannot justify a fresh-path budget.
Threshold or quantity changes require measured rationale and a negative control demonstrating
that excessive cost is still rejected. ADR-42 defines identity semantics, not a millisecond
allowance. The fresh guard compares the median of 15 adjacent legacy/deterministic
full-workload ratios in alternating order, separately for batch and per-event transactions,
with the 1.10 ceiling retained. Every pair includes the actual preparation, timed reset,
transaction boundaries and insert assertions, and verifies the retained 1,000 rows. Retain
all pair timings. Sequential adaptive means put controls at different times even when their
individual spreads are small; a fixed paired median reduces sensitivity to drift and rare
maintenance pauses without deleting observations. Deliberate extra fresh cost must still fail.

Plan 316 owns this policy and its red/green release-gate demonstrations. Plan 321 owns fixture
isolation and fixed-workload evidence. Plan 315 owns attribution, recording and threshold evidence.
Fixture acceptance is demonstrated at `ee2f2667`: three alternating filtered/full pairs,
all 96 names, actual stored counts, fixed rebuild inputs, settled reset probes and five-block
growth evidence are retained. Plan 315 records all five CSVs from 25 successful serial
samples at `b8695a0d`, preserving all 78 names. Same-source controls reproduce every CSV.
Actual producer counts and preparation/SQL/full-factory pairs attribute fresh work; a
+20-ms/action control refuses both transaction shapes. Three consecutive complete
six-guard runs pass with identical source/binary/baseline hashes at `4f2b4b69` under the
1.10 paired ceiling. Plan 316 demonstrates the full release gate at `a4332cfe`: correctness
passes in both complete runs, a retained impossible command baseline produces the sole guard
failure and recipe exit 1, and exact restoration produces six passing guards and recipe exit 0.
Both uninterrupted combined logs, the perturbation, source/binary/baseline identity and wrapper
process statuses are retained. The final evidence/documentation commit preserves the tested
implementation. A later release candidate still requires its own complete gate.

Reruns are attributed (plan 364, 2026-12-11). Retrying is bounded at two levels. Inside a run,
a regression needs both confirmations over the ceiling. Across runs, when the newest manifest
whose `inputs.source` equals the candidate's was rejected, `release-gate` refuses to start until
an attribution record sits beside that manifest. The record classifies each failed stage as
environmental, harness defect or flaky test, in one sentence, with evidence in the gate's
evidence directory. A confirmed regression is environmental only with a same-source control, a
guard run whose candidate and reference are built from the rejected commit. Runs match on the
source digest, not the whole identity, because the identity also digests the PostgreSQL start
time and shell environment, which a reboot changes while the candidate does not. A changed
candidate needs no attribution, and an interrupted run with no failed stage needs none. The
rule adds a refusal and removes none: it reads and writes no ceiling, confirmation count or
baseline. The accepted manifest lists what it supersedes with checksums. `release-ready`
requires the gate's commit to be an ancestor of `HEAD`, with only retained evidence and plan
notes changed since; the tags go on that `HEAD`. Waiving a failed guard is an owner decision
recorded in the release status file, never an agent's.

## Consequences

A maintainer can audit why a number changed and which source/workload it measures. Investigations
may conclude that an old baseline is non-reproducible without inventing an upstream regression.
Filtered/full comparisons and fixed-count checks must pass before recording replacement rows.
Timing-sensitive release evidence is run on a quiet machine independently of developer iteration.

## References

- [MasterPlan 46](../masterplans/46-address-the-rev-20-review-findings-and-the-command-path-performance-regression.md).
- [Plan 315](../plans/315-attribute-the-command-path-append-slowdown-and-restore-trustworthy-benchmark-guards.md).
- [Plan 316](../plans/316-run-the-benchmark-regression-guards-in-the-release-gate.md).
- [Plan 321](../plans/321-isolate-the-keiro-bench-harness-so-each-guard-measures-only-its-own-fixture.md).
- [Harness diagnostics](../../keiro/bench/results/harness-isolation-v1/README.md) retain accepted actual counts, prepared plans, growth spreads, settled checkpoint boundaries and three alternating pairs; rejected cohorts remain separate.
- [Baseline recording and accepted full controls](../../keiro/bench/results/baseline-recording-v2/README.md).
- [Producer attribution and added-cost refusal](../../keiro/bench/results/producer-attribution-v2/README.md).
- [Accepted red/green release evidence](../../keiro/bench/results/release-gates/README.md).
- [Full refusing gate](../../keiro/bench/results/release-gates/20261025T101845Z-a4332cfe.log).
- [Full passing gate](../../keiro/bench/results/release-gates/20261025T104300Z-a4332cfe.log).
- [ADR-42](0042-producer-outbox-identity-is-a-versioned-source-event-contract.md).
- [ADR-48](0048-worker-retention-gates-use-post-major-live-heap-across-isolated-legs.md).

- [Plan 326](../plans/326-make-releases-preflighted-resumable-and-isolated.md) defines resumable evidence, preparation and consumer acceptance.
