---
id: 382
slug: explain-affected-development-targets-with-the-buck2-graph
title: "Explain affected development targets with the Buck2 graph"
kind: exec-plan
created_at: 2026-12-28T01:08:37Z
intention: "intention_01max31czdeg7a4pehxqf0939j"
master_plan: "docs/masterplans/51-expand-the-optional-buck2-workflow-for-keiro-development.md"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-28T01:08:37Z
---

# Explain affected development targets with the Buck2 graph

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Ask which development checks a change affects and get an explanation from the changed file
through its owning build target to dependent suites. See when coverage expands because
ownership is uncertain. Running this query must never issue a release decision.


## Progress

- [ ] M1. An explanation follows a real edit through the generated graph.
- [ ] M2. Uncertain inputs trigger conservative execution.
- [ ] M3. Optional family suggestions integrate without narrowing the path map.


## Surprises & Discoveries


## Decision Log

2026-12-27 — A component dependency graph describes compilation. All runtime benchmark
families share one component, so resolving its target alone cannot justify suppressing any
workload.


## Outcomes & Retrospective


## Context and Orientation

`scripts/run-buck2-conformance.py` discovers generated target labels in `labels`. The verified
workspace registry in `scripts/buck2_dev.py` maps them to Cabal components. A reverse
dependency is a target that consumes the changed component directly or through another target.
Files embedded during compilation, renamed paths, generated fixtures and deleted modules may
lack an owner in the current graph. Consult the pinned `mori://facebook/buck2` query
documentation and executable help inside the pilot before choosing query syntax.

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
requires a private, locked build area, comparison against Cabal's component definitions and
fresh execution of every assertion. Keep Buck2 optional and generated files out of Git. The
existing [pilot guide](../../tools/buck2-conformance/README.md) describes the pinned tools and
their limitations.
[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. An explanation follows a real edit through the generated graph

Add `scripts/buck2_affected.py` and register `affected` in the shared developer command. Read
current file changes against HEAD or `--base REV`, including staged, unstaged, deleted,
renamed and new source files. Map root-relative paths to the synchronized mirror. Query file
owners and reverse dependencies within the registry of tested targets. Intersect with known
labels only after walking dependencies. Record a path to each target, including embedded
compile inputs. Start with a mapped-register fixture and then a shared runtime module. Compare
both predictions to actual build actions and the Cabal inventory.

### M2. Uncertain inputs trigger conservative execution

Offer `--explain` without running tests and `--run` for explicit opt-in execution of the
selected verified suites. Reuse the proof adapter when available. Unresolved owners,
incomplete coverage, stale generation, package or toolchain changes, deletions lacking old
ownership, unknown new source, bad queries and an empty changed set expand to the entire
supported registry. Report components outside the pilot separately and name the Cabal check
that covers them. Never imply repository-wide verification. Mock a missing registry and stale
watcher results before testing renamed source in an isolated snapshot.

### M3. Optional family suggestions integrate without narrowing the path map

Produce a versioned JSON suggestion carrying snapshot digest, changed paths, target labels,
suggested families, reasons and completeness. If a change reaches the benchmark executable
only, report that ambiguity. Use all families where ownership cannot narrow the result safely.
Delegate precise family mapping to the Cabal-only selector when available. Test a shared
runtime change and a workflow-only change against an independent expected map. Keep the
explain-only consumer useful with just the original five targets. Document graph coverage,
fallback and measured query overhead in `tools/buck2-conformance/README.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Use the
Nix shell for both backends. Keep every mutation inside a disposable mirror.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_buck2*.py'
nix develop -c z3 --version
nix develop -c just buck2-pilot-bootstrap
nix develop -c just buck2-dev affected --current --explain
nix develop -c just buck2-dev affected --base HEAD~1 --json
nix develop -c just buck2-dev affected --current --run
```

The proposed command output should include these lines across the scenarios.

```text
selection=all reason=no-changes
coverage=pilot release_evidence=false
```


## Validation and Acceptance

Add `scripts/tests/test_buck2_affected.py`. Run fixtures for a leaf edit, shared dependency,
embedded migration, flag change, missing owner, deleted module and rename. Compare predictions
to actual recompilation and required tests in both warm and fresh workspaces. Require zero
missed expected targets across this matrix. Refuse to claim speedups for missing coverage.
Measure query plus execution against running the full supported set three times. Retain
explain-only behavior if selection cannot be trusted.


## Idempotence and Recovery

Run queries against a locked, current snapshot and check it again before launching a target.
Use argument arrays and correctly escape paths as query literals. Never reuse stale graph
output. If the pilot is unavailable, report the reason and retain normal Cabal commands.


## Interfaces and Dependencies

Begin after
[docs/plans/379-build-current-edits-in-a-verified-buck2-workspace.md](379-build-current-edits-in-a-verified-buck2-workspace.md)
is complete. Optional inputs come from
[docs/plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md](380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md)
and
[docs/plans/381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs.md](381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs.md).

Start from the accepted workspace and its initial registry. The optional benchmark and proof
adapters supply extra labels.
[docs/plans/376-select-performance-families-from-changed-files.md](376-select-performance-families-from-changed-files.md)
owns the path policy. Merge suggestions by union only. The later implementer must show that an
omitted workflow suggestion cannot remove workflow, a stale supplied result expands coverage,
and Cabal alone remains usable.
