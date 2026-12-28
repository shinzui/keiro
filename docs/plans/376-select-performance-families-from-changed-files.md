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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Bind suggestions to the exact base and change set with an independent Cabal-only reader."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Define a shared change digest and test conservative selection against staged reversals and stale suggestions."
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

Add `scripts/perf_selection.py` with a versioned map and reasons. Default to HEAD or
accept `--base REV`. Reject invalid bases and include staged and working changes even
if one reverses the other.

Use the standard-library helper `scripts/dev_changes.py` shared by both selectors. The first
implementer supplies it and shared test vectors. Resolve the base to a commit. Union
base-to-HEAD, HEAD-to-index, index-to-disk and nonignored untracked paths using NUL-delimited
Git output. Include both rename endpoints. Represent each record as an array of path, base,
HEAD, index and disk states in that order. Each state is null for absence or a pair of Git
mode string and lowercase SHA-256 of the bytes. Hash link text for symlinks. Sort paths by raw
bytes, encode paths as lowercase hex and hash the UTF-8 JSON array of base ID, HEAD ID and
ordered records using sorted keys and compact separators. Unmerged entries or unreadable paths
make selection uncertain. Keep outputs outside the change set. Recompute before use. Exclude
only documented non-executable material such as Markdown plans. Run all eight when the diff is
empty, ambiguous or unmapped. Keep explicit family requests exact and reject typos.

### M2. Selection drives the real comparison runner and explains fallback

Trace imports and shared fixtures before narrowing the initial all-family default. Prove
`keiro/bench/WorkflowBench.hs` selects workflow and producer bench changes select producer
identity. Include outbox, retained-sent and producer for shared outbox edits, expanding
further for callers. Cover command, inbox, projection and read-model changes with checked
examples. Map core, migration, common fixture, build and harness edits to all. Wire
`--explain` and `--base` into `scripts/perf.py`. Use `GUARDS` in `scripts/release_workflow.py`
for ordering. Check CSV membership against `GROUPS` in `scripts/bench_guard.py`. Keep
explanation read-only without a build, workspace lock or database. Record selected names and
reasons with the report. Reconcile the live family inventory at startup, refusing to silently
omit a new guard.

### M3. Optional graph input can only broaden coverage

Accept an optional `--graph FILE` for automatic selection only. Reject its use with explicit
family names. The JSON object requires `schema=1`, `base`, `head`, `snapshot_sha256`, `paths`
(the ordered hex paths), `labels`, `families`, `reasons` and boolean `complete`. Labels,
families and reasons are arrays of strings. Compare the resolved commits, paths and digest
with an independent local calculation.

Take the union with the map in guard order, deduplicating families. Missing optional tooling
leaves the map usable. If a requested graph file is missing, stale, incomplete, malformed or
names unknown families, select all eight and explain why. Test the contract with a fixture
and, when available, the real graph consumer. Document examples and fallback behavior in
`keiro/bench/REGRESSION.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Run
timings on a quiet machine with no concurrent compiler, other suite or shared database
workload. Acquire the release workspace lock once for execution. Explanation alone needs no lock.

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
missing workflow, identical paths with different content or a different base, a staged edit
reversed on disk and a clean checkout. Compare expected selections to actual runner
invocations. Verify a two-family change runs each once in order, report the 30–90 second
target separately from all-family fallback, and prove that `Gate.execute` still schedules all
eight after correctness. An all-family run that exhausts the budget must list every unrun
family.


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


Revision 2026-12-27 — Define a shared change digest and test conservative selection against
staged reversals and stale suggestions.
