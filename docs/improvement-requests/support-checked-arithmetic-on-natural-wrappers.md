---
type: Improvement Request
title: Support checked arithmetic on Natural wrappers in aggregate writes
description: Let aggregate authors increment typed counts and compute nonnegative gaps directly while preserving declared operand and result types through code generation.
timestamp: 2026-12-21T23:46:09Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-18T04:06:12Z
requestId: IR-73
status: completed
origin: mori://shinzui/keiei
plan: docs/plans/367-support-checked-arithmetic-on-natural-wrappers-in-aggregate-writes.md
completedAt: 2026-12-21T23:46:09Z
resolution: >-
  Plan 367 delivered the natural-arithmetic clause, checked + and - on opted-in wrappers and
  the as Type(...) result form as one addition to Language 6. The compiled
  keiro-dsl-conformance-natural-wrapper-writes suite covers all three criteria. It is on master
  and unreleased; it needs the first keiro-dsl after 0.28.0.0.
acceptanceCriteria:
  - id: AC-1
    statement: >-
      Strict check accepts direct increment and subtraction on explicitly declared
      Natural wrappers without field projections in the source expression.
    verification: >-
      Check and scaffold a count increment and a level difference. Compile the generated
      consumer and verify its register types. Check that an explicitly constructed gap can
      have a distinct type from the two levels.
  - id: AC-2
    statement: >-
      A common underlying representation never grants an implicit conversion between
      unrelated domain types.
    verification: >-
      Reject count plus revision, level minus count, negative Natural literals and an
      undeclared numeric wrapper with located diagnostics. Keep the existing arbitrary
      projected-write refusal and direct scalar controls.
  - id: AC-3
    statement: >-
      Generated execution, replay and symbolic checks agree on the arithmetic.
    verification: >-
      Increment twice, reset the count, and replay. For target and accepted levels
      (5, 3), (3, 3) and (2, 3), require gaps 2, 0 and 0. Verify the solver preserves
      both subtraction branches and does not treat the operation as an opaque value.
reviews:
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-18T04:07:07Z
    document_timestamp: 2026-12-18T04:06:12Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Author review against the 0.28.0.0 consumer probes and arithmeticEvidence.
      Reproduced the plain, projected and direct wrapper cases. Checked the scope
      against IR-34 and BUG-16.
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-18T15:28:33Z
    document_timestamp: 2026-12-18T04:06:12Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Reproduced both wrapper errors and both projection refusals at 4b9fe36c.
      A disposable consumer of mori://shinzui/keiki/packages/keiki 0.10.0.0
      passed default validation, replayed gaps 2, 0 and 0, and proved both
      branches against the actual update. Plan 367 proposes a successor to
      frozen Language 6, binding agreement checks and replay identity for
      used witnesses. Generated consumer qualification remains open.
---

# Support checked arithmetic on Natural wrappers in aggregate writes

## Consumer need

`mori://shinzui/keiei/plans/16-close-the-scalar-audit-and-qualify-the-integrated-service`
needs distinct types for a criterion count and an assessment level. Adding a criterion
increments the count. Reopening a model resets it to zero and publication requires at
least one criterion. Recording a capability gap subtracts the accepted upper level from
the target, with a floor of zero.

Keep these expressions readable when the operands are domain types.

```text
write criterionCount := reg.criterionCount + 1
write gapSize := cmd.targetLevel - reg.acceptedLevelHigh
```

The first expression needs a literal interpreted in the count's domain. The second
uses two levels of the same type. Allow an explicit result construction if the gap
has a distinct type. No implicit conversion between two different wrappers is needed.

## Reproduction

The two writes pass strict check with plain `Natural` on keiro-dsl 0.28.0.0. In
disposable copies of the Keiei workspace, reuse its existing single-field `GoalRevision`
mapping as a stand-in for a lossless wrapper. Use its declared initial value and
write-lift for setup and reset. The name serves only to reproduce the type check.

```bash
cabal run -v0 keiro-dsl -- check domain/keiei.keiro-workspace --min-language 6 --deny-warnings
```

With a wrapped count, the unprojected increment fails with
`AggregateExpressionWriteTypeMismatch` because the literal cannot inhabit the wrapper.
Even with both levels and the destination using the same mapping, subtraction fails
with `AggregateExpressionOperatorUnsupported`. In `keiro-dsl/src/Keiro/Dsl/Expression.hs`,
`arithmeticEvidence` admits only `Integer` and `Natural`. A derived Haskell `Num`
instance cannot affect that earlier check.

Attempting to expose the underlying number instead also fails.

```text
write criterionCount := mapped(reg.criterionCount.value + 1)
write gapSize := cmd.targetLevel - reg.acceptedLevelHigh.value
```

The first fails with `AggregateExpressionMappedLiftProjectionUnsupported`. In the
second probe only the accepted level is wrapped. It fails with
`AggregateExpressionWriteProjectionUnsupported`.

## Scope and integration

Let authors opt a lossless wrapper into defined numeric operations. Check literal,
operand and destination types before scaffolding. Generate structural operations with
the same concrete and symbolic meaning as the underlying Natural operations. Document
the declaration and an example alongside the aggregate write rules.

[IR-34](let-a-guarded-transition-write-a-mapped-register.md) supplies construction from
scalar inputs. [BUG-16](../bug-reports/16-check-crashes-on-a-mapped-register-projection-in-a-write-expression.md)
replaced a crash with a diagnostic. Keep that protection for general field projections.
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-10` covers the runtime and
solver contract. Use a generated consumer to verify that an accepted expression retains
those guarantees through replay.

## Resolution

Plan 367 implements the request on master. `write criterionCount := reg.criterionCount + 1`
and a same-type difference work as written above, once each type declares
`natural-arithmetic`. A gap with its own type is written
`as Gap(cmd.targetLevel - reg.acceptedLevelHigh)`. The
[aggregate reference](../user/keiro-dsl-aggregates.md#natural-wrapper-arithmetic) gives the
rules and refusals.

Upgrade to the first keiro-dsl release after 0.28.0.0 before using the clause. Moving an
existing event field from `Natural` to a record changes its JSON and needs its own review.
