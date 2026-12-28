---
id: 378
slug: validate-and-accelerate-the-complete-benchmark-gate
title: "Validate and accelerate the complete benchmark gate"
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

# Validate and accelerate the complete benchmark gate

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Reduce the elapsed time of a complete, fresh eight-family comparison while keeping a failed,
noisy or incomplete guard blocking. Report the attainable warm median against a 5–10 minute
goal and make any gap visible.


## Progress

- [ ] M1. The direct producer route preserves failure semantics in an isolated trial.
- [ ] M2. Shared preparation removes duplicate builds without sharing verdicts.
- [ ] M3. A measured full-suite comparison selects only equivalent optimizations.


## Surprises & Discoveries


## Decision Log

2026-12-27 — The historical CSV processes alone consumed about 836 seconds including
confirmations. Producer extraction alone cannot reach ten minutes. Require measured evidence
for each further optimization and preserve the current gate wherever proof is insufficient.


## Outcomes & Retrospective


## Context and Orientation

`scripts/bench-regression.sh` runs standalone families under one workspace lock.
`Gate.execute` in `scripts/release_workflow.py` instead launches a separate stage for each
family after correctness. `scripts/bench_guard.py` rebuilds and resolves the candidate for
each CSV family. `guard` keys reference samples by verified metadata, candidate hash,
measurement environment, family and historical CSV. It recovers only documented timeouts and
confirms flagged cases twice in opposite orders. The
[evidence contract](../../keiro/bench/results/release-gates/README.md) includes attribution on
rejected retries.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. The direct producer route preserves failure semantics in an isolated trial

Exercise the accepted direct producer runner in a shadow copy of the gate against the old
precision path. Require both raw records, ten functional cases and all assertions, preserved
exit and summary conventions, and no development inputs. Capture raw output in the stage log
or checksummed artifacts. Validate injected delay, missing shape, timeout and wrong row count.
Switch the default only if these checks and the paired controls agree. Keep the old precision
command available. Document any durable dispatch decision in ADR-58 with its evidence.

### M2. Shared preparation removes duplicate builds without sharing verdicts

Add a per-invocation candidate resolver to `scripts/bench_guard.py` for use under the lock by
standalone and release paths. Prepare lazily before the first non-reused guard, after
correctness. Validate source, plan, binary and environment before and after every stage. A
changed input fails the run. Bind preparation logs and identities to receipts. Keep standalone
single-family behavior and all stage identities auditable. Preserve three pinned source
builds, the 24-hour limit, exact candidate timing keys and `--fresh`. Test reuse with no
active guards and after an interrupted stage.

### M3. A measured full-suite comparison selects only equivalent optimizations

Use phase records to rank remaining costs. Prototype amortizing startup across families that
share a reference revision in a separate experimental command. Prove fresh database
boundaries, checkpoint and warm-up order, per-family environment including projection p95,
serial order and independent logs. Discard batching if process state or receipts cannot be
isolated. Separately compare fixed adjacent sampling against adaptive timings in shadow
reports only. Leave the 5% goal, 10-second test timeout, historical means, 1.25 ceiling, four
confirmation processes with 240-second family budget and all assertion rules intact. A new
statistical policy needs a separate documented decision before adoption.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_bench_guard.py'
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_release*.py'
nix develop -c just bench-regression
nix develop -c z3 --version
nix develop -c just release-gate --fresh
nix develop -c just release-gate
```

The proposed command output should include these lines across the scenarios.

```text
GUARD(producer-identity)=0
GUARD(retained-sent)=0
BENCH_REGRESSION=PASSED
```


## Validation and Acceptance

Run the last two commands on a clean accepted-source candidate with working preflight,
observing rejection attribution before any rerun. Extend
`scripts/tests/test_release_workflow.py` and `scripts/tests/test_bench_guard.py` to reject
tampered receipts, candidate drift, partial inventories, noisy and conflicting pairs, missing
historical controls, an injected 40% slowdown and development cache substitution. Require all
eight guards and correctness, no benchmark after failed correctness, fresh evidence then
legitimate reuse. Run three matched serial full comparisons on disposable clean snapshots.
Publish per-family savings, variability, all failures and any residual gap in
`keiro/bench/REGRESSION.md`. Keep measuring missed targets separately from correctness.


## Idempotence and Recovery

Use separate directories per experiment. Roll back individual dispatch optimizations on
divergent verdicts while retaining controls and timing reports. Do not edit historical
artifacts, skip attribution, loosen a threshold or publish packages. Recheck isolation with
the actual development commands once available.


## Interfaces and Dependencies

Begin after
[docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md](374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md)
and
[docs/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics.md](377-separate-producer-acceptance-pairs-from-precision-diagnostics.md)
are complete. Optional inputs come from
[docs/plans/375-compare-development-workloads-with-calibrated-local-references.md](375-compare-development-workloads-with-calibrated-local-references.md)
and
[docs/plans/376-select-performance-families-from-changed-files.md](376-select-performance-families-from-changed-files.md).

The accepted fixture controls and producer experiment establish the necessary baseline and
eligibility decision. The optional development modes supply adversarial cache and selection
inputs, which can be simulated first. Own the full runner, receipt compatibility, release
documentation and integration verdict. Follow `agents/skills/exec-plan/ADR.md` for accepted
durable changes.
