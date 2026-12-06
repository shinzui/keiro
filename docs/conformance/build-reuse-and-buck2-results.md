# DSL conformance build reuse and the Buck2 pilot: results

This records what [plan 305](../plans/305-reuse-dsl-conformance-builds-and-pilot-buck2.md)
measured and decided. Phase one made the repository's own Cabal conformance
proofs reuse their compilation state. Phase two built five representative
conformance suites with Buck2, through cabal-buck2, and compared them with
Cabal on the same inputs. Every number below comes from a report written by
`scripts/measure-conformance.py` or `scripts/run-buck2-conformance.py`; the
reports and full logs stay under `dist-conformance/` (ignored by git) and the
paths are given so that a later run can be compared with them.

Plan 304 archived the standalone historical comparator and the published
reservation component. The current pilot selects the Language 6 aggregate
suite with its committed structural event fixture, and the mapped register
construction suite. The measurements below used the original targets.
[Plan 304](../plans/304-retire-legacy-language-and-runtime-compatibility-before-keiro-1-0.md)

## Summary

- **Phase one (Cabal reuse) is complete.** The hydration probe and the
  service-package mutation proof now keep their compiled state in
  configuration-keyed, locked workspaces under `dist-conformance/`, and the
  adoption proof resolves the CLI once. On a repeated run hydration fell
  from 233.2 to 25.0 s and the service-package proof from 170.8 to 29.5 s,
  each compiling nothing for unchanged inputs while running every
  assertion. The independent phases fell from 1477.7 to 989.4 s per run
  (median), and `just verify` passed in 1640.1 s against 2004.6 s.
- **Phase two (Buck2 pilot) succeeded as an experiment.** cabal-buck2
  0.6.0.0 generated explicit Buck2 targets for the five representative
  suites. Their contracts matched the `.cabal` declarations, they ran the
  same assertions, failed both semantic mutations with Cabal's diagnostics,
  and invalidated correctly. This needed three pilot-owned workarounds for
  generator gaps.
- **Decision: expand narrowly.** The pre-registered rule is met through the
  one-fixture edit (Buck2 70–72% faster, with no local-cold regression). The
  release-like provenance restamp shows no gain, and these suites are under
  1% of the gate. Buck2 is recommended as an optional developer tool for the
  generated conformance suites, with the follow-up scope listed below. It
  does not replace or join `just verify`, and Cabal stays the release
  authority.

## Machine and method

All runs were on one aarch64-darwin machine with 36 logical CPUs, GHC 9.12.4,
cabal-install 3.16.1.0 (`jobs: $ncpus`), PostgreSQL clusters created per test
run by keiro-test-support, inside `nix develop`. Each scenario ran three times
in a detached worktree of a fixed commit; medians are reported with their
range. The machine was not dedicated: another checkout was compiling during
the baseline, and parts of the Buck2 bootstrap and of the phase-one
validation ran at `nice 19` beside baseline runs, so the baseline's absolute
numbers carry some contention. Changes of the size reported here are well
outside the spread between runs; small differences are not.

Compilation counts are GHC's own `[i of n] Compiling` lines (Cabal) and the
actions `buck2 log what-ran` lists (Buck2). A Buck2 action is one GHC
invocation for a whole component in the default granularity and one per
module in per-module granularity, plus link, archive and package actions, so
action counts are comparable between Buck2 runs but not with Cabal's module
counts.

## Phase one: Cabal build reuse

Reports: `dist-conformance/reports/baseline.json` (commit `c533b542`, the
workflow before this plan, with only `scripts/measure-conformance.py` added
as an untracked file; run directory `baseline-20261204T202427Z`) and `dist-conformance/reports/reuse.json`
(commit `ea69a512`; run directory `reuse-20261204T224502Z`). Both ran
`nix develop -c python3 scripts/measure-conformance.py <scenario> --runs 3 --gate`
in a fresh detached worktree, so run 1 of each starts with an empty
`dist-newstyle` and an empty `dist-conformance` but the developer's existing
Cabal store (a *local-cold* run). The baseline ran on a contended machine and
the reuse measurement on a quiet one; phases the plan did not change ran
5–9% faster in the reuse report (for example `initial-hole-proof` 132.6 →
125.2 s, `mapped-register-construction-proof` 140.8 → 128.2 s), which is the
size of difference that contention alone explains.

| Phase | baseline median (range), s | reuse median (range), s | change of median |
|---|---|---|---|
| dsl-build | 35.9 (32.3–318.2) | 32.8 (31.4–313.7) | within noise |
| dsl-test | 657.7 (655.4–742.6) | 426.5 (425.0–428.3) | −35% |
| service-package (inside dsl-test) | 170.8 (164.5–180.6) | 29.5 (29.2–168.0) | −83% |
| hspec-behavior-complete (inside dsl-test) | 318.5 (316.8–330.4) | 304.5 (304.0–304.7) | within noise |
| hspec-no-aggregates (inside dsl-test) | 46.6 (45.5–51.9) | 42.5 (42.5–43.3) | within noise |
| corpus-check | 17.0 (16.4–25.9) | 15.4 (15.4–23.2) | within noise |
| process-mutation | 100.8 (93.6–110.4) | 85.8 (85.2–86.3) | −15% (partly noise) |
| hydration | 233.2 (232.7–253.7) | 25.0 (24.9–208.7) | −89% |
| checked-mapping-adoption | 12.2 (11.8–13.1) | 9.8 (9.8–9.8) | −20% (partly noise) |
| initial-hole-proof | 132.6 (130.7–143.0) | 125.2 (125.1–126.1) | not changed by the plan |
| mapped-structural-enum-equality-proof | 91.7 (89.4–101.0) | 86.5 (86.5–87.5) | not changed by the plan |
| consumer-enum-literal-proof | 25.8 (25.1–30.7) | 24.5 (24.4–25.4) | not changed by the plan |
| mapped-register-construction-proof | 140.8 (140.0–152.5) | 128.2 (127.4–129.5) | not changed by the plan |
| replay-compatibility | 0.4 (0.3–0.4) | 0.3 (0.3–0.3) | not changed by the plan |
| **independent phases, total per run** | 1477.7 (1439.1–1850.8) | 989.4 (988.6–1602.8) | −33% |
| **`just verify`, measured once after the runs** | 2004.6 (exit 0) | 1640.1 (exit 0) | −18% |

Phases marked "inside dsl-test" are Hspec examples that `cabal test
keiro-dsl:tests` also runs; they are timed separately with an exact `--match`
and are not added to the total. The first reuse run is local-cold and pays the
same compilation as every baseline run (hydration 208.7 s, service-package
168.0 s); runs 2 and 3 are the repeated-gate case the plan targets.

What was compiled, from each proof's own log (`dist-conformance/reports/*/run-N/`):

- **Hydration probe.** The baseline script built in a fresh `mktemp`
  directory, so every run recompiled the whole probe variant of `keiro` and
  its two reaction probes. The reuse runs wrote 218 object files into
  `dist-conformance/hydration/<key>/` on run 1 and none on runs 2 and 3, whose
  logs report `probe build (process-reactions): 0 modules compiled` and
  `probe build (process-state-authority): 0 modules compiled`; every
  hydration assertion still ran.
- **Service-package proof.** The baseline's Hspec example built a fresh
  disposable project every time. The reuse runs compiled 139 modules on run 1;
  on runs 2 and 3 the log reads `baseline pass (0 modules compiled; 193
  external units match the active plan)`, `expected workflow-name mutation
  failure (4 modules compiled)`, `restored baseline pass (4 modules
  compiled)`. The positive, negative and restored proofs all ran, and the
  mutation's failure is accepted only with its expected-versus-actual
  diagnostic line.
- **Rest of `dsl-test`.** Besides the 141 s the service-package proof no
  longer costs, the Hspec example that compiled a second scaffold of a changed
  workflow (`keeps Expectations fixed when re-scaffolding a changed workflow
  fact`) now checks the immutable Expectations file without that nested
  compilation; the compilation it did is covered by the service-package proof
  in `_verify`. The rest of `dsl-test` fell from 486.9 to 397.0 s.
- **Adoption proof.** The CLI is resolved once with `cabal list-bin` instead
  of a planning pass per invocation; the 2.4 s saved is the size of the noise,
  so it is reported but not claimed.

The gate figure is one run of `just verify` after the three runs, so the
hydration and service-package workspaces were warm (the gate wrote 0 objects
under `dist-conformance/hydration` and 4 under `dist-conformance/service-package`)
— the situation of a maintainer re-running the gate. A first gate in a fresh
checkout pays the cold costs above, about the same as before. Both gates
compiled the same 189 modules in `dist-newstyle`, mostly the suites the
measured phases do not build.

Recovery and invalidation were checked separately, in a disposable worktree
(`dist-conformance/reports/recovery-checks-20261204/results.json`):

| Check | Result |
|---|---|
| Hydration local-cold | 405.8 s on a contended machine; 204 + 14 probe modules |
| Hydration unchanged rerun | 0 modules compiled, every assertion run, 27.2 s |
| One-line edit of `keiro/src/Keiro/Command.hs` | 1 module recompiled |
| Comment-only edit of `keiro/keiro.cabal` | no re-plan (the elaborated plan is unchanged), nothing recompiled |
| Real `ghc-options` edit of `keiro/keiro.cabal` | `plan.json` rewritten, 77 modules recompiled in the same configuration directory |
| Profiling on versus off | distinct configuration keys, so distinct directories |
| Second user with `--no-wait` while a run holds the lock | refused, naming the holder's pid |
| `SIGKILL` of the whole process group mid-build | next run took the lock and passed |
| Service-package local-cold / unchanged | 139 modules, 206 s / 0 + 4 + 4 modules, 31.5 s |
| `SIGKILL` while the service-package copy was mutated | next run restored the copy and passed all three proofs |
| Authored tree after all of the above | clean |

The phase-one obligations remain in `_verify`: `service-package-proof` runs
after `process-reaction-proof`, the hydration and adoption scripts keep every
assertion, and `scripts/tests/` (102 tests) covers lock release after a killed
holder, exclusion of a second user, timestamp preservation of unchanged
copies, replacement of changed or locally mutated copies, restoration after a
failing command and after a hard interruption, and cleanup containment. The
renamed Hspec example also passes from an unpacked `cabal sdist keiro-dsl`
built against the published dependency set.

## Phase two: the Buck2 pilot

### What was built, and how

The pilot lives in `tools/buck2-conformance/` (pins and bootstrap) and
`scripts/run-buck2-conformance.py` (prepare, build, test, mutation,
invalidation-check, compare), exposed as the optional `just
buck2-pilot-bootstrap` and `just buck2-pilot <operation>` recipes; neither is
part of `_verify`. Everything happens in a detached worktree at
`dist-conformance/buck2-pilot/checkout`, recreated when the commit under test
changes; the authored tree stays clean.

| Pin | Value |
|---|---|
| Buck2 | release `2026-10-15`, tag commit `9a1876786f32` (`mori://facebook/buck2`), per-platform SHA-256 in `dependencies.json` |
| cabal-buck2 | 0.6.0.0, tag commit `232627f9021c` (`mori://simonmar/cabal-buck2`); Hackage sdist identical to the tag |
| Rules | bundled haskell-buck2 fork, branch `0.6.0.0` at `02ff7e38ca9d` (`mori://simonmar/haskell-buck2`) |
| cabal-install library linked by the generator | 3.18.1.0 (Cabal 3.18.2.0) |
| Compiler | GHC 9.12.4 from the Nix shell |
| Tested platform | aarch64-darwin only (checksums pinned for four) |

Buck2 compiles every Keiro library and the five suites as explicit targets:
the action log shows `haskell_compile`, `haskell_link`, `archive` and
`haskell_package` actions invoking `ghc-9.12.4` directly, and no Buck2 action
invokes `cabal`. External dependencies (298 units) are *prebuilt by Cabal*
into its store by the generator's linked cabal-install library and imported by
Buck2; Buck2 does not build them, and nothing here claims it accelerated them.
Builds use `-m opt`, which passes `-O` like Cabal's default `-O1` (`dev`
passes none), and `-j 36`, matching the Cabal configuration's
`jobs: $ncpus`. Test results are never reused: `buck2 test` reruns every
binary on every invocation.

### Feasibility

1. **Cabal version skew.** cabal-buck2 never runs a `cabal` binary; its
   linked 3.18.1.0 library solves and builds into the same store, so no 3.18
   `cabal` is needed. It does not reuse store entries the shell's cabal
   3.16.1.0 built: the first generation took 903.5 s (at `nice 19`, beside a
   baseline run), almost all of it rebuilding 261 external packages under new
   unit IDs. Later regenerations take 20–41 s. Each switch between the two
   Cabal versions also rewrites the shared Hackage index cache.
2. **Solver equivalence.** Passes: both plans hold 421 units; the 298
   external units agree in version and flags; `keiro-dsl +werror-generated`
   and `keiro-ops-http +compose-example` agree; no package has two versions.
3. **Source-repository packages.** None in `cabal.project`.
4. **Unsupported packages.** None: generation needed neither `--keep-going`
   nor `--enable-custom-setup`.
5. **Contract preservation.** Passes for all five components through the
   runner's parity check, which compares each generated target's language,
   default and other extensions, `ghc-options` in Cabal's merge order,
   dependencies, `main-is` and module-to-path map with the `.cabal` stanza
   under the active flags, and fails on any difference.

Three generator gaps needed pilot-owned workarounds, each confined to the
worktree and each a candidate upstream issue:

- **Nested Cabal packages.** `keiro-dsl/test` is itself the package
  `keiro-dsl-codec-compare-artifact-info`, and `keiro-dsl-behavior-complete-report`
  is nested too; Buck2 refuses a source file that lies in another `BUCK`
  package, so `keiro-dsl` would not load. The runner deletes the two nested
  packages' generated files (both outside the five suites' closure).
- **macOS frameworks.** The generator drops Cabal's `frameworks:` field, so
  the static link missed `Security` (splitmix) and `Cocoa` (streamly). The
  runner reads them from the store's package database and adds them as
  `linker_flags` defaults in a pilot-owned root `cabal-buck2.bzl`.
- **Package-relative Template Haskell files.** keiro-migrations embeds its
  schema and migration files with paths relative to the package; Buck2
  compiles from the project root and does not make `extra-source-files`
  compile inputs. The runner links those entries at the worktree root and
  adds the generated `keiro-migrations-extra-source-files` target to the
  compile through an `OVERRIDES` `-i$(location …)` flag, so editing an
  embedded file still invalidates the library.

The documented per-module switch, `"per_module": True` in `cabal-buck2.bzl`,
is rejected by the pinned rules; their own key, `"compile_granularity":
"module"`, works.

### Correctness and invalidation

All five components — `keiro-dsl-conformance`,
`keiro-dsl-conformance-structural-nominals`,
`keiro-dsl-conformance-codec-compare`, `keiro-workspace-proof-conformance` and
`keiro-dsl-conformance-process-reactions` — build and pass under `buck2 test`
in both granularities. Test binaries run from their package directory, as
under `cabal test`, so codec comparison finds its package-relative fixtures;
the PostgreSQL-backed process-reaction suite provisions its cluster through
the same environment.

When Plan 304 retires the historical comparator, use
`keiro-dsl-conformance-aggregates-language6` for the current file-based codec
workload. Its structural codec proof reads
`keiro-dsl/test/golden-payloads/structural-conformance/ArtifactCatalog/ArtifactRecorded.v1.json`
and compares exact current event bytes. Removing the file fails that proof.
The component also runs the other current aggregate proofs, so its elapsed
time requires a new baseline.

Both mutations fail with Cabal's exact diagnostics and pass after
restoration, in both granularities:

- service workflow name: `FAIL  workflow/WorkspaceProofWorkflow/name expected="workspace-proof-workflow" actual="workspace-proof-workflow-v2"`;
- process reaction guard (`==` to `!=` on the Sev1 arm): `process reaction conformance failed: guarded Sev1 arm`.

Invalidation probes (`just buck2-pilot invalidation-check`, `-m opt`), each
followed by an unmeasured rebuild of the restored tree so that a probe's count
holds only what its own edit invalidated:

| Probe | component granularity: actions | module granularity: actions |
|---|---|---|
| unchanged | 0 | 0 |
| generated source of one fixture | 2 (that suite's compile and link) | 16 |
| hand-owned hole (comment) | 1 | 15 |
| immutable Expectations (comment) | 1 (workspace-proof suite only) | 4 |
| `keiro` runtime library | 8 (every component) | 88 |
| version banner only | 1 | 15 |
| `ghc-options` line in `keiro-dsl.cabal` | detected as stale generation, regenerated, 2 | regenerated, 16 |
| unused binding in a hole module | fails under `-Werror` | fails under `-Werror` |
| `keiki` removed from a suite's dependencies | fails to compile | fails to compile |
| `fixtures/artifact-info/canonical.json` deleted | codec-compare test fails | codec-compare test fails |
| a declared source deleted | fails at load time | fails at load time |

Unrelated suites were not rebuilt by a fixture, hole, expectations or banner
edit. Per-module granularity has one compile action per module, so the same edit
appears as more, smaller actions; the two columns show invalidation breadth,
not cost.

The generated toolchain and prebuilt-dependency paths are absolute and local
to this machine (`third-party/haskell/cabal-store` and the GHC links point at
the user's store and `/nix/store`); they are **non-portable**. Buck2 also keeps
no action cache across daemon restarts without a cache server: after
`buck2 kill` the next build reruns actions whose outputs are already in
`buck-out`.

### Matched comparison

Report: `dist-conformance/reports/pilot.json` (run directory
`pilot-20261205T003054Z`, commit `ea69a512`, quiet machine), from
`nix develop -c python3 scripts/measure-conformance.py pilot --runs 3`. Every
phase calls `scripts/run-buck2-conformance.py compare`, whose per-stage
records, with action and module counts, are in
`dist-conformance/buck2-pilot/reports/compare.jsonl`. Both backends work on the
same worktree and inputs and build the same five test suites with
everything they depend on inside the workspace:

- **cabal**: `cabal build` / `cabal test` of the five `test:` targets with
  Cabal's default `-O1`, `jobs: $ncpus`, and its own build directory
  `dist-conformance/buck2-pilot/cabal-build` outside the worktree;
- **buck2-component**: `buck2 build` / `buck2 test -m opt -j 36`, one GHC
  action per component;
- **buck2-module**: the same with `compile_granularity = module`, one GHC
  action per module through the rules' persistent worker.

In both Buck2 modes, dependencies are prebuilt by Cabal into its store, test
results are not reused, and only the local daemon's state is cached (no cache
server). Cases:

- **cold** removes the backend's build output (`cabal-build`, or `buck2
  clean`) with the dependency store present;
- **warm** rebuilds and retests with nothing changed;
- **fixture** appends a binding to one generated fixture module
  (`keiro-dsl/test/conformance/Generated/HospitalCapacity/Reservation/Domain.hs`);
- **runtime** appends a comment to `keiro/src/Keiro/Command.hs`;
- **provenance** restamps the generator version in the banner of every
  file that carries one, 111 files including a `.cabal` file, as a release's
  version bump does.

Each edit is reverted, and the tree rebuilt unmeasured, before the next case.
A `.cabal` change makes the runner regenerate the Buck2 files before
building, and that regeneration is inside the provenance numbers.

Build plus test, seconds, median of three (range):

| Case | cabal | buck2-component | buck2-module |
|---|---|---|---|
| cold | 192.3 (192.1–193.1) | 158.5 (158.2–158.8) | 83.0 (82.9–84.7) |
| warm | 14.7 (14.6–15.1) | 1.5 (1.5–1.5) | 1.5 (1.5–1.5) |
| fixture | 18.2 (18.1–18.3) | 5.0 (5.0–5.1) | 5.4 (5.3–5.6) |
| runtime | 21.0 (20.9–21.0) | 7.2 (7.2–7.4) | 5.7 (5.4–5.8) |
| provenance (incl. regeneration) | 48.1 (47.8–48.2) | 49.4 (49.3–51.1) | 46.0 (45.8–46.4) |

| Case | buck2-component vs cabal | buck2-module vs cabal |
|---|---|---|
| cold | 18% faster | 57% faster |
| cold, plus generating the Buck2 files once (21.2 s / 17.7 s) | 7% faster | 48% faster |
| warm | 90% faster | 90% faster |
| fixture | 72% faster | 70% faster |
| runtime | 66% faster | 73% faster |
| provenance | 3% slower | 4% faster |

Split by stage (medians, seconds):

| Case | cabal build / test | buck2-component build / test | buck2-module build / test |
|---|---|---|---|
| cold | 178.7 / 13.6 | 156.3 / 2.2 | 80.9 / 2.1 |
| warm | 4.4 / 10.3 | 0.2 / 1.2 | 0.2 / 1.2 |
| fixture | 7.8 / 10.3 | 3.8 / 1.2 | 4.1 / 1.3 |
| runtime | 9.8 / 11.2 | 6.0 / 1.2 | 4.4 / 1.3 |
| provenance | 36.8 / 11.2 | 48.2 / 1.3 (of which regeneration ≈ 19) | 44.7 / 1.3 (of which regeneration ≈ 17) |

Work done per build (identical in all three runs):

| Case | cabal modules compiled | buck2-component actions | buck2-module actions |
|---|---|---|---|
| cold | 338 | 42 | 391 |
| warm | 0 | 0 | 0 |
| fixture | 8 | 2 | 16 |
| runtime | 1 | 8 | 112 |
| provenance | 97 | 6 (5 GHC compiles) | 145 (97 GHC invocations) |

Reading the numbers:

- The run-to-run spread is under 4% in every case, far from the 25%
  threshold, so no extra repeats were needed.
- Most of Cabal's warm, fixture and runtime time is fixed overhead: a no-op
  `cabal build` of the five targets takes 4.4 s and `cabal test` 10.3 s. Both
  backends run all five suites, the PostgreSQL-backed one included; Buck2's
  daemon has nothing to plan and runs the five binaries concurrently.
- The provenance case is a wash. The restamp touches a `.cabal` file, so
  Buck2 must regenerate (17–20 s), and in component granularity it then
  recompiles every affected component whole. Without the regeneration, module
  granularity would have needed about 29 s; the regeneration cannot be
  skipped, because the generated files carry the `.cabal` declarations.
- Buck2's warm numbers depend on a running daemon. After `buck2 kill` there
  is no persisted action cache, so the next build redoes actions whose
  outputs are already on disk.

### Dependency provisioning, measured separately

The generator's cabal-install 3.18 library does not reuse the store entries
that the shell's cabal 3.16 built. Its first run rebuilt 261 external packages
in 903.5 s; that run was contended (`nice 19`, beside a baseline run), so the
quiet-machine cost is unmeasured but of that order. The cost recurs whenever the
dependency solution changes, in addition to Cabal's own rebuild of the same
packages for the shell's cabal. It is excluded from the table above, as the
cold case's definition excludes dependency provisioning for Cabal too.
Amortized against the fixture case's saving of about 13 s, it is repaid after
roughly 70 edits per dependency-solution change.

### Expansion rule

The rule fixed before measurement: recommend expansion only if all
correctness and invalidation proofs pass, and the pilot's end-to-end median
is at least 25% faster than improved Cabal in the one-fixture-edit case or
the provenance case, without more than a 10% regression local-cold.

| Condition | Result |
|---|---|
| Correctness, mutation and invalidation proofs | all pass, both granularities |
| Fixture case at least 25% faster | met: 72% (component), 70% (module) |
| Provenance case at least 25% faster | not met: −3% / +4% |
| Local-cold regression no more than 10% | met: 18% / 57% faster, 7% / 48% faster with generation |

The rule is met through the fixture case. The provenance case, the one closest
to a release, shows no gain.

### Recommendation

**Expand, narrowly, as an optional developer tool for the generated
conformance suites, not as a release-path change.** Buck2 through cabal-buck2
compiles Keiro's generated conformance code with the same contracts, the same
assertion results and negative-proof diagnostics, and sound invalidation, and
it turns the edit-build-test loop on these suites from 15–21 s into 1.5–7 s.
It does not make a release faster. A version restamp costs the same on both
backends, and these five suites are a small part of `just verify` (1640 s):
their Cabal build plus test is about 15 s warm. Moving only them would save
about 13 s of the gate, under 1%, and nothing on a fresh checkout, where Cabal
must still build everything else.

The follow-up scope, for a later plan; nothing here changes `just verify` or
release prerequisites:

1. Report the three generator gaps upstream to cabal-buck2 (nested packages,
   `frameworks:`, package-relative Template Haskell files), plus the README's
   `per_module` key, and drop each pilot workaround once a pinned release fixes
   it.
2. Extend the pilot to the mutation and proof recipes whose cost is repeated
   recompilation of generated code (`process-mutation` 85.8 s,
   `initial-hole-proof` 125.2 s, the mapped and consumer proofs 239.2 s
   together, and the Hspec plan-337 example), after measuring how much of
   each is compilation rather than assertions. Only that migration could
   move the whole gate, and it is where a per-module, daemon-resident build
   would have its largest effect.
3. Measure the 3.18 store rebuild on a quiet machine, and track the Cabal
   version skew. If cabal-install and cabal-buck2 come to share one library
   version, that double provisioning disappears.
4. Shared caching stays out of scope until a portable toolchain exists (see
   below).

### Maintenance cost and unsupported cases

- **Young generator and forked prelude.** cabal-buck2's first tag was
  2026-10-07, and the rules are a fork of the Buck2 prelude. Both are pinned
  by commit, and the Buck2 binary is pinned to the release the fork's CI
  tests (`2026-11-15` cannot load these rules). Every bump means re-checking
  three pins together.
- **Cabal version skew.** The generator links cabal-install 3.18.1.0, while
  the shell provides 3.16.1.0. The result is a second build of the dependency
  store and index-cache rewrites on every switch.
- **Three pilot-owned workarounds** (above), each of which a generator
  upgrade may break or make unnecessary.
- **Generated files are machine-local.** They embed absolute store and
  `/nix/store` paths, so they are never committed and are regenerated per
  checkout, compiler change, or `.cabal` change (17–41 s).
- **Unsupported here:** nested Cabal packages inside another package's source
  tree, macOS frameworks of prebuilt packages, package-relative Template
  Haskell file reads, and `other-extensions` (cabal-buck2 passes them to GHC
  where Cabal does not; no Keiro component declares any). The pilot was tested
  on aarch64-darwin only.

### Measured, and outside the pilot

Measured: Buck2 file generation and regeneration; compilation and linking of
the Keiro libraries and the five suites; their test execution, including one
PostgreSQL-backed suite; a release-like provenance restamp; and the one-time
rebuild of the dependency store for the generator's Cabal library
(contended).

Not measured: corpus generation (`keiro-dsl` regenerating the fixtures);
the other 60-odd test suites and the Hspec suite; the mutation and proof
scripts; Hackage packaging (`cabal sdist`, upload checks) and Haddock; a
package-version or dependency-unit change beyond that first store rebuild;
and a **shared or remote cache**. No cache service was available or
authorized. The generated toolchain paths are machine-local, and upstream
does not yet consider sharing a cache across machines with different system
software safe. Shared caching is therefore **unmeasured**, and nothing here
claims a benefit from it.
