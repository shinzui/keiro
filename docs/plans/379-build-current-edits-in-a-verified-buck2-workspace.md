---
id: 379
slug: build-current-edits-in-a-verified-buck2-workspace
title: "Build current edits in a verified Buck2 workspace"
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
      note: "Check mirror completeness, generation invalidation and fresh assertions beyond pilot parity."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Isolate mirror Git state and verify source, generated targets, fresh assertions and end-to-end savings."
---

# Build current edits in a verified Buck2 workspace

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Build a changed generated fixture from the current checkout with the pinned Buck2 tools,
without committing it or writing generated build files into the developer's source tree.
Demonstrate a visible failing edit, restoration and a fast repeat.


## Progress

- [ ] M1. The original pilot passes with attributable tools and measured setup cost.
- [ ] M2. A locked mirror builds an uncommitted change and restores it safely.
- [ ] M3. Verified target contracts survive invalidation and restart.


## Surprises & Discoveries


## Decision Log

2026-12-27 — The original pilot measures a detached commit. Feature work requires staged,
unstaged and relevant new files. Preserve reproducible commit-only operation and offer an
explicit current-source mirror.


## Outcomes & Retrospective


## Context and Orientation

`tools/buck2-conformance/bootstrap.py` reads `tools/buck2-conformance/dependencies.json`.
`scripts/run-buck2-conformance.py` prepares a detached checkout, generates build targets
through `mori://simonmar/cabal-buck2` and checks five suites. The bundled rules come from
`mori://simonmar/haskell-buck2` for `mori://facebook/buck2`. A component is a library,
executable, benchmark or test stanza. Parity means its generated target has the same inputs,
options and dependencies as the Cabal definition. `scripts/conformance-workspace.py`
demonstrates locking and content-preserving synchronization.

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
requires a private, locked build area, comparison against Cabal's component definitions and
fresh execution of every assertion. Keep Buck2 optional and generated files out of Git. The
existing [pilot guide](../../tools/buck2-conformance/README.md) describes the pinned tools and
their limitations.


## Plan of Work

### M1. The original pilot passes with attributable tools and measured setup cost

Reproduce the five current targets from `COMPONENTS` in a disposable checkout, including the
Language 6 aggregate and mapped register suites. Record versions, dependency units, package
flags and time spent on first provisioning, solving, generation, build and tests. Check for
duplicate store builds from the generator and shell Cabal version skew. Keep existing pins
unless a matched replacement passes the same suite after checking authoritative releases and
tags. Revalidate nested package handling, macOS frameworks, module granularity and Template
Haskell embedded migration inputs. Prepare minimal upstream reproductions locally and document
when each workaround can be removed.

### M2. A locked mirror builds an uncommitted change and restores it safely

Add `scripts/buck2_dev.py` and `just buck2-dev operation *args`. Reuse the pilot helpers
through an importable module, keeping original commands operational. Pass explicit workspace,
tools, state and report paths. The pilot binds `CHECKOUT` in function defaults, and
`ensure_worktree` can remove a checkout on a commit change. Keep that lifecycle separate. Use
a private Git worktree for each mirror and verify its top-level path before Git operations so
proof scripts cannot discover the enclosing user checkout. Use `locked_workspace` from
`scripts/conformance-workspace.py` for each worktree, purpose and build configuration under
`dist-conformance/buck2-dev/`. Its `sync_owned_tree` skips symbolic links and copies bytes
alone. Check executable modes and links separately.

A mirror is a private copy of the inputs
as they exist on disk. Synchronize current bytes, paths and modes for tracked sources and
explicit untracked project inputs, including deletions. Reject escaping links, unknown
necessary inputs and collisions. Exclude secrets, ignored build trees and generated pilot
state. Build the manifest from disk even when a file is partially staged. Include effective
project overrides such as `cabal.project.local` if safe and reproducible, otherwise refuse the
configuration and explain why. Do not copy ignored files wholesale. Hash the source before
synchronization, compare the copied inputs against it and recheck both after execution. Refuse
concurrent edits, unresolved merges or drift. Generated outputs and owned internal links need
a separate inventory. Preserve timestamps for identical files. Only remove previously owned
mirror inputs. Keep disposable mutations entirely inside the mirror.

### M3. Verified target contracts survive invalidation and restart

Add a component registry, generated-input key and JSON build report. Key build areas on
platform, toolchain, options and purpose, not commit. Include enabled components, project
files, package descriptions, rules, overrides and flags in regeneration checks. Replace
`generated_inputs`' tracked-only, whitespace-split package list with manifest entries. Include
new or removed modules, source roots and embedded-file membership in regeneration checks.
Validate generated files against their recorded hashes before reuse. Let Buck2 rebuild content
edits. Extend `parity` beyond dependency names to compare resolved versions, flags, component
identities and effective compile options against the Cabal plan and actions. Refuse
unrecognized stanzas, absent sources, ambiguous labels or a mismatch. Check actual suite names
and counts against a new Cabal run on the same input. A zero exit with no executed tests
fails. Prove a changed assertion fails and passes after restoration, a migration input
triggers rebuilding and a metadata edit regenerates. Compare module and component modes,
repeat after daemon restart and a new worktree. Evaluate local artifact sharing only with
equivalent reproducible tool paths and a verified cache key. Otherwise report that limit.
Never upload artifacts.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Use the
Nix shell for both backends. Run the original pilot in a disposable checkout. Keep every
mutation inside a disposable mirror.

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_conformance_workspace.py'
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_buck2*.py'
nix develop -c z3 --version
nix develop -c just buck2-pilot-bootstrap
nix develop -c just buck2-pilot prepare --granularity module
nix develop -c just buck2-pilot test --granularity module
nix develop -c just buck2-dev check --current
nix develop -c just buck2-dev check --current
```

The proposed command output should include these lines across the scenarios.

```text
source=current parity=ok suites=5
generation=reused assertions=executed
```


## Validation and Acceptance

Add `scripts/tests/test_buck2_workspace.py`. Check concurrent invocations, stale state,
changed/deleted inputs, signals and user-file preservation. Test a negative fixture first in
an isolated source copy, verify the intended diagnostic through both backends and ensure the
authored diff is unchanged. Include an added untracked module, deletion, staged and unstaged
versions of one file, an edited generated target, a changed override, an empty test result and
a build interrupted midway through generation. Compare with a clean build after each
invalidation.

Use at least three matched repetitions per scenario, rotating backend order and restoring the
same starting inputs and cache state before each edit. Match compiler, optimization,
dependency versions and flags, job limits and assertion inventory. Measure from command start
in the Nix shell through synchronization, regeneration, build, test, validation and cleanup.
Include failures and cache misses. Separate first provisioning from local cold (empty local
outputs with dependencies installed) and warm edits. Report medians, ranges and raw paths.
Recommend only if the edit median is at most 75% of Cabal's, the local-cold median at most
110% and the result survives order reversal. If ranges leave the benefit unclear, retain the
Cabal recommendation. Divide extra setup seconds by median seconds saved per edit and round up
to show break-even edits when savings are positive. Require a working Cabal-only path and no
new dependency of `just verify`. Record tested platforms and timings in
`tools/buck2-conformance/README.md`.


## Idempotence and Recovery

After interruption discard the incomplete manifest, reacquire the correct lock and reconcile
the owned area. Avoid resetting the user's checkout or killing unrelated daemons. Fail closed
on unknown versions, stale generated files or a parity mismatch. Restore commit-only pilot
behavior if the mirror is unreliable.


## Interfaces and Dependencies

No earlier child is required.

Own the shared command, registry and report in `scripts/buck2_dev.py`. Return a locked
workspace handle, snapshot digest over ordered relative input names, modes and content hashes,
canonical labels keyed by package, component kind, name and configuration, generation status,
parity findings, executed assertions, actions and timings. Hold the workspace lock through
result validation. For benchmark work acquire the release workspace lock once before any
mirror locks, acquiring multiple mirrors in sorted path order. Keep the manifest of source
bytes separate from the configuration key so an edit reuses build state but invalidates a
prior result. Supply a read-only snapshot identity function for optional consumers. Use
`-m opt` and record actual compiler and link options. Keep solver and package inventory in
Cabal.


Revision 2026-12-27 — Isolate mirror Git state and verify source, generated targets, fresh
assertions and end-to-end savings.
