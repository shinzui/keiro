---
id: 351
slug: make-keiro-dsl-diff-total-over-empty-replay-body-lists-to-fix-bug-15
title: "Make keiro-dsl diff total over empty replay body lists to fix BUG-15"
kind: exec-plan
created_at: 2026-12-02T21:40:29Z
intention: "intention_01m8wb6z2teex9japegr0efaat"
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
      note: "Comparator made total over absent live members; regressions added"
---

# Make keiro-dsl diff total over empty replay body lists to fix BUG-15

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

`keiro-dsl diff` is the command a service runs before a release to learn whether its
new specification is compatible with what is deployed. Today one valid pair of
revisions makes it die with `NonEmpty.fromList: empty list` and write no report, so the
service gets no verdict at all. This is BUG-15
([report](../bug-reports/15-diff-crashes-on-an-empty-replay-body-list.md)), met by
Keiei (`mori://shinzui/keiei`) and reproduced on master.

After this plan, the same input ends with an `AggGuardTightened` advisory that carries
a paste-ready replay-only transition, the JSON report is written, and the process exits
by the normal classification rules. You can see it by running the reduced reproduction
in Concrete Steps: it crashes before the change and prints the advisory after it.


## Progress

- [x] Milestone 1 (2026-12-02): the new assertions in "classifies whole unions and
  requires complete replay-only coverage" failed on master with `NonEmpty.fromList:
  empty list` at `src/Keiro/Dsl/Diff.hs:1986:42`, and the new `diff-test.sh` case
  failed against the unfixed executable.
- [x] Milestone 2 (2026-12-02): the comparator is total. The unit example and all 33
  `diff-test.sh` cases pass, and `keiro-dsl-test` passes. Gate evidence is in Outcomes
  & Retrospective.
- [x] Milestone 3 (2026-12-02): BUG-15 is `fixed` with `fixedVersion: unreleased` and
  the changelog names the fix.


## Surprises & Discoveries

- The fix suggested in the bug report is unsound. It proposes that `bodyGuardUnion`
  return `Nothing` for an empty list. In this module `Nothing` means the guard is
  *true*, while the union of zero guards is *false*. With `Nothing`, `unionWith` in
  `coveredByCandidate` returns `Nothing`, `guardImplies _ Nothing` is `True`, and a
  replay-only transition that covers only part of the removed history would be judged
  to cover all of it. The advisory would be silently dropped. Found by reading
  `guardUnion` and `guardImplies` in `keiro-dsl/src/Keiro/Dsl/TransitionFamily.hs`
  on 2026-12-02, before any code was changed.

- The crash needs three things at once, which is why the existing tests miss it. The
  old replay body must have no live member in the new revision, a replay-only
  transition with that body must exist in the new revision, and its guard must be
  neither equal to the computed twin's guard nor implied by every old guard. The
  existing test "classifies whole unions and requires complete replay-only coverage"
  covers a removed body with a *complete* twin, which returns through an earlier
  disjunct and never forces the partial value.


## Decision Log

- Decision: Represent "no live member" as an explicit absent case in the caller instead
  of making `bodyGuardUnion` return a value for an empty list.
  Rationale: `Maybe Expr` already uses `Nothing` for true, so no value of that type can
  mean false without changing every reader. The call site knows which case it is in.
  Date: 2026-12-02

- Decision: A removed body with a partial replay-only twin produces the same
  `AggGuardTightened` advisory, with the same computed twin, as a removed body with no
  twin.
  Rationale: This is what the comparator already does for a *changed* body with a
  partial twin (`guardFindings oldUnion (withFamily [edge a, replayEdge (EAnd a b)])`
  is `[AggGuardTightened]`). The plan removes a crash and adds no new classification.
  Date: 2026-12-02

- Decision: Do not add a catch-all exception handler around `diff`.
  Rationale: A handler would turn a comparator defect into a verdict the consumer
  might trust. Keiei gates releases on this output. An honest crash is better than a
  fabricated classification; the right repair is to remove the partial call.
  Date: 2026-12-02


## Outcomes & Retrospective

Completed on 2026-12-02. `guardTighteningDiff` now carries the candidate's live guard
union as `LiveBodyUnion`, whose `LiveBodyAbsent` case is the false union of no members,
and `bodyGuardUnion` takes a `NonEmpty`. The hand reproduction prints `[AggGuardTightened]`
with the twin for the whole old guard, exits zero and writes the report.

Guarantees, with evidence. A partial replay-only twin is still not coverage: the new
assertions cover a removed body beside the partial guards `a` and `a && b`, and the
existing assertion for a changed body beside a partial twin is unchanged and passes. A
complete twin still suppresses the advisory: `guardFindings oldUnion (withFamily
[replayEdge aOrB])` stays `[]`. No classification code, report field or exit rule
changed: the other 32 `diff-test.sh` cases and the report goldens pass unchanged. For a
changed body the computed twin guard is the same expression as before; only the
absent case took a new path, and it yields the old union as `ReplayBodyRemoved` did.
There is no runtime or performance surface.

`nix develop -c just verify` ran every recipe up to `conformance-corpus-policy` successfully
and stopped there only because that recipe requires corpus paths to be committed and
the BUG-16 fixture was still untracked. After the commit, the recipes from
`conformance-corpus-policy` to the end of `_verify`, and `cabal test
keiro-migrations-test`, were run directly and passed. The gate was not re-run from the
start after the commit.
`keiro-dsl/test/diff-test.sh` is in no gate; it was run by hand.

`canonicalUnion` in `unionPreserved` was left as it is: its list always comes from a
`NonEmpty`. No ADR was needed; the change restores behaviour ADR-2 and ADR-4 describe.

One thing this plan did not foresee: changing line numbers in `Diff.hs` makes
`keiro-dsl/record-field-migration-0.15.md` stale, which `just record-migration-policy`
rejects. It was regenerated in the BUG-16 commit with
`python3 scripts/generate-record-migration-manifests.py`.


## Context and Orientation

`keiro-dsl` is the package in `keiro-dsl/` that parses `.keiro` service
specifications, validates them (`check`), generates Haskell (`scaffold`) and compares
two revisions (`diff`). The comparator is `keiro-dsl/src/Keiro/Dsl/Diff.hs`.

Some terms used below. An *aggregate* is a state machine whose *transitions* have a
source state, a command, an optional `guard` expression, `write`s to registers,
`emit`ted events and a target state. A stored event is replayed by finding a transition
that could have produced it and re-checking that transition's guard. A transition is
*live* when it accepts new commands and *replay-only* when it exists only so old events
can still be replayed. A *transition family* is all transitions with the same source
state, command and mode. A *replay body* is a transition with its guard, mode and
location removed: the writes, emits and target that replay depends on. A
`ReplayBodyDelta` (in `keiro-dsl/src/Keiro/Dsl/TransitionFamily.hs`) describes one
replay body of one live family in the old and new revision: `oldBodyMembers` and
`newBodyMembers` are the live transitions that have that body, and `bodyStatus` is
`ReplayBodyRemoved` when the new list is empty, `ReplayBodyChanged` when both are
non-empty but the guards differ, `ReplayBodyAdded` or `ReplayBodyPreserved` otherwise.

When a guard is tightened or a body removed, old events may stop replaying. ADR-2
([docs/adr/0002-replay-only-edges-are-the-sanctioned-remedy-for-guard-tightening.md](../adr/0002-replay-only-edges-are-the-sanctioned-remedy-for-guard-tightening.md))
makes a replay-only transition the sanctioned remedy, and ADR-4
([docs/adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md))
assigns the detection of this hazard to `diff`. `guardTighteningDiff` in `Diff.hs`
implements it: for each affected body it computes a *twin*, the replay-only transition
that would keep history replayable, and reports `AggGuardTightened` with the twin's
text unless the new revision already contains a replay-only transition that covers the
removed region.

The defect is in that coverage test. `proposalForBody` builds
`newUnion = bodyGuardUnion ((.newBodyMembers) bodyDelta)`, and:

```haskell
bodyGuardUnion :: [Transition] -> Maybe Expr
bodyGuardUnion transitions = guardUnion (NE.fromList (map (.guard) transitions))
```

`NE.fromList` throws on an empty list. For `ReplayBodyRemoved` the new list is always
empty. Haskell is lazy, so the exception fires only when `newUnion` is used. It is
used in `coveredByCandidate`, in the third alternative of `coversBody`:

```haskell
coversBody transition =
  guardsCanonicalEqual ((.guard) transition) ((.guard) twin)
    || all (\oldGuard -> guardImplies oldGuard ((.guard) transition)) oldAlternatives
    || all (\oldGuard -> guardImplies oldGuard (unionWith ((.guard) transition))) oldAlternatives
unionWith replayGuard = case (newUnion, replayGuard) of
  (Nothing, _) -> Nothing
  (_, Nothing) -> Nothing
  (Just live, Just replay) -> Just (EOr live replay)
```

The third alternative asks whether live guards and the replay-only guard together
cover every old guard. It runs only when a replay-only transition with the same body
exists and the first two alternatives are false, which is exactly a partial twin. In
these types `Nothing` means "always true": `guardUnion` documents that its result is
`Nothing` exactly when the union is true, and `guardImplies _ Nothing = True`.

The second `NE.fromList` in the same function, over `oldBodyMembers` at the definition
of `oldAlternatives`, is safe today because `proposalForBody` returns early through
`NE.nonEmpty` when the old list is empty, but nothing in the types says so.

The owner reproduction is recorded in
[docs/bug-reports/evidence/BUG-15-master-partial-replay-twin-crash.txt](../bug-reports/evidence/BUG-15-master-partial-replay-twin-crash.txt).
Keiei's own input was not re-run; the reduced input matches its description (a changed
fold that keeps part of the old replay body as a replay-only alternative).

Repository rules that apply: run every build and test through the Nix development
shell from the repository root (`nix develop -c ...`), as `AGENTS.md` requires. Entering
the shell from a package directory creates a stray database directory there.


## Plan of Work

### Milestone 1: failing regressions

Add the failing case to the existing example "classifies whole unions and requires
complete replay-only coverage" in `keiro-dsl/test/Main.hs`, or as a new example beside
it using the same helpers. With the names already defined there (`a` is the guard of
the fixture's emitting transition, `b` its complement, `aOrB` their union, `edge` a
live transition and `replayEdge` a replay-only one), the new assertions are that
`guardFindings oldUnion (withFamily [replayEdge a])` is exactly one `AggGuardTightened`
finding whose detail contains `renderTransition (replayEdge aOrB)`, and that
`guardFindings oldUnion (withFamily [replayEdge (EAnd a b)])` is the same. Before the
fix both throw.

Add a command-line case to `keiro-dsl/test/diff-test.sh` next to section 19, which
already builds a scratch git repository from `keiro-dsl/test/fixtures/reservation.keiro`.
Add a fixture `keiro-dsl/test/fixtures/reservation-body-removed-partial-twin.keiro`
that is `reservation.keiro` with the transition block replaced as in Concrete Steps.
The case asserts that `diff --since HEAD --report-out <path>` exits zero, prints
`[AggGuardTightened]`, and that the report file exists and contains
`"code":"AggGuardTightened"`. This case exists because the unit test cannot observe
that a report is written.

Acceptance: both fail on the unmodified comparator, the unit test with the
`NonEmpty.fromList` exception text.

### Milestone 2: make the comparator total

In `guardTighteningDiff` in `keiro-dsl/src/Keiro/Dsl/Diff.hs`, stop passing a possibly
empty list to a partial function. Convert `newBodyMembers` with `NE.nonEmpty` once in
`proposalForBody` and carry the result as "live members present or absent". Change
`bodyGuardUnion` to take a `NonEmpty Transition`. In `coveredByCandidate`, when there
is no live member the union of live and replay guards is the replay guard alone, so the
third alternative of `coversBody` equals the second and must evaluate to false without
calling `unionWith`. The `ReplayBodyChanged` branch of `twinGuard` keeps its meaning
because that status guarantees a non-empty new list; make that visible by matching on
the converted value and treating the absent case like `ReplayBodyRemoved`. Pass the
already converted `oldMembers` into `coveredByCandidate` so `oldAlternatives` no
longer needs its own `NE.fromList`.

Do not return `Nothing` for the empty case anywhere; see Surprises & Discoveries.

Then check the one similar call elsewhere: `canonicalUnion` in `unionPreserved`
(`keiro-dsl/src/Keiro/Dsl/TransitionFamily.hs`) applies `NE.fromList` to lists that
come from `NE.toList` of a `NonEmpty`, so it cannot be empty; rewrite it to keep the
`NonEmpty` if that is a one-line change, otherwise leave it. The other `NE.fromList`
calls in `keiro-dsl/src` follow parser `some` or non-empty construction and are out of
scope.

Acceptance: the Milestone 1 regressions pass; the existing assertions in the same
example are unchanged and still pass, in particular that a partial twin beside a live
member still yields `[AggGuardTightened]` and that a complete twin yields `[]`; the
full gate passes.

### Milestone 3: records

Add an entry under the unreleased heading of `keiro-dsl/CHANGELOG.md`. Set BUG-15 to
`status: fixed` with `fixedVersion: "unreleased"` and a `resolution`, following
`docs/bug-reports/14-untraced-timer-reschedule-clears-stored-trace-context.md`, and
update its row in `docs/bug-reports/index.md` and `docs/bug-reports/log.md`. The
`diff` section of `docs/user/keiro-dsl-validation-and-evolution.md` needs a change only
if it says anything this fix contradicts; it describes the advisory, which is unchanged.
No ADR changes: the plan restores behaviour ADR-2 and ADR-4 already describe.


## Concrete Steps

All commands run from the repository root.

Reproduce the crash by hand before changing code. The candidate replaces the single
live transition of the fixture with a live transition that has a new write (a different
replay body) and a replay-only transition that keeps the old body under a narrower
guard:

```bash
nix develop -c cabal build exe:keiro-dsl
EXE="$(nix develop -c cabal list-bin exe:keiro-dsl | tail -1)"
D="$(mktemp -d)"; git -C "$D" init -q
cp keiro-dsl/test/fixtures/reservation.keiro "$D/svc.keiro"
git -C "$D" add svc.keiro && git -C "$D" -c user.email=t@t -c user.name=t commit -qm base
```

Edit `$D/svc.keiro` so the `Unrequested -- RequestTransferReservation` block reads:

```text
  Unrequested -- RequestTransferReservation -->
    guard cmd.divertStatus != DivertStatus.TotalDivert || cmd.lifeCriticalOverride
    write patientAcuity := cmd.patientAcuity
    emit  TransferReservationCreated
    goto  Held
  replay-only Unrequested -- RequestTransferReservation -->
    guard cmd.divertStatus != DivertStatus.TotalDivert
    emit  TransferReservationCreated
    goto  Held
```

```bash
"$EXE" diff --since HEAD --report-out "$D/report.json" "$D/svc.keiro"; echo "exit=$?"
```

Before the fix:

```text
keiro-dsl: Uncaught exception ghc-internal:GHC.Internal.Exception.ErrorCall:

NonEmpty.fromList: empty list
...
  fromList, called at src/Keiro/Dsl/Diff.hs:1986:42 in keiro-dsl-0.26.0.0-inplace:Keiro.Dsl.Diff

exit=1
```

After the fix the output contains `[AggGuardTightened]` followed by a block starting
`replay-only Unrequested -- RequestTransferReservation -->` whose guard is the old
guard `cmd.divertStatus != DivertStatus.TotalDivert || cmd.lifeCriticalOverride`,
`exit=0`, and `$D/report.json` exists.

Run the tests:

```bash
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct --test-options='--match "classifies whole unions"'
nix develop -c bash keiro-dsl/test/diff-test.sh
nix develop -c just verify
```


## Validation and Acceptance

The plan is accepted when the hand reproduction above prints the advisory, exits zero
and writes the report; when the new unit assertions and the new `diff-test.sh` case
fail before the Milestone 2 change and pass after it; and when
`nix develop -c just verify` passes.

This change must not weaken what the comparator guarantees. State the evidence for
each of these when recording the outcome. The advisory is still raised for incomplete
coverage: the new assertions cover a removed body with a partial twin, and the
existing ones cover a changed body with a partial twin. A complete twin still
suppresses it: `guardFindings oldUnion (withFamily [replayEdge aOrB])` stays `[]`.
No classification code, report field or exit rule changes: the existing sections of
`diff-test.sh` and the report goldens in `keiro-dsl/test` pass unchanged. The gate
that measures this path is the `keiro-dsl-test` suite, which `just verify` runs.
`keiro-dsl/test/diff-test.sh` is not run by `just verify` or any other recipe (checked
on 2026-12-02), so run it explicitly and record its result.
There is no runtime or performance surface: the change is confined to the pure
comparator.


## Idempotence and Recovery

Every step is repeatable. The hand reproduction uses a temporary directory. The source
change is confined to one function group in `Diff.hs` and reverts cleanly with
`git checkout`. If the new unit assertion passes before the fix, the reproduction is
not reaching the third alternative of `coversBody`; check that the replay-only guard is
neither the full old union nor implied by it.


## Interfaces and Dependencies

No public interface changes. `bodyGuardUnion` is internal to `Keiro.Dsl.Diff`; after
the change its type is:

```haskell
bodyGuardUnion :: NonEmpty Transition -> Maybe Expr
```

`Keiro.Dsl.TransitionFamily.guardUnion`, `guardAlternatives` and `guardImplies` keep
their types and their convention that `Nothing` is the true guard. No dependency
changes.
