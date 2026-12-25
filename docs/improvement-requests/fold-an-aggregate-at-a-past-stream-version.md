---
type: Improvement Request
title: Fold an aggregate at a past stream version
description: >-
  `aggregate show` always folds an aggregate to its stream head, so an operator cannot see the
  state after an earlier event. Add a bounded form that folds through a caller-supplied stream
  version with the command runner's own hydration, answers with typed refusals when that
  version has no settled state, and is served over the ops HTTP surface.
timestamp: 2026-12-25T16:51:09Z
generated:
  by: claude-code/claude-fable-5-2
  at: 2026-12-25T16:51:09Z
requestId: IR-74
status: proposed
origin: mori://shinzui/keiro-ui
relatedPlans:
  - mori://shinzui/keiro-ui/plans/32-pin-the-aggregate-browser-to-a-past-stream-version
acceptanceCriteria:
  - id: AC-1
    statement: >-
      A bounded read at version N returns the state the command runner's replay reaches after
      exactly the first N events, and reports N as the folded version.
    verification: >-
      A test over an aggregate with head H of at least 3 single-event commands asserts, for
      every N from 1 to H, that `inspectAggregate` bounded at N reports `state_version` N,
      `history.head_version` H, and a state equal to replaying the first N events from the
      initial state; at N equal to H the state equals the unbounded read's.
  - id: AC-2
    statement: >-
      The retained snapshot seeds a bounded read only when its version is at or below the
      bound, and the answer says which path was taken.
    verification: >-
      With a compatible snapshot stored at version S, a read bounded at N greater than or equal
      to S reports `hydration.source` `snapshot` at S, and a read bounded below S reports a full
      replay with a reason that names the snapshot as ahead of the bound; both states equal
      the snapshot-free replay of the same prefix.
  - id: AC-3
    statement: >-
      A bound that has no settled state is refused with a typed code, never answered with a
      different version's state and never with `command_failed`.
    verification: >-
      Tests cover a bound of 0, a bound above the head, a bound inside a multi-event command's
      output, and a bound whose prefix is hidden by stream truncation with no covering
      snapshot. Each answers its own code; the truncation case does not return the initial
      state.
  - id: AC-4
    statement: >-
      The bounded read is reachable as `keiro-ops aggregate show --at-version N` and as
      `GET /aggregate/show?name=NAME&id=ID&at_version=N`, and a read without the flag is
      unchanged.
    verification: >-
      An ops-http test compares the bounded HTTP body with the CLI's `--json` output, finds
      `at_version` equal to N in it, and finds the unbounded body identical to the one served
      before this change, with no `at_version` key.
  - id: AC-5
    statement: >-
      Ordinary command hydration pays nothing for the bounded read.
    verification: >-
      The allocation comparisons that guard ADR-54 pass unchanged.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-25T16:51:09Z
    document_timestamp: 2026-12-25T16:51:09Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: >-
      Author check, not an independent review. Read `inspectAggregate`, `hydrateWithSource`,
      `hydrateSeededThrough` and its `finishReplay`, the `aggregate show` parser and
      `runAction`, and the ops-http parse and failure mapping on Keiro master at f964ab17.
      Nothing was built. One read-only request to a running host that mounts aggregate hooks
      confirmed the 400 `invalid_request` answer to `at_version`.
---

# Fold an aggregate at a past stream version

**Authored by:** the keiro runtime console (`mori://shinzui/keiro-ui`) while planning
`mori://shinzui/keiro-ui/plans/32-pin-the-aggregate-browser-to-a-past-stream-version`.
The console plan's main path depends on this request.

## Status

Proposed. No Keiro implementation plan exists as of 2026-12-25.

## Context

The console's aggregate browser shows an aggregate's raw events from Kiroku beside the state
`aggregate show` folds from them. An operator debugging an aggregate asks "what was the state
after event 17, and what did event 18 change". The events side can already be read up to any
version, because Kiroku's stream read takes a version cursor. The state side cannot:
`inspectAggregate` in `keiro/src/Keiro/Inspection/Aggregate.hs` calls `hydrateWithSource`, which
has no end version, and `keiro-ops aggregate show` takes only `--name` and `--id`.

The console cannot fold the events itself. The fold is the application's transducer, codecs and
upcasters, and [ADR-54](../adr/0054-aggregate-inspection-reuses-hydration-without-diagnostics-on-the-command-path.md)
requires inspection to agree with the command runner's replay rather than reimplement it.

The mechanism mostly exists. `hydrateSeededThrough` in `keiro/src/Keiro/Command.hs` stops a
replay at a given stream version, and snapshot seed verification uses it. It is not exported and
nothing in inspection calls it. Kiroku needs no change: the helper bounds the existing forward
stream read. `docs/research/11-upstream-roadmap.md` §4.10 and
`docs/research/09-snapshot-strategy.md` §15 both name point-in-time reads as future work; this
request asks for neither `readStreamUntil` nor snapshot history.

Three properties of that helper matter for inspection and are not a concern for verification:

1. It ends the replay quietly when the next visible event is past the bound. If stream
   truncation hides every event up to the bound, it returns the seed state at the seed version,
   which for a full replay is the initial state at version 0.
2. A bound inside the output of a command that emits several events leaves the transducer in
   flight, which surfaces as `HydrationReplayFailed … HydrationTruncatedChain`.
3. Any hydration failure reaches the HTTP surface as 422 `command_failed`, the same answer as
   an unknown aggregate. The console today titles that answer "No such aggregate".

## Request

1. **Library.** A bounded form of `inspectAggregate` that takes a `StreamVersion` and returns
   the same `AggregateView`, built on the command runner's hydration:
   - the retained snapshot seeds the fold only when it decodes and its version is at or below
     the bound; otherwise the fold starts from the initial state;
   - the read succeeds only when the fold settled at exactly the requested version;
   - seed verification and telemetry stay off, as in `inspectionRunCommandOptions`.
2. **View.** On a bounded read `state_version` and `stream_version` are the bound,
   `history.head_version` is the current head, and a new `at_version` key echoes the bound.
   An unbounded read carries no `at_version` key and is otherwise unchanged. `hydration` reports
   the path taken, with a full-replay reason for a snapshot that is ahead of the bound.
   `snapshot` keeps describing the stored row as observed now.
3. **Refusals.** Each of these answers a distinct typed code, so a caller can tell them from one
   another, from an unknown aggregate and from a replay failure:
   - a bound below 1, rejected in `validateCommand` before a connection is borrowed;
   - a bound above the head, with the head in the message or details;
   - a bound inside a multi-event command's output, ideally naming the version at which that
     output settles;
   - a prefix hidden by stream truncation with no snapshot at or below the bound covering it.

   Code names are Keiro's choice. A deleted stream keeps answering metadata without hydration.
4. **Command and route.** `keiro-ops aggregate show --name NAME --id ID [--at-version N]`,
   served through the derived routes of
   [ADR-53](../adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md) as
   `GET /aggregate/show?name=NAME&id=ID&at_version=N`, inside the inspection admission and
   execution limits like every other read.
5. **Guide.** The inspection guide states what the answer means: the deployed transducer,
   codecs and upcasters applied to the first N events. It is not a record of what an earlier
   build computed, and it usually cannot use the snapshot.

## Why it matters

Without it the console can show which events existed at version N but not what they meant.
Operators reconstruct the state by reading payloads in order, which is the work the fold exists
to do. A bounded read costs no more than today's head read on an aggregate with no usable
snapshot, since it replays at most the same events.

## Out of scope

- Retaining more than one snapshot per stream.
- Bounds by timestamp or global position.
- The same bound on `pm show`. Process-manager inspection uses the same hydration and could
  take the flag later.

## Consumer behaviour without this request

An unknown option is refused by the command parser with 400 `invalid_request`, which is also the
answer of a host that mounts no aggregate hooks. A host running today answers:

```text
GET /aggregate/show?name=probe&id=probe&at_version=2
400 {"error":{"code":"invalid_request","details":{"arguments":["aggregate","show","--name=probe","--id=probe","--at-version=2"]},"message":"Invalid option `--at-version=2'\n\nUsage: keiro-ops COMMAND"}}
```

The console tells the two apart by whether the
unbounded `aggregate show` for the same aggregate succeeded, and on an older host says that the
host cannot fold at a past version. No capability advertisement is requested.
