---
type: Improvement Request
title: Support equality guards for mapped structural enums
description: >-
  Allow a consumer-owned mapped structural enum to participate in exact, type-safe aggregate
  equality guards without introducing a second native enum and an exhaustive adapter.
timestamp: 2026-11-04T05:28:05Z
generated:
  by: human:nadeem
  at: 2026-10-25T17:44:19Z
requestId: IR-60
status: completed
completedAt: 2026-10-26T23:43:06Z
resolution: >-
  Plan 322 implements candidate Language 6 exact equality and inequality for mapped
  structural enums through their existing total binding, including qualified literals,
  finite model reconstruction, binding conformance, scoped identity, and replay evidence.
  Required repository verification passes. Package publication followed in Keiro
  0.22.0.0; downstream adoption remains separate.
plan: docs/plans/322-support-exact-equality-guards-for-mapped-structural-enums.md
origin: mori://shinzui/kotei
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-11-04T05:28:05Z
    document_timestamp: 2026-11-04T05:28:05Z
    scope: status-and-plan-links
    outcome: commented
    provider: openai
    model: unspecified
    effort: unspecified
    context: >-
      Checked completed Plan 322, retained repository qualification and subsequent 0.22
      publication. Completed remains correct; consumer adoption is separate.
      Documentation audit against the working tree and retained evidence; no runtime
      suite was rerun for this audit.
---

# Improvement Request: Support Equality Guards for Mapped Structural Enums

## Status

Completed under
[Plan 322](../plans/322-support-exact-equality-guards-for-mapped-structural-enums.md).
The consumer scope fixture checks, scaffolds, compiles, and passes exact finite equality,
qualified literals, typed reconstruction, binding conformance, wire-byte, replay, and
snapshot checks. All required repository verification passes. Publication followed in
Keiro 0.22.0.0; downstream adoption remains separate.

Proposed from `mori://shinzui/kotei/plans/103-reconstruct-recorded-failure-environments-for-inspection-and-debugging`.
This is a follow-up improvement, not a prerequisite for that implementation. Kotei can retain
its checked enum adapter and qualify a replacement after an upstream release supports it.

Publication is recorded by the
[0.22 release evidence](../../keiro/bench/results/release-gates/README.md#keiro-02200)
and [published consumer](../../keiro/bench/results/release-gates/workflow-326/published/result.json).

## Context and evidence

Kotei has a consumer-owned `RequiredScope` enum with pipeline and diagnostic alternatives.
It occurs in nested runtime records and is also needed in aggregate guards that compare a
terminal command's scope with its scheduled scope. A single structural binding would keep
the owner type, wire domain and reconstruction contract consistent across both uses.

The released keiro-dsl 0.21.0.0 rejected this Language 6 guard at filing time:

```text
guard cmd.requiredScope == reg.requiredScope
```

The standalone reproducer reports
`AggregateExpressionOperatorUnsupported: equality is unsupported for scalar type 'RequiredScope'`.
Its declaration is:

```text
mapped structural enum RequiredScope {
  haskell package=probe module=Example.Scope type=RequiredScope
  binding = "Example.Scope.requiredScopeBinding"
  binding-version = "1"
  canonical-type = "example.RequiredScope.v1"
  fixtures = "Example.Scope.requiredScopeFixtures"
  initial = "Example.Scope.initialRequiredScope"
  wire string {
    PipelineScope as "pipeline"
    DiagnosticScope as "diagnostic"
  }
}
```

The minimal aggregate has a `RequiredScope` register initialized with `initial`, a command
with a field of that same type, and the guard above. At filing time the expression capability
check rejected mapped aggregate scalars. The release version was checked against Hackage
and the upstream `keiro-dsl-0.21.0.0` tag.

[IR-12](make-nominal-id-and-enum-equality-first-class-in-aggregate-expressions.md) and
[Plan 170](../plans/170-make-nominal-id-and-enum-equality-exact-in-aggregate-expressions.md)
already delivered nominal enum equality. Plan 288 also supports nominal enums as structural
leaves. This request concerns the distinct `mapped structural enum` declaration; it does
not claim consumer-bound nominal enums lack equality.

## Current consumer bridge

Kotei keeps the consumer-owned structural `RequiredScope` and introduces a native
`TerminalScope` for direct aggregate guard fields. An exhaustive adapter connects the two
closed domains. Guards stay generated, symbolic and exact; neither a Text shadow register
nor a behavior hole is necessary. This is sufficient to proceed with Plan 103, but duplicates
the enum declaration and requires maintaining the adapter.

## Requested change

Support `==` and `!=` between values of the same mapped structural enum, including command
and register fields and qualified constructors. Preserve declaration identity: unrelated
enums with identical wire alternatives, and enum/Text comparisons, must remain invalid.

Generate a finite, exact symbolic domain for the declared alternatives and reconstruct
consumer-owned values through the total structural binding. Concrete evaluation, generated
code, symbolic witnesses, binding validation and capability reporting must agree. Unsupported
bindings must fail explicitly rather than acquire an opaque equality translation.

General record/union equality, ordering and arithmetic are outside this request.

## Acceptance

1. A mapped structural enum used both inside a nested record and directly in guarded
   command/register fields checks, scaffolds and compiles with one consumer-owned type.
2. Equal and unequal alternatives exercise both equality operators in concrete execution
   and exact symbolic analysis; every reported model reconstructs a valid owner value.
3. Qualified constructors work; cross-enum and enum/Text comparisons are rejected. Invalid
   or incomplete bindings cannot claim exactness. Existing nominal enum behavior still passes.
4. Generated fingerprints, semantic diff and replay/snapshot qualification expose any
   relevant contract change. Adoption does not silently reinterpret historical events or
   require changing the consumer's established pipeline/diagnostic wire values.
5. Kotei can replace its native-enum bridge after release qualification without blocking
   its current diagnostic implementation or weakening its scope guards.
