---
id: 377
slug: separate-producer-acceptance-pairs-from-precision-diagnostics
title: "Separate producer acceptance pairs from precision diagnostics"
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
      verdict: "comments"
      note: "Keep one estimator and test each shape independently including exit and inventory failures."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Test the same paired estimator through both entry points and isolate failures by transaction shape."
---

# Separate producer acceptance pairs from precision diagnostics

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Developers can run the two producer comparisons directly and see every observed pair, with a
separate command for high-precision diagnostics. Aim for 15–30 seconds including preparation.
Keep a working comparison with the existing runner before choosing a release path.


## Progress

- [ ] M1. The direct entry emits two complete independently checkable records.
- [ ] M2. Functional coverage and high-precision diagnostics remain available.
- [ ] M3. Controlled regressions fail through both entry points.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Keep the existing estimator and full actions. Only the two fresh producer cases
currently perform the paired acceptance check. The ten adaptive timings include independent
diagnostics and assertions, so removing the whole group would lose evidence.


## Outcomes & Retrospective


## Context and Orientation

`freshBench` in `keiro/bench/ProducerIdentityBench.hs` calls `checkFreshRatio` during setup.
`measureFreshPairs` checkpoints, warms each side three times and alternates order for 15
adjacent pairs of 1,000-event workloads. It checks row counts outside timing. The median of
deterministic time divided by legacy time must be at most 1.10 for both a single batch
transaction and one transaction per event.
[ADR-42](../adr/0042-producer-outbox-identity-is-a-versioned-source-event-contract.md) fixes
the identity and replay contract. Review the
[existing negative control](../../keiro/bench/results/producer-attribution-v2/README.md)
before reproducing it in isolation.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. The direct entry emits two complete independently checkable records

Factor an explicit paired result and pure median calculation out of `checkFreshRatio`. Keep
one implementation for Tasty and direct use. Expose a direct mode through
`keiro/bench/Main.hs` with its own migrated fixture, counter and producer store. Call the
existing workload for each shape, retaining reset, preparation, warm-up, ordering, transaction
and validation boundaries. Preserve raw nanoseconds, shape, sample order, denominator checks,
ratio and verdict. Emit both shapes even when the first ratio exceeds its ceiling. Abort on a
functional or setup failure and mark the run incomplete. Preserve the existing JSON fields
`batch`, `pairs_ns_legacy_deterministic`, `median_ratio` and `ceiling`. Each pair stores
legacy first regardless of execution order. Check exactly 15 finite positive pairs per shape
and the eighth sorted ratio. Validate both records before reporting success. Keep the
attribution probe a separate option and reject conflicting modes.

### M2. Functional coverage and high-precision diagnostics remain available

In `Justfile` provide `perf-producer` under the standard workspace lock with `+RTS -N2 -RTS`.
Provide `perf-producer-precision` using the exact old command from
`scripts/bench-regression.sh`. In the fast route run bounded functional coverage for all ten
current names, including identifier forcing, replay and four trace-policy variants. Avoid
repeating the paired setup. Reuse the original ten actions in their existing order,
including `sqlBench` preparation. Run each once after warm-up. Invoke the paired check
only at the two original `freshBench` sites. Record names, counts and exits, including
cleanup. Reject ambient smoke settings and verify the exact old precision invocation
still produces all ten results. Validate against a saved name inventory and fail on omissions.
Document the distinct outputs in `keiro/bench/REGRESSION.md`. Leave authoritative dispatch
untouched.

### M3. Controlled regressions fail through both entry points

In a disposable checkout reproduce the recorded 20 ms extra deterministic cost within the
measured workload. Compare old and new modes in alternating order for three clean rounds and
each delayed transaction shape separately. A batch-only delay must fail batch even when
per-event passes and vice versa. Run both delayed together as a final control. Include
historical pairs, borderline ratios at and above 1.10, malformed records and a deliberately
wrong retained count. Report medians, ranges, raw paths, assertion parity and disagreements. A
missed slowdown or lost assertion prevents promotion. Keep the original precision route when
results diverge. Hand off a single comparison report with both commands, inputs, raw records
and the eligibility decision. A negative decision still permits development diagnostics and
leaves release unchanged.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c cabal build keiro:bench:keiro-bench
nix develop -c just perf-producer
nix develop -c just perf-producer-precision
nix develop -c just bench-regression producer-identity
```

The proposed command output should include these lines across the scenarios.

```text
producer_shape=batch pairs=15 ceiling=1.10
producer_shape=per-event pairs=15 ceiling=1.10
```


## Validation and Acceptance

Implement `scripts/tests/test_perf_producer.py` to recompute each median from the two raw
arrays, refuse duplicates and partial data and check exit codes. Both delayed shapes must
return nonzero, clean comparisons must retain all observations and functional controls must
fail on missing rows or broken replay. Compare total wall time to the paired interval. The
earlier 3.89 seconds counted measured actions only.


## Idempotence and Recovery

Isolate mutations from authored files. Restore the private snapshot and rebuild before the
clean control. Never rerun failed samples until they pass. Keep output in a unique
`dist-perf/runs/` directory. Existing producer guards remain selectable if extraction fails.


## Interfaces and Dependencies

Begin after
[docs/plans/373-measure-benchmark-build-and-execution-costs-separately.md](373-measure-benchmark-build-and-execution-costs-separately.md)
is complete. Optional inputs come from
[docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md](374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md).

Use the accepted baseline and phase format. Coordinate fixture lifetime in Main with
[docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md](374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md),
retaining a local bracket until its helper is ready.
[docs/plans/375-compare-development-workloads-with-calibrated-local-references.md](375-compare-development-workloads-with-calibrated-local-references.md)
consumes the direct command and validates complete pair records. Only
[docs/plans/378-validate-and-accelerate-the-complete-benchmark-gate.md](378-validate-and-accelerate-the-complete-benchmark-gate.md)
may change production guard dispatch after equivalence checks.


Revision 2026-12-27 — Test the same paired estimator through both entry points and isolate
failures by transaction shape.
