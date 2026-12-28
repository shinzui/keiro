---
id: 373
slug: measure-benchmark-build-and-execution-costs-separately
title: "Measure benchmark build and execution costs separately"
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
      note: "Reconcile the resumed read-model reference and bound possible savings before prototyping."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Distinguish stage and reference reuse and protect the uninstrumented control and its caches."
---

# Measure benchmark build and execution costs separately

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A maintainer can explain the cost of a slow guard from its recorded files and repeat a
controlled comparison after editing the runner. The first check is reproducing the December 12
breakdown with no new database or build.


## Progress

- [ ] M1. Historical reports reconcile all eight receipts.
- [ ] M2. New profiles distinguish build, setup and sampling, marking unobserved detail.
- [ ] M3. A repeatable baseline distinguishes cold builds from warm edits.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Separate measured process time from the remainder. Stage time also includes
logging, setup and integrity checks, so treating all residual seconds as compilation would
overstate what a build tool can save.


## Outcomes & Retrospective


## Context and Orientation

In `scripts/release_workflow.py`, `Gate.stage` records a receipt with timestamps, status and
checksums. The manifest references those receipts, some from earlier attempts.
`scripts/bench_guard.py` writes one command record per reference, candidate and confirmation
process. The producer instead prints a Tasty duration and JSON timing pairs in its stage log.
Use `keiro/bench/results/release-gates/20261212T151748Z-3ce336a0-manifest.json` as the initial
example. The later resumed run reuses stages. A family is a named group of workloads. Tasty is
the test runner inside the benchmark executable.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. Historical reports reconcile all eight receipts

Create `scripts/perf_report.py` with a read-only `summarize` command. Resolve receipts
relative to the root, verify manifest references and file digests, and reject paths outside
evidence. Classify fresh, reused, interrupted and failed work separately. Sum only executed
intervals. A reused reference command carries the original timestamps. Do not count it again.
Show the stage total, each process category and an unattributed remainder. Show producer pairs
as a subset of test time. Mark missing detail unknown. Prove the calculation on the recorded
attempt and its resumed manifest. Check the manifest stage entry's `reused` flag first, then
`result.json`'s `reference_reused` flag for each executed CSV guard. Parse the two JSON
objects embedded after producer test names in the log. Sum both columns of both
`pairs_ns_legacy_deterministic` arrays and convert nanoseconds to seconds. This gives
3.893694 seconds within 631.18 seconds. The accepted resume has seven reused guards
and one fresh read-model stage of 33.3 seconds, including 31.5 seconds of candidate
execution and zero new reference seconds. Exclude correctness from guard totals.

### M2. Measure build, setup and sampling without guessing at missing phases

Add an opt-in `profile` command with an outer monotonic timer and versioned JSON event records
under `dist-perf/reports/<run>/`. Time Cabal build and list-bin separately. Report linking
separately only when observed, otherwise include it in build. Capture fixture acquisition,
warm-up and cleanup through optional setup events outside measured actions in
`keiro/bench/BenchSetup.hs`. Mark Tasty elapsed time inclusive when breakdowns overlap.
Instrument Python boundaries in `scripts/bench_guard.py` without changing the normal command,
cache identity or release files. Give every profiled family its own output directory.
Share one private reference build root across families so the three pinned revisions
are each built at most once per configuration. A different evidence directory alone still writes the official
timing cache in `guard`. Add an explicit cache-root argument to `reference_binary` for
development callers only. Keep the release caller on its fixed default and test that the
official cache is untouched. When profiling the unmodified runner, use a disposable checkout
with its own build tree. Pass the trace destination only to development runs. Verify that
ordinary runs ignore or reject development settings and produce the same cache keys. First
compare workflow with tracing off and on for identical names, assertions and counts.

### M3. A repeatable baseline distinguishes cold builds from warm edits

Document the experiment in `keiro/bench/REGRESSION.md`. Use a disposable checkout for a first
build with the existing Cabal store. Measure unchanged, workflow implementation edit,
benchmark-only edit and restored runs three times each. Capture the original source before
adding instrumentation. Give the driver a `--root` option and run the unmodified commands
there, using outer timings and existing logs where internal events are absent. Never copy the
instrumented harness into the control. Record revision, diff digest, machine, load, tool
versions, binary and plan hashes, workload names, cache state, medians and ranges. Include a
serial fresh full guard baseline with timing reuse disabled and keep failed attempts. Rank
producer, inbox and workflow costs by measured phase. For each proposed optimization report
the maximum removable seconds. Separate confirmation frequency from time per confirmation.
Count this run toward the later comparison only when its source, protocol, machine and cache
conditions match. Measure Nix entry separately. Publish a compact summary with paths to raw
data. Use the same protocol for subsequent comparisons.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Set `BASELINE_CHECKOUT` to the absolute path of the disposable unmodified
checkout. Use its release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c python3 scripts/perf_report.py summarize keiro/bench/results/release-gates/20261212T151748Z-3ce336a0-manifest.json
nix develop -c python3 scripts/perf_report.py summarize keiro/bench/results/release-gates/20261212T163446Z-dd64a1f0-manifest.json
nix develop -c python3 scripts/perf_report.py profile workflow
nix develop -c python3 scripts/perf_report.py profile --root "$BASELINE_CHECKOUT" --fresh --all
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_bench_guard.py'
```

The proposed command output should include these lines across the scenarios.

```text
guards=8 elapsed_s=1496.3
producer_tests_s=631.2 reference_s=352.9 candidate_s=361.4 confirmation_s=121.6
```


## Validation and Acceptance

Add `scripts/tests/test_perf_report.py`. Reproduce the first result to rounding, mark
read-model inconclusive, and charge the resumed run only for new work. Cover corrupted logs,
shared receipts, partial stages, missing timestamps and overlapping intervals. An interrupted
run must remain visibly incomplete. Before timing any optimized code, save and identify the
untouched baseline.


## Idempotence and Recovery

Write each profile to a new directory and finalize atomically. Hold `workspace_lock` from
`scripts/release_workflow.py` when launching guards and use the existing locked child
protocol. On contention, stop before building. Pass the selected root explicitly to
`workspace_lock`. The lock lives in the Git directory for that worktree. Check host
activity separately before collecting timings. A summarizer never rewrites evidence. Retry a
failed profile under a new run ID.


## Interfaces and Dependencies

No earlier child is required.

Expose a Python phase recorder with run ID, parent phase, family, role, monotonic duration,
state and artifact path. Consumers can add phases. Readers must tolerate absent optional
events. Keep raw command arguments free of credentials and do not serialize the complete
environment.


Revision 2026-12-27 — Distinguish stage and reference reuse and protect the uninstrumented
control and its caches.
