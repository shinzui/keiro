---
id: 381
slug: reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs
title: "Reuse Buck2 builds for DSL conformance and mutation proofs"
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
      verdict: "changes-requested"
      note: "Keep witness mutations inside a Git-isolated mirror and require fresh, exact failure evidence."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Protect intentional edits from resynchronization and verify all eight negative cases before expanding coverage."
---

# Reuse Buck2 builds for DSL conformance and mutation proofs

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Run the expensive proof that a generated service detects a dishonest implementation, then
rerun after an edit while reusing compilation. A proof passes only when a good input succeeds,
the intentional defect fails for the specified reason and restoration succeeds.


## Progress

- [ ] M1. The initial-hole proof fails for the exact intended reasons.
- [ ] M2. Expensive proof families retain their complete diagnostic contracts.
- [ ] M3. Matched edits establish which proof paths save time with all assertions intact.


## Surprises & Discoveries


## Decision Log

2026-12-27 — Expand by proof cost and exact diagnostic parity. Reusing compiled modules can
save time. Remembering a prior test outcome would invalidate a proof.


## Outcomes & Retrospective


## Context and Orientation

`scripts/measure-conformance.py` describes proof phases, including Hspec examples nested in
larger test suites. Hspec is the Haskell test runner used here.
`scripts/run-buck2-conformance.py` already runs five representative components and two
mutations. `keiro-dsl/test/history-dependent-holes-mutation-test.sh` temporarily changes the
authored witness module and checks named failures. A witness supplies concrete behavior
evidence for a generated transition.
[ADR-19](../adr/0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md)
fixes generated language defaults and local extensions. Preserve the active generated-output
warning policy and package-owned tests.

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
requires a private, locked build area, comparison against Cabal's component definitions and
fresh execution of every assertion. Keep Buck2 optional and generated files out of Git. The
existing [pilot guide](../../tools/buck2-conformance/README.md) describes the pinned tools and
their limitations.


## Plan of Work

### M1. The initial-hole proof fails for the exact intended reasons

Add `scripts/buck2_proofs.py` and register `proof` with `scripts/buck2_dev.py`. Run the
original initial-hole proof with Cabal inside a disposable source mirror. Share its mutation
definitions and expected messages across backends through a small command adapter with Cabal
defaults. Verify the Git top level, working directory and resolved write paths all belong to
the private mirror. The script ends with a Git diff check. Run it from that Git worktree and
snapshot the synchronized bytes, including uncommitted edits. Hold one lease across all steps.
Suspend ordinary source synchronization during a mutation and check each temporary digest
before running it. Never refresh a mutation away before the test. Start with a missing witness
in
`keiro-dsl/test/conformance-history-dependent-holes/HistoryDependentHoles/Assignment/BehaviorHoles.hs`.
Require the baseline success, a successful compilation, both named failing rows for
ClearProperty and a restored pass. Then cover all eight mutations using the original
`expect_red` rows, optional diagnostic tags and generated Touch probe. Preserve a fresh log,
exit status and executed test count per step. Require the same failing rows as Cabal and
refuse unexpected extra failures, a build failure, a timeout or a reused log. Verify
restoration against the initial manifest and execute the final passing run even on warm
repeats.

### M2. Expensive proof families retain their complete diagnostic contracts

Start with the measured initial-hole split between build time and actual execution. If
removable compilation and dispatch account for less than 25% of total time, keep that proof on
Cabal and report the bound. Profile `process-reaction-proof`,
`mapped-register-construction-proof`, `mapped-structural-enum-equality-proof`,
`consumer-enum-literal-proof` and `natural-wrapper-writes-proof` from `Justfile`. Include the
behavior-complete and no-aggregate examples named in `scripts/measure-conformance.py`,
especially nested scaffold builds. Use the original fixtures, CLI checks, generated files,
expected failures and restored runs. Inventory each subcommand. Try mapped-register next when
the profile supports it. Its `keiro-dsl/test/mapped-register-construction-mutation-test.sh`
requires both generated runtime failures and separate CLI rejections. Keep the CLI on Cabal
until matched. Distinguish expected compilation failures in other scripts from required
runtime failures using the original proof's contract. Reuse existing mutation definitions if
the [Plan 346 trial](346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing.md) has
migrated a proof by then. Keep this work independent of that trial. Register supported suites
incrementally with parity checks, including dependencies of nested packages previously
excluded by the pilot. Maintain Cabal for unsupported operations and label mixed runs. Keep
hydration and service-package checks in their existing locked areas unless a separately
measured adapter preserves their flag and package boundaries.

### M3. Measure repeated edits without skipping assertions

Extend `scripts/measure-conformance.py` with a separate comparison scenario. Measure at least
three sequential runs per backend on matched cold, warm, single fixture, runtime and package
metadata changes. Alternate backend order, reset the same starting state per edit and match
compiler, effective flags and CPU budget. Measure command entry through sync, regeneration,
execution, restoration and cleanup. Use empty local outputs with the dependency store present
for local cold. Separate bootstrap and report the number of edits needed to repay its cost at
the observed median saving. Record modules or actions, subprocess times, compilation versus
assertion cost, and overlapping examples once. Only trial parallel execution after serial
parity, with independent mirrors, clusters and a shared CPU limit. Compare with the serial
proof inventory and results. Keep serial operation if parallelism saves no time. Never overlap
benchmark measurements. Publish per-proof timings, diagnostic comparisons and the support
matrix in `docs/conformance/buck2-proof-results.md`.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Use the
Nix shell for both backends. Keep every mutation inside a disposable mirror.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_buck2*.py'
nix develop -c z3 --version
nix develop -c just buck2-pilot-bootstrap
nix develop -c just buck2-dev proof initial-hole --current
nix develop -c just buck2-dev proof all --current
nix develop -c python3 scripts/measure-conformance.py buck2-proofs --runs 3
```

The proposed command output should include these lines across the scenarios.

```text
proof=initial-hole baseline=passed mutations=verified restored=passed
assertions=executed
```


## Validation and Acceptance

Use `scripts/tests/test_buck2_proofs.py`. Force an unrelated compiler error, incorrect
diagnostic, unexpected success and interrupted restore. All must fail the proof. Compare
actual test counts and failure text to Cabal, including unchanged runs. Check that
`proof all` lists every requested proof with its actual backend, including Cabal
fallbacks. Missing, skipped or unexpected outcomes fail the aggregate. Verify identical
source bytes after restoration and unchanged user files. Recommend only proof paths with
complete semantic parity, at least 25% median warm edit improvement and no more than 10%
local-cold regression. Keep the original Cabal recipes operational without pilot tools.


## Idempotence and Recovery

Use a separate purpose-specific mirror for each mutating proof. Capture its synchronized bytes
before mutations and restore in a finally block. After interruption invalidate that mirror
until resynchronized. Never restore from HEAD over an uncommitted edit. Revert to serial
execution if concurrency changes results or resource use is unbounded.


## Interfaces and Dependencies

Begin after
[docs/plans/379-build-current-edits-in-a-verified-buck2-workspace.md](379-build-current-edits-in-a-verified-buck2-workspace.md)
is complete.

Consume the accepted registry, snapshot API and private workspace locks. Keep package-local
Hspec tests runnable from a source distribution. The optional proof adapter must never become
a required dependency of `_verify`. Add per-proof labels and affected fixture paths for graph
consumers.


Revision 2026-12-27 — Protect intentional edits from resynchronization and verify all eight
negative cases before expanding coverage.
