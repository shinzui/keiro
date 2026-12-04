# Buck2 conformance pilot

An optional, bounded experiment from
[plan 305](../../docs/plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md):
can Buck2 compile and run five representative DSL conformance components
faster than the improved Cabal workflow, without weakening any contract? Cabal
remains the release and Hackage authority. Nothing in `just verify` depends on
this directory, and Buck2 is never a release prerequisite.

Results and the expansion decision are in
[docs/conformance/build-reuse-and-buck2-results.md](../../docs/conformance/build-reuse-and-buck2-results.md).

## What is pinned

`dependencies.json` records every pin:

- the Buck2 release `2026-10-15` (tag commit `9a1876786f32806f6b65fc51f4c1c3077efc38a5`,
  `mori://facebook/buck2`), with a SHA-256 for each platform's download. This
  is the release haskell-buck2 0.6.0.0's CI tests its bundled rules against;
  the newer `2026-11-15` cannot load them (`prelude/android/gen_aidl.bzl`
  calls a builtin `warning()` that release lacks);
- cabal-buck2 0.6.0.0 (tag commit `232627f9021c307d14f54d228aa0c50f1e655f4e`,
  `mori://simonmar/cabal-buck2`), installed from the Hackage source
  distribution whose SHA-256 is pinned and whose Haskell sources were compared
  with the tag;
- the rule fork that 0.6.0.0 bundles, haskell-buck2 branch `0.6.0.0` at
  `02ff7e38ca9dcff8f4a1dc7d4dcf82987023b403` (`mori://simonmar/haskell-buck2`),
  checked against `CABAL_BUCK2_VERSION` in the generated `buck2/version.bzl`;
- the cabal-install library the generator links (3.18.1.0) and GHC 9.12.4.

Only `aarch64-darwin` has been exercised. The other platforms have verified
checksums but are untested; the bootstrap refuses any platform without a pin.

## Running it

From the repository root, inside `nix develop`:

```bash
python3 tools/buck2-conformance/bootstrap.py          # pinned buck2 + cabal-buck2 into dist-conformance/buck2-pilot/bin
python3 scripts/run-buck2-conformance.py prepare      # worktree, cabal buck2 --enable-tests, parity check
python3 scripts/run-buck2-conformance.py build        # buck2 build -m opt of the five components
python3 scripts/run-buck2-conformance.py test         # buck2 test, every assertion rerun
python3 scripts/run-buck2-conformance.py mutation
python3 scripts/run-buck2-conformance.py invalidation-check
```

`--mode dev|opt` selects the Buck2 build mode (`opt`, the default here, is the
one that matches Cabal's `-O1`; Buck2's own default `dev` is unoptimized).
`--granularity module` compiles each module as its own action through
cabal-buck2's experimental per-module mode; run `prepare` with the same flag
first. The runner enables it with `"compile_granularity": "module"` in the
root `cabal-buck2.bzl`, the key the bundled rules accept; the 0.6.0.0 README's
`"per_module": True` is rejected by `haskell_library`. Builds and tests run
with `-j` equal to the CPU count, the same budget as Cabal's `jobs: $ncpus`,
and `buck2 test` reruns every test binary each time.
`just buck2-pilot <operation> [args]` is a shorthand.

The matched comparison with Cabal is `compare --backend cabal|buck2-component|buck2-module
--case cold|warm|fixture|runtime|provenance --stage prepare|build|test|restore`,
one stage per call so that `scripts/measure-conformance.py pilot` times each.
Cabal builds the same five test suites from the same worktree into
`dist-conformance/buck2-pilot/cabal-build`; Buck2 regenerates its files inside
the build stage when a case edits a `.cabal` file, and that time is counted.

## Pilot-owned workarounds

`prepare` applies three workarounds to the generated worktree, and only there.
None changes `cabal.project`, a `.cabal` file, or the Cabal solution.

- **Nested packages outside the pilot's closure.** `keiro-dsl/test` and
  `keiro-dsl/test/conformance-behavior-complete` are Cabal packages of their
  own inside the `keiro-dsl` package directory. Open-source Buck2 refuses a
  source file that belongs to a subpackage, so `keiro-dsl` would not load.
  `prepare` deletes the generated `BUCK`, `BUCK.cabal.bzl` and `cabal-buck2/`
  of those two packages, which none of the five components depend on.
- **macOS frameworks.** cabal-buck2 0.6.0.0 drops Cabal's `frameworks:` field,
  so a static link misses `Security` (splitmix) and `Cocoa` (streamly).
  `prepare` reads the frameworks the prebuilt store packages registered and
  writes them as `linker_flags` defaults into a root `cabal-buck2.bzl`.
- **Files that Template Haskell embeds.** keiro-migrations embeds
  `expected-schema/`, `migrations/` and friends through
  `makeRelativeToProject`. Cabal compiles from the package directory; Buck2
  compiles from the project root and does not make `extra-source-files` an
  input of the compile. `prepare` links each top-level `extra-source-files`
  entry at the worktree root and adds the generated
  `keiro-migrations-extra-source-files` target to the compile through a `-i`
  flag (an `OVERRIDES` entry in `cabal-buck2.bzl`), so an edit to an embedded
  file still invalidates the library.

## Where things live

All pilot state is under `dist-conformance/buck2-pilot/`, which git ignores:
`bin/` (the two tools), `downloads/`, `src/` (the unpacked generator source),
`reports/` (logs and JSON evidence), and `checkout/`, a detached git worktree of
the commit under test. `cabal buck2` writes `BUCK`, `BUCK.cabal.bzl`,
`buck2/`, `cabal-buck2/`, `third-party/haskell`, `.buckconfig` and `PACKAGE`
into that worktree only. They embed absolute local tool paths, so none of them
is committed. Mutations and invalidation probes edit the worktree and restore
it from git.

The worktree is disposable:

```bash
(cd dist-conformance/buck2-pilot/checkout && ../bin/buck2 kill)
git worktree remove --force dist-conformance/buck2-pilot/checkout
git worktree prune
```

then `prepare` rebuilds it. Stop the Buck2 daemon with `buck2 kill` inside the
worktree, never by process name.
