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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Protect receipts across separate stage processes and require equivalence before dispatch changes."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Gate dispatch changes on equivalent failure coverage, measured savings and auditable cross-process preparation."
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

- [ ] M1. A controlled trial accepts or rejects the direct producer route.
- [ ] M2. A measured decision settles whether to share candidate preparation.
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

### M1. Test the direct producer route without changing release dispatch

Check the producer eligibility report first. Reuse matching control evidence from the same
implementation. If a control already failed, demonstrate the original route remains active and
record rejection. Otherwise compare the direct runner with the original precision path in an
isolated copy of the gate. Require both raw records, ten functional cases and all assertions,
preserved exit and summary conventions, and no development inputs. Capture raw output in the
stage log or checksummed artifacts. Validate injected delay, missing shape, timeout and wrong
row count. Audit every failure the ten adaptive tests can produce, including timeout, repeated
work and cleanup. A single successful action cannot establish that repeated work is safe. If a
failure mode or required artifact would disappear, keep the precision path authoritative.
Defer any switch to M3. Keep the original command available.

### M2. Measure the value of sharing preparation across processes

Compare repeated build and lookup time against the added validation cost. Skip sharing
when expected savings are within run-to-run variation. Otherwise prototype a per-invocation
candidate resolver in `scripts/bench_guard.py`. Each `Gate.stage` launches a separate
shell, so an in-memory cache cannot span stages. Have the lock holder create a private
temporary directory per invocation, pass its location only to owned children and remove
it on exit. Ignore any inherited resolver location at the outer boundary.

Inside the first executing CSV stage, after its running receipt is written, build and resolve
once and atomically record the Cabal identity and preparation log. Reuse only within this
invocation. Keep producer preparation independent unless identical build options and output
are proved. Copy the preparation record and log into each consuming stage's checksummed
artifacts. Preserve the existing stage commands and projection-only environment. Keep the
temporary path out of cache keys and receipts and prove that the measurement environment
matches the original. Check normalized dependency identity using the same rules as `identity`
in `scripts/release_workflow.py`. Validate source, plan, binary and environment before and
after every stage. A changed input fails the run. Bind preparation logs and identities to
receipts. Keep standalone single-family behavior and all stage identities auditable. Preserve
three pinned source builds, the 24-hour limit, exact candidate timing keys and `--fresh`.

Test reuse after an interrupted stage. Prove zero resolver builds for a fully reused
gate, one for multiple fresh CSV stages and a new resolution on retry. Reject an
injected descriptor, changed executable, missing build log and stale state.

### M3. A measured full-suite comparison selects only equivalent optimizations

Rank remaining costs by phase, starting with inbox setup versus sampling. If startup
is material, check the pinned executable's filters and output support before prototyping
batching across families sharing a reference revision. Discard batching if it would
change the reference, combine projection settings with another family or prevent
independent recovery of any receipt. Otherwise use a separate experimental command to
prove fresh database boundaries, checkpoint and warm-up order, per-family settings
including projection p95, serial order and independent logs.

Separately compare fixed adjacent sampling against adaptive timings in shadow
reports only. Leave the 5% goal, 10-second test timeout, historical means, 1.25 ceiling, four
confirmation processes with 240-second family budget and all assertion rules intact. A new
statistical policy needs a separate documented decision before adoption.

Compare each eligible change separately with the untouched runner before combining them.
Alternate order on matching snapshots. Report exercised cases, raw durations, confirmation
counts and verdicts for every attempt. Separate savings on identical workloads from fewer
confirmations. Never promote experimental sampling or batching that would require changing the
immutable reference executables. Require repeatable end-to-end savings beyond observed noise,
matching controls and no unexplained change in verdict or evidence. Verify a changed fixture
against ADR-58, including re-recording when its measured boundary changes. Leave any unproved
change development-only. Record accepted durable changes in ADR-58 before running the final
gate on the resulting source.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_bench_guard.py'
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_release*.py'
nix develop -c z3 --version
nix develop -c env KEIRO_BENCH_FRESH_REFERENCE=1 just bench-regression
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

Run the last two commands on a clean candidate with working preflight. Run the resume only
after acceptance or the required rejection attribution. Verify `--fresh` executes correctness
and every guard without reference timing reuse. Check a successful resume reuses the original
receipts. Exercise partial reuse and interrupted recovery in tests. Extend
`scripts/tests/test_release_workflow.py` and `scripts/tests/test_bench_guard.py` to reject
tampered receipts, candidate drift, partial inventories, noisy and conflicting pairs, missing
historical controls, an injected 40% slowdown and development cache substitution. Require all
eight guards and correctness, no benchmark after failed correctness, fresh evidence then
legitimate reuse. Run three matched serial full guard comparisons on disposable clean
snapshots with fresh reference timings. A standalone guard can otherwise reuse timings. Use
`KEIRO_BENCH_FRESH_REFERENCE=1` for both sides and separate output directories. Keep the
actual release-gate run separate from these experiments. Publish per-family savings,
variability, all failures and any residual gap in `keiro/bench/REGRESSION.md`. Keep measuring
missed targets separately from correctness.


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


Revision 2026-12-27 — Gate dispatch changes on equivalent failure coverage, measured savings
and auditable cross-process preparation.
