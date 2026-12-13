---
id: 360
slug: retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary
title: "Retire predecessor ledger and edition migration paths and set the keiro-dsl 1.0 library boundary"
kind: exec-plan
created_at: 2026-12-10T00:27:36Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
master_plan: "docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T00:27:36Z
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      verdict: "comments"
      note: "Pre-implementation round: design holds; bench claim false; one broken test unnamed"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Applied review corrections; paired corpus-check timing; keep EP-2 bench stanza building"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-13T04:50:33Z
      mode: "implement"
      note: "Implemented M1-M4 with the M3 single-library fallback; owner acceptance pending"
---

# Retire predecessor ledger and edition migration paths and set the keiro-dsl 1.0 library boundary

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

`keiro-dsl scaffold` writes small text files beside the Haskell it generates and reads them
back on the next run. Release 0.28.0.0 executes only Language 6, yet the tool still ships
code that upgrades output trees written by releases 0.10 to 0.14, two command-line flags
that drive it, a ledger reader that answers every problem with one sentence, and a Haskell
library that exposes almost every internal module. This plan removes the first, sharpens the
second and narrows the third, so that what is frozen at 1.0 is only what Language 6 uses.

Afterwards three things are observable. A user whose output tree holds a ledger this release
cannot use is told the line and the reason, for example ``line 7: naming edition
`idiomatic-v1` is retired``, and is told whether to restore the file or to run
`keiro-dsl 0.27.0.0` first; today every such case prints "exists but could not be used".
`keiro-dsl scaffold --help` no longer lists `--apply-name-migrations` or
`--apply-generated-haskell-edition`, and an output tree holding a pre-0.11 sidecar name is
refused with the file named and nothing written. A Haskell program that depends on the
`keiro-dsl` library can import nineteen modules (parse, print, check, report, diff, compose,
topology) and cannot import `Keiro.Dsl.ScaffoldRun`, `Keiro.Dsl.ScaffoldRecord` or any other
back-end module; `nix develop -c just dsl-api-boundaries` fails if the list changes without
the script and the decision record changing with it.

Nothing a current user has on disk changes: every ledger, fragment and generated module in
the committed Language 6 corpus is rewritten to the same bytes.


## Progress

- [x] Milestone 1: predecessor naming editions and pre-0.11 sidecar names are refused on
  sight with a pointer to 0.27.0.0, and the two flags, the three migration modules' moving
  parts and the tests that synthesised such trees are gone; the corpus regenerates unchanged.
  Done 2026-12-13:
  - `HaskellSourceMove`, `SidecarMigration`, both flags and every "Removed outright"
    export are gone. `RetiredSidecars` and the `RetiredSidecarPresent` refusal are new.
  - `keiro-dsl-test` passes 1,018 examples; the new "ledger refusals" block has 16 cases,
    each comparing tree snapshots.
  - `corpus-regen` changes only the hand-built golden line. The sidecar transcript matches
    Concrete Steps, and both flags are refused by the option parser with exit 1.
- [x] Milestone 2: the three ledger readers return a located, specific reason; every row the
  writer always emits is required; the conformance ledger no longer tolerates a malformed
  duplicate row; ledger bytes for the corpus are unchanged.
  Done 2026-12-13:
  - The three readers return `Either LedgerFailure` with a line and a reason. The
    edition and duplicate-row transcripts match Concrete Steps.
  - Render-of-parse holds for all 50 committed scaffold ledgers and the conformance
    ledger.
  - `keiro-dsl-test` passes 1,034 examples. Corpus regeneration leaves no diff.
- [x] Milestone 3: the public `keiro-dsl` library offers exactly the modules in the
  boundary list, proven by a suite that compiles against the public library alone and by the
  rewritten `dsl-api-boundaries` gate; the stale `-Wno-deprecations` allowance is resolved. Done 2026-12-13 with the plan's fallback, which awaits the owner's acceptance:
  - There is one library, compiled as before. The 20-module boundary is a documented
    contract:
    - the package description lists the modules;
    - the 42 other exposed modules carry a "not covered by the package versioning
      policy" header;
    - `check-keiro-dsl-api-boundaries.py` checks the constant, the description and the
      headers against each other, and restricts `keiro-dsl-public-api-test` to the 20.
  - `-Wno-deprecations` is removed.
  - `keiro-dsl-test` passes 1,033 examples, and `keiro-dsl-public-api-test` passes.
    Corpus regeneration leaves no diff.
- [x] Milestone 4: the decision record, both changelogs and the user pages agree with the
  code, and `nix develop -c just verify` passes.
  Done 2026-12-13:
  - ADR-72 is accepted, with the owner's acceptance of the fallback recorded as pending.
    ADR-15, ADR-19, ADR-22 and the `scaffold record` term are amended.
  - Changelogs, user pages and the authoring skill are updated, and `just verify`
    passes.
- [x] Performance evidence: corpus-check baseline recorded before Milestone 1; candidate
  medians after Milestones 2 and 3 are each at most 1.10 times it, with raw numbers
  recorded (Validation and Acceptance, Performance).
  Done 2026-12-13: the baseline median is 5.10. Paired ratios against the baseline
  worktree are 0.958 after Milestone 2 and 1.004 after Milestone 3.


## Surprises & Discoveries

- Milestone 3 prototype (2026-12-13). The two-library design failed the plan's
  documentation test. `cabal haddock keiro-dsl --haddock-for-hackage` produced an archive
  that documents only the private library: all 80 modules, under
  `keiro-dsl-0.28.0.0-docs/keiro-dsl-internal/`, with nothing for the public library
  itself. Hackage would have shown no `keiro-dsl` documentation while publishing every
  internal page. The changelog checker also stopped seeing into re-exported modules.

  The plan's fallback was taken: one library with every module exposed, and the boundary
  a documented contract enforced by the same script. The archive again has the
  0.27.0.0 layout: module pages at the root, internal pages carrying the notice. The
  checker reads all 62 exposed modules unchanged. The fallback hides nothing from the
  compiler, so the owner must accept it before this plan is complete.

  Found while prototyping:
  - Generated `--codec-comparison` modules import `Keiro.Dsl.CodecCompare`, so it is in
    the boundary (20 modules, not 19).
  - `Keiro.Dsl.Diff` now re-exports `FoldSurfaceError` and `renderFoldSurfaceError`, so
    `diffSources` can be typed from boundary modules.
  - Six types in boundary signatures are still exported only by internal modules:
    `CoordinationImpact`, `MappedImpactDelta`, `ProjectionSupplyAnalysis`,
    `AggregateSymbols`, `MappedConsequence` and `ResolvedAggregateType`. A 1.0 boundary
    should re-export them or narrow those signatures.
  - The `tools/corpus-regen` move into the package served only the split, and was
    reverted.

- Milestone 2 (2026-12-13):
  - **Row order.** The readers keep `mapping` and `nominal-mapping` rows in file order.
    Before, ordinary rows came first, and render-of-parse failed on
    `structural-nominal-leaves`. Mapping drift is keyed by spec name, so the order
    changes no report.
  - **Retired source language.** It is detected by the text of the
    `LanguageVersion` error, since that module is not this plan's to edit. A ledger with
    no `source-language` row is classed as a retired format and gets the 0.27.0.0
    pointer.
  - **Ledger reads.** Workspace runs now decode each ledger once; before, they read the
    workspace and context ledgers twice each.

- Milestone 1 (2026-12-13), two deviations from the plan:
  - `WorkspaceSidecars` also takes the context name, so the retired-context-ledger check
    happens in the same single bounded walk. A workspace run therefore refuses a retired
    context ledger even when the current ledgers also exist, matching the context-scope
    rule that refuses a tree holding both names.
  - The single-spec run now reads its ledger once, before the conformance preflight,
    instead of twice.

  `RetiredSidecars` is in `exposed-modules` until Milestone 3 sets the boundary.

- Performance baseline (2026-12-13), recorded before Milestone 1 at `29d350d3` on a quiet
  Apple M5 Ultra (36 cores, 256 GiB). `scripts/check-conformance-corpus.sh` real seconds:
  10.32, 6.42, 5.10, 5.06, 5.04, a median of 5.10. The first run is cold. The corpus check
  takes about 5 s on this machine, not the 41 s the plan's example shows, so 0.1 s is
  about 2% of it. The baseline `keiro-dsl` binary is kept outside the tree for paired
  reruns.
- Performance after Milestone 2 (2026-12-13, candidate `71cb9ef4`, same machine):
  - Sequential run: 5.33, 5.45, 5.52, 5.44, 5.44, a median of 5.44. Against the 5.10
    baseline that is a ratio of 1.067, under the 1.10 ceiling.
  - Because the gap was steady, baseline and candidate were run back to back. The
    baseline was a `git worktree` at `29d350d3`, built first; five alternating pairs.
  - Baseline: 5.350, 5.549, 5.778, 5.541, 5.537, a median of 5.541.
  - Candidate: 5.311, 5.254, 5.542, 5.504, 5.198, a median of 5.311.
  - The paired ratio is 0.958. The sequential gap was drift between sessions, not a
    cost of the change.
- Performance after Milestone 3 (2026-12-13, candidate `1678dedc`), five alternating pairs
  against the same baseline worktree:
  - Baseline: 5.565, 5.217, 5.244, 5.221, 5.220, a median of 5.221.
  - Candidate: 5.420, 5.182, 5.221, 5.253, 5.240, a median of 5.240.
  - The ratio is 1.004.

Findings from reading the code at `43edc0f6` while drafting, where it differs from or adds to
REV-21 (`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`).

- F13's reachability argument holds, with one exception the review did not record. Git
  history: role-bearing sidecar names and `module-role` rows first shipped in 0.11.0.0
  (`ad12b562`, `9d03237f`), `semantic-impact` and `query-contract-baseline` rows in 0.12.0.0,
  `idiomatic-v2` in 0.15.0.0 (`7b06bc52`), and Language 6 in 0.17.0.0 (`6b16d217`; the
  0.16.0.0 registry has no version 6). The `SourceLanguage` decoder refuses any ledger whose
  source language is not 6. So no tool-written Language 6 ledger has an older edition, an old
  file name, or lacks those rows. The exception is the `process-reaction` row: releases 0.17
  to 0.27 wrote `"version":null,"fingerprint":null` with `"verification":"custom-unverified"`
  for a process without a reaction body, which candidate Language 6 allowed. Such a row can
  sit in a tool-written Language 6 ledger, and 0.28 reads it without comment.

- `--apply-name-migrations` has no Language 6 use. A source move is planned only when the
  old module path differs from the new one and normalises to it
  (`planSourceMoves` in `keiro-dsl/src/Keiro/Dsl/HaskellSourceMove.hs`). The only segment a
  current author controls verbatim is the module root, and a non-normalised root is refused
  before any write:

  ```text
  $ keiro-dsl scaffold a.keiro --out o --module-root Http_App
  error: generated Haskell name invariant violated -- refusing to scaffold; nothing was written
    Http_App/Generated/MyService/Nominals.hs:1: module segment 'Http_App' is not UpperCamelCase
  ```

  The flag's other job, renaming sidecars, applies only to pre-0.11 names.

- The brief for this plan assumed back-end modules could simply move to `other-modules`.
  They cannot: `keiro-dsl/app/Main.hs` imports 27 library modules including `ScaffoldRun`
  and `WorkspaceScaffold`, the main test suite imports about 60, and the separate package
  `keiro-dsl/tools/corpus-regen` imports `ConformancePackage`, `Scaffold`, `ScaffoldRecord`
  and `WorkspaceRecord`. The public modules also import the back end (`CheckReport`,
  `Workspace`, `Topology` and `Composition` reach `ScaffoldRun`), so the back end cannot be
  split into a library layered above the public one either. Milestone 3 is designed around
  this.

- No registered downstream project imports a `Keiro.Dsl.*` module. `mori registry dependents
  shinzui/keiro --packages` lists `mori://shinzui/kotei`, `mori://shinzui/keiei` and
  `mori://shinzui/shikigami` as depending on `keiro-dsl`; all three use the executable only
  (searched for `import Keiro.Dsl` in each checkout). No other package in this repository
  imports one.

- The conformance ledger has no provenance rows, as F14 says, but its first line is the
  generated banner naming the tool version and language, which the reader skips; it records
  a file inventory and nothing language-dependent. The workspace ledger has no
  `process-reaction` rows at all, so F14's remark about them applies to the context ledger.

- Six ledger round-trip tests use `IdiomaticNamingV1` merely as a field value, and the byte
  fixture `keiro-dsl/test/fixtures/record-migration/workspace-scaffold-record.ledger.golden`
  has `naming-edition idiomatic-v1` on line 7. They are not migration tests but stop
  compiling or parsing once the old editions go.

- No package in this repository carries a `DEPRECATED` or `WARNING` pragma. The dependency
  `keiki` deprecates `mkInCtor`, `mkInCtor0`, `mkWireCtor` and `mkWireCtor0`; neither the
  generator sources nor the committed generated tree mention them. Nothing found by reading
  needs `-Wno-deprecations`; only a build can confirm it.

Findings of the pre-implementation review round on 2026-12-09, each checked against the
tree at `7d410f36`.

- Nothing builds or runs the programs under `keiro-dsl/bench/`. Commit `ab495156`
  ("retire superseded generated predecessor suites") deleted the three stanzas
  `benchmark keiro-dsl-codec-bench`, `benchmark keiro-dsl-parser-bench` and
  `benchmark process-scaling` from `keiro-dsl/keiro-dsl.cabal`; `grep -i bench
  keiro-dsl/keiro-dsl.cabal` now prints nothing, and no recipe or script names them. The
  sources remain. `bench/parser-scaling/Main.hs` generates `language keiro-dsl 4` and
  `language keiro-dsl 5` sources (lines 211, 284, 393), which this release refuses, and it
  and `bench/process-scaling/Main.hs` import the back-end modules `Keiro.Dsl.Scaffold` and
  `Keiro.Dsl.ScaffoldRun`. The earlier draft of this plan said these programs "must still
  build"; they are not built today. So no harness measures any `keiro-dsl` path, and this
  plan carries its own paired measurement (Validation and Acceptance, Performance).

- No runtime path can be affected by the library split. No other package's cabal file
  depends on the `keiro-dsl` library (`git grep -ln keiro-dsl -- '*.cabal'` lists only this
  package, its corpus tool and the two conformance runtime packages, which name it in a
  package name or a banner, not in `build-depends`). Generated modules import nothing from
  `Keiro.Dsl.*`; the only such imports under `keiro-dsl/test/conformance*` are in
  hand-written test `Main.hs` files (`Validate`, `Topology`, `Parser`, `LanguageVersion`,
  `Diff`), all boundary modules.

- The retired-sidecar check adds no filesystem walk. Today every single-specification
  scaffold already calls `planSidecarMigrations` (`ScaffoldRun.hs` line 1165), which runs
  the bounded three-level search in `SidecarMigration.hs` (`descend`, lines 82 to 106).
  `findRetiredSidecars` must keep the same bound and the same single call per run.

- The 48 committed scaffold ledgers already satisfy every Milestone 2 rule: each has
  exactly one `semantic-impact ` row and one `naming-edition idiomatic-v2` row; in each
  context ledger the number of `module-role ` rows equals the number of `generated ` plus
  `hole ` rows; all 46 `module ` rows across the three workspace ledgers carry role keys; no
  `process-reaction ` row holds a null (the three `"version":null` rows in the corpus are
  `router-selection` rows, which this plan does not tighten); and no ledger has a
  `query-contract ` row without `query-contract-baseline v1`. The largest ledger is 228
  lines and 33 kB.

- One existing test builds exactly the ledger Milestone 2 starts to refuse. Near line
  10635 of `keiro-dsl/test/Main.hs` a case deletes the `semantic-impact ` row from a fresh
  ledger, scaffolds again and asserts the line "baseline: unavailable (legacy ledger)"
  (line 10642). It is the only test assertion of that text.

- `queryBaselineUnavailable` and the report field `queryContractBaselineUnavailable`
  (`ScaffoldRun.hs` lines 1273, 289 and 2083; `WorkspaceScaffold.hs` lines 621, 435 and
  946) are deleted by
  `docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`,
  a Phase 1 plan expected to land first. They are a different line from the
  semantic-impact "baseline: unavailable (legacy ledger)" text at `ScaffoldRun.hs` line
  1940, which this plan rewords.

- `scripts/check-compatibility-retirement.py` compares the cabal file's test components
  with `testComponents` in the retirement manifest (line 101), so the new suite must be
  registered there in the same commit; `scripts/measure-conformance.py` only counts
  `test-suite` stanzas and pins no number.


## Decision Log

- Decision: the owner accepts the Milestone 3 fallback. keiro-dsl stays one library,
  and its 20 supported modules are a documented contract that
  `check-keiro-dsl-api-boundaries.py` and `keiro-dsl-public-api-test` enforce.
  Rationale: the two-library prototype would have published no usable Hackage
  documentation (Surprises). The plan named this fallback and required the owner's
  acceptance of it.
  Date: 2026-12-13

- Decision: delete the edition, source-move and sidecar-rename machinery and both flags, and
  refuse on sight. Recommended default; the owner may instead keep it for one more release.
  Rationale: it is reachable only from a hand-edited ledger or a tree no release since 0.14
  wrote, the tests that exercise it build such trees by hand, and
  `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
  already names 0.27.0.0 as the migration tool. Keeping it would make it 1.0 behaviour.
  Date: 2026-12-10

- Decision: keep both ledger headers at `v1`.
  Rationale: `docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`
  requires ledgers byte-identical after this plan. A `v2` header would rewrite all 48
  committed ledgers here and every consumer's on its next scaffold, and a reader that
  accepted only `v2` would strand every 0.28-written ledger with no release able to convert
  it. The header is redefined as naming the container (one header line, prefixed rows,
  unknown rows ignored), which has not changed; what is refused is content, reported per row.
  A 0.28-written ledger is read by the new reader exactly as before.
  Date: 2026-12-10

- Decision: remove the type `GeneratedHaskellNamingEdition` and the `namingEdition` record
  fields; keep the row `naming-edition idiomatic-v2` as a required literal.
  Rationale: one edition exists. A one-constructor type with a parser is the constant gating
  REV-21 objects to in F10. A future edition needs a new decision record anyway.
  Date: 2026-12-10

- Decision: refuse a `process-reaction` row whose `version` or `fingerprint` is absent or
  null, classified as written by a predecessor. The owner may prefer to accept it.
  Rationale: such a row means the previous run generated a process without a reaction body,
  which Language 6 no longer admits; comparing against it produces drift with no baseline.
  Running 0.27.0.0 over the reaction-form source rewrites the row.
  Date: 2026-12-10

- Decision: `query-contract-baseline` stays optional and absent means an empty baseline.
  Rationale: the writer omits it for a service that has never had a query contract
  (`queryHistoryBaseline` in `ScaffoldRun.hs`), and the row predates Language 6, so absence is
  a fact, not a predecessor marker. `query-contract` rows without it are refused. The wrong
  "legacy ledger" wording for a first query contract (F9) belongs to
  `docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`.
  Date: 2026-12-10

- Decision: add no provenance rows to the conformance ledger.
  Rationale: it holds a file list, a service key, a package name and a module name; none
  depends on the language, and adding rows would change committed bytes.
  Date: 2026-12-10

- Decision: implement the boundary as one private internal library holding every module and
  a public library that re-exports the boundary list, after a bounded prototype.
  Rationale: see the third discovery above. The package already uses a private library
  (`generated-haskell-language-internal`) to give its tests access to internals.
  Date: 2026-12-10

- Decision: the public list is the nineteen modules named in Interfaces and Dependencies;
  in-memory generation (`Keiro.Dsl.Scaffold`, `ScaffoldRun`) is not public at 1.0.
  Recommended default; the owner may widen it.
  Rationale: adding a module later is a minor version, removing one is a major version, and
  no known consumer imports any. The command line is the supported way to generate.
  Date: 2026-12-10

- Decision: move `keiro-dsl-corpus-regen` into `keiro-dsl.cabal` as an executable behind a
  manual flag instead of giving it a second ledger parser or a public ledger API.
  Rationale: the corpus gates rely on it reading ledgers exactly as the tool does.
  Date: 2026-12-10

- Decision: prove "no performance regression" with a paired wall-time measurement of the
  whole-corpus check, taken before Milestone 1 and after Milestones 2 and 3, with a 1.10
  ceiling on the ratio of medians.
  Rationale: the only path this plan changes that scales with input is the scaffold run's
  ledger read and pre-write checks, and no harness in the repository measures it (see the
  2026-12-09 discoveries). The corpus check runs the built `keiro-dsl` once per corpus
  directory, 48 ledgers in all, so it exercises exactly that path end to end with a fixed
  workload. 1.10 is the ceiling the producer guard uses for a same-machine paired ratio
  (`docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md`).
  Date: 2026-12-09

- Decision: leave the orphaned sources under `keiro-dsl/bench/` untouched and do not
  register them as components in this plan.
  Rationale: whether to restore or delete them is evidence policy, which belongs to
  `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`
  or to the owner. If they are registered again after Milestone 3 they must depend on
  `keiro-dsl:keiro-dsl-internal`, because they import `Keiro.Dsl.Scaffold` and
  `Keiro.Dsl.ScaffoldRun`.
  Date: 2026-12-09


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

Completed 2026-12-13. The owner accepted the Milestone 3 fallback the same day.

Commits:
- `0489f221` (M1): retired editions and sidecar names are refused.
- `71cb9ef4` (M2): exact ledger readers.
- `1678dedc` (M3): the boundary as a checked contract.
- The M4 documentation commit.

What changed:
- `keiro-dsl scaffold` no longer renames, backs up or rewrites a user's files. A tree with
  a retired edition, sidecar name or null process-reaction version is refused before any
  write, naming the file or row and pointing to 0.27.0.0.
- The three ledger readers require every row the writer always emits, and report a line
  and a reason.
- The library boundary is the 20-module documented contract. It is checked by
  `dsl-api-boundaries` and `keiro-dsl-public-api-test`.

Guarantees:
- **Generated and ledger bytes.** After each milestone, corpus regeneration on the
  committed tree left no diff, and `conformance-corpus-policy`, `generated-name-policy`
  and `release-static` passed. Render-of-parse holds for all 50 committed scaffold
  ledgers and the conformance ledger. The only committed test byte that changed is
  line 7 of the hand-built workspace golden.
- **Refusal before write.** Every refusal test compares tree snapshots.
- **Fold, replay and wire identity.** No generator, fingerprint, codec or runtime module
  was edited.
- **Performance.** The corpus check's paired ratios against a baseline worktree at
  `29d350d3` are 0.958 after M2 and 1.004 after M3 (ceiling 1.10). An apparent 1.067 in a
  sequential run after M2 was drift between sessions.
- **Tests.** `keiro-dsl-test` passes 1,033 examples, `keiro-dsl-public-api-test` passes,
  and `just verify` passes.

Differs from the plan:
- **The fallback library boundary.** In the prototype, Hackage docs covered only the
  private library (Surprises). It needs the owner's acceptance.
- **`CodecCompare` is public,** because generated code imports it.
- **The corpus-regen move into the package was reverted,** because it served only the
  split.
- **The six internally exported types** in boundary signatures remain a 1.0 follow-up.

Lesson: the plan's bounded prototype, with a stated fallback, turned an unknowable fact
into a cheap check. Keeping the corpus-check timing paired against a built baseline
worktree kept drift between sessions from looking like a regression.


## Context and Orientation

This is EP-4 of the MasterPlan
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`,
in its Phase 2 (what the 1.0 freeze waits on, not what the 0.28.0.0 tag waits on). It
addresses findings F13, F14 and F15 of REV-21. It has no hard dependency. It soft-depends on
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`,
which removes exports inside front-end modules: whichever lands second appends to the other's
decision record. The MasterPlan gives this plan ownership of the library's module list and
the `dsl-api-boundaries` gate, forbids it to change any generated byte, and forbids it to
change the identifier `keiro-dsl/runtime-semantics/5`.

`keiro-dsl` (directory `keiro-dsl/`) is a Haskell package with a library (`src/`), an
executable (`app/Main.hs`) and many test suites (`test/`). The executable reads a `.keiro`
specification, or a `.keiro-workspace` manifest listing several, and `scaffold` writes Haskell
modules under `--out`. Terms used below:

A *sidecar* is a text file `scaffold` writes beside the modules. A *scaffold ledger* is the
sidecar the next run reads to learn what the previous run wrote:
`keiro-dsl-ledger.context.<context>.txt` for one specification (the *context ledger*, first
line `keiro-dsl scaffold record v1`) or `keiro-dsl-ledger.workspace.<service>.txt` for a
workspace (first line `keiro-dsl workspace scaffold record v1`). Each later line is a *row*:
a prefix such as `spec: `, `generated `, `module-role ` or `semantic-impact `, then text or
one line of JSON. From it the tool reports stale files, changed mappings and changed process
reactions. The *conformance ledger* `keiro-dsl-conformance-ledger.txt` is the same idea for
the optional generated test package. The *Cabal fragment* is a sidecar a person pastes into
a build file; nothing reads it back. The *naming edition* is the row `naming-edition …`
recording which naming and record style the generated Haskell uses; `idiomatic-v2` is the
only one written since 0.15.0.0, and `legacy-v1` and `idiomatic-v1` are its predecessors. A
*reaction process* is the only process form in Language 6; its ledger row records a version
and a fingerprint used to detect changed coordination. The *corpus* is the generated output
committed under `keiro-dsl/test/conformance*`, regenerated by `just corpus-regen` and
compared by `just conformance-corpus-policy`.

The code this plan changes:

`keiro-dsl/src/Keiro/Dsl/HaskellName.hs` defines `GeneratedHaskellNamingEdition`
(`LegacyNamingV1`, `IdiomaticNamingV1`, `IdiomaticNamingV2`) and
`parseGeneratedHaskellNamingEdition`, which accepts all three spellings.

`keiro-dsl/src/Keiro/Dsl/ScaffoldRecord.hs` holds `ScaffoldRecord`, `renderRecord` and
`parseRecord :: Text -> Maybe ScaffoldRecord`. It re-exports
`GeneratedHaskellNamingEdition (..)`. Absent `module-role` rows parse as an empty list, an
absent `semantic-impact` row as `Nothing`, and `ProcessReactionRecordRow` decodes `version`
and `fingerprint` with `.:?`. `keiro-dsl/src/Keiro/Dsl/WorkspaceRecord.hs` is the workspace
equivalent (`parseWorkspaceRecord`), where a `module` row's three role keys are optional.
`keiro-dsl/src/Keiro/Dsl/ConformancePackage.hs` has `parseConformancePackageRecord`, whose
`service-key`, `runtime-package` and `facade-module` rules filter to rows that parse before
counting them, so one valid row plus one malformed row is accepted.

`keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs` runs a single-specification scaffold. `readRecord`
turns any parse failure into `LedgerReadUnreadable path`, rendered by `renderRefusals` as
"scaffold ledger … exists but could not be used". The specific text
`retiredLedgerLanguage` in `keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs` is lost on the way
because the row is decoded with `Aeson.decodeStrict'`. The same module holds the edition
migration (`preflightGeneratedHaskellEditionMigration`, backups under
`.keiro-dsl-generated-haskell-migrations/`, a scan of hand-written files for renamed record
labels) and applies source moves (`preflightSourceMoves`, `applyPreparedSourceMoves`).
`keiro-dsl/src/Keiro/Dsl/WorkspaceScaffold.hs` repeats the sequence for workspaces.
`keiro-dsl/src/Keiro/Dsl/HaskellSourceMove.hs` plans and rewrites module renames.
`keiro-dsl/src/Keiro/Dsl/SidecarMigration.hs` plans renames from the five pre-0.11 names in
`keiro-dsl/src/Keiro/Dsl/SidecarNames.hs` (`legacyContextRecordFileName` and four siblings)
and scans three directory levels for an orphaned `keiro-dsl-conformance-record.txt`.

`keiro-dsl/keiro-dsl.cabal` lists 62 `exposed-modules` and 19 `other-modules` in the main
library, a private library `generated-haskell-language-internal`, and a `common
generated-output` stanza used by 30 test suites that compile committed generated code. That
stanza sets `-Wno-deprecations` with a comment about "Published Languages 1-4".
`scripts/check-keiro-dsl-api-boundaries.py` (recipe `dsl-api-boundaries`) checks that
`Prepared*` types are exported abstractly and that five protected modules are exposed.
`keiro-dsl/tools/corpus-regen/` is a separate package whose `CorpusPlan.hs` reads every
committed ledger to rebuild the `scaffold` command line for each corpus directory; it still
adds `--apply-generated-haskell-edition` when a ledger says `IdiomaticNamingV1`.

`keiro-dsl/src/Keiro/Dsl/WorkspaceAdoption.hs` uses the word "legacy" for something current:
importing a context ledger's history into a workspace ledger the first time a workspace
scaffolds into a directory. It stays.

Relevant decision records, all under `docs/adr/`:

`docs/adr/0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md`
makes the naming edition an explicit contract and says every pre-v2 edition "requires
explicit adoption". This plan keeps the contract and the row and replaces adoption by
refusal; the record is amended.
`docs/adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md`
defines the current sidecar names, says old names migrate "through a refusal and an explicit
apply step", and says unknown rows and JSON keys are ignored while known rows reject
corruption. This plan removes the apply step and keeps the rest; the record is amended.
`docs/adr/0015-workspace-scaffold-history-is-workspace-keyed-with-attributable-adoption.md`
defines adoption and the `superseded-by:` line, which depends on unknown rows being ignored.
`docs/adr/0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md` and
`docs/adr/0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md` define
the `source-language` and `semantic-contract` rows and freeze the runtime profile identifier.
`docs/adr/0047-dsl-retirement-requires-complete-retained-history-evidence.md` requires a
retirement to name exact symbols, files, replacement and known dependents; Interfaces and
Dependencies below does. `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
decides that predecessor readers are deleted, not frozen, that 0.27.0.0 is the migration
release, and that "small negative refusal tests for … identifiable unsupported formats" are
kept. `docs/adr/0062-the-service-topology-is-a-versioned-keiro-owned-contract-emitted-under-the-lowest-sufficient-schema-id.md`
fixes topology bytes, which this plan does not touch. No cross-repository record applies.


## Plan of Work

### Milestone 1: refuse predecessor editions and sidecar names; delete the migration

At the end, a tree from before 0.15 is refused with a named file or row and a pointer to
0.27.0.0, and the tool has no code that renames, backs up or rewrites a user's files.

In `HaskellName.hs` delete `GeneratedHaskellNamingEdition`, its three functions and
`currentGeneratedHaskellNamingEdition`; add one constant for the literal `idiomatic-v2`.
In `ScaffoldRecord.hs` and `WorkspaceRecord.hs` remove the `namingEdition` field and the
re-export; the writer emits the constant row at the same position; the reader requires
exactly one `naming-edition ` row equal to it.

Delete `HaskellSourceMove.hs` and `SidecarMigration.hs`. In `SidecarNames.hs` delete the
five `legacy*FileName` exports and add a new internal module
`keiro-dsl/src/Keiro/Dsl/RetiredSidecars.hs` exporting `SidecarScope (..)`,
`RetiredSidecar (..)` (the retired path and the current name it corresponds to) and
`findRetiredSidecars :: FilePath -> SidecarScope -> Maybe FilePath -> IO [RetiredSidecar]`.
It checks the two exact old names for the scope in the output root, and keeps the existing
bounded search for `keiro-dsl-conformance-record.txt` (three levels, skipping
`.keiro-dsl-name-migrations`, where earlier releases left backups that must never trigger a
refusal). It is the only place the old names are spelled.

In `ScaffoldRun.hs` and `WorkspaceScaffold.hs` delete every export listed under "Removed
outright" in Interfaces and Dependencies, with the private helpers only they use
(`holeUsesOnLine`, `planRecordedSourceMoves`, `planWorkspaceSourceMoves`, the remediation
report renderer). Fold the body of `executeServiceScaffoldWithRuntimePackageAndMigrations`
into `executeServiceScaffoldWithRuntimePackage`, and likewise for the workspace entry point.
Add the refusal `RetiredSidecarPresent ![RetiredSidecar]`, checked before any ledger is
read. Stop falling back to the old-named ledger in `readMigrationRecord`, and keep
`checkContextHistory`'s refusal of a retired context ledger by routing it through
`findRetiredSidecars`. If
`idiomaticV2LabelMigrations` in `keiro-dsl/internal/Keiro/Dsl/GeneratedHaskellLanguage.hs`
has no remaining importer, drop it from that module's export list; the rewrite it feeds
(`modernizeScaffoldModule`) is current generation and stays.

In `app/Main.hs` delete `applyNameMigrationsSwitch`, `applyGeneratedHaskellEditionSwitch`
and the two `Scaffold` constructor fields. In `tools/corpus-regen/src/CorpusPlan.hs` delete
`ceApplyGeneratedHaskellEdition`, both uses of the flag, the `IdiomaticNamingV1` import, and
the `keiro-dsl-scaffold-record.` alternative in `isRecordPath`.

Tests, all in `keiro-dsl/test/Main.hs`. Delete the `describe` blocks
"Haskell.name-migration" (five cases, from "pairs a legacy module path with its stable
idiomatic artifact" to "applies the same move protocol to a two-member workspace without
changing ownership") and "sidecar migration (EP-198)", and from "generated Haskell edition
migration" the cases "refuses without mutation and adopts idiomatic-v2 with durable backups
while preserving Hole bytes", "uses the same refusal and backup protocol for a workspace
ledger", "refuses a tampered edition backup without changing the tree", "detects an
interrupted apply while the ledger is pre-current and recovers after restoring backups" and
"drives the built CLI through refusal, apply, and idempotent rerun". Keep its two
"refuses an unreadable … ledger without changing the tree" cases under a new `describe
"ledger refusals"`. Rewrite "refuses and then applies old workspace sidecar names before
reading history" as a refusal-only case, and keep "refuses an orphaned predecessor
conformance record before writing" and "refuses a retired context ledger without adopting or
changing its output" with the new constructor. Delete the helpers
`scaffoldRecordWithEdition` and `workspaceRecordWithEditionAndModules`, and drop the
`namingEdition` field from the records built near lines 674, 3920, 3956, 4114, 5264, 12003,
14426, 14480 and 14506. Change line 7 of
`keiro-dsl/test/fixtures/record-migration/workspace-scaffold-record.ledger.golden` to
`naming-edition idiomatic-v2`; this is a hand-built test record, not corpus output.

Add to "ledger refusals", each asserting the refusal and an unchanged tree snapshot
(`treeSnapshot`): a context ledger and a workspace ledger with the row edited to
`idiomatic-v1`, to `legacy-v1` and to `idiomatic-v9`; a tree holding only
`keiro-dsl-scaffold-record.<context>.txt`; a tree holding both that and the current ledger;
a tree holding `keiro-dsl-manifest.<context>.txt`; the two workspace names; and a tree whose
only old-named file is under `.keiro-dsl-name-migrations/sidecar-v1/`, which must scaffold
normally. Add one case that runs the built executable with `--apply-name-migrations` and
expects the option parser's error and exit status 1.

Update `scripts/check-keiro-dsl-api-boundaries.py` (remove the two `PROTECTED_EXPORTS`
entries whose subjects are gone) and
`docs/maintenance/pre-1.0-compatibility-retirement.json` (the row listing
`SidecarMigration.hs`: move the path to `deletedFiles`), so `release-static` stays green.

Acceptance: the test suite passes; the transcripts in Concrete Steps match; regenerating the
corpus leaves `git status --short keiro-dsl/test` empty apart from the one fixture line.

### Milestone 2: exact ledger readers

At the end, each reader says which line is wrong and why, requires what the writer always
writes, and renders the same bytes as before.

Add `keiro-dsl/src/Keiro/Dsl/LedgerFailure.hs`:

```haskell
data LedgerFailureClass = LedgerFromRetiredFormat | LedgerMalformed
data LedgerFailure = LedgerFailure {failureClass :: !LedgerFailureClass, reason :: !Text}
```

Change `parseRecord`, `parseWorkspaceRecord` and `parseConformancePackageRecord` to return
`Either LedgerFailure`. `LedgerReadUnreadable` and the refusal `LedgerUnreadable` carry the
failure (rename them `LedgerReadRefused` and `LedgerRefused`);
`InvalidConformancePackageRecord` carries it too. Rendering prints the reason, then for
`LedgerFromRetiredFormat` "use keiro-dsl 0.27.0.0 to migrate the ledger before
regenerating" and for `LedgerMalformed` "restore the ledger from version control before
scaffolding again". A reason names the 1-based line where one row is at fault.

The rules, for both scaffold ledgers unless noted. The first line must be the header. Each
scalar row (`spec: `, `module-root: `, `layout: `, and for workspaces `service: `,
`manifest: `, `context: `) appears exactly once; the reason gives the count found. The
`source-language` row is decoded with `Aeson.eitherDecodeStrict'`; a retired or unversioned
language is `LedgerFromRetiredFormat` with the existing `retiredLedgerLanguage` sentence.
`semantic-contract` must equal the contract the source language implies. `naming-edition`:
the two predecessor spellings are `LedgerFromRetiredFormat` (``naming edition `idiomatic-v1`
is retired``), anything else is `LedgerMalformed`. In the context ledger the `module-role`
rows must describe exactly the `generated` and `hole` rows (same kinds and paths, same
order); in the workspace ledger every `module` row must carry all three role keys. Exactly
one `semantic-impact` row is required, so the field becomes `SemanticImpactSnapshot` without
`Maybe`. `query-contract` rows require the `query-contract-baseline v1` row; the row alone
or neither is accepted. A `process-reaction` row requires `version` and `fingerprint`, so
those fields lose `Maybe`; a null is `LedgerFromRetiredFormat`. Every known JSON row that
does not decode, every unsafe path and every duplicate identity is `LedgerMalformed` naming
the row kind. Unknown rows are still ignored: `docs/adr/0022-…` and the `superseded-by:` line
depend on it. In the conformance ledger each of `service-key `, `runtime-package ` and
`facade-module ` must occur exactly once as a row and then parse.

Because the `ToJSON` instances are unchanged and `Just x` encodes as `x`, rendered bytes do
not change. Follow the compiler from the three type changes: `processRecordSnapshot`,
`semanticImpactForMappingDrift (previousRecord >>= (.semanticImpact))`, the two
`currentRecord` builders, `tools/corpus-regen`'s `loadHistory` (which should now print the
reason), `test/Keiro/Dsl/MappedRegisterConstruction.hs`, and about 75 call sites in
`test/Main.hs` that compare with `Just`. `renderSemanticImpactReport` prints "baseline:
unavailable (legacy ledger)" when there is no previous snapshot; after this milestone that
happens only when there is no previous ledger, so reword it to "baseline: none (no previous
ledger)". The case near line 10635 of `test/Main.hs` that deletes the `semantic-impact `
row and asserts the old sentence is split in two: scaffolding over the edited ledger is now
a `LedgerMalformed` refusal with an unchanged tree, and the new sentence is asserted on a
first scaffold into an empty directory. Do not touch the query-contract baseline report
(`queryBaselineUnavailable`), which is a different line; if
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`
has landed it is already gone. See the Decision Log.

Rewrite the module header comments of `ScaffoldRecord.hs`, `WorkspaceRecord.hs` and
`SidecarNames.hs`, which still describe old readers and legacy records.

Tests in `keiro-dsl/test/Main.hs`, in "ledger refusals": one case per rule above, built by
editing the text of a freshly scaffolded ledger, asserting the class and that the reason
contains the row prefix and line; a duplicate `layout: ` row; a deleted `semantic-impact`
row; deleted `module-role` rows; a `process-reaction` row with `"version":null`; a
`query-contract` row without the baseline; a conformance ledger with a second, malformed
`service-key` row; an unknown row `future-row x` and a `superseded-by:` line, both accepted.
One property: for every committed ledger under `keiro-dsl/test` (found as the corpus tool
finds them), `renderRecord <$> parseRecord text == Right text`, and likewise for workspace
and conformance ledgers. That property is the byte-identity proof for readers and writers.

Acceptance: the suite passes; the transcripts match; the corpus regenerates unchanged.

### Milestone 3: the library boundary

At the end, the public library is a list of re-exported modules, everything else is private
to the package, and a gate holds the list.

Start with a bounded prototype, because one fact could not be established by reading:
whether documentation is produced for modules a library re-exports from a private library of
the same package. Restructure the cabal file as described next, then run
`nix develop -c cabal haddock keiro-dsl --haddock-for-hackage` and list the archive it names.
Accept the design if the archive contains `Keiro-Dsl-Parser.html` and `Keiro-Dsl-Validate.html`
and `nix develop -c cabal check` in `keiro-dsl/` reports no new error. If documentation for
the re-exported modules is missing, stop, record the output in Surprises & Discoveries, and
take the fallback: keep one library with every module exposed, make the boundary list a
documented contract (package description, a "not covered by the versioning policy" line in
each internal module header, the decision record) enforced by the same script, and still do
the rest of this milestone. The fallback hides nothing from the compiler, so it needs the
owner's acceptance before the plan is marked complete.

The cabal change. Rename the main library stanza to `library keiro-dsl-internal` with
`visibility: private`, keeping `hs-source-dirs: src`, `autogen-modules` and dependencies, and
list every module under `exposed-modules`. Add a new unnamed `library` with no source
directory, `build-depends: keiro-dsl:keiro-dsl-internal` and a `reexported-modules` field
holding the boundary list. The executable, `keiro-dsl-test` and any other component that
imports an internal module depend on `keiro-dsl:keiro-dsl-internal`; components that import
only boundary modules (`keiro-dsl-runtime-vocabulary-test`,
`keiro-dsl-conformance-topology-machine`, `keiro-dsl-conformance-process-timers`,
`keiro-dsl-conformance-keyword-segments`, `keiro-dsl-conformance-contract-rollout`) keep
depending on `keiro-dsl` and so act as public consumers. Move `tools/corpus-regen` into the
package: add `flag corpus-tools` (manual, default off), an `executable keiro-dsl-corpus-regen`
with `hs-source-dirs: tools/corpus-regen/src` that is `buildable: False` unless the flag is
set and takes its `Cabal-syntax` dependency only then; delete
`tools/corpus-regen/keiro-dsl-corpus-regen.cabal`; in `cabal.project` remove that package
line and set `flags: +werror-generated +corpus-tools` for `keiro-dsl`. The executable name is
unchanged, so `just corpus-regen`, `scripts/check-conformance-corpus.sh` and
`scripts/release_workflow.py` keep working. Search `scripts/` for other readers of the cabal
file's library stanza and adjust them: `scripts/generate-record-migration-manifests.py`
splits on `exposed-modules:` and `other-modules:` near line 146, and
`scripts/run-buck2-conformance.py` and `scripts/measure-conformance.py` parse components.

The internal library keeps the stanza's `import: warnings, shared` line and every
`ghc-options` and extension field unchanged, so each module is compiled with the same flags
as before and stays in one library with the modules it is inlined into; the public library
contributes names only and compiles nothing. Do not register the sources under
`keiro-dsl/bench/` as components (see the Decision Log). One exception is decided by the
parent MasterPlan: M0 of
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`
restores the `benchmark keiro-dsl-parser-bench` stanza in Phase 1. If that stanza exists
when this milestone starts, keep it building: its program imports `Keiro.Dsl.Scaffold` and
`Keiro.Dsl.ScaffoldRun`, so add `keiro-dsl:keiro-dsl-internal` to its `build-depends`, and
confirm with `nix develop -c cabal build keiro-dsl:keiro-dsl-parser-bench`.

Add the test suite `keiro-dsl-public-api-test` (`keiro-dsl/test/public-api/Main.hs`), which
depends on `base`, `text` and `keiro-dsl` only. Move
`keiro-dsl/test/Keiro/Dsl/FrontendPublicApiProbe.hs` into it and extend it with explicitly
typed bindings for one path through each public use: parse a source, check it, build a check
report, diff two sources, compose and check a workspace, build and encode a topology. Every
type in those signatures must be importable from a boundary module. When one is not, either
move the function out of the boundary module or add the type's home module to the list;
record each such case in the Decision Log, and never add a module from the back-end set
named in Interfaces and Dependencies. Register the new suite in the `testComponents` list of
`docs/maintenance/pre-1.0-compatibility-retirement.json`.

Rewrite `scripts/check-keiro-dsl-api-boundaries.py`: hold the boundary list as a constant
and fail unless the public library's `reexported-modules` equals it exactly; fail if the
public library has `exposed-modules` or `hs-source-dirs`, or if `keiro-dsl-internal` is not
private; keep the abstract-export checks for `AggregateType`, `NominalType` and `Diff` and
the `Prepared*` rule, applied to the internal library's modules; keep
`GeneratedHaskellLanguage` in its own private library. Extend `--self-test` with a rejected
fixture for each new rule.

Then the deprecation allowance. Remove `ghc-options: -Wno-deprecations` and its comment from
`common generated-output` and build every test suite with `werror-generated` on, which
`cabal.project` already sets. If the build is clean, the flag is gone. If a deprecation
fires, do not change the generator (that would change generated bytes); restore the flag
with a comment naming the exact symbol, module and package, and record it in Surprises &
Discoveries.

Acceptance: `nix develop -c just dsl-api-boundaries` prints `OK`; the new suite passes; a
scratch module that imports `Keiro.Dsl.ScaffoldRun` against the public library fails to
compile; all suites build with warnings as errors.

### Milestone 4: record, changelogs, documentation, full verification

Create the decision record. `docs/adr` is a profile-governed bundle: obtain the handle with
`okf id next docs/adr --profile docs/adr/profile.dhall ADR` (do not assume a number; other
plans of the same MasterPlan also add records), write the file with the frontmatter the
existing records use, and add a `log.md` entry with `okf log add`. Title: "The keiro-dsl
library is a named module list and scaffold ledgers are a frozen row contract". It states the
boundary list and the rule for changing it; that the command line is the generation
interface; the ledger statement (header names the container; the required rows; unknown rows
ignored; optional rows and what absence means; the literal rows `naming-edition idiomatic-v2`
and `"languageSupport":"stable"`, the latter kept byte-for-byte whatever
`docs/plans/359-…` does to the Haskell type; no provenance rows in the conformance ledger);
that retired formats are refused with a pointer to 0.27.0.0 and never migrated in place; and
the retirement inventory `docs/adr/0047-…` asks for. Amend `docs/adr/0019-…` and
`docs/adr/0022-…` with a dated note pointing to it, and advance their timestamps.

Changelogs. In `keiro-dsl/CHANGELOG.md` under Unreleased: Breaking Changes lists both flags;
the refusal of predecessor editions, pre-0.11 sidecar names and null process-reaction
versions; every removed module, export, constructor and field by name (the lists in
Interfaces and Dependencies); the modules no longer importable; the removal of the
`keiro-dsl-corpus-regen` package. Bug Fixes lists the specific ledger reasons and the
conformance ledger duplicate-row fix. Other Changes lists the flag `corpus-tools` and the
removed `-Wno-deprecations`. Add a two-line summary under the same headings in the root
`CHANGELOG.md`.

Documentation. `docs/user/keiro-dsl-cli.md`: the `scaffold` option list, the ledger
paragraphs near lines 257 to 266 (reword "legacy ledger" and "older ledger … remains
readable"), and a short list of ledger refusal messages. In
`docs/user/keiro-dsl-workspaces-and-generated-code.md` replace the rename table and the two
migration sections (lines 250 to 311) with what is refused and the 0.27.0.0 route.
`docs/user/api-reference.md`: the library's public modules. Remove the flags from
`agents/skills/keiro-dsl-authoring/SKILL.md`, `LOOP.md` and `NOTATION.md`. Add a line at the
top of `docs/guides/adopting-keiro-dsl-idiomatic-v2.md` saying its commands exist in
0.27.0.0 and earlier. Add the refusals to
`blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md` and
`docs/guides/migrating-keiro-pre-1.0-compatibility.md` only if
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
is already complete; otherwise that plan picks them up from the changelog.

Acceptance: `nix develop -c just verify` passes, and the two performance ratios from
Validation and Acceptance are recorded and within the ceiling.


## Concrete Steps

All commands run from the repository root, through the Nix development shell. Do not enter
the shell from a package directory: it would create a stray database directory there.

Commit at each milestone with a Conventional Commits subject (for example
`refactor(dsl)!: refuse predecessor editions and sidecar names`) and these trailers:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```

Before Milestone 1, on a clean tree and a quiet machine (no other build, test or
benchmark running), record the performance baseline. The first command builds everything
the loop needs, so the loop times only the corpus check:

```bash
git rev-parse HEAD
nix develop -c cabal build exe:keiro-dsl keiro-dsl-corpus-regen
nix develop -c bash -c 'for i in 1 2 3 4 5; do /usr/bin/time -p scripts/check-conformance-corpus.sh 2>&1 | grep "^real"; done'
```

Each iteration prints one line such as `real 41.20` (the number depends on the machine).
Write the commit and the five numbers into Surprises & Discoveries and take the median.
Repeat the same three commands after Milestone 2 and after Milestone 3 and record them
beside the baseline. The check in Validation and Acceptance uses these numbers.

After each of Milestones 1 to 3:

```bash
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct
nix develop -c just corpus-regen
git status --short keiro-dsl/test
nix develop -c just conformance-corpus-policy
nix develop -c just generated-name-policy
nix develop -c just release-static
```

`git status --short keiro-dsl/test` must print nothing after the fixture line from
Milestone 1 is committed.

To see the refusals by hand, work in a new directory outside the repository:

```bash
keiro-dsl new aggregate > a.keiro
keiro-dsl scaffold a.keiro --out o > /dev/null
mv o/keiro-dsl-ledger.context.my-service.txt o/keiro-dsl-scaffold-record.my-service.txt
keiro-dsl scaffold a.keiro --out o; echo "exit $?"
```

Before this plan the last command prints "sidecar migration required … re-run scaffold with
--apply-name-migrations". After Milestone 1:

```text
error: retired sidecar name present -- refusing to scaffold; nothing was written
  o/keiro-dsl-scaffold-record.my-service.txt (current name: keiro-dsl-ledger.context.my-service.txt)
  use keiro-dsl 0.27.0.0 to migrate this output tree; if the current file already exists, remove the retired one
exit 1
```

Restore the name, edit the ledger's `naming-edition idiomatic-v2` row to `idiomatic-v1` and
scaffold again. Before: "generated Haskell edition migration required: idiomatic-v1 ->
idiomatic-v2". After Milestone 2:

```text
error: scaffold ledger o/keiro-dsl-ledger.context.my-service.txt cannot be used; nothing was written
  line 7: naming edition `idiomatic-v1` is retired
  use keiro-dsl 0.27.0.0 to migrate the ledger before regenerating
exit 1
```

Restore the row and append a second `layout: prefixed` line. Before: "exists but could not
be used". After, the reason line is ``expected exactly one `layout: ` row, found 2`` and the
hint is "restore the ledger from version control before scaffolding again".

Milestone 3:

```bash
nix develop -c cabal haddock keiro-dsl --haddock-for-hackage
nix develop -c cabal build all --enable-tests --enable-benchmarks
nix develop -c cabal test keiro-dsl:test:keiro-dsl-public-api-test --test-show-details=direct
nix develop -c python3 scripts/check-keiro-dsl-api-boundaries.py --self-test
nix develop -c just dsl-api-boundaries
```

```text
keiro-dsl API boundary policy self-test: OK
keiro-dsl API boundary policy: OK
```

Milestone 4:

```bash
okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce
nix develop -c z3 --version
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just verify
```


## Validation and Acceptance

Required acceptance, as behaviour:

The three transcripts above match, each with exit status 1 and an unchanged output tree.
`keiro-dsl scaffold --help` lists neither flag, and passing either prints the option
parser's "Invalid option" error. Scaffolding the same specification twice into one directory
prints no refusal and leaves the ledger byte-identical (`keiro-dsl/test/compatibility-retirement-test.sh`
already asserts this and must keep passing). A tree whose only old-named file is under
`.keiro-dsl-name-migrations/` scaffolds normally.

`keiro-dsl-public-api-test` compiles against the public library alone and passes; a module
importing `Keiro.Dsl.ScaffoldRecord` against that library is rejected by GHC because the
module is not visible.
`just dsl-api-boundaries` passes and fails when a module is added to `reexported-modules`
without the script constant.

Guarantees this change must not weaken, and what shows it:

Generated bytes and ledger bytes for existing sources. Evidence: `nix develop -c just
corpus-regen` followed by an empty `git status --short keiro-dsl/test`; `nix develop -c just
conformance-corpus-policy` and `nix develop -c just generated-name-policy` pass; the new
render-of-parse property holds for all 48 committed scaffold ledgers and the conformance
ledger. The only committed test byte that changes is line 7 of the hand-built
`workspace-scaffold-record.ledger.golden`.

Refusal before write. Every new or changed refusal test compares a tree snapshot before and
after. The retired-sidecar check runs before any ledger read and before any directory is
created.

Fold identity, replay and wire identity. No generator, fingerprint, codec or runtime module
is edited; `keiro-dsl/runtime-semantics/5` and the `semantic-contract` row are unchanged, as
the ledger property shows. The identity and replay vectors live in the runtime packages'
tests, which `just verify` runs and which this plan does not touch.

Drift reporting. Stale-file, mapping, router-selection, behaviour and process-reaction drift
are computed from the same fields; the existing tests for each (for example "round-trips
additive semantic impact ledger rows and rejects known-row corruption" and the
`process-reaction` drift cases) must pass with only the `Maybe`/`Either` adjustments. The
one deliberate change is that a null process-reaction version is refused instead of compared.

Performance. Required: no path gets measurably slower. The paths this plan changes, how
often each runs, and what measures it:

- Runtime packages and generated services (per event, per step, per request, per poll):
  not touched. No runtime package depends on the `keiro-dsl` library and no generated
  module imports it, and no generator output changes, so the seven guards in
  `scripts/bench-regression.sh` (`producer-identity`, `outbox`, `inbox`, `command`,
  `projection`, `read-model`, `workflow`) and the `inspection-interference` benchmark of
  `keiro-ops-http` measure nothing this plan can move. They are not run for this plan and
  no claim is made from them. The byte-identity evidence above is what shows generated
  run-time code is the same code.
- Ledger reading in `keiro-dsl scaffold` (once per command-line invocation; cost linear in
  ledger rows, at most 228 rows and 33 kB in the corpus). Added: one exactly-once count per
  scalar row kind, one comparison of `module-role` rows with `generated` and `hole` rows,
  and line numbers in failures; all single passes over rows already in memory. JSON rows
  are decoded once, as today (`eitherDecodeStrict'` in place of `decodeStrict'`). Do not
  introduce a second decode of any row or a per-row scan of the whole ledger.
- Pre-write checks in `scaffold` (once per invocation). Removed: sidecar-rename planning,
  source-move planning and the edition scan of hand-written files. Kept at the same bound:
  one three-level search for an orphaned conformance record, now in `findRetiredSidecars`.
  No new directory walk is added.
- `keiro-dsl check`, `pretty`, `diff`, `topology`: no code changes; the modules are the
  same compilation units with the same flags, re-exported by name.
- Build: the public library compiles no module. One small test suite is added and the
  corpus tool becomes a component of this package; neither is on a user's build path
  (`corpus-tools` defaults off).

Nothing in the repository measures the two `scaffold` paths: `keiro-dsl.cabal` declares no
benchmark, and the sources under `keiro-dsl/bench/` have had no component since `ab495156`.
The evidence is therefore the paired measurement in Concrete Steps: same machine, same
command, baseline at the commit before Milestone 1 and candidate after Milestones 2 and 3,
five runs each. Acceptance: the candidate median `real` time is at most 1.10 times the
baseline median, at both points. If a point exceeds 1.10, rerun baseline and candidate
back to back (a second checkout made with `git worktree add` at the baseline commit, each
built first, five runs each, alternating); exceeding 1.10 again is a regression that must
be found and removed before the milestone is accepted, not explained away. Record the
commits, all raw numbers and both medians in Surprises & Discoveries and state the two
ratios in Outcomes & Retrospective. This is a whole-process measure on one machine; it
bounds end-to-end scaffold time over the corpus and is not a statement about any runtime
path.

Not required, and not to be added without a scope decision: a ledger migration command, a
`v2` header, provenance rows in the conformance ledger, or a public generation API.


## Idempotence and Recovery

Every step is a source edit verified by re-runnable commands. `just corpus-regen` rewrites
only tracked generated files and can be repeated; if it changes any file, the change is a
defect in this work: inspect with `git diff keiro-dsl/test`, fix the reader or writer, and
restore the tree with `git checkout -- keiro-dsl/test`. Never commit regenerated corpus
output from this plan.

The milestones are separate commits and can be reverted independently in reverse order.
Milestone 3's cabal restructuring is the riskiest step: do the prototype on a clean tree,
and if the acceptance criterion fails, `git checkout -- keiro-dsl/keiro-dsl.cabal
cabal.project` and take the fallback. Deleting `tools/corpus-regen/keiro-dsl-corpus-regen.cabal`
changes the build plan, so run `nix develop -c cabal build all --enable-tests` once before
relying on incremental builds.

For users, the change removes a recovery tool. The recovery path is stated in every refusal:
install `keiro-dsl` 0.27.0.0, run `scaffold` with the flags that release documents, commit,
then upgrade. Backup directories left by earlier releases (`.keiro-dsl-name-migrations/`,
`.keiro-dsl-generated-haskell-migrations/`) are never read, written or deleted.


## Interfaces and Dependencies

No new package dependency. `Cabal-syntax` moves from the deleted
`keiro-dsl-corpus-regen` package into a flag-guarded executable of `keiro-dsl`.

The boundary list (the public library's `reexported-modules`): `Keiro.Dsl.Frontend`,
`Keiro.Dsl.Parser`, `Keiro.Dsl.PrettyPrint`, `Keiro.Dsl.Syntax`, `Keiro.Dsl.Grammar`,
`Keiro.Dsl.Expression`, `Keiro.Dsl.Source`, `Keiro.Dsl.SourceIndex`,
`Keiro.Dsl.LanguageVersion`, `Keiro.Dsl.SemanticContract`, `Keiro.Dsl.TypeGraph`,
`Keiro.Dsl.Validate`, `Keiro.Dsl.CheckReport`, `Keiro.Dsl.Diff`, `Keiro.Dsl.DiffReport`,
`Keiro.Dsl.Workspace`, `Keiro.Dsl.WorkspaceDiff`, `Keiro.Dsl.Composition` and
`Keiro.Dsl.Topology`. Milestone 3 may add a module that only defines types these modules'
signatures name. It may never add the back-end set: `Scaffold`, `ScaffoldRun`,
`ScaffoldRecord`, `WorkspaceScaffold`, `WorkspaceRecord`, `WorkspaceAdoption`,
`ConformancePackage`, `SidecarNames`, `RetiredSidecars`, `LedgerFailure`, `Manifest`,
`Harness`, `ServiceHarness`, `Skeleton`, `Goldens`, `HaskellImport`, `HaskellName`.

No longer importable from the public library (all remain in the private one): every module
in today's `exposed-modules` that is not in the boundary list, 43 in all.

Removed outright. Modules: `Keiro.Dsl.HaskellSourceMove`, `Keiro.Dsl.SidecarMigration`.
Flags: `--apply-name-migrations`, `--apply-generated-haskell-edition`. Package:
`keiro-dsl-corpus-regen`. From `Keiro.Dsl.HaskellName`: `GeneratedHaskellNamingEdition (..)`,
`currentGeneratedHaskellNamingEdition`, `renderGeneratedHaskellNamingEdition`,
`parseGeneratedHaskellNamingEdition`. From `Keiro.Dsl.SidecarNames`:
`legacyContextRecordFileName`, `legacyWorkspaceRecordFileName`,
`legacyConformanceRecordFileName`, `legacyContextManifestFileName`,
`legacyWorkspaceManifestFileName`. From `Keiro.Dsl.ScaffoldRecord` and
`Keiro.Dsl.WorkspaceRecord`: the `GeneratedHaskellNamingEdition (..)` re-export and the
`namingEdition` fields. From `Keiro.Dsl.ScaffoldRun`: `GeneratedHaskellEditionImpact (..)`,
`GeneratedHaskellEditionUse (..)`, `HoleUseForm (..)`,
`PreparedGeneratedHaskellEditionMigration`, `preparedGeneratedHaskellEditionImpact`,
`preflightGeneratedHaskellEditionMigration`, `applyPreparedGeneratedHaskellEditionMigration`,
`withGeneratedHaskellEditionSourceMoves`, `generatedHaskellEditionBackupRoot`,
`PreparedSourceMove`, `preparedSourceMove`, `preflightSourceMoves`,
`applyPreparedSourceMoves`, `withSidecarMovesApplied`,
`executeServiceScaffoldWithRuntimePackageAndNameMigrations`,
`executeServiceScaffoldWithRuntimePackageAndMigrations`, seven `Refusal` constructors
(`NameMigrationRequired`, `NameMigrationRefusal`, `SidecarMigrationRequired`,
`SidecarMigrationRefusal`, `GeneratedHaskellEditionRequired`,
`GeneratedHaskellEditionRefusal`, `SidecarMovesAlreadyApplied`), and the `nameMoves` and
`sidecarMoves` fields of `ScaffoldReport`. From `Keiro.Dsl.WorkspaceScaffold`:
`executeWorkspaceScaffoldWithNameMigrations`, `executeWorkspaceScaffoldWithMigrations` and
the same two report fields. Replacement for all of them: `keiro-dsl` 0.27.0.0. Known
dependents: none outside this package (see Surprises & Discoveries).

Changed signatures, at the end of Milestone 2:

```haskell
-- Keiro.Dsl.ScaffoldRecord
parseRecord :: Text -> Either LedgerFailure ScaffoldRecord
-- Keiro.Dsl.WorkspaceRecord
parseWorkspaceRecord :: Text -> Either LedgerFailure WorkspaceRecord
-- Keiro.Dsl.ConformancePackage
parseConformancePackageRecord :: Text -> Either LedgerFailure ConformancePackageRecord
-- Keiro.Dsl.ScaffoldRun
data LedgerRead a = LedgerAbsent | LedgerParsed !a | LedgerReadRefused !FilePath !LedgerFailure
```

`ScaffoldRecord.semanticImpact` and `WorkspaceRecord.semanticImpact` become
`SemanticImpactSnapshot`; `ProcessReactionRecordRow.version` becomes `Natural` and
`fingerprint` becomes `Text`. `Refusal` gains `RetiredSidecarPresent ![RetiredSidecar]` and
`LedgerRefused !FilePath !LedgerFailure` in place of `LedgerUnreadable !FilePath`.

Shared with other plans of the MasterPlan. This plan reads but does not edit
`Keiro.Dsl.LanguageVersion` beyond calling its decoder with `eitherDecodeStrict'`; that
module, `LanguageSupport` and the `DiagnosticCode` type belong to
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`.
If that plan lands first, its export removals inside boundary modules stand and this plan
only moves modules; if this plan lands first, that plan must not move a module across the
boundary. The first-query-contract wording belongs to
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`;
this plan's only contact with it is that `queryContractBaseline` stays a `Bool`.
