---
type: Bug Report
title: keiro-dsl diff crashes on an empty replay body list and writes no report
description: "The released compatibility comparator terminated with NonEmpty.fromList: empty list while comparing a changed aggregate fold, so the consumer received neither a verdict nor a JSON report."
generated:
  by: process:claude-code
  at: "2026-12-02T20:42:08Z"
bugId: BUG-15
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 351 makes the guard-tightening comparator explicit about a replay body with no live member: its live guard union is false, so a partial replay-only transition is not coverage and diff reports AggGuardTightened with the computed twin and writes the report."
severity: degraded
origin: mori://shinzui/keiei
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.26.0.0"
environment: "Observed by Keiei on 2026-11-28 with the released keiro-dsl 0.26.0.0 in its Nix shell (GHC 9.12.4, aarch64-darwin), comparing its working tree against Keiei commit bf9d47f. The partial call is present in the keiro-dsl-0.26.0.0 tag and unchanged on Keiro master at ed9a28c3."
observed: "keiro-dsl diff exited with an uncaught exception, NonEmpty.fromList: empty list, located at Keiro/Dsl/Diff.hs:1986:42. No JSON report was produced."
expected: "docs/user/keiro-dsl-validation-and-evolution.md directs a service to run diff --since <deployed-ref> with --report-out and to follow the rollout constraints it reports. For any pair of revisions that both pass check, diff should end with a classification, or with a diagnostic that names the transition family it could not classify, and should write the report."
reproduction:
  - In Keiei at a revision after bf9d47f, change the CapabilityAssessment specification so that the re-proposal transition on a disputed assessment has a different fold, and add exact-subject guards to the same family, leaving part of the old replay body as a replay-only alternative.
  - Confirm that keiro-dsl check domain/keiei.keiro-workspace --deny-warnings passes on both revisions.
  - Run keiro-dsl diff against bf9d47f with a JSON report path, as Keiei's just dsl-diff recipe does.
  - Observe the exception and that no report file is written. The reporter has not reduced this to a standalone fixture.
workaround: "Isolate the changed aggregate member from the other changes in a disposable checkout and keep the old fold for the disputed case, which lets the released comparator finish. Retained history and fresh admission are then exercised separately."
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
    context: "Reporter's evidence check: the error text and location are copied from the Keiei friction entry FRIC-11, recorded by another agent on 2026-11-28. The call was read at keiro-dsl/src/Keiro/Dsl/Diff.hs:1986 on master ed9a28c3 and in the keiro-dsl-0.26.0.0 tag. The crash was not re-run for this report and there is no reduced fixture. This is not owner confirmation."
---

# keiro-dsl diff crashes on an empty replay body list and writes no report

Keiei met this while auditing its aggregate boundaries under
`mori://shinzui/keiei/plans/14-audit-aggregate-boundaries-and-enforce-the-organizational-invariants`.
The consumer record is `mori://shinzui/keiei/okf/friction-log/concepts/FRIC-11`.

## Observed behaviour

The comparator stopped before printing a verdict:

```text
NonEmpty.fromList: empty list
Keiro.Dsl.Diff.hs:1986:42; no JSON report produced.
```

The location is this function, which is the same in the `keiro-dsl-0.26.0.0` tag and
on master at `ed9a28c3`:

```haskell
bodyGuardUnion :: [Transition] -> Maybe Expr
bodyGuardUnion transitions = guardUnion (NE.fromList (map (.guard) transitions))
```

It takes a plain list and converts it with the partial `NE.fromList`. In
`proposalForBody` the old members are checked with `NE.nonEmpty` first, but the new
members are passed as they are:

```haskell
oldMembers <- NE.nonEmpty (sortOn canonicalTransition ((.oldBodyMembers) bodyDelta))
let oldUnion = bodyGuardUnion (NE.toList oldMembers)
    newUnion = bodyGuardUnion ((.newBodyMembers) bodyDelta)
```

A body delta with status `ReplayBodyChanged` or `ReplayBodyRemoved` and no new members
would reach the partial call. A second unchecked `NE.fromList` over `oldBodyMembers`
is at line 1913. Keiei's description was that the comparator evaluated an empty live
body list while it was evaluating a partial replay-only alternative. Which of the two
call paths Keiei's input took has not been established.

## Impact

Keiei gates releases on the six compatibility surfaces that `diff` reports. A crash
gives no verdict on any of them, so a valid change cannot be released through the
gate, and the consumer cannot tell a breaking change from a comparator defect.

## Possible fix

Make `bodyGuardUnion` total by returning `Nothing` for an empty list, or have its
callers handle the empty case explicitly, and add a comparator fixture whose changed
family leaves an empty new or old body list.

## Owner validation

Confirmed on 2026-12-02 by the owning repository, on master at `534a6568`. The
reduced input and transcript are in
[evidence/BUG-15-master-partial-replay-twin-crash.txt](evidence/BUG-15-master-partial-replay-twin-crash.txt).
Keiei's own revisions were not re-run; the reduced input matches its description.

- The call path is the first of the two named above. For a `ReplayBodyRemoved` delta
  the new member list is always empty, and `newUnion` is forced in the third
  alternative of `coversBody`, through `unionWith`.
- That alternative runs only when the new revision has a replay-only transition with
  the removed body whose guard is neither equal to the computed twin's guard nor
  implied by every old guard. A removed body with no replay-only transition, or with a
  complete one, does not crash, which is why the existing tests pass.
- The `NE.fromList` over `oldBodyMembers` cannot fail today, because `proposalForBody`
  returns early when that list is empty.
- This is not an operator error. Both revisions pass `check`, and keeping part of an
  old replay body as a replay-only transition is the remedy `diff` itself advertises.

The first "possible fix" above is unsound and must not be used. In this module
`Nothing` is the true guard, and the union of no guards is false. Returning `Nothing`
for an empty list would make a partial replay-only transition count as complete
coverage and drop the `AggGuardTightened` advisory.
[ExecPlan 351](../plans/351-make-keiro-dsl-diff-total-over-empty-replay-body-lists-to-fix-bug-15.md) plans the repair.

## Resolution

Fixed on master on 2026-12-02 under [ExecPlan 351](../plans/351-make-keiro-dsl-diff-total-over-empty-replay-body-lists-to-fix-bug-15.md). The reduced
input above now ends with `[AggGuardTightened]`, the computed replay-only twin for the
whole old guard, exit zero and a written report. The regression in
`keiro-dsl/test/Main.hs` and the new case in `keiro-dsl/test/diff-test.sh` both failed
with the exception before the change. A partial replay-only twin is still not treated
as coverage.
