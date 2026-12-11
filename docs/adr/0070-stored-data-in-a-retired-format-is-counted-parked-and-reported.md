---
type: Architecture Decision Record
title: Stored data in a retired format is counted, parked and reported
description: New input is checked strictly, stored rows are trusted unless their derived identities are ambiguous, and a retired format is parked or dead-lettered once with its reason and listed by a read-only preflight instead of being retried, refused or dropped.
timestamp: 2026-12-11T04:12:34Z
docId: ADR-70
status: Accepted
date: 2026-12-11
originatingPlan: docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md
---

# Stored data in a retired format is counted, parked and reported

## Context

Keiro 0.28 tightened its workflow identity constructors. `mkWorkflowIdentity`
refuses an empty name or id, a `:` in either, a `#` in an id, and a name that
neither name validator accepts. Version 0.28 also retired formats that earlier
releases wrote: sleep timers without a generation, raw child results without an
envelope, unrecorded awakeable ids and unmanaged read-model registrations.
[ADR-49](0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md)
removed the readers for those formats on purpose.

Every read of a stored row went through the new constructors. A row an earlier
release wrote, such as `('orders', 'tenant:42')`, was refused. The refusal
happened when the row was read, so the resume pass returned its error and
started again with the same row first. The rows behind it starved
(REV-21 F17). Collection skipped the row forever. A signal or child completion
aimed at it threw. A timer whose fire action threw stopped the drain (F18). A
retired sleep payload threw on every attempt (F20). Nothing told an operator
which stored rows were affected before the upgrade.

## Decision

New input is checked strictly. Stored rows are trusted unless the identities
derived from them are ambiguous. Operator input and newly started workflows
still go through `mkWorkflowIdentity`. Rows already in the store are read with
`readStoredWorkflowIdentity`, which builds coordinates from the exact stored
text. It refuses only when `storedIdentityProblem` finds one of these shapes:

- an empty name or an empty id, which leaves no identity to address;
- a `:` in the name or the id, because generation-scoped journal and timer ids
  join their fields with `:`, so `('b', '1:x')` at generation 0 and `('b', '1')`
  at generation 1 derive the same ids;
- an id ending in `#` followed by ASCII digits, because `#<n>` is the generation
  suffix of a rotated stream, so id `x#2` at generation 0 names the stream of
  id `x` at generation 2.

Nothing that `mkWorkflowIdentity` accepts has one of these shapes, and a test
checks this exhaustively over a small alphabet. The SQL form
`workflow_id ~ '#[0-9]+$'` and the Haskell classifier agree; a test checks that
too.

A row with an ambiguous derivation is parked, not run. Parking needs no schema
change: the row becomes `suspended` with `last_error` set to
`parked: <reason>` and no wake hint, so discovery no longer selects it. Each
park transition is logged once and counted in `keiro.workflow.parked`. Wake
sources settle their own rows and park the owner instead of throwing. A
signalled or cancelled awakeable is settled, a finished child keeps its result
and its link, and a parked recipient gets no journal append
(`JournalRefusedParked`). Collection deletes by exact stored text. It never
selects an id ending in `#<digits>`, because deleting that stream could delete
another workflow's journal. An operator finds a parked row with
`lookupStoredWorkflow`. `cancelParkedWorkflow` then settles its derived tables
(the instance row, the step-index marker, sleep timers, awakeables and the
child link) without writing to its stream.

A retired format is handled once, with its reason recorded, and is never
retried forever or dropped. A timer whose fire action throws keeps its
`firing` row with the exception in `last_error`, is counted in
`keiro.timer.fire.errors` and is requeued, and the drain continues. A sleep
timer without a generation, or one owned by a parked workflow, is
dead-lettered with its reason. A sleep timer owned by a terminal workflow is
cancelled before its payload is decoded.

A read-only preflight reports retired data before an upgrade.
`Keiro.StoredDataPreflight` and `keiro-ops preflight stored-data` count and
sample each category. They use only columns present at migration 0033, so they
run against a 0.27 or a 0.28 schema. Each statement runs in its own
transaction. The command exits 3 when a blocking category matches. The report
names the two categories it cannot detect: a retired dispatch dedupe id, and a
raw child result that is itself an object with an `ok` key.

## Scope

The park rule covers the stored shapes the 0.28 constructors refuse. It does
not cover the hyphen-boundary collision between two identities those
constructors accept. A name may contain `-` and so may an id, so name
`order-fulfillment` with id `x` and name `order` with id `fulfillment-x` share
the stream `wf:order-fulfillment-x`. Parking either one would stop workflows
0.28 runs today. That collision is handled by
[plan 365](../plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md),
which refuses to start a workflow whose stream another identity already owns
and adds a preflight category. It extends the parked representation and the
category list defined here; it does not replace them.

## One live identity per journal stream

Plan 365 adds the stream-key rule this ADR's Scope deferred. The stream-name
encoding is unchanged: a workflow still writes `wf:<name>-<id>`, so the journals
of every existing workflow stay where they are. What changes is that at most one
live identity may name a stream. The unique expression index
`keiro_workflows_stream_key`, over `workflow_name || '-' || workflow_id` and
partial on `stream_share < 2`, enforces it when an instance row is inserted. A
start whose stream another identity holds fails with `WorkflowStreamShared` and
writes nothing; a child start inside a parent's run fails the parent within its
crash budget.

Migration `0035` adds `keiro_workflows.stream_share`, which says what the row
is to its stream:

- `0`: the only identity that names the stream; every new row.
- `1`: the representative of a group that shared a stream before `0035`, the
  member with the smallest `(workflow_name, workflow_id)`. It stays in the
  unique index, so no new identity can join the group.
- `2`: another member of such a group, indexed by
  `keiro_workflows_stream_duplicate_idx`.

The migration marks every member of a pre-existing group and parks the active
ones with the representation above: `suspended`, no wake hint, and
`last_error` naming the stream. A marked row is never discovered, claimed or
resurrected, because each member has replayed the others' steps and no member
can be told to own the journal. An operator cancels it. Collection deletes a
duplicate's rows without its stream and snapshots, and holds the
representative back until no duplicate of its key remains, so the stream is
deleted with the last member. The stored-data preflight reports shared streams
as `shared-workflow-journal-stream-active` (blocking) and
`shared-workflow-journal-stream-terminal`, using only columns present at
migration 0033.

## Consequences

- An upgrade with retired data no longer wedges a worker. Each affected row
  costs one park transition, one log event and one counter increment. When a
  0.27 worker still runs during a rolling upgrade, the counter counts park
  transitions, not distinct workflows.
- Public types gained cases: `ResumeSummary.parked`, `JournalRefusedParked` and
  `ResumeWorkflowParked`. A timer fire action's synchronous exception no longer
  reaches the caller of the worker. This includes an `Error e` effect that the
  caller handled outside the worker.
- Workflow references in `keiro-ops` and `keiro-ops-http` are no longer refused
  at the input boundary. A reference the constructors accept costs no
  statement; any other costs one primary-key lookup and is "not found" when no
  row exists.
- The retired readers stay removed. Retired data is visible, bounded and
  recoverable by an operator, not readable by the runtime.
- An identity that 0.27 started is refused by 0.28 when another identity
  already holds its stream; it needs a different id. `0035` stops every active
  member of a stream already shared, including the one that was replaying its
  own steps correctly, and there is no un-park command.
- `WorkflowInstanceRow` and `WorkflowGcCandidate` gain `streamShare`, and
  `ResurrectOutcome` gains `WorkflowSharesJournalStream`. A direct
  `runWorkflow` call for a marked identity is not refused; the runtime's own
  paths never make one.
- The storage-layer schema modules stay exposed with `Text` coordinates and
  document that they bypass identity validation. A row written through them is
  classified when it is read, so it is parked visibly instead of stranded.
