---
type: Improvement Request
title: Accept reviewed conformance fact changes without hand-editing the baseline
description: >-
  One new use of a shared mapped type can change hundreds of long expectation rows. Report
  such a change compactly and provide an explicit way to accept it after review.
timestamp: 2026-12-31T06:03:11Z
generated:
  by: claude-code/claude-opus-5-6
  at: 2026-12-31T05:12:38Z
requestId: IR-79
status: completed
completedAt: 2026-12-31T06:03:11Z
plan: docs/plans/383-review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline.md
resolution: >-
  Implemented under Plan 383 and awaiting release. The generated runner groups
  changed mapped facts by declaration while retaining exact comparisons.
  The explicit accept-conformance command edits only the reviewed literal list.
  The compiled service proof verified additions, removals, byte preservation,
  a no-op second acceptance and an unchanged upgrade from both historical inputs.
origin: mori://shinzui/daidokoro
relatedPlans:
  - mori://shinzui/daidokoro/plans/13-record-product-verdicts-producers-and-tea-brewing-settings
acceptanceCriteria:
  - id: AC-1
    statement: >-
      A new consumer of a mapped declaration is reported once per declaration, as the
      consequences added and removed.
    verification: >-
      In a workspace where several aggregates share a mapped type through many paths, add an
      aggregate that uses it. Verify the report names the declaration, the new consumer and
      the new paths without printing the unchanged consequences.
  - id: AC-2
    statement: >-
      A reviewed change can be accepted with one explicit command that keeps
      application-owned text in the baseline module.
    verification: >-
      Accept the change from AC-1. Verify the conformance target passes, a hand-written
      header comment survives, and the Git diff holds only the reported changes. A second
      acceptance writes nothing.
  - id: AC-3
    statement: Nothing accepts a change implicitly.
    verification: >-
      Run scaffold, scaffold with --force-generated-overwrite, and the conformance target
      against a changed service. Verify none of them edits the baseline and the target still
      fails.
  - id: AC-4
    statement: The comparison stays as strict as it is now.
    verification: >-
      Remove a consumer, attribute a path to the wrong consumer, and leave a stale fact in the
      baseline. Verify each fails and names the affected fact.
  - id: AC-5
    statement: An existing baseline keeps its meaning across the upgrade.
    verification: >-
      Upgrade a service whose 0.28.0.0 or 0.29.0.0 baseline passes, without changing its
      specification. Verify it still passes, or converts without asking for a new review of
      unchanged facts.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-31T05:12:38Z
    document_timestamp: 2026-12-31T06:03:11Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-opus-5-6
    effort: unspecified
    context: >-
      Author check, not an independent review. Read mappedSurfaceFactValues,
      renderExpectations and the generated runner's comparison at 678f1082. Counted facts
      and changes from Daidokoro's Git history, which uses 0.28.0.0. Nothing was built or
      run against 0.29.0.0.
---

# Accept reviewed conformance fact changes without hand-editing the baseline

`KeiroConformance.Expectations` is create-once, and the
[workspace guide](../user/keiro-dsl-workspaces-and-generated-code.md) says
to review and edit it to accept an intentional change. That works for a few
process or workflow facts. It does not work for mapped-surface facts in a
service whose aggregates share types.

## What happened

Daidokoro has seven aggregates that share types such as names and
quantities. All 704 of its facts are mapped-surface facts. The module is
1.5 MB, and some values are over 3,600 characters long.

| Change | Facts added | Facts changed |
|---|---|---|
| Optional note on a new Product command and event | 4 | 24 |
| New Producer aggregate reusing the name types | 72 | 344 |
| Brewing settings on Product reusing recipe quantities | 44 | 72 |

No fact was removed. Each time, a one-off script parsed the `FAIL` rows,
checked that every difference only added the expected consumer, and rewrote
the module. See
`mori://shinzui/daidokoro/okf/friction-log/concepts/FRIC-4`.

Mori met the same problem from the other side. Comparing a fresh scaffold
with its accepted module gave 4,969 changed lines for 15 changed facts, and
the fresh file lacked the reviewed header. It also needed a script. See
`mori://shinzui/mori/okf/friction-log/concepts/FRIC-81`.

The risk is to the review itself. A person cannot see one unexpected
consumer among hundreds of long rows, so the easy path is to copy the
actual values without reading them. The authoring guide warns against
exactly that.

## Cause

`mappedSurfaceFactValues` in
[SemanticImpact.hs](../../keiro-dsl/src/Keiro/Dsl/SemanticImpact.hs) emits
one fact per path to a mapped declaration. Its value is the consequence set
of the whole declaration, so that set repeats on every path. A new consumer
changes all of them. Daidokoro's 704 facts have only 85 distinct values.

The runner prints both complete values for a mismatch and has no way to
write an accepted baseline.

## Request

Make the review show what changed, and make acceptance a separate,
deliberate step. Recording each consequence set once per declaration, with
its paths listed separately, would remove most of the repetition. Keiro may
choose another form that meets the criteria.

Keep the ownership rule in
[ADR-20](../adr/0020-service-conformance-packages-import-one-runtime-owned-facade.md):
the application owns the baseline, and the generator never replaces it
unasked. An acceptance command would be a new, explicit exception, so that
record may need an update.

Daidokoro is not blocked. Its script works, but every service that shares
mapped types has to write its own.


## Resolution

[Plan 383](../plans/383-review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline.md) implemented the
[review and acceptance workflow](../user/keiro-dsl-workspaces-and-generated-code.md#review-and-accept-a-fact-change).
The service proof showed two new consequences once and eight new paths.
Both scaffold modes and both runner modes left the reviewed module untouched.
Explicit acceptance added eight rows and changed 17 values. Reversing the
change restored the original bytes. The same frozen baseline from 0.28.0.0
and 0.29.0.0 passed unchanged. This records implementation in Keiro.
Release and adoption by consumers are separate.
