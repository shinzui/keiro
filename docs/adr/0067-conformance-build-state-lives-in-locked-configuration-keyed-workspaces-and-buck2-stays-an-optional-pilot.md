---
type: Architecture Decision Record
title: Conformance build state lives in locked configuration-keyed workspaces and Buck2 stays an optional pilot
description: Repository conformance proofs keep compiled state, never test results, in flock-locked workspaces under dist-conformance keyed by tool and configuration identity, and Buck2 through cabal-buck2 is an optional developer tool for generated suites, not part of the gate.
timestamp: 2026-12-05T02:30:00Z
docId: ADR-67
status: Accepted
date: 2026-12-05
originatingPlan: docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md
---

# Conformance build state lives in locked configuration-keyed workspaces and Buck2 stays an optional pilot

## Context

The DSL conformance gate compiled the same Keiro runtime again on every run of
two proofs. The hydration probe builds `keiro` with a probe flag, and the
service-package mutation proof builds a scaffolded service package around the
local `keiro` sources. Each used a fresh temporary build directory: 233 s and
171 s on every run, most of it recompiling unchanged code. The service-package
proof was also nested in the package-owned Hspec suite, which then could not
run from an unpacked source distribution without the repository around it.

Plan 305 also tested whether Buck2 could compile the generated conformance code
faster than Cabal. The route was cabal-buck2 (`mori://simonmar/cabal-buck2`
0.6.0.0), which generates Buck2 targets from the `.cabal` files and uses the
bundled rules of `mori://simonmar/haskell-buck2`. External dependencies are
prebuilt by Cabal. The pilot compared Buck2 with improved Cabal on five
representative suites, at matched optimization and concurrency. The full
results are in
[the results document](../conformance/build-reuse-and-buck2-results.md).

## Decision

**Build state ownership.**

- A repository proof that needs its own compiled state keeps that state in
  `dist-conformance/<namespace>/<key>/`, through
  `scripts/conformance-workspace.py`.
- The key is derived from tool, platform and configuration identity (compiler,
  Cabal, flags, profiling), and never from the commit or from source content.
  A source edit therefore reuses the same area, and Cabal's own freshness
  checks recompile what changed. A configuration change gets a separate area.
- Each area is held under an `fcntl.flock` lock for the whole proof. The
  operating system releases the lock when the holder dies, so the helpers keep
  no "already passed" marker and no PID file. A second user waits, or with
  `--no-wait` is refused with the holder's PID.
- Proof inputs are copied into the area with content-preserving
  synchronization. Unchanged files keep their timestamps; changed or locally
  mutated files are replaced; cleanup removes only manifest-owned files.
- Every proof restores its authored inputs and reruns all assertions on every
  invocation. Only compilation output is reused, never a test outcome.
- These locks are separate from the release workspace lock that `just verify`
  holds.
- The service-package mutation proof is a repository gate
  (`just service-package-proof` in `_verify`). The Hspec suite keeps only the
  package-owned assertions, so it still passes from an unpacked
  `cabal sdist keiro-dsl`.

**Buck2.**

- Buck2 through cabal-buck2 remains an optional, experimental developer tool
  for the generated conformance suites: `tools/buck2-conformance/`,
  `scripts/run-buck2-conformance.py`, and the `buck2-pilot*` recipes.
- It is not a dependency of `_verify`, a release prerequisite, or a packaging
  authority. Cabal and the `.cabal` files remain the single module and
  dependency inventory ([ADR-22](0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md)).
- Generated Buck2 files are never committed. They embed machine-local store and
  toolchain paths and are regenerated in a detached worktree under
  `dist-conformance/buck2-pilot/checkout`.
- Any generated target must pass the runner's parity check against its `.cabal`
  stanza before a result counts: language and extensions
  ([ADR-19](0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md)),
  warning gate, dependencies and modules.
- Buck2 runs with `-m opt` to match Cabal's `-O1`. The pins move together: the
  Buck2 binary is pinned to the release the rules' own CI tests.
- Expanding Buck2 beyond the pilot is follow-up work with its own plan. That
  plan covers upstreaming the generator gaps and migrating the
  recompilation-heavy mutation and proof recipes; it must measure again before
  any change to the gate.

## Consequences

- Repeated gates skip unchanged recompilation. Hydration fell to 25 s and the
  service-package proof to 30 s, with every assertion still run. `just verify`
  went from 2004.6 s to 1640.1 s on a warm machine. A first gate in a fresh
  checkout still pays the full compile cost.
- Deleting `dist-conformance/` is always safe: it only costs a rebuild. Clearing
  one namespace (`conformance-workspace.py clear`) never touches the Cabal store
  or `dist-newstyle`.
- A comment-only `.cabal` edit does not re-plan Cabal, because the elaborated
  plan is unchanged. A real metadata change does re-plan and recompile in the
  same area.
- The Buck2 pilot showed sound invalidation and the same assertion results as
  Cabal. A one-fixture edit ran 70–72% faster, and a warm no-op 90% faster.
  A release-like version restamp showed no gain, because a `.cabal` change
  forces regeneration (17–20 s). The five suites are under 1% of the gate, so
  Buck2 speeds up the developer loop, not releases.
- Using Buck2 has costs:
  - cabal-buck2 links cabal-install 3.18 while the shell provides 3.16, so the
    dependency store is built twice. The first build took about 900 s.
  - Three workarounds owned by the pilot cover nested Cabal packages, dropped
    macOS `frameworks:`, and package-relative Template Haskell files.
  - Buck2 keeps no action cache across daemon restarts without a cache server.
  - Shared caching is unmeasured and unsupported while toolchain paths are
    machine-local.
