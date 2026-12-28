---
type: Architecture Decision Record
title: Workflow wake-source rows govern exposure and terminal races
description: Wake-source rows are the durable authority for exposure and terminal lifecycle while generation-scoped journal entries deliver their results.
timestamp: 2026-12-28T04:10:38Z
docId: ADR-6
status: Accepted
date: 2026-07-23
---

# 6. Workflow wake-source rows govern exposure and terminal races

Date: 2026-07-23

Status: Accepted


## Context

Workflow wake results are journaled on a specific generation, while the rows
that represent awakeables and parent-child links live for the logical workflow
execution. That distinction is necessary: `continueAsNew` rotates journal
history, but an external promise or child execution may still be terminal.

Three gaps violated that lifecycle. A failed child stored no reason on its link
row, so a later-generation `awaitChild` could not reproduce the failure after
rotating past the original failure journal entry. An awakeable id was journaled
and could be handed to an external system before its row was registered, so an
immediate signal looked like an unknown id. Finally, `signalAwakeable` decided
whether to append from a row snapshot read before its transaction, allowing a
concurrent cancel and signal to both appear to win.

ADR 5 establishes the generation-scoped step index as the authoritative lookup
for a journaled result. It deliberately does not let an earlier generation
resolve a later one, so durable wake-source lifecycle state needs its own rule.


## Decision

Wake-source rows are the durable authority for exposure and terminal lifecycle;
generation-scoped journal entries deliver their results to a particular run.

An awakeable row is registered inside the journaled allocation step's action,
before the allocation result can be appended, returned, or handed off. The
await arm retains its idempotent registration as a repair path for historical
allocations whose journal entry exists without a row.

A child link persists its terminal failure reason. On an `awaitChild` journal
miss, a `ChildFailed` row raises `WorkflowChildFailed` directly on any parent
generation. Rows created before the reason column use the child instance's
`last_error`, then a stable generic message, as compatibility fallbacks.

Terminal row transitions and their journal delivery are arbitrated inside one
database transaction. A signal appends when it performs the pending-to-completed
transition, when it repairs an already-completed row from the stored payload,
or when an in-transaction status read observes that another signal completed
the row. If cancellation won, the signal appends nothing and returns `False`.

The workflow's own terminal state governs delivery in the same way. The
journal-append transaction declines an ordinary step append into a generation
that already carries a stopping terminal marker — `__workflow_cancelled__` or
`__workflow_failed__` — and reports the refusal as `JournalRefusedTerminal`
rather than an error. An ordinary refused wake source still settles its own durable row:
a signalled promise completes, a fired timer is marked fired, a finished child
records its result. Delivery is what is withheld, never the source's own
lifecycle transition, because the row is the durable authority and a workflow
that is later resurrected recovers the result from it through the await arm.
Completion, cancellation, failure, and rotation additionally arbitrate distinct
lifecycle outcomes under the shared generation lock defined by
[ADR 27](0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md).
An idempotent retry of the winning marker remains accepted as already present;
a different lifecycle marker is refused, so the journal and derived instance
row cannot disagree about which lifecycle transition won.


Reviewed awakeable delivery is an opt-in exception. The application locks
its decision and authority rows first and checks for an existing receipt.
Keiro takes the generation lifecycle lock, the result step lock and a
nonblocking promise lock, in that order. An ordinary signal can already
hold the promise while waiting for the step. A skipped row therefore
requires a retry. At Read Committed, fresh reads must still identify the
same pending allocation, incarnation, generation and suspension under
[ADR 23](0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md).
Any ending marker excludes delivery. Only a fresh journal append, a fresh
index insertion and a conditional running transition after the store lock
can commit the promise and application receipt. A refusal rolls back both.

The application confirms the immutable receipt in a separate primary
transaction before disclosing the winner or returning an event ID to a
timer. An explicit rollback can still return the callback value. The
deterministic event ID identifies a step shared by all contenders. Only
the receipt identifies the operation and committing attempt. If workflow
cleanup cancels a firing timer before acknowledgement, the receipt still
proves the wake and the cancelled timer has no fired event ID.


## Consequences

- Migration `0020-keiro-workflow-children-failure-reason.sql` adds the nullable
  child failure reason without backfilling or rewriting existing rows.
- A parent can observe a failed child after `continueAsNew` without importing a
  prior generation's journal result.
- An awakeable id is signalable as soon as workflow code can observe it.
- Cancellation and completion are mutually exclusive terminal outcomes from
  the workflow's perspective; a cancellation winner cannot leak a value into
  the journal.
- Existing idempotent repair remains supported for completed rows missing a
  journal entry and for historical allocation rows missing before the await.
- A crash after awakeable row registration but before allocation journaling may
  leave an unreachable pending row. Workflow garbage collection already removes
  awakeables by owner coordinates, and the id was never exposed.
- `signalAwakeableFrom` is public as a narrow deterministic race-test seam.
  Ordinary callers should continue to use `signalAwakeable`.
- A wake source must not read a quiet return from `appendJournalEntry` as proof
  the workflow received anything; the workflow may have been terminal. It must
  settle its own row on that path regardless, or its work is retried forever
  against a workflow that will never accept it.
- Because the refusal reads the *derived* terminal-marker index row rather than
  immutable journal history, `resurrectFailedWorkflow` restores acceptance by
  construction, consistent with ADR 8.
- Distinct lifecycle markers are mutually exclusive within a generation. The
  shared lifecycle lock does not serialize ordinary step appends or unrelated
  workflows.
