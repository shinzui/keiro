---
id: 352
slug: plan-transducer-imports-for-write-expression-root-types-to-fix-bug-16
title: "Plan transducer imports for write-expression root types to fix BUG-16"
kind: exec-plan
created_at: 2026-12-02T21:40:29Z
intention: "intention_01m8wb71pve2xvegj2sqyskym6"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-02T21:40:29Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-03T02:10:14Z
      mode: "implement"
      note: "Milestone 2 replaced by a validation refusal after Keiki reported ProjectionOutsideGuard for projected writes"
---

# Plan transducer imports for write-expression root types to fix BUG-16

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A Keiro DSL author can give a register a consumer-owned type, called a *mapped* type,
and read one field of it with a projection such as `reg.acceptedLevelHigh.value`.
Today, using such a projection inside a `write` expression makes
`keiro-dsl check` die with an uncaught Haskell `error` instead of printing `OK` or a
located diagnostic. This is BUG-16
([report](../bug-reports/16-check-crashes-on-a-mapped-register-projection-in-a-write-expression.md)),
met by Keiei (`mori://shinzui/keiei`) and reproduced on master. The same projection in
a `guard` works, so the source is supported and the crash is a generator defect.

After this plan, `check` refuses that source with a located error,
`AggregateExpressionWriteProjectionUnsupported`, at the projection, and exits
non-zero without crashing. The original aim was to make the source pass. That changed
during implementation: Keiki, the state-machine library Keiro generates against,
supports field projections in guards only and refuses one in a write, so a source that
passed `check` would have failed later. See the revision note at the end of this
document and the Decision Log. You can see the result by running the reproduction in
Concrete Steps: it crashes before the change and prints the located error after it.


## Progress

- [x] Milestone 1 (2026-12-02): reduced fixture
  `keiro-dsl/test/fixtures/mapped-write-projection.keiro` reproduces the crash, and the
  probe matrix is recorded in Surprises & Discoveries. The planning regression failed on
  master with `validated aggregate Haskell reference failed: MissingHaskellReference`.
- [x] Milestone 2, revised (2026-12-02): `check` refuses a projected field in a write
  expression at the projection. The example "refuses a projected field in a write
  expression at the projection (BUG-16)" in `keiro-dsl/test/Main.hs` passes for four
  refused and three admitted shapes; the reduced fixture and the Keiei reproduction
  both print the located error. Gate evidence is recorded in Outcomes & Retrospective.
- [x] Milestone 3 (2026-12-02): BUG-16 is `fixed` with `fixedVersion: unreleased`; the
  changelog and `docs/user/keiro-dsl-aggregates.md` state the rule.


## Surprises & Discoveries

- Keiki supports field projections in guards only. Planning the import (the original
  Milestone 2) was implemented first and exercised in a temporary compiled suite. All
  of its value and replay assertions passed, and the generated harness failed on
  "validateTransducer is empty" with:

  ```text
  ProjectionOutsideGuard {tvwEdge = EdgeRef {edgeSource = GaugeOpen, edgeIndex = 1}, tvwProjectionPath = "limits./ceiling", ..., tvwProjectionLocation = "update", tvwDetail = "projection limits./ceiling appears in an edge update; field projections are supported only in guards"}
  ```

  Keiki's `src/Keiki/Core.hs` documents the constructor: "Projections are a guard-only
  structural feature; raw evaluation remains total, but default validation rejects this
  placement." The import change and the suite were removed.

- The crash hid a second, quieter failure. When a guard in the same aggregate names the
  projected type, the import is planned, so on master `check` and `scaffold` both
  succeed for a projection in a write and the generated aggregate then fails Keiki
  validation. The refusal covers this case too; the regression has a row for it.

- Probe matrix on master, each as the only use of the mapped type: register-rooted
  projection in a write crashed; command-rooted projection in a write crashed;
  projection under arithmetic crashed; a whole mapped command field written to a
  register passed (it renders as a field copy and names no type); a whole mapped
  register copied to another register passed. Domain outcome reasons are not affected:
  the `EventStream` module that renders them already collects owner types from every
  outcome expression (`outcomeImportTypes`), and they are evaluated with `K.evalTerm`
  outside any edge, so Keiki's restriction does not apply to them.

- `docs/user/keiro-dsl-aggregates.md` said outcome reasons use "the same typed scalar
  expression scope as guards and writes", listing projections. That sentence was wrong
  for writes and is corrected.

- The crash does not need arithmetic or `mapped(...)` construction. Owner isolation on
  2026-12-02 (see the evidence file) shows a mapped register alone passes, the
  projection in a guard passes, and the bare write `write gapSize :=
  reg.acceptedLevelHigh.value` crashes. The trigger is a register-rooted projection in
  a write expression whose owner type is not otherwise imported by the transducer.

- The missing reference names `GoalRevision` because the reproduction reuses Keiei's
  existing one-field mapped record of that name. The report asked why a type from
  another aggregate was requested; it is simply the type the edited register was bound
  to.


## Decision Log

- Decision (2026-12-02, supersedes the first and second decisions below): refuse a
  projected field in a write expression in validation, with the new error
  `AggregateExpressionWriteProjectionUnsupported`, and do not change the import plan.
  Rationale: With the import planned, a compiled suite showed the generated transducer
  computes the right values and replays, but Keiki's default validation reports
  `ProjectionOutsideGuard` for each such write ("field projections are supported only
  in guards"). Every generated harness asserts that validation is empty and
  `validateEventStreamWith` fails validated construction on any warning, so accepting
  the source would move the failure later, which is the gap IR-68 describes. This plan
  foresaw the branch in its third decision. It is an error, not a warning, like the
  existing `AggregateExpressionMappedLiftProjectionUnsupported` for the same
  restriction inside `mapped(...)`. The refusal applies at every language version that
  resolves projections, because the Keiki restriction does not depend on the DSL
  language.
  Date: 2026-12-02

- Decision: Fix the import plan so the source is accepted; do not reject the projection
  in validation.
  Rationale: `docs/user/keiro-dsl-aggregates.md` documents mapped registers and
  projections, the guard path already supports the same projection, and the renderer
  already emits correct code for the write path once the import exists. Rejecting it
  would remove a documented capability to hide a planning omission.
  Date: 2026-12-02

- Decision: Collect import types for writes and outcomes with a function that mirrors
  what the write renderer names, not by reusing the guard collector on every
  expression.
  Rationale: The renderer writes a bare register root as `B.reg @"name"` with no type,
  so the guard collector would add imports the module never uses for write
  expressions. Generated modules must compile without unused-import warnings.
  Date: 2026-12-02

- Decision: Keep the `error` call in `renderDomainType`, and do not convert it to a
  diagnostic.
  Rationale: The report suggests replacing it with a diagnostic. After the fix a
  failed lookup there is a generator defect, not an author mistake, and there is no
  source location that would help the author. The protection against recurrence is a
  test that plans imports for every expression shape (Milestone 1), not a softer
  failure. Revisit only if Milestone 1 finds a shape that is truly unsupported; that
  shape must then be refused by validation with a located diagnostic.
  Date: 2026-12-02


## Outcomes & Retrospective

Completed on 2026-12-02, with a different result from the one the plan set out for.
`check` no longer crashes on a projected field in a write expression; it refuses the
source with `AggregateExpressionWriteProjectionUnsupported` at the projection. The
source is not supported by Keiki, so Keiei's workaround of keeping the value on a
primitive register is the supported form.

Guarantees, with evidence. No generated code changed: `Scaffold.hs` is untouched and
`just conformance-corpus-policy` regenerated nothing. No accepted source changed
meaning. `check` accepts strictly less: all 63 `keiro-dsl` suites pass, so no existing
fixture or conformance specification used a projection in a write, and `jitsurei-verify`
passes. Projections in guards and outcome reasons are unchanged; the regression admits
a guard-only projection and the existing guard and outcome suites pass.

`nix develop -c just verify` ran every recipe up to `conformance-corpus-policy` successfully
and stopped there only because that recipe requires corpus paths to be committed and
the BUG-16 fixture was still untracked. After the commit, the recipes from
`conformance-corpus-policy` to the end of `_verify`, and `cabal test
keiro-migrations-test`, were run directly and passed. The gate was not re-run from the
start after the commit.

Lessons. A crash in a planner that follows validation can mean validation accepted
something the runtime library refuses, not that the planner forgot something; compile
and run the generated code against Keiki before choosing which side to fix. This is
the same class of gap as IR-68: `check` passing a source whose generated aggregate
Keiki's default validation refuses. A new fixture under `keiro-dsl/test/fixtures` must
be listed in the source-language inventory example in `keiro-dsl/test/Main.hs` and
committed before `just verify` can pass its corpus policy.


## Context and Orientation

`keiro-dsl` is the package in `keiro-dsl/` that parses `.keiro` service
specifications, validates them (`check`) and generates Haskell (`scaffold`). `check`
also runs the pure planning half of `scaffold`, so a planning failure surfaces in
`check`. The generator is `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`.

Terms used below. An *aggregate* is a state machine with *registers* (named state
values), commands, events and *transitions*. A transition may have a `guard`
expression and `write register := expression` lines. A *mapped structural record* is a
DSL declaration that binds a record shape to a Haskell type owned by the consuming
service, for example `mapped structural record GoalRevision { haskell package=keiei-core
module=Keiei.Register type=GoalRevision ... }`. A *projection* reads one field of such
a value, written `reg.name.field` or `cmd.name.field`. The *transducer* is the
generated module `<Prefix>.Generated.Transducer` that holds the aggregate's state
machine as a Keiki value; Keiki (`mori://shinzui/keiki`) is the state-machine library
Keiro generates against. An *import plan* (`HaskellImportPlan`, module
`keiro-dsl/src/Keiro/Dsl/HaskellImport.hs`) is the set of Haskell names a generated
module may reference; the renderer asks it how to spell each name and the lookup fails
if the name was never planned.

In `Scaffold.hs`, expressions are resolved to `TypedScalarExpr` trees. A
`ScalarRootProvenance` is either `ScalarRegisterRoot name ownerType` or
`ScalarCommandRoot name ownerType`. The transducer's plan is built where the module is
rendered:

```haskell
expressionImportTypes =
  nub
    ( concatMap typedExpressionImportTypes (generatedTransitionGuards resolvedTransitions)
        <> concatMap typedExpressionLiteralTypes resolvedExpressions
    )
importPlan = transducerImportPlan aggregate expressionImportTypes consumerLiteralNominals (concatMap typedWriteValueReferences resolvedExpressions)
```

`typedExpressionImportTypes` returns the owner type of every root and projection, but
it is applied to guards only. For all expressions, which include writes, only literal
types and the functions named by `mapped(...)` and `initial` are collected. The write
renderer, however, names owner types. `renderOutcomeKeikiTerm` handles write and
outcome terms:

```haskell
TypedRoot (ScalarRegisterRoot registerName _) -> renderedAtom ("B.reg @" <> tshow registerName)
TypedRoot (ScalarCommandRoot name ownerType) -> ... <> renderDomainType importPlan aggregate ownerType <> ")"
TypedProject provenance projection ->
  renderedAtom (renderStructuralProjectionTerm importPlan aggregate transition provenance projection)
```

and `renderStructuralProjectionTerm` and `renderNominalProjectionTerm` both end in
`renderDomainType importPlan aggregate ownerType`. `renderDomainType` treats a failed
lookup as impossible:

```haskell
renderDomainType importPlan aggregate resolvedType =
  either
    (error . ("validated aggregate Haskell reference failed: " <>) . show)
    id
    (renderAggregateHaskellSource importPlan (aggregateConsumerHaskellSource ((.symbols) aggregate) resolvedType))
```

So a write expression that projects from a register of a consumer-owned type renders
that type's name without the plan containing it. The lookup fails unless a guard
happens to mention the same type. The functions `renderOutcomePredicate` and
`renderOutcomeComparisonTerm` in the same file render the expressions of domain
outcomes (typed `rejected` and `no-op` results) through the same term renderer, so
they may be affected in the same way; Milestone 1 establishes that.

The owner reproduction and isolation are in
[docs/bug-reports/evidence/BUG-16-master-write-projection-import-crash.txt](../bug-reports/evidence/BUG-16-master-write-projection-import-crash.txt).

Existing tests that matter: `keiro-dsl/test/Main.hs` holds the `keiro-dsl-test` unit
suite. `keiro-dsl/test/fixtures/mapped-register-construction.keiro` with the compiled
suite `keiro-dsl-conformance-mapped-register-construction`
(`keiro-dsl/test/conformance-mapped-register-construction/`) and the mutation script
`keiro-dsl/test/mapped-register-construction-mutation-test.sh` prove mapped register
writes end to end. Generated conformance sources are checked in and regenerated with
`just corpus-regen`; `just conformance-corpus-policy` fails when they are stale.

No ADR decides import planning for write expressions. ADR-12
([docs/adr/0012-structural-consumer-mappings-use-one-schema-authority-and-total-bindings.md](../adr/0012-structural-consumer-mappings-use-one-schema-authority-and-total-bindings.md))
governs mapped structural types and is not changed by this plan.

Repository rules that apply: run every build and test through the Nix development
shell from the repository root (`nix develop -c ...`), as `AGENTS.md` requires.


## Plan of Work

### Milestone 1: reduced reproduction and probe matrix

`keiro-dsl/test/fixtures/mapped-write-projection.keiro` is the smallest specification
that crashed: one aggregate, one mapped structural record `Limits`, a register of that
type, and a transition whose write is `write ceiling := reg.limits.ceiling`. The
neighbouring shapes were probed with the built executable and are listed in Surprises &
Discoveries.

### Milestone 2 (revised): refuse the projection in validation

Write expressions are resolved by `resolveWriteExpr` in
`keiro-dsl/src/Keiro/Dsl/Expression.hs`. Its ordinary path now passes the resolved
term to `validateWriteTerm`, which walks arithmetic and fails at the first
`TypedProject` node with the expression code `ScalarWriteProjectionUnsupported`, at
that node's source location. `keiro-dsl/src/Keiro/Dsl/Validate.hs` maps it to the
public error `AggregateExpressionWriteProjectionUnsupported`. The `mapped(...)` path
already refused projections through `validateLiftChild` and is unchanged. Because any
validation error stops scaffold planning, the renderer is never asked for the unplanned
type, so `renderDomainType` and the import plan in `Scaffold.hs` are unchanged.

The regression is the example "refuses a projected field in a write expression at the
projection (BUG-16)" in `keiro-dsl/test/Main.hs`. It derives variants from the fixture
by replacing the write line. Refused: a register-rooted projection, a command-rooted
projection, a projection under arithmetic, and a projection whose owner type a guard
also names. Admitted, with the transducer text forced so planning is exercised: a whole
mapped command field, direct scalar roots, and a projection in the guard only. It also
asserts the diagnostic is an error on line 29 of the fixture.

### Milestone 3: records

`keiro-dsl/CHANGELOG.md` lists the fix and, under Breaking Changes, the new refusal and
the two new constructors. `docs/user/keiro-dsl-aggregates.md` states that write
expressions cannot read a projected field and corrects the sentence that said they
could. BUG-16 is `fixed`. No ADR was added: the rule restates a Keiki restriction at
the boundary ADR-4 already assigns to `check`.


## Concrete Steps

All commands run from the repository root.

```bash
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal run -v0 exe:keiro-dsl -- check keiro-dsl/test/fixtures/mapped-write-projection.keiro --min-language 6
```

Before the change:

```text
keiro-dsl: Uncaught exception ghc-internal:GHC.Internal.Exception.ErrorCall:

validated aggregate Haskell reference failed: MissingHaskellReference "Generated.MappedWriteProjection.Gauge.Transducer" (HaskellReference {moduleName = "Conformance.MappedWriteProjection.Domain", name = "Limits", namespace = TypeNamespace, qualification = PreferUnqualified})
```

After the change, with a non-zero exit:

```text
keiro-dsl/test/fixtures/mapped-write-projection.keiro:29: error[AggregateExpressionWriteProjectionUnsupported]: write expressions cannot read a projected field; projections are supported only in guards. Write from a direct scalar command field or register instead
```

The consumer-shaped reproduction is the edit in the evidence file applied to a copy of
Keiei's `domain/` directory (`mori path mori://shinzui/keiei`); never edit the Keiei
checkout itself. After the change it reports the same error at
`domain/keiei/capability-assessment.keiro:158`.

Run the tests:

```bash
nix develop -c z3 --version
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct --test-options='--match "BUG-16"'
nix develop -c cabal test keiro-dsl:tests
nix develop -c just verify
```


## Validation and Acceptance

The plan is accepted when `check` reports the located error for the reduced fixture
and for the consumer-shaped reproduction instead of crashing; when the regression
example passes; and when `nix develop -c just verify` passes.

This change must not weaken existing guarantees. No generated code changes: `Scaffold.hs`
is untouched, so `just conformance-corpus-policy` shows no regenerated file, and wire
bytes, fold identity, snapshots and replay of every accepted source are as before. The
change narrows what `check` accepts. Every newly refused source either crashed `check`
or produced an aggregate that Keiki's default validation refuses, so no source that
worked end to end under default validation is lost; a consumer running non-default
Keiki validation options could lose a source, and the changelog says so. The gate that
measures the path is `keiro-dsl-test`; the existing fixtures and conformance corpus,
all of which `check` and scaffold in `cabal test keiro-dsl:tests`, show that no
existing specification used a projection in a write. There is no runtime surface.


## Idempotence and Recovery

All steps are repeatable. The change is two small edits and reverts with
`git checkout`. If a future Keiki release supports projections in updates, remove
`validateWriteTerm`'s refusal and then plan the import as the superseded decisions
describe: the alias bindings rendered by `renderStructuralProjectionTerm` name the
owner type, and `expressionImportTypes` in `Scaffold.hs` collects owner types from
guards only.


## Interfaces and Dependencies

Two exported sum types gain a constructor, which is a breaking change for exhaustive
matches: `Keiro.Dsl.Expression.ExpressionDiagnosticCode` gains
`ScalarWriteProjectionUnsupported`, and `Keiro.Dsl.Validate.DiagnosticCode` gains
`AggregateExpressionWriteProjectionUnsupported`, an error that `check` prints and
includes in its JSON report. No dependency changes. The restriction itself belongs to
Keiki (`ProjectionOutsideGuard` in `Keiki.Core`, read at version 0.9.1.0).


## Revision Notes

2026-12-02: The plan was written to make the reported source pass by planning the
missing import. Implementation showed Keiki refuses a projection in a write, so
Milestone 2 was replaced by a validation refusal and every section was rewritten to
describe the delivered change. The Context section still explains the import-planning
cause of the crash, which is accurate; the first two superseded entries in the Decision
Log record the original approach.
