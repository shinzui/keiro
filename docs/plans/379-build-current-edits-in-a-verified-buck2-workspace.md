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

Reproduce the five current targets from `COMPONENTS`, including the Language 6 aggregate and
mapped register suites. Record versions, dependency units, package flags and time spent on
first provisioning, solving, generation, build and tests. Check for duplicate store builds
from the generator and shell Cabal version skew. Keep existing pins unless a matched
replacement passes the same suite after checking authoritative releases and tags. Revalidate
nested package handling, macOS frameworks, module granularity and Template Haskell embedded
migration inputs. Prepare minimal upstream reproductions locally and document when each
workaround can be removed.

### M2. A locked mirror builds an uncommitted change and restores it safely

Add `scripts/buck2_dev.py` and `just buck2-dev operation *args`. Reuse the pilot helpers
through an importable module, keeping original commands operational. Hold a lock per worktree,
purpose and build configuration under `dist-conformance/buck2-dev/`. A mirror is a private
copy of the inputs as they exist on disk. Synchronize current bytes, paths and modes for
tracked sources and explicit untracked project inputs, including deletions. Reject escaping
links, unknown necessary inputs and collisions. Exclude secrets, ignored build trees and
generated pilot state. Track a content manifest, recheck it before returning a result and
refuse concurrent edits. Preserve timestamps for identical files. Only remove previously owned
mirror inputs. Keep disposable mutations entirely inside the mirror.

### M3. Verified target contracts survive invalidation and restart

Add a component registry, generated-input key and JSON build report. Key build areas on
platform, toolchain, options and purpose, not commit. Include enabled components, project
files, package descriptions, rules, overrides and flags in regeneration checks. Rebuild edited
source through Buck2 itself. Use the existing `parity` check and refuse unrecognized stanza
forms. Prove a changed assertion fails and passes after restoration, a migration input
triggers rebuilding and a metadata edit regenerates. Compare module and component modes,
repeat after daemon restart and a new worktree. Evaluate local artifact sharing only with
equivalent reproducible tool paths and a verified cache key. Otherwise report that limit.
Never upload artifacts.


## Concrete Steps

From the repository root, run the following after implementing the indicated commands. Use the
Nix shell for both backends. Keep every mutation inside a disposable mirror.

```bash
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
authored diff is unchanged. Measure three matched repetitions per scenario including
synchronization. Require a working Cabal-only path and no new dependency of `just verify`.
Record tested platforms and timings in `tools/buck2-conformance/README.md`.


## Idempotence and Recovery

After interruption discard the incomplete manifest, reacquire the correct lock and reconcile
the owned area. Avoid resetting the user's checkout or killing unrelated daemons. Fail closed
on unknown versions, stale generated files or a parity mismatch. Restore commit-only pilot
behavior if the mirror is unreliable.


## Interfaces and Dependencies

No earlier child is required.

Own the shared command, registry and report in `scripts/buck2_dev.py`. Return a locked
workspace handle, snapshot digest over ordered relative input names, modes and content hashes,
canonical component labels, configuration identity, generation status, parity findings,
actions and timings. Keep the manifest of source bytes separate from the configuration key so
an edit reuses build state but invalidates a prior result. Supply a read-only snapshot
identity function for optional consumers. Use `-m opt` and record actual compiler and link
options. Keep solver and package inventory in Cabal.
