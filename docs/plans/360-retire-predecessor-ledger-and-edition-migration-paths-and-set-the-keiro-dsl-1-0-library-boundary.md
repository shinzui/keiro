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

- [ ] Milestone 1: predecessor naming editions and pre-0.11 sidecar names are refused on
  sight with a pointer to 0.27.0.0, and the two flags, the three migration modules' moving
  parts and the tests that synthesised such trees are gone; the corpus regenerates unchanged.
- [ ] Milestone 2: the three ledger readers return a located, specific reason; every row the
  writer always emits is required; the conformance ledger no longer tolerates a malformed
  duplicate row; ledger bytes for the corpus are unchanged.
- [ ] Milestone 3: the public `keiro-dsl` library offers exactly the modules in the
  boundary list, proven by a suite that compiles against the public library alone and by the
  rewritten `dsl-api-boundaries` gate; the stale `-Wno-deprecations` allowance is resolved.
- [ ] Milestone 4: the decision record, both changelogs and the user pages agree with the
  code, and `nix develop -c just verify` passes.


## Surprises & Discoveries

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


## Decision Log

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


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

(To be filled during and after implementation.)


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
ledger)". Do not change `queryBaselineUnavailable`; see the Decision Log.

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

Acceptance: `nix develop -c just verify` passes.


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

Performance. No per-event, per-step or per-request path is touched: the change is confined
to the `keiro-dsl` command-line tool's start-up reading of at most three small files, and to
build structure. `scripts/bench-regression.sh` has no guard that measures `keiro-dsl`, and
none is needed; the programs under `keiro-dsl/bench/` measure parsing and module planning,
which are unchanged, and must still build.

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
