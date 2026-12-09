---
type: Improvement Request
title: Claim outbox rows in enqueue order when created_at ties
description: >-
  Order outbox claims and head-of-line checks by an enqueue sequence instead of
  (created_at, outbox_id), so rows enqueued in one transaction publish in the order they
  were enqueued now that producer outbox ids are SHA-256-derived UUIDs.
timestamp: 2026-12-08T23:45:18Z
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-06T05:45:00Z
requestId: IR-71
status: completed
plan: docs/plans/356-claim-outbox-rows-in-enqueue-order-with-an-enqueue-sequence-to-fulfill-ir-71.md
completedAt: 2026-12-08T23:45:18Z
origin: mori://shinzui/meibo
acceptanceCriteria:
  - id: AC-1
    statement: Rows enqueued with one message key in one transaction are claimed and published in enqueue order under PerKeyHeadOfLine.
    verification: In a keiro-postgres test, enqueue at least eight producer rows with the same key in one transaction, drain them with a claim limit of 3, and observe that the published sequence equals the enqueue sequence for several different event payloads (so the outbox ids sort differently).
  - id: AC-2
    statement: PerSourceStream also publishes rows enqueued in one transaction in enqueue order.
    verification: Repeat AC-1 with distinct keys under PerSourceStream and observe enqueue order across keys.
  - id: AC-3
    statement: A failed row still blocks only the rows enqueued after it under the head-of-line policies.
    verification: Fail the third row of an AC-1 batch and observe that rows enqueued before it are published, and rows after it with the same key (PerKeyHeadOfLine) or any key (PerSourceStream) wait until it is resolved.
  - id: AC-4
    statement: An existing database migrates without changing the relative order of its unsent rows.
    verification: Migrate a store holding pending rows with distinct created_at values and observe that they publish in their previous (created_at) order.
  - id: AC-5
    statement: The OrderingPolicy documentation states the ordering key and drops the created_at caveat that no longer applies.
    verification: Read the haddock on OrderingPolicy in Keiro.Outbox.Types.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-06T05:45:00Z
    document_timestamp: 2026-12-06T05:45:00Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: >-
      Author review after observing the reordering on the Labs meibo.v1 topic
      (mori://tan/tan-ng-labs/plans/27-deploy-meibo-as-the-labs-directory, M4). The claim and
      head-of-line SQL was read in keiro/src/Keiro/Outbox/Schema.hs and the identity
      derivation in keiro/src/Keiro/Outbox/Identity.hs at keiro 7bdbd269 (version
      0.26.0.0), which Meibo runs through keiro-runtime generation 12. No keiro test was run.
---

# Claim outbox rows in enqueue order when created_at ties

## Status

Completed on `master` for the upcoming 0.28.0.0 release. The maintainer declined the requested 0.26.x backport.

Raised by `mori://shinzui/meibo` while deploying it on Labs under
`mori://tan/tan-ng-labs/plans/27-deploy-meibo-as-the-labs-directory`. No `meibo.v1`
consumer exists yet, so nothing is wrong downstream today. The first consumer either
needs this fix or must order every record by its source position itself.

## Observation

Meibo's publisher started on Labs with `from-beginning` and enqueued its 42-event
backlog. `enqueueOutboxBatch` in Meibo reads up to 100 events and writes all of their
outbox rows and its checkpoint in one transaction. Meibo publishes sequentially, one
record at a time, waiting for each delivery report. Even so, the `meibo.v1` topic
(one partition) received the records in an order unrelated to the event log. By
offset, the `keiro-source-global-position` headers read
`14, 29, 39, 34, 16, 7, 36, 11, 15, 3, …, 12, 6`.

Per-key order was also broken. Eight message keys had records out of order:
- a principal's `credential.linked` was published before its `principal.registered`;
- an organization's eight `org.member.added` records came out permuted;
- for one principal, a handle rename and its revert, source positions 41 and 42,
  reached the topic as 42 then 41. A consumer applying records in topic order ends
  with the temporary handle.

Nothing was lost or duplicated: 44 records, 44 distinct message ids, and every source
position once. Single changes enqueued in separate passes publish in order.

## Cause

Every ordering decision in `keiro/src/Keiro/Outbox/Schema.hs` uses
`(created_at, outbox_id)`:
- the candidate `ORDER BY r.created_at, r.outbox_id` in `claimSql`;
- the `earlier` comparisons in the `PerKeyHeadOfLine` and `PerSourceStream`
  pre- and post-filters;
- the final `ORDER BY claim_created_at, outbox_id`;
- `listOutbox`.

`created_at` is transaction-start time, so every row enqueued in one transaction
ties. The tie then falls to `outbox_id`. Since the deterministic producer identity
(`Keiro.Outbox.Identity`), `outbox_id` is the first 128 bits of a SHA-256 over the
producer's source, name, source event id and emission index. Ordering by it is
effectively random.

The `OrderingPolicy` haddock does note a `created_at` caveat, but only for
*concurrent* enqueues through escape hatches. The case here is the ordinary
producer path writing a batch in one transaction, which the documentation
presents as ordered ("delivers every fact about one subject in production order",
as Meibo's `partitionKey` comment puts it).

## Why this is a Keiro request

The ordering policy is Keiro's contract. A producer cannot work around it reliably.
Enqueueing one event per transaction gives each row its own `created_at`, but ties at
microsecond resolution still fall back to the hash. It also gives up the atomic
batch-plus-checkpoint write that `enqueueOutboxBatch` relies on.

## Requested outcome

- Give each outbox row an enqueue sequence that increases in insertion order within
  a transaction, for example `enqueue_seq bigint GENERATED ALWAYS AS IDENTITY`,
  indexed for the claim. Use it in every ordering decision listed under Cause.
- `source_global_position` would fix event-sourced producers, but rows enqueued
  outside a producer have none, so a sequence is the general key.
- Migrate existing rows by assigning the sequence in
  `(created_at, source_global_position NULLS LAST, outbox_id)` order. That
  preserves today's order wherever `created_at` differs, and repairs ties for
  producer rows.
- Ship it in a 0.26.x patch so the keiro-runtime cohort
  (`mori://shinzui/haskell-nix`) can retain it without a minor-version move.

## Out of scope

- Cross-partition ordering. Kafka promises order only within a partition, and that
  is the scope of `PerKeyHeadOfLine`.
- Republishing or reordering records already on a topic.
