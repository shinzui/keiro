---
type: Improvement Request
title: Report at check time a guarded pair whose replay disjointness rests on an enum register
description: >-
  Make strict check and the Keiki inversion check agree when two guarded edges that
  emit the same event are separated only by a comparison on a DSL-declared enum
  register.
timestamp: 2026-12-02T20:42:08Z
generated:
  by: claude-code/claude-fable-5-2
  at: 2026-12-02T20:42:08Z
requestId: IR-68
status: in-progress
origin: mori://shinzui/keiei
plan: docs/plans/353-report-at-check-time-a-same-event-guarded-pair-keiki-cannot-prove-disjoint.md
acceptanceCriteria:
  - id: AC-1
    statement: A source in which two same-state edges emit the same event and are distinguished only by comparing a DSL-declared enum register does not pass strict check silently.
    verification: Run check --deny-warnings on a fixture with a two-value enum register and two complementary guarded edges emitting one event, and observe either a located diagnostic naming both edges or a generated aggregate whose Keiki validation reports no inversion ambiguity.
  - id: AC-2
    statement: The same guarded pair over a Bool register keeps passing, and its generated aggregate keeps passing Keiki validation.
    verification: Run the Bool control of the same fixture through check, scaffold and the generated aggregate's Keiki validation.
  - id: AC-3
    statement: The user documentation states which register carriers can separate same-event guarded edges for replay.
    verification: Read the aggregate guide and confirm it names the supported carriers and the diagnostic.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-02T20:42:08Z
    document_timestamp: 2026-12-02T20:42:08Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: >-
      Author review. The observation is copied from the Keiei friction entry FRIC-16,
      recorded by another agent on 2026-11-29, and was not re-run. The Keiki proof
      boundary was read in Keiki's implemented IR-9. No Keiro source was changed or
      executed for this request.
---

# Report at check time a guarded pair whose replay disjointness rests on an enum register

## Status

Accepted on 2026-12-02; [ExecPlan 353](../plans/353-report-at-check-time-a-same-event-guarded-pair-keiki-cannot-prove-disjoint.md) plans the first requested
outcome, a `check` diagnostic, and is not yet implemented.

The owning repository validated the request by reading both sources and did not execute
it. Keiro lowers an enum register comparison to a comparison of wire text read through
a projection witness (`renderOutcomeComparisonTerm` and `renderNominalProjectionTerm`
in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`). Keiki's disjointness proof keeps only a
bare register compared with a literal on a `Bool` or integral carrier, and drops a
field projection with the exact text Keiei saw. `keiro-dsl` has no disjointness
analysis of its own, so `check` cannot agree with Keiki today. This is not an operator
error: a comparison on a DSL-declared enum register does not reach Keiki in a form its
proof accepts, however the author writes it. Mapped structural enums were not examined.

Two things follow for the plan. A closed enum domain alone would not make the pair
prove disjoint, because the projection blocks the proof before the carrier is
consulted; the second outcome below would also need a different lowering. And Keiki's
rule is not specific to enums, so the diagnostic covers every same-state, same-mode
pair with the same first event that Keiki would report. The plan's first milestone
executes the enum and Bool cases before any diagnostic is written.

Executed on 2026-12-03 (UTC) under the plan's first milestone. The compiled suite
`keiro-dsl-conformance-replay-disjointness` runs Keiki 0.9 default validation on
generated transducers for nine guarded pairs from
`keiro-dsl/test/fixtures/replay-disjointness.keiro`. The enum pair is reported with the
text above and the Bool pair is clean. Six of the nine pairs are reported by Keiki, and
all nine pass `check --deny-warnings`. The diagnostic itself is not implemented.

Keiei's scalar audit tried to replace the `fallbackDeclared` Bool register on
CapabilityContribution with a two-value enum. Two guarded edges in `AcceptedState`
both emit `CapabilityContributionPaused` and were told apart by comparing that
register's constructors. Released `keiro-dsl 0.26.0.0` passed
`check --deny-warnings` and the compatibility diff. The generated aggregate then
failed Keiki 0.9.1.0 validation with `InversionAmbiguity` for the two edges, and
Keiei's PostgreSQL contribution fixture failed:

```text
register proof blocked by unsupported equality conjunct: field projection (TFieldProj)
```

Keiei kept the Bool register.
[Consumer friction](mori://shinzui/keiei/okf/friction-log/concepts/FRIC-16) ·
[Scalar qualification](mori://shinzui/keiei/plans/16-close-the-scalar-audit-and-qualify-the-integrated-service)

## Why this is a Keiro request

Keiki's disjointness proof is deliberately narrow. Its
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-9` was first filed for
finite enumerated carriers and was narrowed to the standard `Bool` domain, because
Keiki cannot trust a consumer's `Enum` or `Eq` instances. That boundary is sound for
arbitrary Haskell types.

A DSL-declared enum is a different case: Keiro generates the type and knows every
constructor. Keiro is therefore the place that can either refuse the source early or
give Keiki a closed domain it can trust.

## Requested outcome

Strict `check` and the generated aggregate's Keiki validation should give the same
answer for this shape. Either of these would satisfy Keiei:

- `check` reports a located diagnostic for a same-event guarded pair whose only
  separating comparison is on a register carrier Keiki cannot prove disjoint, naming
  both edges and the carrier.
- Keiro supplies a producer-owned closed domain for DSL-declared enums to the
  generated aggregate so the pair proves disjoint. This needs a matching Keiki
  interface and would be a separate Keiki request.

The first is enough to remove the late failure. The choice is the owner's.

## Out of scope

Disjointness over arbitrary consumer-bound Haskell types, and any change to Keiki's
live-first replay semantics.
