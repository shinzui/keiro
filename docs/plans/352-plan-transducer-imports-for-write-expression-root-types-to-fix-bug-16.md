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

After this plan, `check` prints `OK` for that source, `scaffold` generates a transducer
module that imports the mapped type and compiles, and the generated aggregate computes
the same register value the specification states. You can see it by running the
reproduction in Concrete Steps: it crashes before the change and prints `OK` after it.


## Progress

- [ ] Milestone 1: a reduced fixture and a probe matrix reproduce the crash in the
  `keiro-dsl` test suite, and the matrix records which write and outcome expression
  shapes are affected.
- [ ] Milestone 2: the transducer import plan covers every type the write and outcome
  renderers name; the regression passes, the generated module compiles without unused
  import warnings in a conformance suite, and `nix develop -c just verify` passes.
- [ ] Milestone 3: BUG-16 is `fixed` with `fixedVersion: unreleased`, and the
  `keiro-dsl` changelog names the fix.


## Surprises & Discoveries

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

(To be filled during and after implementation.)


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

Write the smallest standalone specification that crashes: one aggregate, one mapped
structural record with a single `Natural` field, a register of that type, and a
transition whose only use of the type is `write other := reg.thatRegister.value`. The
declaration form to copy is `mapped structural record GoalRevision` in
`mori://shinzui/keiei` at `domain/keiei/registers.keiro` (artifact-level URI pending),
or the mapped declaration at the top of
`keiro-dsl/test/fixtures/mapped-register-construction.keiro`. Save it as
`keiro-dsl/test/fixtures/mapped-write-projection.keiro`.

Add an example to `keiro-dsl/test/Main.hs` that runs scaffold planning on the fixture
and expects success. Find the helper the neighbouring mapped-register examples use to
plan or scaffold a fixture, and force the rendered transducer text so laziness cannot
hide the failure. It must fail on master with the `validated aggregate Haskell
reference failed` message.

In the same example group, probe the neighbouring shapes, each as the only use of its
type in the aggregate, and record in Surprises & Discoveries which crash on master:
a register-rooted structural projection in a write (known to crash); a command-rooted
structural projection in a write; a whole command field of a mapped type written to a
register; a projection or root of a consumer-owned nominal type (a DSL `id` or `enum`
bound to a consumer Haskell type) in a write; and each of these inside a domain
outcome expression, if outcome expressions admit them. Shapes that validation rejects
with a located diagnostic are fine and need no change; note them.

Acceptance: the suite has examples that fail only with the missing-reference error,
and the plan lists the affected shapes.

### Milestone 2: plan the imports the write renderer needs

In `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`, add a collector beside
`typedExpressionImportTypes` that returns, for a write or outcome expression, exactly
the owner types `renderOutcomeKeikiTerm`, `renderOutcomeComparisonTerm`,
`renderStructuralProjectionTerm` and `renderNominalProjectionTerm` pass to
`renderDomainType`: the owner of every `TypedProject`, the owner of every
`ScalarCommandRoot`, and no type for a bare `ScalarRegisterRoot`. Feed it into
`expressionImportTypes` for the write expressions of `resolvedTransitions`, and for
outcome expressions if Milestone 1 showed them affected. Put a comment on the collector
and on the renderer saying the two must change together.

If the outcome modules build their own plan (`outcomeImportPlan` appears where domain
outcome types are rendered), apply the same rule there only for shapes Milestone 1
proved affected.

Then prove the generated code is right, not only that planning succeeds. Extend the
compiled mapped-register conformance fixture
(`keiro-dsl/test/fixtures/mapped-register-construction.keiro`) with a register and a
transition that writes from a projection of the mapped register, in a way that leaves
its existing transitions and their replay identity unchanged, and add an assertion in
`keiro-dsl/test/conformance-mapped-register-construction/Main.hs` that after the
command the target register holds the projected value. Regenerate the checked-in
sources with `just corpus-regen`. If extending that fixture disturbs its mutation
script, create a small separate conformance suite instead, following the cabal stanza
of `keiro-dsl-conformance-mapped-register-construction` in `keiro-dsl/keiro-dsl.cabal`.

Acceptance: the Milestone 1 examples pass; the conformance suite compiles under the
package's warning flags and its new assertion passes; `git diff` of regenerated
conformance sources shows changes only in the fixture that was extended; the full gate
passes.

### Milestone 3: records

Add an entry under `## [Unreleased]` in `keiro-dsl/CHANGELOG.md`. Set BUG-16 to
`status: fixed` with `fixedVersion: "unreleased"` and a `resolution`, following
`docs/bug-reports/14-untraced-timer-reschedule-clears-stored-trace-context.md`, and
update its row in `docs/bug-reports/index.md` and `docs/bug-reports/log.md`. If
`docs/user/keiro-dsl-aggregates.md` does not say that projections may appear in write
expressions, add one sentence where it describes mapped register construction. No ADR
is expected.


## Concrete Steps

All commands run from the repository root.

Reproduce with the reduced fixture once it exists:

```bash
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal run -v0 exe:keiro-dsl -- check keiro-dsl/test/fixtures/mapped-write-projection.keiro --min-language 6
```

Before the fix (module and type names follow the fixture):

```text
keiro-dsl: Uncaught exception ghc-internal:GHC.Internal.Exception.ErrorCall:

validated aggregate Haskell reference failed: MissingHaskellReference "<Prefix>.Generated.Transducer" (HaskellReference {moduleName = "...", name = "...", namespace = TypeNamespace, qualification = PreferUnqualified})

HasCallStack backtrace:
  error, called at src/Keiro/Dsl/Scaffold.hs:7599:6 in keiro-dsl-0.26.0.0-inplace:Keiro.Dsl.Scaffold
```

After the fix the command prints `OK` and exits zero.

The consumer-shaped reproduction, if `mori path mori://shinzui/keiei` resolves on the
machine, is the edit shown in the evidence file applied to a copy of Keiei's `domain/`
directory, checked with
`check domain/keiei.keiro-workspace --min-language 6 --deny-warnings`. Never edit the
Keiei checkout itself.

Run the tests:

```bash
nix develop -c z3 --version
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct
nix develop -c just corpus-regen
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-mapped-register-construction --test-show-details=direct
nix develop -c just mapped-register-construction-proof
nix develop -c just verify
```


## Validation and Acceptance

The plan is accepted when `check` prints `OK` for the reduced fixture and for the
consumer-shaped reproduction; when the Milestone 1 examples fail before the Milestone 2
change and pass after it; when a compiled conformance suite proves the written register
holds the projected value; and when `nix develop -c just verify` passes.

This change must not weaken existing guarantees. State the evidence for each when
recording the outcome. Generated output for existing sources is unchanged: after
`just corpus-regen`, the only regenerated files that differ belong to the extended
fixture, which shows no import was added to any other transducer. Wire bytes, fold
identity and snapshots are untouched: the change adds imports to one generated module
and alters no codec, fingerprint or register layout; the goldens in `keiro-dsl/test`
and `just record-migration-policy` pass unchanged. Mapped write guarantees hold:
`just mapped-register-construction-proof` passes with every mutation still failing by
name. The gates that measure the affected path are `keiro-dsl-test` for planning and
the compiled conformance suite for generated code; `check` on its own does not compile
generated Haskell, so it cannot prove the import is correct. There is no runtime
performance surface.


## Idempotence and Recovery

All steps are repeatable. `just corpus-regen` rewrites checked-in generated sources
deterministically; if it changes files outside the extended fixture, the collector is
adding imports to modules that did not need them. Revert with `git checkout` on the
generated directories, narrow the collector, and regenerate.


## Interfaces and Dependencies

No public interface or dependency changes. The new collector is internal to
`Keiro.Dsl.Scaffold`, for example:

```haskell
typedWriteExpressionImportTypes :: TypedScalarExpr -> [ResolvedAggregateType]
```

`transducerImportPlan` keeps its type and receives a larger `importedTypes` list.
