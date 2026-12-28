---
id: 380
slug: compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal
title: "Compare optimized Keiro benchmark builds with Buck2 and Cabal"
kind: exec-plan
created_at: 2026-12-28T01:08:37Z
intention: "intention_01max31czdeg7a4pehxqf0939j"
master_plan: "docs/masterplans/51-expand-the-optional-buck2-workflow-for-keiro-development.md"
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
      note: "Verify resolved build settings by role and measure matched end-to-end and startup costs."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Check optimized builds per source role and bind development binaries to the correct locked workspace."
---

# Compare optimized Keiro benchmark builds with Buck2 and Cabal

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Developers can compare the cost of producing an optimized `keiro-bench` executable with Cabal
and Buck2 and exercise the same workflow against each. Recommend a backend only for scenarios
with verified equivalence and measured savings.


## Progress

- [ ] M1. An optimized target agrees with the Cabal component and actually runs.
- [ ] M2. The development runner can reject a stale or mismatched executable.
- [ ] M3. An edit matrix establishes the benefit and limits of build reuse.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Time the build separately from the running program. Equivalent targets and
optimized binaries are prerequisites to a useful performance comparison. An unoptimized
default or mixed reference and candidate backends can bias the result.


## Outcomes & Retrospective


## Context and Orientation

The `benchmark keiro-bench` stanza of `keiro/keiro.cabal` includes both `bench` and `test`
source directories, a threaded runtime and RTS options. The existing `generate` in
`scripts/run-buck2-conformance.py` enables tests, `parity` expects test-suite targets and
`pilot_config` sets linker options for tests and executables. Each requires explicit coverage
for benchmarks. `scripts/bench_guard.py` defines three immutable reference revisions for seven
families. Producer identity compares two workloads inside one executable.

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
requires a private, locked build area, comparison against Cabal's component definitions and
fresh execution of every assertion. Keep Buck2 optional and generated files out of Git. The
existing [pilot guide](../../tools/buck2-conformance/README.md) describes the pinned tools and
their limitations.
[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
reserves release acceptance for isolated fixed workloads, verified evidence and the existing
numerical rules. Keep development runs out of release receipts and timing caches.


## Plan of Work

### M1. An optimized target agrees with the Cabal component and actually runs

Add `scripts/buck2_bench.py` and register `bench` with `scripts/buck2_dev.py`. Enable
benchmarks for this workspace only, including regeneration after changes. Add
`--enable-benchmarks` to both generator calls in `generate` and include it in the generation
key. The pinned `mori://simonmar/cabal-buck2/packages/cabal-buck2` generator handles the
`exitcode-stdio-1.0` benchmark kind. Extend `pilot_config` for that kind and use the registry
instead of the pilot's test-only `labels` lookup. Discover the emitted label and executable
output from the generated definitions and Buck2. Extend component checks to the benchmark
kind, both source roots, mixed test helpers, flags, dependency units, warnings, runtime
options, framework links and embedded migrations. Compare actual GHC options for optimization,
linking and profiling. Reject mismatches even in opt mode. Exercise workflow first in the
package directory, with `-j1 --time-mode wall --stdev Infinity +RTS -N2 -RTS` and the workflow
filter. Require the four names in `keiro/bench/baseline-workflow.csv`, their assertions,
growth checks and replay cleanup under both backends. Run each binary from its own package
directory with identical options. Include the ordinary entry as a control when the
development-only smoke entry is available.

### M2. The development runner can reject a stale or mismatched executable

Under the workspace lease emit a JSON descriptor with `schema=1`, `backend`, `role` (candidate
or reference), `source` (current or a full pinned commit), `manifest_sha256`, `toolchain`,
`plan_sha256`, `optimization`, `linking`, `parity`, `cwd`, `executable` and `binary_sha256`.
Use absolute paths inside the matching owned workspace. Recompute identities from the locked
workspace and build report before and after execution. Resolve references in separate
immutable-source mirrors. Compare each role with Cabal at its own revision, then check common
settings across roles. Different source revisions can legitimately have different plan
digests. Test a real candidate and the workflow reference before trying other revisions.
Refuse unsupported pinned builds and fall back to Cabal for both sides before measurement.
Never retry a failed assertion on another backend to obtain a pass. Provide `--backend buck2`
on the optional development commands when available. Until then exercise the same contract
through a standalone package-directory invocation and fake consumer. Never feed descriptors
into release commands.

### M3. An edit matrix establishes the benefit and limits of build reuse

Compare Cabal, Buck2 component and module builds on the same machine and snapshots. Use at
least three matched repetitions per scenario, rotating backend order and restoring the same
starting inputs and cache state before each edit. Match compiler, optimization, dependency
versions and flags, job limits and assertion inventory. Measure from command start in the Nix
shell through synchronization, regeneration, build, test, validation and cleanup. Include
failures and cache misses. Separate first provisioning from local cold (empty local outputs
with dependencies installed) and warm edits. Report medians, ranges and raw paths. Recommend
only if the edit median is at most 75% of Cabal's, the local-cold median at most 110% and the
result survives order reversal. If ranges leave the benefit unclear, retain the Cabal
recommendation. Divide extra setup seconds by median seconds saved per edit and round up to
show break-even edits when savings are positive. Include local cold with a warm dependency
store, unchanged, a changed assertion in `keiro/bench/WorkflowBench.hs`, runtime
implementation, `keiro-core`, metadata regeneration, a daemon restart and a second worktree.
Include real changed object code and verify restoration. Record bootstrap, synchronization,
generation, build and link, total edit-to-first-result and measured execution separately.
Finish builds before timing workloads. Publish the measured recommendation in
`docs/conformance/buck2-benchmark-results.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Use the
Nix shell for both backends. Keep every mutation inside a disposable mirror.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_buck2*.py'
nix develop -c just buck2-pilot-bootstrap
nix develop -c cabal build keiro:bench:keiro-bench
nix develop -c just buck2-dev bench --current --family workflow
nix develop -c just buck2-dev bench --current --compare --runs 3
```

The proposed command output should include these lines across the scenarios.

```text
component=keiro-bench parity=ok mode=opt
family=workflow cases=4 release_evidence=false
```


## Validation and Acceptance

Add `scripts/tests/test_buck2_bench.py`. Reject removed source roots, a missing module, wrong
optimization, changed runtime flags, descriptor tampering and a stale snapshot. Run an
intentionally broken replay assertion through both binaries. Compare full case lists,
same-source alternating controls and a known added delay. Recommending Buck2 for incremental
builds requires at least 25% median end-to-end improvement without over 10% local-cold
regression and no unexplained backend timing bias. Otherwise preserve the experimental report
and Cabal default.


## Idempotence and Recovery

Take the release workspace lock once before acquiring candidate and reference mirror
locks in sorted path order. Reuse the caller's lease when invoked through the performance
runner. Write output to a unique pilot directory, invalidate stale descriptors, and rerun
preparation on configuration changes. Leave Cabal's official reference cache untouched. A
failed equivalence check must be visible even when falling back.


## Interfaces and Dependencies

Begin after
[docs/plans/379-build-current-edits-in-a-verified-buck2-workspace.md](379-build-current-edits-in-a-verified-buck2-workspace.md)
is complete.

Use the verified current-edit workspace and registry. Integrate with
[docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md](374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md)
and
[docs/plans/375-compare-development-workloads-with-calibrated-local-references.md](375-compare-development-workloads-with-calibrated-local-references.md)
via the development descriptor. Whichever side lands later tests a full workflow round trip
and stale-manifest refusal with the actual consumer. Use the seven pinned-family definitions
directly from `scripts/bench_guard.py` and keep Cabal as the only release backend.


Revision 2026-12-27 — Check optimized builds per source role and bind development binaries to
the correct locked workspace.
