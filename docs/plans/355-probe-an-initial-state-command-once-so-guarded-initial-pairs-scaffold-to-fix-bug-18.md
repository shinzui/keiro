---
id: 355
slug: probe-an-initial-state-command-once-so-guarded-initial-pairs-scaffold-to-fix-bug-18
title: "Probe an initial-state command once so guarded initial pairs scaffold to fix BUG-18"
kind: exec-plan
created_at: 2026-12-03T03:47:14Z
intention: "intention_01m8x03tc2e55v8nwhzezy4eyr"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-03T03:47:14Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-03T04:21:09Z
      mode: "implement"
      note: "Implemented in the session that created the plan; compiled regression suite added"
---

# Probe an initial-state command once so guarded initial pairs scaffold to fix BUG-18

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An aggregate may have several transitions for one command out of one state, told apart
by guards. From any state but the first this works. From the initial state `keiro-dsl
check` refuses it with `GeneratedOccurrenceCollision` and
`GeneratedPlanningInvariantViolation`, an internal invariant, not a rule of the
language ([BUG-18](../bug-reports/18-initial-state-guarded-pair-refused-by-harness-name-collision.md)).

After this change such an aggregate passes `check`, scaffolds, and its generated
harness passes. It is visible by running

```bash
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-initial-guarded-pair --test-show-details=direct
```

and seeing `PASS  RegisterSplit: accepts Decide from RegisterSplitOpen`.


## Progress

- [x] Guarded pairs of generated transitions out of the initial state pass `check` and
  scaffold (2026-12-03 UTC): the reduced specification from the bug report prints `OK`;
  a unit example asserts no errors and one probe of each kind.
- [x] The generated harness passes for three shapes (2026-12-03 UTC): a pair split on a
  Bool register, a pair split on a command field, and a pair in which the sibling the
  sample takes emits nothing. Compiled suite `keiro-dsl-conformance-initial-guarded-pair`.
- [x] No existing output changed: regenerating the corpus left every tracked file under
  `keiro-dsl/test/conformance*` unmodified.

Not done, by decision: a hole-owned initial transition that shares its command with
another initial transition is still refused. See the Decision Log.


## Surprises & Discoveries

- The fix the bug report suggested, a transition index in the probe names, is not
  enough. A probe steps the machine from the initial registers with one sample command.
  For a complementary pair at most one guard holds, so one of two per-transition probes
  would always fail.

- The refusal was pinned by a test. The unit example "refuses duplicate live initial
  harness helpers with both source locations" was added by plan 191
  (`docs/plans/191-unify-generated-transition-layout-for-replay-only-conformance.md`,
  commit `c7df34a4`), whose message says it refuses "residual helper and lexical
  declaration collisions before writes". It asserted the refusal for exactly the
  generated pair this plan admits. It was a guard against writing a module that does
  not compile, not a rule of the language: no ADR or user document states one. The
  example now asserts that the generated pair is admitted and that the hole-owned
  variant is refused at the same two locations.

- A synthetic acceptance probe was already able to fail for a single initial transition
  whose guard is false for the sample and the initial registers. That is unchanged and
  is not addressed here.

- A transition may emit nothing. The forward/replay probe compares a forward step with
  a replay of the events it emitted, and skips non-emitting transitions. In a group the
  step may take a non-emitting sibling of the transition whose sample was used, so the
  probe has to treat an empty emission as "nothing to compare".


## Decision Log

- Decision: generate one acceptance probe and one forward/replay probe per command,
  keeping the names `accept<Command>` and `forwardReplay<Command>`.
  Rationale: the harness row is labelled "accepts <Command> from <State>", which is a
  statement about the command. Keeping the names leaves the generated text for a
  command with one initial transition byte-identical, so no existing corpus changes.
  Date: 2026-12-03

- Decision: the group acceptance probe passes when some transition fires on its own
  sample and reaches its own target (`or` over the transitions).
  Rationale: each transition has its own sample because `commandSampleValue` chooses
  some values from the transition's guard. Requiring every transition to fire is
  unsatisfiable for a complementary pair on registers; requiring one keeps the check
  that the command is accepted from the initial configuration and lands where the
  specification says. It does not prove that every transition of the group is
  reachable.
  Date: 2026-12-03

- Decision: leave hole-owned transitions out. A hole-owned initial transition that
  shares its command with another initial transition is still refused by the same
  collision diagnostic.
  Rationale: each hole-owned transition carries its own behavior witness obligation and
  its own `holeWitness<Command>` helper; merging obligations is a design question, and a
  compiled test of it needs hand-written witness modules. The refusal is located and
  writes nothing.
  Date: 2026-12-03


## Outcomes & Retrospective

Guarded pairs of generated transitions out of the initial state pass `check`, scaffold,
and pass their generated harness. Evidence: the compiled suite passes for three shapes;
the unit suite passes (982 examples), including the changed plan 191 example;
regenerating the corpus changed no tracked generated file.

Remaining gap: a hole-owned initial transition that shares its command with another
initial transition is still refused. The group acceptance probe shows that the command
is accepted from the initial configuration, not that each guarded transition is
reachable.


Verification on 2026-12-03 (UTC): all 66 `keiro-dsl` test suites ran; 65 passed and
`keiro-dsl-test` had two failures (the conformance baseline entry and the plan 191
example), both fixed, after which `keiro-dsl-test` passed alone (982 examples). The 65
compiled suites were not re-run after those two test-only edits.
`just release-static generated-name-policy conformance-corpus-policy` passes on the
committed tree. The full `just verify` was not run.

## Context and Orientation

`keiro-dsl` (package directory `keiro-dsl/`) turns a `.keiro` specification into Haskell
modules. For each aggregate it writes `Generated.<Context>.<Aggregate>.Harness`, which
exports `harnessAssertions :: [(String, Bool)]`. A consumer's test driver runs them.
The renderer is `emitHarness` in `keiro-dsl/src/Keiro/Dsl/Harness.hs`.

Terms used below:

- The *initial state* is the first name in an aggregate's `states` line.
- A *live* transition is one without the `replay-only` marker.
- A *synthetic probe* is harness code generated for a live transition out of the initial
  state that the generator owns. `accept<Command>` steps the transducer from the initial
  state and registers with a sample command and checks the target state.
  `forwardReplay<Command>` steps the same way, decodes the emitted events through the
  codec, replays them, and compares the final state and every register.
- A *hole-owned* transition (`implementation hole`) is written by the consumer. Its
  probes are *witness probes*, which read the consumer's behavior witnesses.
- The *name planner* is `aggregateHarnessOccurrences` in
  `keiro-dsl/src/Keiro/Dsl/Validate.hs`. During `check` it predicts every top-level name
  each generated module will declare and reports two declarations of one name as
  `GeneratedOccurrenceCollision`. It must agree with the renderer.

Before this plan both the renderer and the planner produced `accept<Command>` and
`forwardReplay<Command>` once per initial live transition, so two transitions for one
command collided.

[ADR-4](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md) (gate a change at the earliest sound boundary) is the reason the
planner exists; this plan keeps the planner and the renderer in step and adds no ADR.


## Plan of Work

In `keiro-dsl/src/Keiro/Dsl/Harness.hs`:

1. Add `initialSyntheticProbeGroups`, the synthetic probe transitions grouped by
   command in declaration order, and `probeCommands`.
2. `acceptDecl` takes a group. For one transition it renders the old text. For several
   it renders `or [lands <sample> <target>, ...]` with a local `lands`.
3. `forwardReplayDecl` takes the first emitting transition of a group and a flag saying
   whether a sibling emits nothing; with the flag it adds the arm
   `Just (_, _, []) -> []`.
4. The `harnessAssertions` rows and the `++ forwardReplay<Command>` lines are emitted
   once per command.

In `keiro-dsl/src/Keiro/Dsl/Validate.hs`, the name planner plans `accept<Command>` for
the first generated transition of a command and `forwardReplay<Command>` for the first
emitting one. A hole-owned transition plans its names as before.

Add the fixture `keiro-dsl/test/fixtures/initial-guarded-pair.keiro` and the compiled
suite `keiro-dsl-conformance-initial-guarded-pair`, shared with
[plan 354](354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md).
Its aggregates `RegisterSplit`, `CommandSplit` and `SilentSibling` are this plan's.


## Concrete Steps

From the repository root:

```bash
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-initial-guarded-pair --test-show-details=direct
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-options='--match "BUG-1"'
nix develop -c cabal run -v0 keiro-dsl-corpus-regen -- regenerate --allow-dirty
git status --short keiro-dsl/test
```

The reduced specification is in
`docs/bug-reports/evidence/BUG-18-master-initial-state-pair-harness-collision.txt`.
Save it as `svc.keiro` and run `keiro-dsl check svc.keiro --min-language 6`; it prints
`OK` after the fix.


## Validation and Acceptance

- The reduced specification passes `check`. Before the fix it reports two
  `GeneratedOccurrenceCollision` errors and exits 1.
- The compiled suite prints `PASS` for every harness row of `RegisterSplit`,
  `CommandSplit` and `SilentSibling`, including "validateTransducer is empty", and for
  three rows that assert the probes are present: an acceptance row and forward/replay
  rows for the first two, an acceptance row and no forward/replay rows for the third.
- The unit example "admits guarded transitions for one command out of the initial state
  (BUG-18)" passes. It also asserts that the hole-owned variant is still refused.
- After regenerating the corpus, `git status --short keiro-dsl/test` lists no tracked
  generated file as modified.
- `nix develop -c cabal test keiro-dsl:tests` passes.


## Idempotence and Recovery

The change is confined to the harness renderer and its name planner. If the two
disagree, `check` reports `GeneratedPlanningInvariantViolation` and writes nothing, so
a mistake is refused before any file is produced.


## Interfaces and Dependencies

No exported Haskell interface or diagnostic code changes. A source shape that was
refused is now accepted. Generated harness text changes only for a command with more
than one generated live transition out of the initial state, which could not be
generated before. Transducer, codec, event-stream and wire output are untouched.
