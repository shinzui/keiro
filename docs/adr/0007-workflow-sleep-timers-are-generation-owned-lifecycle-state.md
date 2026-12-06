---
type: Architecture Decision Record
title: Workflow sleep timers are generation-owned lifecycle state
description: The workflow generation that first arms a sleep owns that timer, its fire_at/wake_after hint, and its completion.
timestamp: 2026-12-06T14:04:04Z
docId: ADR-7
status: Accepted
date: 2026-07-23
---

# 7. Workflow sleep timers are generation-owned lifecycle state

Date: 2026-07-23

Status: Accepted


## Context

A workflow sleep is represented by a row in `keiro.keiro_timers`. The row is
armed by one journal generation, later appends that sleep step's result, and
uses the workflow instance's `wake_after` column as a discovery hint. Earlier
implementations treated these pieces independently.

A timer fire resolved the workflow's current generation at fire time. A timer
left in `firing` after its append committed could therefore be requeued after
`continueAsNew` and resolve a same-named sleep on the next generation. Every
replay arm also rewrote `wake_after` even though the insert-only timer retained
its original `fire_at`, postponing discovery after the timer became due.
Finally, workflow garbage collection deleted only terminal timer rows. A
scheduled timer could survive deletion of the journal and instance, fire later,
and recreate the workflow from incomplete history.

ADR 5 requires all generation-scoped await results to remain recoverable from
the workflow step index. This decision supplies the complementary ownership and
lifecycle rules for the sleep timer that produces such a result.


## Decision

The workflow generation that first arms a sleep owns that timer and its
completion. Workflow-sleep payloads carry the arming generation in `gen`. The
worker appends through `prepareJournalAppend` to that generation. A stale re-fire
checks the original generation for an existing append. A workflow-sleep payload
without `gen` reaches the worker as a decode failure before any journal append.
Keiro 0.27.0.0 can finish those timers before an environment adopts the removal
release. The current writer retains the generation-0 timer ID formula.

The timer insert that wins first-arm-wins scheduling owns both `fire_at` and
the workflow instance's `wake_after` hint. `scheduleTimerOnceTx` reports whether
it inserted; only that successful insert writes the hint. A successful fire
clears `wake_after` in the same transaction as its journal append.

A fire is successful only when its journal append is fresh. A re-fire whose
append reports the step already present — the first fire committed but its
worker crashed before marking the timer fired — clears nothing. The hint is
single-writer state owned by a first arm, so by the time a stale timer is
requeued the workflow may have armed a later sleep whose insert wrote the
current hint, and no replay ever rewrites it.

Workflow garbage collection removes every workflow-sleep timer owned by an
eligible terminal instance, regardless of timer status. As defense in depth, a
claimed timer whose instance row still exists with `completed`, `cancelled`, or
`failed` status cancels itself and appends nothing.

A missing instance row is not treated as terminal. A workflow can crash after
arming a first-operation sleep but before recording its suspended instance; in
that case the fire is allowed to append, and the append transaction recreates
the discoverable running instance.


## Consequences

- A sleep completion is generation-scoped even across timer-worker retries and
  `continueAsNew`.
- Re-entering a due or already-fired sleep cannot extend its discovery delay.
- A fired sleep becomes immediately discoverable because its journal append
  and wake-hint clear commit atomically.
- A stale re-fire cannot erase a live hint, so a workflow that armed a second
  sleep keeps skipping discovery until that sleep is actually due.
- Collecting a terminal workflow also collects scheduled, firing, fired,
  cancelled, and dead workflow-sleep timers.
- Terminal instance status prevents a surviving timer from recreating deleted
  journal data during a partial-GC recovery window.
- The missing-instance recovery path remains valid and is covered separately
  from terminal-instance refusal.
- `scheduleTimerOnceTx` now returns `Bool`; callers that do not need insertion
  ownership may discard it with `void`.
