---
type: Bug Report
title: Two guarded transitions for one command out of the initial state are refused by a generated-name collision
description: "check refuses an aggregate whose initial state has two transitions for the same command with GeneratedOccurrenceCollision and GeneratedPlanningInvariantViolation, because the generated harness names its initial-edge probes by command alone."
generated:
  by: process:claude-code
  at: "2026-12-03T02:57:21Z"
bugId: BUG-18
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 355 generates one acceptance probe and one forward/replay probe per command for generated initial transitions, so guarded pairs out of the initial state pass check and scaffold. A hole-owned transition that shares its command with another initial transition is still refused."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.26.0.0"
environment: "keiro master at 11659d15 (keiro-dsl 0.26.0.0 sources) in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found on 2026-12-03 (UTC) while building the replay disjointness characterization suite for plan 353."
observed: "keiro-dsl check reports GeneratedOccurrenceCollision for 'acceptDecide' and 'forwardReplayDecide' in the generated harness, then GeneratedPlanningInvariantViolation: validated service failed an internal scaffold-planning invariant, and exits non-zero. The same two transitions out of a non-initial state pass."
expected: "Two transitions for one command out of one state, separated by complementary guards, are an ordinary aggregate shape and are accepted from any non-initial state. They should be accepted from the initial state too, or refused by a diagnostic that states the restriction instead of an internal invariant."
reproduction:
  - Check the specification in evidence/BUG-18-master-initial-state-pair-harness-collision.txt: one aggregate whose first state Open has two `Open -- Decide` transitions guarded by `reg.flag == true` and `reg.flag == false`.
  - Observe the two GeneratedOccurrenceCollision errors and the GeneratedPlanningInvariantViolation.
  - Add an initial state with one transition into Open and observe that check passes.
workaround: "Give the aggregate a separate initial state so the guarded pair leaves a non-initial state."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-03T02:57:21Z"
    document_timestamp: "2026-12-03T02:57:21Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: "Owner report. Reproduced from the reduced specification with the built executable. The naming was later confirmed in keiro-dsl/src/Keiro/Dsl/Harness.hs."
---

# Two guarded transitions for one command out of the initial state are refused by a generated-name collision

Found while building the characterization suite for
[ExecPlan 353](../plans/353-report-at-check-time-a-same-event-guarded-pair-keiki-cannot-prove-disjoint.md).
The transcript is in
[evidence/BUG-18-master-initial-state-pair-harness-collision.txt](evidence/BUG-18-master-initial-state-pair-harness-collision.txt).

## Observed behaviour

```text
svc.keiro:17: error[GeneratedOccurrenceCollision]: logical declarations 'Decide', 'Decide' normalize to the same Haskell occurrence 'acceptDecide' in generated.initialpair.gate.harness (ValueSpace)
  svc.keiro:12: note: 'Decide' also normalizes here
svc.keiro:1: error[GeneratedPlanningInvariantViolation]: validated service failed an internal scaffold-planning invariant: error: generated Haskell name invariant violated -- refusing to scaffold; nothing was written |   Generated/InitialPair/Gate/Harness.hs:37: repeated top-level type signature 'acceptDecide' (first declared at line 31) | ...
```

Lines 12 and 17 are the two transitions. The generated harness has one acceptance probe
and one forward/replay probe per transition out of the initial state, and names them
from the command, so two initial transitions for one command produce the same names.

## Impact

The refusal is located and nothing is written, so no wrong code is generated. The
author is told about an internal invariant and a generated module, not about a rule of
the language, and the documentation does not state such a rule. Whether the shape is
meant to be supported is not established.

## Possible fix

Include the transition index in the initial-edge probe names, as the transducer's
`transition<N>...` labels do, or reject the shape in validation with a diagnostic that
names the restriction.

## Resolution

Fixed on master on 2026-12-03 (UTC) under [ExecPlan 355](../plans/355-probe-an-initial-state-command-once-so-guarded-initial-pairs-scaffold-to-fix-bug-18.md). The shape is
supported. The possible fix above (a transition index in the probe names) was not used:
with one probe per transition, at most one of a complementary pair can pass, because
the probe steps from the initial registers with a sample command. The harness now has
one probe per command:

- `accept<Command>` passes when some transition for the command fires on its own sample
  and reaches its own target.
- `forwardReplay<Command>` uses the sample of the first emitting transition. If a
  sibling emits nothing and is the one taken, there is no chain to replay and the probe
  adds no rows.

For a command with one initial transition the generated text is unchanged, and the 63
existing conformance suites regenerate byte-for-byte unchanged. The compiled suite
`keiro-dsl-conformance-initial-guarded-pair` runs the harness for a pair split on a
register, a pair split on a command field, and a pair with a silent sibling.

The report said it was not established whether the shape was meant to be supported.
The refusal turned out to be pinned by a unit example from plan 191, which added it to
stop a module with duplicate declarations from being written. No ADR or user document
makes it a language rule, so the shape was admitted and that example was changed.

Not fixed: a hole-owned initial transition that shares its command with another initial
transition is still refused by `GeneratedOccurrenceCollision`. Each hole-owned
transition has its own witness obligation, and merging those was left out of scope.
