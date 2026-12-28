---
type: Architecture Decision Record
title: Application publication holds shared workflow instance locks
description: Application transactions lock their roots before checking a bounded set of workflow incarnations and generations through commit.
timestamp: 2026-12-28T05:19:18Z
docId: ADR-73
status: Accepted
date: 2026-12-28
originatingPlan: docs/plans/372-guard-application-transactions-against-workflow-generation-changes.md
---

# Application publication holds shared workflow instance locks

## Context

An owner may review several runs before stopping admissions. Locking the
resource orders admissions, but rotation and collection do not take that
lock. The maximum recorded generation can be zero for a missing instance.
After collection a replacement can have the same key, generation, timestamps,
stream name and deterministic event IDs.

## Decision

Bind each review to the exact name, ID, incarnation UUID and generation.
The database assigns the UUID on insert. Updates, revival and rotation keep
it. Recreating the row starts a new lifetime. Existing reviews without this
identity need a fresh preview.

In a read-write Read Committed transaction, the owner locks all contended
application roots in a stable order and checks exact membership. Then
`Keiro.Workflow.Guard` takes shared instance locks for the whole set in
Haskell name and ID order, skipping writer-locked rows and refusing the
entire set on any miss. Fresh statements check indexed generation and
continuation evidence after each lock. Overlapping readers can proceed.
Rotation must update the instance before committing its marker and seed.

Under [ADR-27](0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md)
a journal writer can already hold lifecycle, step and store locks when it
needs the instance. Taking those locks inside the guard would invert that
order. Restrict the continuation to selected reads and application writes.
Do not chain guards, acquire later roots or call workflow mutations.

Collection must commit its permanent reservation and exclusive owner on
the same instance before deleting snapshots or streams. A guard blocks
that reservation or sees a busy or reserved row. Only a confirmed failure
permits automatic release of the owner. A timeout cannot prove the old
worker has stopped deleting by name. Follow the
[recovery procedure](../user/migrations.md#reviewed-workflow-cancellation-and-collection)
for an abandoned claim.

## Consequences

Shared locks can delay even ordinary instance updates. Bound the review
to 100 distinct pairs and end the transaction promptly on refusal. Earlier
locks survive a typed refusal. The application owns membership, admission,
authorization and receipt recovery. Only commit publishes the writes.
The guard cannot promise that a missing step stays absent or that a saved
observation remains current after the transaction ends.
