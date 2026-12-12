---
id: 267
slug: add-safe-mapped-register-construction-to-declared-transitions
title: "Add safe mapped-register construction to declared transitions"
kind: exec-plan
created_at: 2026-08-22T04:28:31Z
intention: "intention_01m0kvc9ghefb8gas2m3hcyx1x"
provenance:
  revisions:
    - model: "gpt-6-astra"
      harness: "codex-cli"
      at: 2026-09-21T19:48:40Z
      mode: "update"
      note: "Refresh candidate baseline and validate released-Keiki feasibility; reject projected lift inputs without weakening validation."
    - model: "gpt-6-astra"
      harness: "codex-cli"
      at: 2026-10-14T14:13:59Z
      mode: "update"
      note: "Address review with own-revision replay comparison, explicit build-only lift diff, opaque skeleton/lexical checks, recurring mutation gate, Nix commands, and ADR-49 release sequencing; 8 probe assertions and 814 baseline tests pass."
    - model: "gpt-6.1-sol"
      harness: "codex-cli"
      at: 2026-10-14T16:42:29Z
      mode: "implement"
      note: "Implement candidate mapped construction, preserve released contracts, and verify generated replay and evolution boundaries."
  reviews:
    - model: "gpt-6-astra"
      harness: "codex-cli"
      at: 2026-09-21T19:57:26Z
      verdict: "comments"
      note: "Refreshed design has released-Keiki feasibility evidence: 8 probe assertions, 791 unit examples, and structural/snapshot suites pass."
    - model: "gpt-6-astra"
      harness: "codex-cli"
      at: 2026-10-14T14:11:07Z
      verdict: "changes-requested"
      note: "Pre-update review: hybrid replay-impact resolution breaks valid lift removal/source changes; specify opaque skeletons, lexical validation, diff classification, recurring mutation gate, Nix checks, and release ordering."
---

# Add safe mapped-register construction to declared transitions


This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture


After this plan, an author using candidate Language 6 can keep a transition generated-owned,
declare its guard normally, and still construct a consumer-owned mapped register value. The two
new write-only forms are `initial`, which selects the target mapped declaration's checked initial
symbol, and `mapped(expression)`, which applies one target-declaration-owned, typed, versioned
unary lift over a direct scalar input. Projected fields inside mapped or nominal values remain
unsupported lift inputs, preserving Keiki's guard-only projection rule. A transition can therefore
clear a `MaybeTime`-like register or construct its
`Just markedAt`-like value without handing the guard and every update to an unrestricted
`EdgeBuilder` Hole.

The observable proof is a new compiled `keiro-dsl` conformance service with complementary guarded
siblings. Its generated transducer contains the declared `B.requireGuard` and `B.slot` lines,
uses `K.opaqueLit` for `initial` and `K.TApp1` for the declared lift, passes Keiki's sibling guard
verification, and reaches the same vertex and complete register file through forward execution,
encoded-event replay, and full replay. Mutation checks show that mixed Hole ownership remains
rejected, an unrecoverable command input remains rejected, a changed lift is caught by declared
cases, and a lift-version change moves fold identity and replay impact.

The implementation will fulfill the validated, narrowed form of
[IR-34](../improvement-requests/let-a-guarded-transition-write-a-mapped-register.md). It does not
make every mapped write newly legal: same-typed whole-value copies already work, and arbitrary
construction remains outside the language. It also does not relax
`AggregateTransitionOwnershipConflict` or add a partial `EdgeBuilder` callback.


## Progress


- [x] (2026-10-14) Complete restoring mutation recipe: all nine mutations fail their expected named gate, original digests match after restoration, the compiled baseline passes, and all 26 focused examples pass.
- [x] (2026-10-14) Complete all package and repository verification recipes in Nix. The full `just verify` run passed through the re-export gate, then required regenerated record migration inventories; those inventories and every remaining recipe passed in a sequential follow-up. Full DSL unit coverage passes 884 examples; the PGMQ suite retains two existing pending examples.
- [x] Reconcile 73 pre-existing native Mori request-metadata errors in other requests, then close IR-34 and repeat native and pinned-profile request validation. The feature and repository checks are complete; this acceptance bookkeeping gate remains open. Done 2026-12-12 (plan 363, M5): `okf validate docs/improvement-requests --strict --profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce` reports `OK: 71 concepts`, and IR-34 is `completed`.

- [x] (2026-10-14) Full corpus regeneration: 57 entries, source/suite and record/disk consistency pass, with no generated changes. `cabal build all --enable-tests --enable-benchmarks` passes. Focused construction regressions now pass 26 examples, including parenthesized initial shadowing and ID literal preservation.

- [x] (2026-10-14) Recheck Hackage and upstream release tag, verify Z3 4.16.0 in Nix, and rerun all eight retained feasibility assertions successfully.

- [x] (2026-10-14) Review against Keiro `65702725` and update the replay-impact,
      lexical-validation, opaque-skeleton, diff, verification, and release-ordering instructions.
      Re-run the retained feasibility probe in Nix: eight assertions pass. This is plan review,
      not feature implementation or release approval.
- [x] (2026-10-14) Add regression coverage for valid lift removal and source-type changes without resolving
      old writes against new declarations; preserve exact lift-free replay-impact behavior.
- [x] (2026-09-21) Refresh against Keiro `0d7cea6c`, verify released Keiki 0.9.1.0,
      and run the standalone default-validation/guard/replay feasibility probe. This is
      planning evidence; the DSL feature remains unimplemented.
- [x] (2026-10-14) Extend the existing candidate Language 6 and gate the two mapped-register construction spellings while
      preserving every Language-1-through-5 parse, diagnostic, canonical, and generated byte.
- [x] (2026-10-14) Add target-contextual `initial` resolution and total generated lowering for mapped register
      writes, with focused parser, checker, renderer, fingerprint, and scaffold tests.
- [x] (2026-10-14) Add the optional mapped `write-lift` declaration, its checked source/function/version/cases
      contract, and `mapped(expression)` resolution for an exact source type and mapped target.
- [x] (2026-10-14) Carry lift provenance through imports, create-once obligations, mapping ledgers, fold
      identity, semantic diff, replay impact, and generated structural conformance.
- [x] (2026-10-14) Add and regenerate the candidate Language-6 compiled conformance service and its
      forward/replay, guard-verification, snapshot, and negative mutation evidence.
- [x] (2026-10-14) Register this feature in the existing candidate-primary conformance inventory without moving
      any current suite, skeleton, or language/profile identifier. Full corpus regeneration and policy pass with no existing generated-module changes.
- [x] (2026-10-14) Close the pre-implementation validation gaps: reject a predicate-valued lift child at check
      time, reject every projected lift child recursively, diagnose `initial` shadowing under
      Language 6, enforce walker exhaustiveness in the
      scaffold and fingerprint modules, decode the ledger lift field optionally, and append the
      lift fold field only when a lift is used.
- [x] (2026-10-14) Amend ADRs 3, 12, 17, and 18, current aggregate/type-mapping user guidance, consumer adoption guidance, changelogs, and corpus inventories. Strict ADR, user-documentation, and guide validation pass; all 54 requests pass their pinned strict OKF profile. Keep IR-34 accepted pending the separate native metadata gate above.


## Surprises & Discoveries


- Observation (2026-10-14 final verification): the record migration policy checks generated inventories of exported fields and generated modules, including source locations. This feature requires regenerating `keiro-dsl/record-field-migration-0.15.md` and `keiro-dsl/generated-haskell-edition-idiomatic-v2.md`; the resulting inventory changes pass policy. This is documentation generation, not a change to pre-existing scaffold output.

- Observation (2026-10-14 implementation): installed `mori v6.0.0.0 (9b6d0e1)` imposes native request metadata beyond the pinned local OKF profile: the full improvement-request command initially reported 74 missing `generated`/`completedAt` fields across existing requests, while strict pinned-profile validation passes all 54 concepts. Truthful current revision attribution for IR-34 reduces this to 73 errors, all in other requests. This is not caused by mapped construction. Keep IR-34 accepted until the extra metadata gate is reconciled; do not invent historical authorship or completion times for unrelated requests.

- Observation (2026-10-14 implementation): conformance discovery reads tracked ledger paths. New ledger/fragment sidecars match repository ignores and therefore require explicit force-add for this curated corpus. The first full regeneration left all pre-existing files unchanged but failed suite coverage until those new sidecars were tracked. A concurrent Cabal build/test run also collided on `Main.o.tmp`; serialize all remaining Cabal gates rather than share one build directory concurrently.

- Observation (2026-10-14 implementation): the Nix/Cabal environment can register two instances of released Keiki 0.9.1.0. Fresh-stub compiler tests must use the exact selected package ID from Cabal `plan.json`, following the existing structural skeleton test, rather than `-package keiki`. The first strict stub test exposed this ambiguity; it was an environment selection issue, not a type/import workaround.

- Observation (2026-10-14 implementation): replay impact already consumes own-revision `FoldEvidence` after adjacent work; no hybrid remains in the current baseline. Preserve that lift-free algorithm and add the construction-aware complete-surface comparison as specified. The new compiled service passes guard verification, complete register comparisons at every history prefix, encoded/full replay, snapshot composition, finite lift cases, and all 25 consumer behavior witnesses. Its lifecycle commands carry explicit timestamps because released Keiki constructor derivation refuses empty record payloads.

- Observation (2026-10-14 implementation): the current tree has extracted fold walkers and transition segments into `keiro-dsl/src/Keiro/Dsl/FoldEvidence.hs`; `FoldFingerprint.hs` is now a public facade. Apply exhaustive-pattern enforcement and used-lift encoding to both modules, with the implementation in FoldEvidence.

- Observation (2026-10-14): `matchedAggregateImpact` in
  `keiro-dsl/src/Keiro/Dsl/ReplayImpact.hs` compares the old fold against a hybrid made from
  the new service and old transitions (`replaceAggregateTransitions oldAggregate.transitions
  newAggregate`). Resolving new lift metadata in that hybrid would fail for two individually
  valid revisions: remove a lift and replace its write with `initial`, or change its source from
  `Time` to `Bool` and change the command expression accordingly. The previous claim that the
  conditional fold field requires no replay-classifier work was incorrect. Resolve each real
  revision against its own declarations and use the bounded comparison defined below.

- Observation (2026-10-14): `mkQualifiedValueName` in `TypeGraph.hs` checks only nonblank text.
  `mappedLexicalRules` / `qualifiedFacts` in `Validate.hs` separately check module/value spelling.
  Adding lift fields only to the checked declaration would let malformed nonempty symbols reach
  generation. Both function and cases must enter that lexical pass at the lift location.

- Observation (2026-10-14): `bindingObligationsForService` in `ExplainBindings.hs` enumerates
  structural and nominal declarations, not opaque ones. `emitBindingSkeleton` and
  `bindingSkeletonImportPlan` in `Scaffold.hs` likewise have no opaque branch; their fallback
  assumes a nominal declaration. The motivating opaque lift therefore needs an explicit
  obligation/render/import path. Extending only the structural path is insufficient.

- Observation (2026-10-14): ADR 49 approves a future staged Language-6-only cutoff, but the
  working tree still registers stable Language 5 and candidate Language 6 with the schema-2
  mixed corpus. Preserve that current baseline in this feature and sequence it before Language
  6 finalization; do not claim perpetual legacy support or perform plan 304's retirement here.

- Observation (2026-09-21): the old plan's language bootstrap instructions are obsolete.
  `LanguageVersion.hs` already registers candidate 6 with syntax profile 5 and runtime profile 5;
  `conformance-baseline.json` is schema 2 and already owns candidate-primary suites. Extend these
  in place. Do not revert runtime profile 5, create Language 7, or move the skeleton corpus.

- Observation (2026-09-21): accepting an arbitrary scalar-typed lift child is unsafe as a plan.
  `TypedProject` in `Expression.hs` can resolve a direct scalar from a mapped owner, but lowers
  to Keiki `TFieldProj`. Released Keiki recursively traverses `TApp1` and arithmetic in
  `termProjectionInfos`; `projectionValidationWarnings` rejects projections in updates with
  `ProjectionOutsideGuard`. Wrapping a projection does not hide it. Reject it in the new lift
  resolver; never change Keiki to admit it. This is a restriction of the new feature, not a
  change to existing Languages 1-5 write diagnostics.

- Observation (2026-09-21): `RegisterType` and `MappedKey` in the previous proposed interfaces
  are not existing types. `AggregateType.hs` imports `TypeGraph.hs`, so importing the resolved
  aggregate type back into `TypeGraph.hs` would create a module cycle. Define a small closed
  `LiftSource` enumeration in `TypeGraph.hs` and convert it in `Expression.hs`.

- Observation (2026-09-21): Hackage's preferred-version endpoint still names 0.9.1.0 as newest,
  and upstream tag `v0.9.1.0` peels to `15bc83b1eb38d78488862f24bb1d873aa32a919a`.
  The Mori checkout is five documentation/tooling commits ahead; `git diff v0.9.1.0 -- src
  keiki.cabal` is empty. A compiled probe against the installed released package accepts the
  `Time -> Maybe Time` update and constant clear under default validation, proves complementary
  Bool siblings disjoint with the symbolic checker, reproduces both registers through full
  replay, and rejects removal of head-event command recovery. No Keiki patch or disabled check
  is needed for this narrower path. The probe does not prove arbitrary consumer functions total.

- Observation: generated transitions already copy a whole mapped value when a command field and
  register have the same mapped type. The missing operation is construction, not mapped-register
  assignment in general.
  Evidence: `write currentArtifact := artifact` in
  `keiro-dsl/test/fixtures/structural-conformance.keiro` scaffolds to
  `B.slot @"currentArtifact" =: d.artifact` in
  `keiro-dsl/test/conformance-structural/Generated/StructuralConformance/ArtifactCatalog/Transducer.hs`.
  (`consumer-types.keiro` carries the same write but is only used by temporary-directory scaffold
  tests; no conformance directory compiles it.) The resolver admits the copy because
  `checkExpected` compares equal `AggregateMapped` keys (`keiro-dsl/src/Keiro/Dsl/Expression.hs`).

- Observation: Keiki 0.9.1.0 already contains every execution primitive this feature needs.
  `TOpaqueLit` carries a value without a `Show` constraint, `TApp1` applies a pure Haskell unary
  function, and `USet` stores the result in one statically named slot. Update operands are not
  inverted; replay recomputes them after recovering the command.
  Evidence: `Term`, `Update`, `evalTerm`, `runUpdate`, `termReadsInput`, and the derived-term replay
  walkers in the released source at `mori://shinzui/keiki/packages/keiki`. Hackage and the
  upstream `v0.9.1.0` tag agreed at plan creation on 2026-08-21.

- Observation: Keiki's recoverability gate is schema-wide, not term-driven. `hiddenInputReasons`
  requires every declared `InCtor` field to be recovered by a top-level `TInpCtorField` in the
  head emitted event (`HirUnionMiss`, `HirHeadUnrecoverable`), regardless of which update terms
  read it; `termReadsInput (TApp1 _ term) = termReadsInput term` only drives the epsilon-edge
  check. Wrapping a command projection in a lift therefore cannot make an unrecoverable command
  replay-safe, but a mutation that drops the field from the head event fails for reasons
  independent of `TApp1`. Keiki also does not descend into derived terms when computing recovered
  slots in outputs (`visitedSlotsOf`), so a lift must never be lowered into an event field.
  Evidence: `hiddenInputReasons`, `visitedSlotsOf`, `termReadsInput`, and `edgeReadsInput` in
  `src/Keiki/Core.hs` at `mori://shinzui/keiki/packages/keiki` 0.9.1.0.

- Observation: `keiro-dsl check` has no command-recoverability diagnostic. Enforcement happens
  when the generated harness runs Keiki's `validateTransducer defaultValidationOptions` and the
  forward/replay register-equality row; both are conformance-time, not check-time.
  Evidence: `keiro-dsl/src/Keiro/Dsl/Harness.hs` (`validateTransducer is empty` row and
  `forwardReplayDecl`); no `HiddenInput`/`Unrecoverable` code exists in
  `keiro-dsl/src/Keiro/Dsl/Validate.hs`.

- Observation: Keiki computes no behavioral identity of a transducer. `Keiki.Shape` hashes only
  type-level state and register-file shape and documents that guards, updates, function bodies,
  and values are intentionally excluded. An opaque function in `TApp1` or a value in `TOpaqueLit`
  is invisible to every identity Keiki produces, so keiro-dsl's fold fingerprint is the sole
  identity for a lift and its version is the only detection of a changed lift.
  Evidence: `src/Keiki/Shape.hs` (`stateShapeHash`, `regFileShapeHash`, module Haddock) and the
  absence of any `FoldVersion`/fingerprint symbol in Keiki `src/`.

- Observation: `setSlotN` forces every written slot value to weak head normal form at each step,
  and replay re-runs updates forward from the recovered command. A partial lift therefore throws
  inside `runUpdate` during replay of stored history, not only during the live command.
  Evidence: `setSlotN`, `runUpdate`, `applyEventKernel` in `src/Keiki/Core.hs`.

- Observation: `initial` is not a reserved word, while `mapped` is. A register or command field
  named `initial` is legal today, and under Language 5 `write x := initial` resolves it as an
  ordinary unqualified root. `mapped(` cannot begin any current expression, so the new call form
  is unambiguous; a bare `initial` write is not.
  Evidence: `reservedWords` in `keiro-dsl/src/Keiro/Dsl/Parser/Core.hs`; `resolveRoot` in
  `keiro-dsl/src/Keiro/Dsl/Expression.hs`; `registerInitialCanonicalName` already renders a
  mapped register initial as the word `initial` (`keiro-dsl/src/Keiro/Dsl/AggregateType.hs`).

- Observation: `resolveWriteExpr` applies `predicateValued` to the top node only, and
  `renderKeikiTerm` lowers a predicate node with `error`. Without a child check, a lift whose
  declared source is `Bool` would accept `mapped(reg.a == reg.b)` at check time and crash the
  scaffolder, violating ADR 4's earliest-boundary rule.
  Evidence: `keiro-dsl/src/Keiro/Dsl/Expression.hs` (`resolveWriteExpr`, `predicateValued`) and
  `impossiblePredicate` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`.

- Observation: the library compiles with non-fatal `-Wall`; only `Expression.hs` opts into
  `-Werror=incomplete-patterns`, and the generated-output `-Werror` flag does not cover `src/`.
  Of the `TypedScalarNode` match sites outside `Expression.hs`, exhaustive sites include
  `typedExpressionChildren`, `renderKeikiTerm`, `renderOutcomeKeikiTerm`, and `equalityIdentities`
  children, while other match sites use `_` fallbacks that can silently mishandle a
  new node. `typedExpressionImportTypes` is guard-only by design because `=:` infers write operand
  types and an unused import is fatal under generated `-Werror`; a lift or initial symbol that
  appears only in a write needs a new value-reference collection path, not a new case.
  Evidence: `keiro-dsl/keiro-dsl.cabal` (`common warnings`), `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`
  (`generatedTransitionGuards` comment, `typedExpressionImportTypes`,
  `qualifiedValueReference`), `keiro-dsl/src/Keiro/Dsl/FoldFingerprint.hs` (`exprNames`,
  `equalityIdentities`).

- Observation: the mapping ledger decoder uses strict `.:` for every field, including the
  existing nominal mapping's `Maybe` initial symbol, and enforces `schema == 1`. A missing key fails
  the row, and
  `parseRecord` traverses rows, so one failing row drops the whole scaffold record and its drift
  history. Backward-readable decoding of a new optional field must use `.:?`.
  Evidence: `keiro-dsl/src/Keiro/Dsl/MappedConsumer.hs` (`FromJSON MappingIdentity`),
  `keiro-dsl/src/Keiro/Dsl/ScaffoldRecord.hs` (`parseRecord`); `.:?` precedent in
  `keiro-dsl/src/Keiro/Dsl/ExplainBindings.hs`.

- Observation: the fold surface is newline-joined segments of `|`-joined fields hashed with
  FNV-1a-128; nothing is length-delimited. Mapped-register segments enter an aggregate's surface
  only when one of its registers has that type, and `ReplayImpact` recomputes
  `aggregateFoldSurfaceForService` rather than classifying diff codes. A lift field appended to
  every transition segment, even empty, would move every pinned digest; appended only when a lift
  is used, it preserves lift-free identity. The 2026-10-14 review below corrects the earlier
  inference that this alone settles replay selection: the classifier also builds a hybrid graph
  that cannot safely resolve changed lift contracts.
  Evidence: `keiro-dsl/src/Keiro/Dsl/FoldFingerprint.hs` (`aggregateFoldSurface`,
  `mappedRegisterSegments`, `transitionSegment` with its conditional `outputOwnershipSegment`),
  `keiro-dsl/src/Keiro/Dsl/ReplayImpact.hs` (`matchedAggregateImpact`),
  `keiro-dsl/test/fixtures/fold-identity-baseline.golden`, and the
  `<aggregate>FoldFingerprint` literals in every generated transducer.

- Observation: generated code never uses `K.opaqueLit` today; a mapped register initial renders
  as the bare alias-qualified symbol (`Bindings.emptyGeometry`) in the initial register file, and
  `TApp1` appears only in hand-written Hole code. Generated transducers already import
  `Keiki.Core qualified as K` unconditionally, and `Keiki.Builder` does not re-export
  `opaqueLit` or the `Term` constructors.
  Evidence: `regInitialValue` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`, the import block of
  `keiro-dsl/test/conformance-structural/Generated/StructuralConformance/ArtifactCatalog/Transducer.hs`,
  and the `Keiki.Builder` import list.

- Observation: consumer-owned nominal registers also select a declaration-owned initial symbol
  with the bare `initial` token (`InitialNominal`), so the target-initial write form has a second
  natural target that the original scope did not name.
  Evidence: `resolveRegisterInitial` in `keiro-dsl/src/Keiro/Dsl/AggregateType.hs`.

- Observation: the frontend-0.7 compatibility manifest pins declared Languages 1 through 3 plus
  legacy forms; released Languages 1 through 5 are pinned by
  `keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs`. Language 5 uses syntax profile
  `keiro-dsl/syntax-profile/4` and runtime profile `keiro-dsl/runtime-semantics/4`; profile numbers
  are independent of language numbers. The existing candidate makes
  `currentAuthoringLanguageVersion` return 6; this plan must preserve that default and all
  existing skeleton evidence.
  Evidence: `keiro-dsl/test/frontend-0.7/manifest.json`,
  `keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs`, `keiro-dsl/src/Keiro/Dsl/Skeleton.hs`.

- Observation: `mapped opaque` declarations have no nested block today; structural and refined
  declarations now have their own shape/policy clauses. The nested `write-lift` block reuses the
  `version` and
  `fixtures` key spellings of the outer declaration and must be brace-scoped so the outer clause
  loop cannot absorb them.
  Evidence: `pOpaqueClause` and `pMappedStructural` in `keiro-dsl/src/Keiro/Dsl/Parser/Mapped.hs`.

- Observation: normal Hole code receives the complete `EdgeBuilder`; it can conjoin another
  guard and update arbitrary registers. Emitting the source guard before invoking that Hole would
  not preserve authoritative sibling coverage or write ownership.
  Evidence: `generatedOnCmdBlock` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` and the builder
  operations in `mori://shinzui/keiki/packages/keiki`.

- Observation: Language 5 remains stable and published; candidate Language 6 and its
  `candidate-primary` baseline role have already been restored by subsequent work. The earlier
  language-publication history is recorded in
  [ExecPlan 263](263-publish-stable-keiro-dsl-language-5-and-close-the-blocker-review.md).

- Observation: Rei's motivating register was unobservable inside its Keiki aggregate and was not
  a snapshot seed. Rei's application state and projection independently derive the timestamp from
  the stored event. Dropping that register was correct, but the DSL limitation remains real for a
  future register that is read.
  Evidence: the audit recorded in IR-34 against
  `mori://shinzui/rei/plans/206-author-the-rei-service-workspace-at-keiro-dsl-language-5`.


## Decision Log


- Decision (2026-10-14 implementation): classify complete unqualified `initial` RHSs after the ordinary scalar parse, including redundant parentheses. This preserves `initial.field`, arithmetic, qualified roots, and initial-named ID literal syntax while preventing parentheses from bypassing shadowing and then losing their meaning during canonical rendering. Claim `mapped` only when its opening parenthesis follows, so legacy invalid bare-keyword diagnostics retain their parser path.

- Decision (2026-10-14 implementation): lift-only metadata findings also bypass inherited projection findings. The primary mapped-build advisory already records consumer paths; adding projection review/rebuild consequences would incorrectly imply changed event or projection behavior for an unused register constructor. A dedicated event/queue/query/projection-only regression pins the complete vector and replay neutrality.

- Decision (2026-10-14 implementation): update the split aggregate/types references in place; the former `docs/user/typed-spec-toolchain.md` no longer exists. Keep its new construction guidance beside the current mapped adoption guide. The approved architecture is distilled into ADRs 3, 12, 17, and 18; public constructor/record additions require a future shared PVP-major release, without publishing or changing language maturity here.

- Decision (2026-10-14): For an aggregate using either new construction form in either revision,
  `ReplayImpact` compares complete fold surfaces of the two real, validated aggregates against
  their own checked services. If those surfaces differ, select all old event types for that
  aggregate and include its snapshot streams. Union normal decode impact as before. If the
  surfaces are equal, retain the existing transition/decode impact calculation. Never run the
  old-transition/new-declaration hybrid on this branch. Aggregates using neither form retain
  the existing algorithm byte-for-byte in their observable reports.
  Rationale: this deliberately conservative aggregate-level selection avoids invalid hybrid
  resolution without introducing another fingerprint or weakening errors. It may select more
  event types for an aggregate using construction when another fold component changes. Narrower
  event selection is optional future work, not a release prerequisite. Unused declaration lifts
  and cases-only edits remain replay-neutral because they do not alter the complete fold.

- Decision (2026-10-14): Both new mapped-lift diff codes produce consumer-build advisories through
  `mappedBuildChange`, `mappedBuildVector`, and `RemedyRunConformance`. Actual use in an aggregate
  independently produces the existing `AggFoldSurfaceChanged` snapshot advisory and replay
  selection. Do not send lift metadata through all mapped use paths as a wire/queue change.
  Rationale: the function constructs register values; it does not change mapped codec policy.
  A declaration used only in events, a queue, or a read-model contract needs a rebuild and
  conformance, not a false wire incompatibility or aggregate replay requirement.

- Decision (2026-10-14): Implement before candidate Language 6 is finalized for ADR 49's
  deprecation release D; leave publication and the later breaking release R to their release
  work. If Language 6 has become published before work starts, revise the language placement
  before changing its grammar. Run every build, test, mutation, and repository gate inside
  `nix develop`, with `z3 --version` checked first.
  Rationale: package release numbering, source-language publication, and consumer deployment are
  separate decisions. New public constructors/record fields also require a PVP API review for
  the shared package release; this plan does not choose or publish a version.

- Decision: Extend candidate Language 6's existing syntax profile 5 and preserve its runtime
  profile 5, all existing capabilities, and every pre-feature corpus owner and fold byte.
  Rationale: the August instructions to create the candidate and reuse runtime profile 4 have
  been superseded by the current tree. No new global runtime capability is needed here.
  Date: 2026-09-21

- Decision: A lift argument may contain direct scalar literals, whole direct scalar command or
  register roots, and existing supported arithmetic over them; recursively reject `TypedProject`
  and predicate nodes. Nominal-to-scalar projections are projections too. Emit a located
  `AggregateExpressionMappedLiftProjectionUnsupported` diagnostic for the projection case.
  Rationale: Keiki's guard-only projection boundary must remain intact. A successful scalar type
  check alone does not establish a legal update. Do not use `unsafeCoerce`, substitute a getter
  application for `TFieldProj`, suppress validation warnings, or modify Keiki's symbolic registry.
  Date: 2026-09-21

- Decision: Require a dependency feasibility gate before DSL edits, preserving Keiki's exact
  default validation options and keeping the consumer function outside guard and event terms.
  Rationale: the earlier implementation was deferred over unsafe Keiki changes. Executable
  evidence must establish the narrower path without reopening those changes. If the compiled
  service needs them after all, stop this feature; a passing term evaluation is insufficient.
  Date: 2026-09-21

- Decision: Implement only target mapped `initial` and one declaration-owned unary lift; do not
  generalize all mapped expressions.
  Rationale: same-typed mapped copies already work. These two forms cover the reproduced clear/set
  shape while keeping the permanent language surface small and target-typed.
  Date: 2026-08-21

- Decision: Extend candidate Language 6 in its existing syntax profile 5 while preserving
  runtime-semantics profile 5 (updated 2026-09-21).
  Rationale: published Language 5 is immutable. The new expression is fold-visible only when used,
  so an unchanged aggregate upgraded from Language 5 to 6 need not acquire a global runtime fold
  segment.
  Date: 2026-08-21

- Decision: Use this exact source surface:

  ```text
  mapped opaque MaybeTime {
    haskell package=example module=Example.Domain type=MaybeTime
    codec = "example.MaybeTime.v1"
    version = "1"
    fixtures = "Example.Bindings.maybeTimeCases"
    initial = "Example.Bindings.noTime"
    write-lift from Time {
      function = "Example.Bindings.atTime"
      version = "1"
      fixtures = "Example.Bindings.atTimeCases"
    }
  }

  write dormantSince := initial
  write dormantSince := mapped(cmd.markedAt)
  ```

  Rationale: the outer declaration fixes the target and consumer package. One optional nested
  clause makes the lift unambiguous, keeps all hand-owned provenance together, and leaves the
  write expression free of module/package strings.
  Date: 2026-08-21

- Decision: Restrict the first lift source to one direct aggregate scalar: `Text`, `Int`,
  `Integer`, `Bool`, `Natural`, or `Time`.
  Rationale: those types already have total aggregate expression and generated Haskell lowering.
  The motivating `Time -> MaybeTime` case fits. Containers, `Json`, nominal types, and mapped
  sources would expand type/import/proof policy without a demonstrated need and can receive a
  later language feature.
  Date: 2026-08-21

- Decision: Treat `initial` and `mapped(...)` as complete write right-hand sides, not general
  expression atoms.
  Rationale: construction has a target type only at a write site. A dedicated `pWriteExpr` keeps
  guards, outcomes, rules, and nested arithmetic free of context-dependent meanings. Bare
  `initial` in Languages 1-5 retains its current ordinary-name resolution and diagnostics.
  Date: 2026-08-21

- Decision: Lower `initial` to `K.opaqueLit <qualified-initial>` and lower a lift to
  `K.TApp1 <qualified-function> <typed-source-term>` inside the generated `B.slot` assignment.
  Rationale: both are existing typed Keiki terms. Generated code continues to own the named slot,
  guard, event vector, mode, and target; the application can supply a value/function but cannot
  mutate the edge envelope.
  Date: 2026-08-21

- Decision: A lift function is pure and total by contract, carries a mandatory non-empty version,
  and carries a mandatory `NonEmpty (Text, source, target)` case symbol.
  Rationale: Haskell cannot prove totality or purity in the presence of bottoms and unsafe
  operations, and Keiro does not hash arbitrary source. The type boundary, finite executable
  evidence, explicit version, fold identity, and code review are the honest assurance available.
  Changing the body without changing the version remains a contract violation; tests must not
  claim universal automatic detection.
  Date: 2026-08-21

- Decision: Keep transition `BehaviorOwnership` as `GeneratedOwned`, while recording the
  consumer-owned lift function, version, and cases in mapping provenance and conformance.
  Rationale: the generated machine selects and invokes the declared function in exactly one
  declared write; the function cannot replace the guard or update a second slot. Calling the
  whole edge Hole-owned would discard truthful generated authority, while omitting lift
  provenance would hide hand-owned behavior.
  Date: 2026-08-21

- Decision: Never permit a normal `EdgeBuilder` Hole beside a declared guard or write.
  Rationale: mixed authorities would violate ADR 17 and could silently narrow the guard or modify
  another register outside canonical diff and fold identity.
  Date: 2026-08-21

- Decision: Reject a predicate-valued lift child at check time with the existing
  `ScalarOperatorUnsupported`/`AggregateExpressionOperatorUnsupported` diagnostic, exactly as a
  predicate-valued top-level write is rejected today.
  Rationale: `renderKeikiTerm` lowers predicates with `error`; the only sound boundary for this
  input is the resolver (ADR 4). A `Bool`-sourced lift must not be able to reach the scaffolder
  with `mapped(reg.a == reg.b)`.
  Date: 2026-08-22

- Decision: Under Language 6, a bare `initial` as the complete write right-hand side always means
  the target's declared initial. If the aggregate declares a register named `initial`, or the
  transition's command declares a field named `initial`, the checker raises a new located
  diagnostic (equivalent to `AggregateExpressionWriteInitialShadowed`) that names
  `reg.initial`/`cmd.initial` as the disambiguation. `pWriteExpr` matches `initial` only when it
  is the entire right-hand side; `initial.field`, `initial + 1`, and any qualified spelling fall
  through to `pExpr`. Languages 1 through 5 are untouched.
  Rationale: `initial` is not reserved, so silently changing the meaning of an existing
  Language-5 program on upgrade would be a semantic regression with identical canonical bytes.
  A diagnostic is the only option that keeps Language 5 frozen, keeps Language 6 unambiguous, and
  never reinterprets a program.
  Date: 2026-08-22

- Decision: Add `{-# OPTIONS_GHC -Werror=incomplete-patterns #-}` to `Keiro.Dsl.Scaffold` and
  `Keiro.Dsl.FoldFingerprint` before adding the new constructors, replace every `_` fallback that
  would mishandle `TypedMappedInitial`/`TypedMappedLift` (or the raw `EWriteInitial`/
  `EWriteMapped`) with explicit cases, and add a dedicated write-side value-reference collector
  for the initial and lift symbols alongside the guard-only `typedExpressionImportTypes`.
  Rationale: `src/` builds with non-fatal `-Wall`, so "all walkers must become exhaustive" is
  otherwise unenforced and a missed walker compiles green. Write operand types are deliberately
  not imported, so the lift symbol needs its own collection path rather than a widened type
  collector, which would produce an unused import that is fatal under the generated-output gate.
  Date: 2026-08-22

- Decision: Decode the optional mapping-ledger lift field with `.:?`, keep the per-row
  `schema` at 1 and the record header at v1, and add a test that decodes a ledger written before
  the field existed.
  Rationale: the current decoder uses strict `.:` for every field, and a single failing row drops
  the entire scaffold record. A naive copy of the existing style would silently erase drift
  history for every consumer on the first post-upgrade scaffold.
  Date: 2026-08-22

- Decision: Record used-lift provenance as one additional field of the existing
  transition segment, appended only when the transition uses a lift. Encode the new field as
  compact JSON tuples in write order, with strings escaped, rather than concatenating arbitrary
  version strings with colons (updated 2026-09-21).
  Rationale: only the new payload needs unambiguous framing; a positional field present
  but empty on lift-free transitions would move every pinned digest, which this plan classifies as
  a design stop. Conditional presence also yields "only aggregates whose transition uses the lift"
  in identity; replay selection additionally needs the own-revision comparison recorded on
  2026-10-14 because its existing hybrid graph cannot safely resolve changed lift contracts.
  Date: 2026-08-22

- Decision: A lift is lowered only into a `B.slot` update and never into an event field or
  output hook; the conformance service asserts that no generated event output term contains
  `K.TApp1`.
  Rationale: Keiki does not descend into derived terms when computing recovered slots in outputs,
  so a derived event term cannot establish recovery of its child input or register. Other
  top-level event fields can still make such an event recoverable; do not claim every derived
  output is invalid. This feature stays write-only. Updates are re-run forward from the recovered
  command and remain subject to the projection restriction and consumer totality contract.
  Date: 2026-08-22

- Decision: Consumer-owned nominal register targets receive a dedicated diagnostic from the
  `initial` write form in this plan rather than silent support.
  Rationale: `InitialNominal` is lowered identically and could be admitted later, but admitting it
  here widens the proof surface beyond the reproduced mapped case. Naming it explicitly avoids an
  accidental extension through an unlisted branch.
  Date: 2026-08-22


## Outcomes & Retrospective


Implementation outcome (2026-10-14): candidate Language 6 now supports target mapped `initial` and declaration-owned scalar `mapped(...)` writes under generated guard and slot ownership. Parser/checker safety, total lowering, create-once binding obligations, persisted lift provenance, conditional fold identity, build-only diff advisories, and own-revision replay impact are implemented. Existing released language/profile contracts and generated corpus bytes remain unchanged.

The focused suite passes all 26 examples, including strict fresh-stub compilation for all six scalar sources plus the Time alias, import collisions, workspace locations, backward ledger decoding, complete diff vectors, valid evolution, independent aggregate selection, and compact-JSON framing. The compiled lifecycle service passes complementary guard verification, every-prefix forward/encoded/full replay with all registers, snapshot composition, finite lift cases, and all 25 consumer behavior witnesses. All nine negative mutations fail their named gates, restore byte-identical targets, and finish with a green compiled service and focused suite.

Full corpus regeneration and consistency pass for 57 entries with no existing generated-module changes. All packages build with tests and benchmarks enabled. The full Nix verification run passes the runtime suites (756 core examples, 15 retention examples, 80 PGMQ examples with two existing pending, 51 operations examples, and 25 Jitsurei examples), all DSL suites including 884 unit examples, documentation/profile checks, and source policies. After regenerating the required migration inventories, the remaining record/generated-name/corpus policies, process recovery and initial-hole mutations, replay compatibility, and checked-mapping adoption recipes pass. Formatting checks 305 files with zero changes; strict ADR validation covers 52 concepts, user/guide validation covers 34/29 concepts, and pinned-profile request validation covers all 54 concepts.

The sole open acceptance item is the installed native Mori request validator's 73 pre-existing missing metadata errors in other requests. IR-34 itself has no native metadata errors and retains truthful current revision attribution, but remains `accepted` until this bundle-level gate is reconciled. No unrelated historical authorship or completion dates were invented. No release, consumer deployment, or data migration has occurred; public DSL record changes require the separately coordinated shared PVP-major release.

The 2026-10-14 review found a release-blocking plan defect in replay comparison and incomplete
instructions for opaque binding skeletons, symbol validation, and automated mutation coverage.
This update supplies the missing design and regression requirements. The core dependency probe
still passes under the required Nix shell. The feature is a reasonable candidate for the next
package release only after implementation and all acceptance gates; no DSL feature or release
has been completed by this review. Previous recorded work is a `gpt-6-astra` revision and a
`comments` review on 2026-09-21; original authorship remains unknown.

The 2026-09-21 refresh establishes feasibility for direct scalar lift inputs using released
Keiki, corrects the candidate-language baseline, and narrows the argument grammar to preserve
Keiki's projection restrictions. The original plan had no provenance block; earlier authorship
and review history are unknown. This refresh does not implement IR-34 or establish its final
conformance acceptance. The generated DSL service, encoded replay, snapshot admission, drift,
and restoring mutation suite remain implementation obligations.


## Context and Orientation


The owning package is `mori://shinzui/keiro/packages/keiro-dsl`, whose Cabal file is
`keiro-dsl/keiro-dsl.cabal`. It owns `.keiro` parsing, semantic checking, scaffold generation,
fold fingerprints, semantic diff, replay impact, and compiled conformance. No public runtime API
change belongs in `keiro-core` or `keiro`, and no dependency release is required. Keiki remains
the execution engine through the already-admitted `keiki >=0.9 && <0.10` bound.

A mapped type is a consumer-owned Haskell type described by a `.keiro` declaration. The raw AST
lives in `keiro-dsl/src/Keiro/Dsl/Grammar.hs`; mapped declarations are parsed in
`keiro-dsl/src/Keiro/Dsl/Parser/Mapped.hs`, rendered in
`keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs`, and converted to a complete checked graph in
`keiro-dsl/src/Keiro/Dsl/TypeGraph.hs`. `StructuralDecl` and `OpaqueDecl` are the downstream
authorities. Add an optional `MappedWriteLift` to both rather than creating an aggregate-local
copy of the contract.

Aggregate transition expressions are parsed in
`keiro-dsl/src/Keiro/Dsl/Parser/Expression.hs` and resolved in
`keiro-dsl/src/Keiro/Dsl/Expression.hs`. Today `TypedScalarNode` contains literals, register or
command roots, mapped scalar projections, arithmetic, and predicates. `resolveWriteExpr` first
resolves the target register type, then checks the right-hand side against it. Introduce a
write-specific surface node for target initial selection and one for mapped lifting, and add
typed nodes that retain the checked target declaration, qualified symbol, lift version, source
type, and child expression. Do not teach `resolveScalarExpr` used by guards or outcomes to infer a
write target. Add the raw lift declaration to the generic `HasLocs` traversal in
`keiro-dsl/src/Keiro/Dsl/Workspace.hs`, so workspace member diagnostic locations survive
composition. Exercise malformed declarations and lifted-child errors in a multi-member workspace
as well as a standalone source.

`keiro-dsl/src/Keiro/Dsl/Validate.hs` owns `mappedLexicalRules`, including `qualifiedFacts`;
add function and cases references there. `TypeGraph.mkQualifiedValueName` alone does not validate
Haskell spelling. Preserve existing external spelling rules, and use the lift's location for
malformed module/value diagnostics. Append expression and declaration diagnostic codes through
the existing validation translation; do not leave errors as generator exceptions.

`keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs` currently calls the general `pExpr` for every
`write`. Change only that clause to call a new `pWriteExpr`. Under Language 6, it recognizes the
whole-RHS spellings `initial` and `mapped(<admitted scalar expression>)`; otherwise it delegates
to `pExpr`. In Languages 1-5, `initial` continues through the existing ordinary expression parser,
and `mapped(...)` is refused at its exact marker with `LanguageFeatureRequiresVersion`.

`keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs` registers Languages 1 through 6. Language 5 is
`Stable PublishedLanguage`; Language 6 is `Candidate CandidateLanguage`, with predecessor 5,
syntax profile `keiro-dsl/syntax-profile/5` and runtime profile `keiro-dsl/runtime-semantics/5`.
Insert `MappedRegisterConstructionSyntax` into the existing candidate syntax feature set and
preserve the runtime profile and its capabilities exactly. Extend the existing profile tests in
`keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs`; do not replace their current candidate expectations.
The `frontend-0.7` manifest and published fixtures stay frozen. `currentAuthoringLanguageVersion`
is already 6 and no skeleton migration belongs to this work.

`keiro-dsl/src/Keiro/Dsl/Scaffold.hs` resolves every generated transition once into
`ResolvedGeneratedTransition`. `renderKeikiTerm` produces the term placed on the right-hand side
of `B.slot`, while `generatedOnCmdBlock` keeps a Hole-owned edge separate. Extend the
typed-expression walkers, Haskell import occurrence planning, and term renderer, and make the
module fail to build on an incomplete match first (see the Decision Log). An initial node renders
`K.opaqueLit` around the alias-qualified initial symbol obtained through
`qualifiedValueReference`, the same path `regInitialValue` uses for the initial register file; the
`K` alias for `Keiki.Core` is already imported by every generated transducer, and `opaqueLit` is
not re-exported by `Keiki.Builder`. A lift node renders `K.TApp1` with the alias-qualified declared
function and the recursively rendered source term. Neither symbol is collected by the guard-only
`typedExpressionImportTypes`; add a write-side value-reference collector so the import plan
qualifies them without introducing an unused type import. It must not render an `EdgeBuilder`
callback, and it must never appear in an event output term.

`keiro-dsl/src/Keiro/Dsl/StructuralConformance.hs` emits the one service-level module that checks
all mapped declaration evidence. Add lift imports and labelled assertions there. The declared
case symbol has the generated type expectation `NonEmpty (Text, source, target)`; every label must
be non-empty and unique, and every tuple must satisfy `function source == expected`. Extend the
create-once obligation and skeleton machinery in `keiro-dsl/src/Keiro/Dsl/ExplainBindings.hs` and
`keiro-dsl/src/Keiro/Dsl/Scaffold.hs` so a missing hand-owned module receives correctly typed
function and cases stubs exactly once. Add explicit lift-function and lift-cases obligation kinds,
including their stable ledger spellings in `renderKind` and `parseKind`. Enumerate lifts for both
structural and opaque declarations, even when unused by aggregates, because service conformance
checks every declared lift. The opaque branch must render the consumer type and source scalar
through the import plan; it must not fall through to nominal rendering or import nominal binding
helpers. Plan `NonEmpty`, `Text`, and the selected scalar type (`UTCTime` or `Natural` when needed)
without unused imports. Preserve existing lift-free opaque scaffolds: this work adds the new lift
obligations, not a general opaque codec/domain skeleton generator. The fixture's opaque domain,
codec instances, outer codec cases, and initial value remain hand-supplied as today. When an
existing hand-owned module needs a new lift symbol, report the obligation without overwriting it;
test both fresh separate modules and later additions to existing modules.

`keiro-dsl/src/Keiro/Dsl/MappedConsumer.hs` records dependency modules and persisted mapping
identity. Add an optional lift identity containing source type, function, version, and cases to
both structural and opaque mappings. The existing `FromJSON MappingIdentity` decodes every field with strict
`.:`; the new field must be decoded with `.:?` and encoded only when present, and the per-row
`schema` stays at 1, so ledgers written before the field existed keep decoding.
`mappingDrift` compares whole identities, so lift changes become drift-visible without further
work; `keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs` renders that drift and imports the function/cases
modules from the target declaration's consumer package through `mappedModules`.

Persisted replay identity comes from `keiro-dsl/src/Keiro/Dsl/CanonicalEncoding.hs` and
`keiro-dsl/src/Keiro/Dsl/FoldFingerprint.hs`, not presentation text. The canonical encoder is a
per-constructor pretty-printer with a precedence ladder; add the new constructors at the atom
level so every old encoding stays byte-identical, and never renumber an existing level. The fold
surface is newline-joined segments of `|`-joined fields. For a used lift, `transitionSegment`
appends one more `|`-joined field (equivalent to
`mapped-write-lifts=<compact JSON array of [register,mapped-name,source-type,function,version]>`)
only when the
transition uses a lift, following the conditional `outputOwnershipSegment` precedent; a lift-free
transition's bytes must not change. The cases symbol is evidence-only and does not enter
execution identity. Because mapped-register segments are register-gated, an unused declared lift
cannot change an aggregate fingerprint. The mapped initial symbol already participates in the
mapped-register segment; the new `initial` expression makes its use explicit in the transition
segment through its canonical spelling.

`keiro-dsl/src/Keiro/Dsl/MappedDiff.hs` compares declaration metadata and
`keiro-dsl/src/Keiro/Dsl/Diff.hs` assigns compatibility consequences. Add
`MappedWriteLiftChanged` for add/remove/source/function/version changes and
`MappedWriteLiftFixturesChanged` for evidence-only case-symbol changes, copying the
`MappedFixturesChanged` classification (`mappedBuildVector`, `RemedyRunConformance`, build-only
change shape) for the latter. Both codes take the explicit consumer-build branch of `mappedFindingChanges`, rather than its
fallback over all use paths. Used execution changes independently produce
`AggFoldSurfaceChanged`. Private/public wire, queue, and read-model compatibility dimensions stay
unchanged for a lift-only edit; tests must assert the full compatibility vector, not just a code.
`keiro-dsl/src/Keiro/Dsl/ReplayImpact.hs` must also change: when either actual aggregate contains
`EWriteInitial` or `EWriteMapped`, compare its actual old/new fold surfaces and apply the
conservative aggregate-level selection in the 2026-10-14 Decision Log. Retain existing
`changedTransitionEvents` and decode impact, but bypass the hybrid surface in that branch.
Propagate failures from either actual service. Never suppress a failed hybrid with an empty
fingerprint or treat unresolved writes as replay-neutral. Cases-only edits and unused lifts stay
replay-neutral; valid lift removal and source replacement must produce an impact report rather
than `FoldSurfaceError`.

The compiled proof should be a new fixture at
`keiro-dsl/test/fixtures/mapped-register-construction.keiro`, generated output under
`keiro-dsl/test/conformance-mapped-register-construction/`, a new Cabal test suite named
`keiro-dsl-conformance-mapped-register-construction`, and a restoring mutation driver at
`keiro-dsl/test/mapped-register-construction-mutation-test.sh`. Keep the published scalar and
mapped conformance fixtures unchanged. Extend `keiro-dsl/test/conformance-baseline.json` with one
`candidate-primary` Language-6 suite; the role already exists. Preserve all current rows and the
schema-2 contract checked by `keiro-dsl/test/Keiro/Dsl/ConformanceBaseline.hs`. Existing candidate
fixtures and skeletons are regression evidence too, and must not move as an incidental edit.

The controlling local decisions are:

- [ADR 3](../adr/0003-snapshot-compatibility-is-a-three-component-discriminator.md), which
  requires spec-visible fold behavior and manual behavior versions to enter snapshot admission.
- [ADR 4](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md), which
  requires invalid types, ownership, and hidden inputs to fail at the earliest boundary holding
  enough evidence, with runtime/conformance defense afterwards.
- [ADR 12](../adr/0012-structural-consumer-mappings-use-one-schema-authority-and-total-bindings.md),
  which makes mapped declarations the schema/provenance authority and requires finite evidence
  without claiming arbitrary Haskell is inspected.
- [ADR 16](../adr/0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md), which
  freezes published languages and permits an active candidate to be corrected before publication.
- [ADR 17](../adr/0017-aggregate-transitions-have-explicit-generated-or-hole-behavior-ownership.md),
  which requires exclusive generated or Hole guard/write ownership.
- [ADR 18](../adr/0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md),
  which separates syntax/runtime capabilities and freezes persisted canonical encoding.

[ADR 47](../adr/0047-dsl-retirement-requires-complete-retained-history-evidence.md) also applies:
candidate status does not waive retained-history obligations. A lift version change detects a
behavior change; it does not prove old events retain their meaning. Rebuilding snapshots is
necessary but is not deployment approval. Compare retained-history observations before consumer
adoption, preserving an old replay path when the new lift changes required historical meaning.
No consumer adoption, implementation retirement, or dependency patch belongs to this plan.
[ADR 49](../adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md)
and [plan 304](304-retire-legacy-language-and-runtime-compatibility-before-keiro-1-0.md) scope the
retained-history rule: D retains old source/data support; R deliberately retires enumerated
contracts and requires current data or an application-owned migration. Implement this feature
before Language 6 finalization for D. Its legacy-preservation assertions describe today's
supported baseline and do not override R's later deletion of retired compatibility coverage.

During implementation amend ADRs 3, 12, and 17 if needed to record the implemented lift boundary,
and ADR 18 for the new used-lift identity encoding. ADR 16 already authorizes amendment of the
existing candidate; update it only for a new language-policy decision. This refresh changes no
accepted architecture. It applies the current ownership, earliest-boundary, and replay policies.
No cross-repository ADR controls this plan.


## Plan of Work


### Milestone 0: prove the released dependency path without changing Keiki


Run the standalone probe from Concrete Steps against released Keiki 0.9.1.0. It must accept
constant and direct-command lifts under `defaultValidationOptions`, prove complementary Bool
siblings disjoint, recover identical vertex/register values by full replay, and reject an
unrecoverable command mutation. Confirm the resolved package version from Cabal's plan. Do not
use a local source override, weakened validator, altered `Sym` evidence, or patched dependency.
This gate has passed during the refresh; rerun it before implementation if dependencies change.
Its scope is the low-level execution path, not generated-code or consumer-history acceptance.

### Milestone 1: extend Language 6 and make mapped `initial` executable


Before touching any constructor, add `-Werror=incomplete-patterns` to `Keiro.Dsl.Scaffold` and
`Keiro.Dsl.FoldFingerprint` and confirm the package still builds; this makes incomplete explicit
matches fatal. Wildcard matches still
need the separate walker audit below; the flag alone cannot detect them. Add
`MappedRegisterConstructionSyntax` to existing candidate Language 6 in
`Keiro.Dsl.LanguageVersion`, keeping stable version 5 and existing candidate runtime profile 5
unchanged. Preserve the
existing candidate role in the conformance-baseline checker; do not regenerate the corpus yet. Add
write-specific AST/parser/pretty/canonical support for `initial`, with `pWriteExpr` accepting it
only as the complete right-hand side, and make `resolveWriteExpr` resolve the target register
through `resolveRegisterInitial`. It succeeds only for `InitialMapped`; direct, generated nominal,
consumer nominal, unknown, or mapped declarations without an initial receive a stable located
diagnostic before scaffolding. Add the `initial` shadowing diagnostic for aggregates that declare
a register, or whose command declares a field, named `initial`.

Extend `TypedScalarNode`, every expression walker (replacing `_` fallbacks that would mishandle
the new node), the write-side value-reference collector, and `renderKeikiTerm` so a valid node
becomes `K.opaqueLit Bindings.initialValue` inside the normal generated `B.slot` line. Add unit
tests for Language-6 parse/render/check/scaffold, the shadowing diagnostic, and exact Language-5
preservation, including an unchanged `fold-identity-baseline.golden`. At the end of this
milestone, a guarded Language-6 transition can clear a mapped register without any Hole, and
focused `keiro-dsl-test` groups pass.

### Milestone 2: add one checked declaration-owned mapped lift


Extend the `MappedStructural` and `MappedOpaque` constructors of `MappedDecl` with a raw optional
`write-lift` block and both checked declaration forms with `Maybe MappedWriteLift`. The current
`MappedRefined` constructor also checks to `CheckedStructural`: preserve it with `Nothing` for
the lift. Refined targets may use their existing declared initial through `initial`, but a new
refined `write-lift` declaration is explicitly unsupported in this plan. Cover structural record,
enum, union, and bare-value declarations, opaque declarations, and refined-initial selection in
the checker/scaffold matrix. Pass `FrontendContext` into the opaque parser so nested `write-lift`
uses `languageFeatureKeyword` at its own marker without globally reserving another identifier.
Parse, pretty-print, validate, and resolve its direct source
type, qualified function, non-empty version, qualified cases symbol, and exact location. Update
`Validate.mappedLexicalRules` for both symbols and the workspace location traversal for the new
raw declaration. Reject
duplicates, partial blocks, unsupported source types, invalid symbols/versions, a lift used for a
non-mapped target, a target without a lift, and a source expression whose resolved type differs
from the declared source. Preserve direct same-type mapped copies through the existing
`TypedRoot` path.

Add `mapped(expression)` to `pWriteExpr`, a resolved typed node whose entire child tree is
rejected when it contains a predicate or `TypedProject`, import occurrences through the write-side
collector, and `K.TApp1` lowering.
Extend mapping identities with an `.:?`-decoded optional field and explicit structural/opaque
create-once lift obligations, including stable obligation-kind encoding and decoding. Test a
checked-in pre-lift ledger, new obligation round trips, and opaque lift stubs in separate modules
with type-correct imports under generated `-Werror`. Existing hand-owned modules must receive
missing-obligation reports rather than rewritten content. Generate service-level conformance
assertions for the declared function/cases. Add exact diff classifications and the conditional
transition fold field. Use the same resolved checked graph and propagate `FoldSurfaceError`;
never manufacture a fingerprint after failed lift resolution. Freeze the compact JSON encoding
with goldens covering multiple writes, non-ASCII versions, quotes, colons, pipes, and newlines;
fixture names and locations are excluded. Implement the construction-aware replay branch and explicit build-only mapped diff classification
before testing evolution. Compare individually valid old/new specs for lift removal plus rewrite
to `initial`, and `Time`-to-`Bool` source replacement plus a corresponding new child expression.
Both comparisons must succeed and select the affected aggregate's old event types and snapshots.
Invalid actual revisions still fail resolution. Include another aggregate holding the same mapped
type but using only whole-value copies: its fold and replay selection must stay unchanged on a
lift version edit. Then verify that add/remove, function, source, and version changes are visible,
a cases-only change is replay-neutral, an unused lift does not move aggregate identity, and every
lift-free fixture's fingerprint and generated `<aggregate>FoldFingerprint` literal is unchanged.
At the end of this milestone the complete source surface checks and scaffolds deterministically,
and unit/diff/replay tests pass.

### Milestone 3: prove the guarded machine and every safety boundary


Create the Language-6 conformance fixture around a `MaybeTime`-like consumer type and a Boolean
register that selects complementary siblings. Include at least these paths: create with the
target initial, mark dormant using `mapped(cmd.markedAt)`, clear by an automatic awakening, remain
dormant on the complement, explicitly awaken, and reopen. The first emitted event on every
lift-reading edge must recover `markedAt`. Keiki's gate requires the whole command schema to be
recovered from the head event regardless of which terms read it, and keiro-dsl `check` does not
enforce recoverability, so this requirement is proven by the generated harness's
`validateTransducer` row and the forward/replay equality row, not by `check`.

Scaffold the generated modules, fill only the create-once domain, binding, lift, lift-case, and
behavior-witness files (supply the opaque domain/codec and existing outer cases manually, as
explained above), and register the suite in Cabal and the baseline as
`candidate-primary` Language 6. Its `Main.hs` must assert exact register values, complementary
branch selection, unchanged Keiki guard verification, generated ownership, forward/encoded/full
replay agreement, fold-fingerprint composition, snapshot invalidation, and that no generated
event output term contains `K.TApp1`. Add a mutation driver with a guarded temporary directory
and trap-based restoration, following `keiro-dsl/test/mapped-surface-mutation-test.sh`. It must
turn red when the lift body contradicts cases, lift provenance is omitted from generated
identity, the command field read by the lift disappears from the head event (this fails through
Keiki's schema-wide recoverability gate and is a regression guard, not evidence about `TApp1`),
a generated guard or slot is bypassed, a projected argument is wrapped inside a lift or arithmetic,
a lift is moved into an event
output (rejected by this feature's own write-only placement policy), or a guard/write is
combined with `implementation hole`. Check a named diagnostic or failed assertion for every expected-red case, rather than accepting
any nonzero exit (a syntax error, missing solver, or unrelated compiler failure is not evidence).
Always rerun the green baseline after restoration. Add a `mapped-register-construction-proof`
recipe in `justfile`, include it in `verify`, and have it invoke the mutation driver. This makes
the release gate exercise the safety proof on later changes as well as on initial implementation.

Regenerate the conformance corpus. Accept only the new Language-6 suite and provenance
attributable to that input; preserve all pre-existing candidate suites and skeletons. The
Language-1-through-5 source fixtures, canonical goldens, and generated banners remain unchanged.

### Milestone 4: document, distill, and close the request


Update `docs/user/keiro-dsl-aggregates.md` and `docs/user/keiro-dsl-types-and-mappings.md`, `docs/user/mapped-consumer-adoption.md`,
`docs/corpus/keiro-dsl-corpus.md`, `keiro-dsl/CHANGELOG.md`, and the root `CHANGELOG.md` with the
candidate Language-6 syntax, generated/Hole ownership rule, purity/version obligation, finite
evidence limit, and rollout/replay consequences. Distill the implemented boundary into the ADRs
identified in Context and Orientation and
add matching OKF log entries. Keep every plan-local implementation detail here rather than turning
the ADRs into a
task transcript.

Review public `keiro-dsl` exports changed by added constructors and record fields, follow the
repository API-boundary checks, and document any required consumer source updates for the shared
PVP release. Confirm Language 6 is still candidate; if finalization or retirement work has landed,
reconcile the plan's language/corpus assumptions before proceeding. This plan prepares release
content but does not publish or perform the D/R cutoff.

Run the complete package and repository gates. Only after they pass, set IR-34 to implemented,
link this plan from the request, and add its improvement-request log event. Review this plan's
Decision Log, discoveries, and outcome before marking Progress complete; promote any newly
durable boundary into an existing ADR or a newly allocated ADR as required by the ADR workflow.


## Concrete Steps


Work from the repository root. All verification commands below run inside the Nix development
shell; the shell is required even when host tools happen to exist. Before relying on Keiki, repeat the dependency lookup and release
check because the Mori corpus may lag the authoritative registry:

```bash
cd /Users/shinzui/Keikaku/bokuno/keiro

mori registry search keiki
mori registry show shinzui/keiki --full
mori registry docs shinzui/keiki
curl -fsSL https://hackage.haskell.org/package/keiki/preferred.json
git ls-remote --tags https://github.com/shinzui/keiki.git 'refs/tags/v*'
```

Mori must resolve `mori://shinzui/keiki/packages/keiki`; the authoritative package index and tag
must still include 0.9.1.0. Read `Term`, `Update`, `evalTerm`, `termReadsInput`, and replay handling
from the exact source path returned by Mori. Compare that checkout to the release tag before
treating it as released source. Inspect `dist-newstyle/cache/plan.json` to verify the actual Cabal
selection is 0.9.1.0, not an unpublished local dependency. If the released API no longer has the behavior
described here, stop and revise this plan instead of guessing or adding a bound workaround.

Verify the solver, then run the retained feasibility probe in the same Nix environment:

```bash
nix develop -c z3 --version
nix develop -c cabal exec -- runghc -XOverloadedLabels docs/plans/evidence/267-mapped-register-feasibility.hs
```

Expected: eight `PASS` lines and exit 0. This probe directly constructs typed Keiki terms using
public APIs and a timestamp carrier; it does not exercise the future DSL parser or generated
code. It includes an identity projection under a lift that must produce `ProjectionOutsideGuard`.
An unavailable compiler, dependency, or z3 is a failed prerequisite, not passing evidence.

Run focused tests after each implementation slice:

```bash
nix develop -c cabal test keiro-dsl-test --test-options='--match "FrontendProfiles"'
nix develop -c cabal test keiro-dsl-test --test-options='--match "mapped register construction"'
nix develop -c cabal test keiro-dsl-test --test-options='--match "mapped types"'
nix develop -c cabal test keiro-dsl-test --test-options='--match "aggregate fold fingerprints"'
nix develop -c cabal test keiro-dsl-test --test-options='--match "replay impact"'
nix develop -c cabal test keiro-dsl-test --test-options='--match "conformance baseline"'
```

Require a nonzero example count for every focused command. Hspec `--match` is a substring
selector here: joining labels with `|` runs zero examples and must not be counted as a pass.
The new `mapped register construction` group exists only after implementation; prior to it,
run the full `cabal test keiro-dsl-test --test-show-details=direct` baseline.

The focused output must distinguish the released and candidate contracts:

```text
Language 5: bare initial keeps ordinary-root resolution (or the existing unknown-root error)
Language 5: mapped(...) fails with LanguageFeatureRequiresVersion
Language 6: mapped target initial checks and scaffolds
Language 6: declared Time -> MaybeTime lift checks and scaffolds
Language 6: predicate-valued lift child is rejected at check time
Language 6: mapped/nominal projection beneath lift or arithmetic is rejected at check time
Language 6: bare initial beside a register named initial is diagnosed
Language 6: invalid lift function/cases symbols fail at their workspace member location
valid lift removal/source replacement: replay-impact succeeds and selects the changed aggregate
unused lift/cases-only edit: replay-impact remains neutral
fresh opaque lift skeleton: correct signatures/imports and repeat-scaffold preservation
mixed implementation hole plus guard/write: AggregateTransitionOwnershipConflict
pre-lift mapping ledger still decodes
lift-free fold surfaces are byte-identical
```

Generate the new candidate fixture in place, then fill only create-once files and check that a
second scaffold run does not overwrite them:

```bash
nix develop -c cabal run -v0 keiro-dsl -- check keiro-dsl/test/fixtures/mapped-register-construction.keiro
nix develop -c cabal run -v0 keiro-dsl -- scaffold \
  keiro-dsl/test/fixtures/mapped-register-construction.keiro \
  --out keiro-dsl/test/conformance-mapped-register-construction
nix develop -c cabal test keiro-dsl-conformance-mapped-register-construction --test-show-details=direct
nix develop -c cabal run -v0 keiro-dsl -- scaffold \
  keiro-dsl/test/fixtures/mapped-register-construction.keiro \
  --out keiro-dsl/test/conformance-mapped-register-construction
git diff --check
```

The conformance executable should print named passing assertions comparable to:

```text
PASS  generated guarded initial write selects no timestamp
PASS  generated mapped lift writes the command timestamp
PASS  complementary guard verification remains disjoint
PASS  forward, encoded replay, and full replay agree
PASS  lift version participates in fold and snapshot identity
```

Run the mutation proof and confirm it restores every touched file:

```bash
nix develop -c just mapped-register-construction-proof
git diff --check
```

Regenerate and validate candidate corpus ownership:

```bash
nix develop -c just corpus-regen
nix develop -c cabal test keiro-dsl-test --test-options='--match "conformance baseline"'
nix develop -c cabal test keiro-dsl-conformance-mapped-register-construction --test-show-details=direct
```

Inspect the diff. Existing Language-1-through-5 fixtures and generated modules may not change.
No broad corpus or skeleton migration is permitted. If a pre-existing suite changes, fix the
accidental coupling before continuing.

Run formatting, package, and OKF gates. `just verify` additionally requires the repository's
configured PostgreSQL/process-compose environment; it is an implementation integration gate,
not part of the plan-only validation completed below. Use an isolated verification database.


```bash
nix develop -c cabal build all --enable-tests --enable-benchmarks
nix develop -c cabal test keiro-dsl:tests
nix fmt -- --ci
git diff --check
nix develop -c okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce
nix develop -c mori improvement-requests validate --path /Users/shinzui/Keikaku/bokuno/keiro
nix develop -c okf validate docs/improvement-requests --strict \
  --profile mori/improvement-requests-profile.dhall \
  --profile-enforce --log-enforce
JITSUREI_DATABASE=jitsurei_plan267_verify nix develop -c just verify
```

After every ADR timestamp change, add the matching reserved-bundle log event with `okf log add`
before strict validation. After all gates pass, close IR-34 and validate it again:

```bash
nix develop -c okf log add docs/improvement-requests IR-34 \
  --kind Implemented \
  --message "Implement IR-34 through ExecPlan 267 with candidate Language-6 target initial and versioned mapped-lift writes under generated ownership."
nix develop -c mori improvement-requests validate --path /Users/shinzui/Keikaku/bokuno/keiro
nix develop -c okf validate docs/improvement-requests --strict \
  --profile mori/improvement-requests-profile.dhall \
  --profile-enforce --log-enforce
git status --short
```

Every implementation commit must use a Conventional Commit subject and these trailers:

```text
ExecPlan: docs/plans/267-add-safe-mapped-register-construction-to-declared-transitions.md
Intention: intention_01m0kvc9ghefb8gas2m3hcyx1x
```


## Validation and Acceptance


Acceptance requires all of the following observable behavior, not merely a successful build:

- The language registry reports Language 5 as stable and published and Language 6 as the sole
  candidate. Every released Language-1-through-5 fixture, diagnostic, canonical golden, and
  generated banner stays byte-identical. Under Language 5, bare `initial` retains its released
  ordinary-name behavior and `mapped(...)` fails at the feature marker with
  `LanguageFeatureRequiresVersion`; under Language 6, both new write forms parse and round-trip.
- `write dormantSince := initial` succeeds only when `dormantSince` is a mapped register whose
  checked declaration supplies an initial symbol. The generated assignment is equivalent to
  `B.slot @"dormantSince" =: K.opaqueLit Bindings.noTime`, remains inside the ordinary generated
  transition, and contains no `EdgeBuilder` Hole. Consumer-nominal, direct, generated-nominal,
  and initial-less mapped targets receive stable located diagnostics. When the aggregate declares
  a register, or the command a field, named `initial`, a bare `initial` write is diagnosed rather
  than reinterpreted; `reg.initial`/`cmd.initial` keep their Language-5 meaning.
- A declared `write-lift from Time` accepts `mapped(cmd.markedAt)` only when the source expression
  checks as exactly `Time`, contains neither predicates nor mapped/nominal projections at any depth,
  and the target is the mapped declaration
  that owns the lift. Missing, duplicate, partial, invalid-symbol, unsupported-source,
  wrong-source, wrong-target, predicate-child, projected-child (including arithmetic-wrapped
  projections), and unversioned declarations fail at their
  declaration or use site with stable located diagnostics; none reaches the scaffolder's
  `error` path. Existing same-typed whole mapped-value copies continue to check through their old
  path.
- `Keiro.Dsl.Scaffold` and `Keiro.Dsl.FoldFingerprint` carry `-Werror=incomplete-patterns`, and
  no `_` fallback over `TypedScalarNode` or `Expr` silently absorbs the new constructors.
- The generated term for the valid lift is equivalent to
  `K.TApp1 Bindings.atTime <rendered-command-term>` inside the generated `B.slot` update. The
  generated source still declares the guard, event vector, mode, target, and every update.
  Combining any declared guard or write with `implementation hole` still fails with
  `AggregateTransitionOwnershipConflict`.
- Structural conformance imports and executes the declared `NonEmpty (Text, UTCTime, MaybeTime)`
  cases, rejects blank or duplicate labels, and fails when `atTime source /= expected`. Missing
  consumer files receive correctly typed create-once stubs; a second scaffold run preserves the
  user's implementations. These finite cases are evidence, not a claim that arbitrary Haskell
  purity or totality has been proved. Both structural and opaque declarations have typed lift
  obligations and fresh create-once skeleton tests; new obligations in existing modules are
  reported without rewriting those modules. Malformed nonempty function/cases names fail the
  lexical checker, including exact member attribution in composed workspaces.
- The compiled fixture exercises complementary guarded siblings and observes exact register
  values after initial, lifted, clearing, dormant-complement, explicit-awakening, and reopen
  paths. Keiki sibling verification succeeds. Forward execution, encoded-event replay, and full
  replay reach the same vertex and complete register file.
- Removing the lift-read command field's recovery from the first event makes the generated
  conformance harness fail through Keiki's `validateTransducer` row, demonstrating that the lift
  cannot smuggle a hidden replay dependency past Keiki. This is conformance-time evidence;
  `keiro-dsl check` is not claimed to detect it. No generated event output term contains
  `K.TApp1`.
- A used lift's target mapped name, direct source type, qualified function, and version change
  transition fold identity, aggregate fingerprint, semantic diff, replay impact, and snapshot
  admission. Changing only its cases symbol reports `MappedWriteLiftFixturesChanged` and is
  replay-neutral. Removing a lift while changing its write to `initial`, or changing source type
  together with its child expression, yields a successful diff/replay-impact report for two valid
  services. Actual invalid services still fail; no old write is resolved against new declarations.
  Construction-aware fold changes conservatively select all old event types and snapshot streams
  in that aggregate. Lift-free aggregates retain their existing replay-impact reports.
  Adding or changing an unused declaration lift may request a consumer rebuild
  but does not change an unrelated aggregate fingerprint. Every lift-free fixture's fold surface,
  `fold-identity-baseline.golden`, and generated `<aggregate>FoldFingerprint` literal remain
  byte-identical.
- The mapping ledger records the optional lift with `.:?` decoding and `schema` 1, and a test
  decodes a checked-in ledger written before the field existed. Add/remove/source/function/
  version changes report `MappedWriteLiftChanged`; cases-symbol drift reports the evidence-only
  code. Both codes have a consumer-build advisory and conformance remedy; lift-only edits do not
  claim private/public wire, queue, or read-model incompatibility. Actual aggregate fold changes
  separately receive the existing fold advisory. Function and cases modules are attributed to the
  mapped declaration's consumer package.
- `keiro-dsl-conformance-mapped-register-construction`, its restoring mutation test, the focused
  tests in Concrete Steps, `cabal test keiro-dsl:tests`, `cabal build all`, the corpus policy,
  formatting, strict ADR and improvement-request validation, and `just verify` all pass inside
  Nix. `just verify` includes the new mutation recipe, whose negative checks require the expected
  diagnostic/assertion rather than an arbitrary failing exit. IR-34
  remains accepted until this evidence exists and becomes implemented only in the final verified
  change.

This acceptance also closes the operator-error question: no Rei code must change to pass the new
suite. The implementation is justified by a newly observable fixture that truly reads and
snapshots the mapped register. The audited Rei aggregate remains valid because its removed
register was neither read by its Keiki machine nor used as a snapshot seed, while its application
state and projection derive the timestamp from stored events.


## Idempotence and Recovery


Parser, checker, pretty-printer, fingerprint, and test commands are read-only or deterministic and
can be rerun after any edit. Scaffolding is also repeatable: generated-owned files may be
regenerated, but consumer-owned bindings, lift implementations, case tables, and witnesses are
create-once obligations and must not be overwritten. Verify this explicitly with the second
scaffold invocation in Concrete Steps before accepting the feature.

The mutation driver must copy each file it changes into a directory created with `mktemp -d`,
install a trap before its first mutation, and restore the originals on success, failure, or
interrupt. It must finish by rerunning the green conformance test. If interrupted before the
trap is installed, inspect `git status --short` and restore only files named by the driver from
its temporary copies; never reset the worktree because unrelated user changes may be present.

There is no database migration. A service whose snapshot discriminator no longer matches must
discard the incompatible snapshot. Before adoption, verify full replay against retained history
and compare complete semantic observations under the old and new lifts; a version bump cannot
authorize a changed historical interpretation. Preserve a compatible historical path if needed. Do
not rewrite events or weaken snapshot admission to recover from a changed lift version.

`just corpus-regen` is deterministic, but the corpus workflow may require a clean committed
baseline. Preserve unrelated work, including pre-existing plans, and commit or otherwise isolate
only this plan's implementation before retrying. If regeneration changes a published
Language-1-through-5 artifact, do not accept the bulk diff; locate and fix the accidental
current-language pointer, revert only the generated files owned by this work, and regenerate.

Stop and revise the plan before implementation continues if the design requires a new Keiki API,
a new global runtime profile or rollback to profile 4, a relaxed `EdgeBuilder` ownership boundary,
more than one lift per
target, a mapped/container/nominal lift source, or a change to released canonical bytes. Those
are larger compatibility decisions, not recovery tactics for this plan.


## Interfaces and Dependencies


Before release, account for changed public AST, checked-declaration, diagnostic, and obligation
constructors under the existing PVP policy and API-boundary rules. Syntax remains candidate-only
until the separate Language 6 publication decision. No new package dependency is required. `keiro-dsl` continues to use the released
`mori://shinzui/keiki/packages/keiki` 0.9.1.0 through its existing `keiki >=0.9 && <0.10` bound.
The implementation relies only on Keiki's public typed term/update surface: `K.opaqueLit` (or its
exported `TOpaqueLit` constructor), `K.TApp1`, and `B.slot ... =:`. Confirm the exact exported
names from the Mori-resolved 0.9.1.0 source rather than importing internal modules or guessing.

In `keiro-dsl/src/Keiro/Dsl/Grammar.hs`, add a located optional declaration and two write-only raw
expression constructors equivalent to:

```haskell
data MappedWriteLiftDecl = MappedWriteLiftDecl
  { mappedWriteLiftLoc :: !Loc
  , mappedWriteLiftSource :: !TypeExpr
  , mappedWriteLiftFunction :: !Text
  , mappedWriteLiftVersion :: !Text
  , mappedWriteLiftFixtures :: !Text
  }

data Expr
  = -- existing constructors
  | EWriteInitial !Loc
  | EWriteMapped !Loc !Expr
```

`MappedDecl` gains `Maybe MappedWriteLiftDecl`. In
`keiro-dsl/src/Keiro/Dsl/Parser/Expression.hs`, export `pWriteExpr` alongside `pExpr`;
`keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs` uses it only after `write <register> :=`.
`keiro-dsl/src/Keiro/Dsl/Parser/Mapped.hs` parses at most one complete `write-lift` block.
`keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs` and
`keiro-dsl/src/Keiro/Dsl/CanonicalEncoding.hs` render the new constructors without changing old
constructor encodings.

In `keiro-dsl/src/Keiro/Dsl/TypeGraph.hs`, introduce non-empty validated identity types
equivalent to:

```haskell
data LiftSource = LiftText | LiftInt | LiftInteger | LiftBool | LiftNatural | LiftTime
  deriving stock (Eq, Ord, Show)

newtype LiftVersion = LiftVersion { unLiftVersion :: Text }

data MappedWriteLift = MappedWriteLift
  { mappedWriteLiftSourceType :: !LiftSource
  , mappedWriteLiftFunctionName :: !QualifiedValueName
  , mappedWriteLiftVersionValue :: !LiftVersion
  , mappedWriteLiftCasesName :: !QualifiedValueName
  , mappedWriteLiftLocation :: !Loc
  }
```

`LiftSource` lives in `TypeGraph.hs` without importing `AggregateType.hs`. In `Expression.hs`,
convert it exhaustively to `AggregateText`, `AggregateInt`, `AggregateInteger`, `AggregateBool`,
`AggregateNatural`, or `AggregateTime` for exact comparison. Normalize `UTCTime` to `LiftTime`
through the existing alias policy; do not allow arbitrary `TypeExpr` values in checked lifts.
Use the existing `Name` for mapped identity below (not a nonexistent `MappedKey`).

Both checked `StructuralDecl` and `OpaqueDecl` carry `Maybe MappedWriteLift`. The checker admits
only direct scalar sources represented by the existing checked equivalents of `Text`, `Int`,
`Integer`, `Bool`, `Natural`, and `Time`; it does not unwrap containers, nominal types, or mapped
types. `keiro-dsl/src/Keiro/Dsl/AggregateType.hs` remains the authority for resolving the mapped
target and its `InitialMapped` symbol.

In `keiro-dsl/src/Keiro/Dsl/Expression.hs`, extend the typed expression representation with nodes
equivalent to:

```haskell
data TypedScalarNode
  = -- existing constructors
  | TypedMappedInitial !Name !QualifiedValueName
  | TypedMappedLift !Name !MappedWriteLift !TypedScalarExpr
```

`resolveWriteExpr` supplies the target context. `TypedMappedInitial` has the target mapped type;
`TypedMappedLift` has that same result type and contains a child whose checked type exactly equals
the aggregate type converted from
`mappedWriteLiftSourceType` and whose complete child tree is rejected if it contains any predicate
node or `TypedProject`. General
`resolveScalarExpr` remains target-independent and never produces these nodes. `exprNames` and
the `GuardAtomOutOfScope` scope rule, which already cover write right-hand sides, treat
`EWriteInitial` as naming nothing and recurse into `EWriteMapped`. `typedExpressionChildren`
returns the lift child so every recursive walker sees the command read beneath it.

`keiro-dsl/src/Keiro/Dsl/Scaffold.hs` renders those nodes as `K.opaqueLit initialValue` and
`K.TApp1 liftFunction sourceTerm`, respectively, within the existing generated `B.slot`
assignment. All expression folds, input-read collectors, import-occurrence planners, and
qualification logic must become exhaustive. The DSL scalar `Time` lowers to Haskell `UTCTime` from
`Data.Time`.
The consumer binding contract generated through
`keiro-dsl/src/Keiro/Dsl/ExplainBindings.hs` and checked in
`keiro-dsl/src/Keiro/Dsl/StructuralConformance.hs` is equivalent to:

```haskell
noTime :: MaybeTime
atTime :: UTCTime -> MaybeTime
atTimeCases :: NonEmpty (Text, UTCTime, MaybeTime)
```

`keiro-dsl/src/Keiro/Dsl/MappedConsumer.hs` adds an optional backward-compatible ledger value
equivalent to `WriteLiftIdentity { sourceType, function, version, fixtures }` and
`keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs` reports its drift. The JSON decoder reads the field with
`.:?` so an absent key is `Nothing` (the surrounding fields keep their strict `.:`); the encoder
writes the field only when a lift exists; the per-row `schema` remains 1.

User guidance must state the runtime consequence of the purity/totality contract: Keiki forces
each written slot to weak head normal form and re-runs updates forward during replay, so a lift
that throws fails replay of stored history, not only the live command, and a lift whose body
changes without a version change silently changes replayed register values with no detection
available from Keiki.

`keiro-dsl/src/Keiro/Dsl/FoldFingerprint.hs` receives a used-lift provenance segment containing
the target mapped key, resolved direct source type, qualified function, and lift version.
`keiro-dsl/src/Keiro/Dsl/MappedDiff.hs`, `keiro-dsl/src/Keiro/Dsl/Diff.hs`, and
`keiro-dsl/src/Keiro/Dsl/ReplayImpact.hs` handle evolution as described in Acceptance: mapped
metadata codes are build advisories, ordinary aggregate fold comparison detects used changes,
and replay resolves the two real service versions independently for aggregates containing the
new construction forms. Keep the existing hybrid algorithm only for aggregates using neither
form; no hybrid may attempt typed lift resolution. No new
Keiki type, `EdgeBuilder` callback, public `keiro-core` API, or external service is part of this
plan.


## Refresh Validation Evidence (2026-09-21)


Validated against Keiro `0d7cea6c` before edits. No DSL implementation or Keiki source was changed.
The original plan had no recorded author or reviews. The current revision and assessment are
recorded by the provenance script, without inventing historical authorship.

Hackage `https://hackage.haskell.org/package/keiki/preferred.json` returned 0.9.1.0 as newest;
upstream tags confirm the release commit recorded above. The Mori checkout's source and Cabal
file match that tag. `dist-newstyle/cache/plan.json` selected `keiki` 0.9.1.0 with global package
style. The retained feasibility probe passed all eight assertions, including the negative
projected-update case under unchanged default validation.

```text
FrontendProfiles: 9 examples, 0 failures
Full keiro-dsl-test: 791 examples, 0 failures
Feasibility probe: 8 PASS, exit 0
keiro-dsl-conformance-structural: PASS
keiro-dsl-conformance-snapshot: PASS
Strict ADR validation: OK: 47 concepts
Strict local improvement-request profile: OK: 47 concepts
```

The existing structural and snapshot suites were also compiled and executed with
`cabal test keiro-dsl-conformance-structural keiro-dsl-conformance-snapshot --test-show-details=direct`.
They are baseline evidence, not tests of the future lift syntax.

The full test run includes the existing mapped-type, fold-fingerprint, replay-impact, and
conformance-baseline groups. An earlier combined `--match` expression selected zero examples;
that run is excluded from evidence and was replaced with the complete suite. The prospective
DSL fixture, mutation driver, generated encoded replay, and snapshot/lift identity tests do not
exist yet and are explicitly not claimed as passing. Repository-wide `just verify`, regeneration,
and deployment/adoption checks remain future implementation gates.

Revision note (2026-09-21): refreshed all candidate-language and corpus assumptions; added a
released-dependency feasibility milestone and reproducible probe; excluded recursive projection
arguments instead of weakening Keiki; removed the proposed module cycle; accounted for refined
mapped declarations; made new lift identity framing explicit; and preserved retained-history
gates. The feature remains unimplemented and IR-34 remains accepted.


## Review Validation Evidence (2026-10-14)


Reviewed Keiro `65702725`, with a clean worktree before the review. Hackage's preferred-version
endpoint still reports Keiki 0.9.1.0 as latest; upstream tag `v0.9.1.0` still peels to
`15bc83b1eb38d78488862f24bb1d873aa32a919a`. Cabal's plan selects the Hackage repository tarball
for 0.9.1.0. The Mori checkout has since changed `keiki.cabal` and added SCXML rendering, so do
not repeat the September claim that the whole checkout matches the release. Its `Core.hs`,
`Symbolic.hs`, and `Shape.hs` are unchanged from that tag. The reviewed term, validation, and
replay APIs therefore still match released source.

```text
nix develop -c z3 --version: Z3 4.16.0
nix develop -c cabal exec -- runghc -XOverloadedLabels docs/plans/evidence/267-mapped-register-feasibility.hs:
8 PASS, exit 0
nix develop -c cabal test keiro-dsl-test --test-show-details=direct:
814 examples, 0 failures; PASS (240.9 seconds test execution)
```

This review does not claim that future DSL syntax, generated lift modules, mutation driver, or
release gates already pass. IR-34 remains accepted. No dependency or runtime code was changed.

Revision note (2026-10-14): corrected hybrid replay comparison for valid lift contract evolution;
made mapped diff classification explicitly build-only with independent used-fold impact; added
opaque obligation/render/import and lexical/workspace validation instructions; required a named,
recurring mutation gate; moved prospective verification into Nix; and reconciled release
sequencing with ADR 49. The core scope and the eight-check feasibility result remain unchanged.

Revision note (2026-10-14 implementation): implement the candidate parser/checker/lowering, lift obligations and persisted provenance, used-lift fold framing, build advisories, and own-revision replay branch; add the compiled lifecycle proof. Mutation, expanded regression, corpus, documentation, and all repository recipe gates now pass. Record generated migration inventories and final evidence; retain the explicit native Mori metadata reconciliation and IR closure item.

Revision note (2026-10-14 final verification): complete all implementation and repository verification recipes, regenerate required public-field inventories, distill durable behavior into ADRs and user guidance, and retain IR-34 as accepted solely pending the native Mori metadata gate in unrelated requests.
