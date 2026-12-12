---
type: Architecture Decision Record
title: Outbox publication follows enqueue sequence
description: Claims and head-of-line checks use a database-assigned sequence to preserve insertion order within a transaction.
timestamp: 2026-12-12T03:30:00Z
docId: ADR-68
status: Accepted
date: 2026-12-08
originatingPlan: docs/plans/356-claim-outbox-rows-in-enqueue-order-with-an-enqueue-sequence-to-fulfill-ir-71.md
---

# Outbox publication follows enqueue sequence

## Context

Rows inserted together share a transaction-start timestamp. Breaking ties with
a hash-derived producer ID put a rename and its revert on one Kafka partition
in reverse order. A consumer applying that partition in order would retain
the wrong handle (IR-71).

## Decision

PostgreSQL assigns each inserted row an identity sequence. Use that sequence
for candidate selection, predecessor checks, claim results and source listings.
Keep `created_at` for operational timing and `outbox_id` for stable identity.
A replay retains the existing row's position. Sequence gaps are harmless.

Finalization is fenced on the claim (plan 362, BUG-5). A claim increments
`attempt_count` and returns it. Every finalize statement (sent, batch sent,
rejected, failed, dead, skipped) matches `outbox_id`, `status = 'publishing'` and
that `attempt_count`, so a publisher whose row was reclaimed and claimed again
changes nothing. Only a claim and the fenced skip, which undoes its own claim's
increment, may write `attempt_count`. An operator replay or repair must never
lower it, or a stale publisher's fence could match again.

## Consequences

A serial publisher can deliver one ordered group's rows in insertion order
within a transaction. A transaction with a higher number can commit first,
so callers requiring strict order across transactions must serialize enqueues.
The batch callback must preserve order when sending to the broker.

Migration `0034` takes an exclusive lock on `keiro.keiro_outbox` with its first
statement and holds it while it rewrites every retained row and rebuilds three
indexes. Every transaction that enqueues, publishes or inspects the outbox waits for
that whole time, so the cutover stops publishers and either stops or accepts
stalled enqueuers, and shrinks the table first with `outbox gc-sent`. It waits at
most five seconds for the lock (a transaction-local `lock_timeout`) and then fails
with `55P03` having changed nothing. The timeout bounds the wait, not the hold. The
schema fingerprint records the column's identity, so a sequence that stopped
numbering rows is drift (plan 362, F26).

A source position exists only for some producers. A wall-clock timestamp can
tie or move backward. Splitting a batch into one transaction per event would
add commit overhead and prevent the caller from atomically checkpointing the
whole batch.
