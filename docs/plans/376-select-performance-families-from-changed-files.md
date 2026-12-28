---
id: 376
slug: select-performance-families-from-changed-files
title: "Select performance families from changed files"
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

# Select performance families from changed files

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A developer can run `just perf-dev` without remembering which guards cover an edit.
`--explain` shows the changed paths, selected families and reasons without starting
PostgreSQL. Explicit names stay available.


## Progress

- [ ] M1. A deterministic path map covers direct and shared edits.
- [ ] M2. Selection drives the real comparison runner and explains fallback.
- [ ] M3. Optional graph input can only broaden coverage.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Use a conservative path map as the default because many families share one
executable. Unknown inputs expand coverage. A build graph can add evidence but cannot prove a
specific workload is irrelevant.


## Outcomes & Retrospective


## Context and Orientation

`scripts/bench-regression.sh` defines eight guards. `keiro/bench/Main.hs` composes distinct
workload groups in the same `keiro-bench` component. The command runner in `scripts/perf.py`
accepts explicit family names and writes advisory results. Source changes can span
`keiro/src/Keiro/`, `keiro-core/`, testing helpers, configuration and embedded migrations.

[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. A deterministic path map covers direct and shared edits

Add `scripts/perf_selection.py` with a versioned map and reasons. Compare the worktree and
index with HEAD or a supplied `--base REV`, including staged changes, unstaged changes, both
paths of renames, deletions and nonignored untracked files. Read null-delimited Git output.
Reject invalid bases. Include both staged and working changes even if one reverses the other.
Exclude only documented non-executable material such as Markdown plans. Run all eight when the
diff is empty, ambiguous or unmapped. Keep explicit family requests exact and reject typos.

### M2. Selection drives the real comparison runner and explains fallback

Trace imports and shared fixtures before narrowing the initial all-family default. Prove
`keiro/bench/WorkflowBench.hs` selects workflow and producer bench changes select producer
identity. Include outbox, retained-sent and producer for shared outbox edits, expanding
further for callers. Cover command, inbox, projection and read-model changes with checked
examples. Map core, migration, common fixture, build and harness edits to all. Wire
`--explain` and `--base` into `scripts/perf.py`. Use the exact keys and snapshot digest
algorithm agreed with the optional graph consumer. Record selected names and reasons with the
report. Reconcile the live family inventory at startup, refusing to silently omit a new guard.

### M3. Optional graph input can only broaden coverage

Accept a versioned JSON suggestion with snapshot digest, changed paths, target labels,
families, reasons and completeness. Take the union with the map. Missing optional tooling
leaves the map usable. Explicitly requested graph output that is stale, incomplete or
malformed forces all families with an explanation. Test the contract with a fixture and, when
available, the real graph consumer. Document examples and fallback behavior in
`keiro/bench/REGRESSION.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Use the release workspace lock once per invocation.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_perf*.py'
nix develop -c just perf-dev --explain
nix develop -c just perf-dev --base HEAD~1 --explain
nix develop -c just perf-dev workflow
nix develop -c just perf-dev
```

The proposed command output should include these lines across the scenarios.

```text
selection=explicit families=workflow
selection=fallback families=all reason=unmapped
```


## Validation and Acceptance

Add `scripts/tests/test_perf_selection.py` with temporary Git repositories. Include mixed
edits, a deleted migration, spaces and newlines in names, a rename across families, a graph
missing workflow and a clean checkout. Compare expected selections to actual runner
invocations. Verify a two-family change runs each once in order, report the 30–90 second
target separately from all-family fallback, and prove the release runner always enumerates all
eight.


## Idempotence and Recovery

Read Git state without changing the user's index or branch. On source drift while running,
mark the comparison incomplete and show the new selection. Recompute the decision for each
edit.


## Interfaces and Dependencies

Begin after
[docs/plans/375-compare-development-workloads-with-calibrated-local-references.md](375-compare-development-workloads-with-calibrated-local-references.md)
is complete.

The accepted development runner supplies the dispatch API. Own family decisions and the
suggestion schema.
[docs/plans/382-explain-affected-development-targets-with-the-buck2-graph.md](382-explain-affected-development-targets-with-the-buck2-graph.md)
supplies optional graph results. Whichever lands later must test the real union, an old
snapshot and a missing Buck2 installation. No generated targets are required by Cabal.
