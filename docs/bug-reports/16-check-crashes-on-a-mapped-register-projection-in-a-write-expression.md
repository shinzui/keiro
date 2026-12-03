---
type: Bug Report
title: keiro-dsl check crashes on a mapped register projection used in a write expression
description: "Strict check terminated with an uncaught MissingHaskellReference raised from the scaffold planner when a write expression subtracted a field projected from a mapped structural register."
generated:
  by: process:claude-code
  at: "2026-12-02T20:42:08Z"
bugId: BUG-16
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 352 makes check refuse a projected field in a write expression with the located error AggregateExpressionWriteProjectionUnsupported. The source is not supported: Keiki admits field projections in guards only and its default validation reports ProjectionOutsideGuard for one in an edge update."
severity: degraded
origin: mori://shinzui/keiei
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.26.0.0"
environment: "Observed by Keiei on 2026-11-29 with the released keiro-dsl 0.26.0.0 in its Nix shell (GHC 9.12.4, aarch64-darwin), in a disposable copy of its workspace. The error call is present in the keiro-dsl-0.26.0.0 tag and unchanged on Keiro master at ed9a28c3."
observed: "keiro-dsl check domain/keiei.keiro-workspace --min-language 6 --deny-warnings terminated with a Haskell error call: validated aggregate Haskell reference failed: MissingHaskellReference for the generated transducer module. It printed no diagnostic with a source location."
expected: "docs/user/keiro-dsl-reference.md says check prints OK and exits zero only after semantic validation and the pure scaffold-planning gates succeed. A source that those gates cannot plan should be refused with a located diagnostic and a non-zero exit, not an uncaught exception. docs/user/keiro-dsl-aggregates.md describes mapped register construction with mapped(...) in candidate Language 6, so the source is either supported and should plan, or unsupported and should be rejected by validation."
reproduction:
  - In a copy of the Keiei workspace, bind the CapabilityAssessment acceptedLevelHigh register to a one-field mapped structural record over Natural.
  - Construct it in the two acceptance paths with mapped(cmd.acceptedLevelHigh).
  - Keep the existing gap subtraction, now written as cmd.targetLevel - reg.acceptedLevelHigh.value.
  - Run keiro-dsl check domain/keiei.keiro-workspace --min-language 6 --deny-warnings and observe the uncaught error. The reporter has not reduced this to a standalone fixture.
workaround: "Keep the accepted upper level and the gap calculation on the primitive Natural register."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-02T20:42:08Z"
    document_timestamp: "2026-12-02T20:42:08Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: "Reporter's evidence check: the error text and steps are copied from the Keiei friction entry FRIC-15, recorded by another agent on 2026-11-29. The error call was read at keiro-dsl/src/Keiro/Dsl/Scaffold.hs:7599 on master ed9a28c3 and found at the same line in the keiro-dsl-0.26.0.0 tag. The crash was not re-run for this report and there is no reduced fixture. This is not owner confirmation."
---

# keiro-dsl check crashes on a mapped register projection used in a write expression

Keiei met this during its scalar audit under
`mori://shinzui/keiei/plans/16-close-the-scalar-audit-and-qualify-the-integrated-service`.
The consumer record is `mori://shinzui/keiei/okf/friction-log/concepts/FRIC-15`.

## Observed behaviour

```text
validated aggregate Haskell reference failed: MissingHaskellReference "Keiei.CapabilityAssessment.Generated.Transducer" (HaskellReference {moduleName = "Keiei.Register", name = "GoalRevision", namespace = TypeNamespace, qualification = PreferUnqualified})
```

The message comes from `renderDomainType` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`,
which treats a failed reference lookup as impossible after validation:

```haskell
renderDomainType importPlan aggregate resolvedType =
  either
    (error . ("validated aggregate Haskell reference failed: " <>) . show)
    id
    (renderAggregateHaskellSource importPlan (aggregateConsumerHaskellSource ((.symbols) aggregate) resolvedType))
```

So validation accepted a source whose import plan for the generated transducer lacks a
type the renderer then asks for. The missing reference names `GoalRevision` in
`Keiei.Register`, which is a register type of a different aggregate from the one that
was edited. Why that type is requested for the CapabilityAssessment transducer has not
been established.

## Impact

Keiei could not give the accepted maturity level a distinct type and left three
register paths on primitives. The crash also hides whether the source is meant to be
supported.

## Possible fix

Either include every type a write expression's projections resolve to in the
transducer import plan, or reject the projection in validation with a located
diagnostic. In both cases replace the `error` call with a diagnostic that `check`
reports and exits on.

## Owner validation

Confirmed on 2026-12-02 by the owning repository, on master at `534a6568`, by applying
the reported edit to a disposable copy of Keiei's `domain/` directory. The edit,
transcript and isolation runs are in
[evidence/BUG-16-master-write-projection-import-crash.txt](evidence/BUG-16-master-write-projection-import-crash.txt).

- The trigger is a register-rooted projection in a write expression. A mapped register
  with `mapped(...)` construction and no projection passes. The same projection in a
  guard passes. The bare write `write gapSize := reg.acceptedLevelHigh.value`
  crashes, so the subtraction is not needed.
- The cause is in the transducer import plan in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`.
  `typedExpressionImportTypes`, which collects the owner types of roots and
  projections, is applied to guards only. The write renderer
  (`renderOutcomeKeikiTerm`, `renderStructuralProjectionTerm`) names the owner type of
  a projection, so the name is rendered without having been planned.
- `GoalRevision` appears in the message because the reproduction binds the register to
  Keiei's existing one-field mapped record of that name. No type from another
  aggregate is involved.
- This is not an operator error. Mapped registers and projections are documented, and
  the guard path accepts the same projection.

Command-rooted projections, whole command fields of a mapped type and domain outcome
expressions go through the same renderer and have not been tested.
[ExecPlan 352](../plans/352-plan-transducer-imports-for-write-expression-root-types-to-fix-bug-16.md) plans the repair and probes those shapes first. It keeps
the `error` call: once the plan is complete, a failed lookup there is a generator
defect, not an author mistake.

## Resolution

Fixed on master on 2026-12-02 under [ExecPlan 352](../plans/352-plan-transducer-imports-for-write-expression-root-types-to-fix-bug-16.md), by the second of
the two outcomes the report allowed: the source is unsupported and validation now
refuses it. The reported edit gets

```text
domain/keiei/capability-assessment.keiro:158: error[AggregateExpressionWriteProjectionUnsupported]: write expressions cannot read a projected field; projections are supported only in guards. Write from a direct scalar command field or register instead
```

The owner validation above concluded that the source should be accepted. That was
wrong. With the import planned, a compiled suite showed the generated transducer
computes and replays the right values, but Keiki 0.9.1.0 default validation reports
`ProjectionOutsideGuard` for each projected write, so the generated aggregate would
have been refused after scaffolding. Keiei's workaround, keeping the value on a
primitive register, is therefore the supported form and not a stopgap.

On master before the fix, the same projection passed `check` and `scaffold` whenever a
guard in the aggregate named the projected type, and failed only in the generated
harness. The refusal covers that case as well.
