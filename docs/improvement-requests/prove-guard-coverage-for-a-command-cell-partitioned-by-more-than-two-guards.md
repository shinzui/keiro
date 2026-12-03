---
type: Improvement Request
title: Prove guard coverage for a command cell partitioned by more than two guards
description: >-
  Classify a state and command cell as total when its guards form a nested partition,
  such as A, not-A and B, and not-A and not-B, instead of reporting unknown coverage
  for every transition in it.
timestamp: 2026-12-03T03:49:07Z
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-03T03:49:07Z
requestId: IR-70
status: proposed
origin: mori://shinzui/kawa
acceptanceCriteria:
  - id: AC-1
    statement: A cell whose three guards are a nested complementary partition is classified GuardTotal, and its passing witnesses count as verified.
    verification: Run behavior-complete conformance on a fixture with guards `a != b`, `a == b && c == d` and `a == b && c != d` from one state for one command, and observe GuardTotal in the generated contract and unverified=0 in the summary row.
  - id: AC-2
    statement: A cell whose guards leave a case uncovered keeps a non-total classification.
    verification: Remove the third guard from the AC-1 fixture and observe that the cell is not classified GuardTotal.
  - id: AC-3
    statement: The user documentation states which guard shapes the coverage classifier proves total.
    verification: Read the behavior conformance section of the workspaces guide and confirm it names the recognized shapes and what remains unknown.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-03T03:49:07Z
    document_timestamp: 2026-12-03T03:49:07Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: >-
      Author review while reviewing Kawa MasterPlan 6. The classification was read from
      Kawa's generated Source BehaviorContract at 90e7991, which records GuardUnknown for
      exactly the 12 transitions described, and from cellGuardCoverage and
      complementExpr in keiro-dsl, whose classifier is unchanged between the
      keiro-dsl-0.26.0.0 tag and b23957d5. The fixture in AC-1 was not executed.
---

# Prove guard coverage for a command cell partitioned by more than two guards

## Status

Proposed. No plan implements it.

## Observation

Kawa's `Source` aggregate splits `ConfigureSource` and `RotateAuth` into three guarded
transitions per state. The first rejects a command addressed to another source. The
second is a no-op when every compared value is unchanged. The third handles a change.
For `ConfigureSource` from `Ready`:

```text
guard cmd.sourceId != reg.owner
guard cmd.sourceId == reg.owner && cmd.sourceKind == reg.kind && cmd.name == reg.name && cmd.scheme == reg.scheme && cmd.secretRef == reg.secretRef
guard cmd.sourceId == reg.owner && (cmd.sourceKind != reg.kind || cmd.name != reg.name || cmd.scheme != reg.scheme || cmd.secretRef != reg.secretRef)
```

The three guards are mutually exclusive and together cover every command. The same shape
occurs for both commands in `Ready` and `Suspended`. Behavior-complete conformance passes
all 24 Source witnesses, but the generated contract marks all 12 transitions in these
four cells `GuardUnknown`. The summary therefore reports them as unverified. The
two-guard `EnableSource` and `DisableSource` cells, which compare only the owner, are
`GuardTotal`. Kawa's MasterPlan records the 12 as executed witnesses whose static
coverage could not be proven.
[Kawa adoption](mori://shinzui/kawa/masterplans/6-adopt-the-keiro-runtime-and-dsl-across-kawa)
· [Source aggregate](mori://shinzui/kawa/plans/32-run-kawa-aggregates-from-a-checked-keiro-workspace)

## Cause

`cellGuardCoverage` in `keiro-dsl/src/Keiro/Dsl/BehaviorCoverage.hs` returns `GuardTotal`
when a transition is unguarded, or when some pair of guards in the cell satisfies
`left == complementExpr right`. It returns `GuardPartial` when all guards are literal
false, and otherwise returns `GuardUnknown`. In the cell above, the complement of the
first guard is `cmd.sourceId == reg.owner`, and the complement of the second is a
disjunction. Neither equals another guard in the cell, so the check finds no complementary
pair. The classifier is conservative, and the result is honest. The workspaces guide,
however, describes unverified results only as arising from opaque predicates and
one-way projections, and these guards contain neither.

## Why this is a Keiro request

The guard shape is the natural way to write a command with a wrong-target rejection, an
idempotent no-op and an accepted change. Kawa cannot rewrite it into complementary pairs
without losing one of the three typed outcomes, so the gap can only be closed by the
classifier.

## Requested outcome

Recognize a cell as total when its guards form a partition that the classifier can
establish from the comparisons it already understands. The minimal case is a nested
partition: a guard `A`, and guards `B` and `C` that both conjoin the complement of `A`,
where `B` and `C` are complements of each other after removing that shared conjunct. A
more general decision procedure over the cell's comparisons is also acceptable. Either
way, keep `GuardUnknown` for any case the classifier cannot prove, and document the shapes
it proves.

## Out of scope

Proving totality for guards that read opaque Hole predicates or cross one-way
projections. Changing the default policy, under which unverified witnesses do not fail
`--behavior-complete`.
