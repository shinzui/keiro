---
type: Reference
title: Durable Outbox
description: Reference durable outgoing integration handoff, ordering, dead letters, and publishing.
docId: DOC-16
tags: [keiro, outbox, integration-events, reference]
generated:
  by: human:nadeem
  at: 2026-09-18T04:06:27Z
timestamp: 2026-12-08T23:45:18Z
---

# Durable Outbox

The `Keiro.Outbox` module gives an application a durable handoff
between "this service has decided to publish an integration event" and
"this service has actually published it to Kafka". Without an outbox,
publishing inline would either (a) commit a domain event and then crash
before the Kafka publish — losing the integration event — or (b)
publish to Kafka before the domain event is committed — leaking events
that did not happen.

The outbox solves both. A producer-subscription writes one
`keiro.keiro_outbox` row per mapped private event in the same Postgres
transaction that advances its subscription checkpoint. A separate
publisher worker drains the rows into Kafka and marks each row sent,
rejected, retryable, or dead.

Publish semantics are **at-least-once**: if the publisher crashes after
Kafka acknowledges a record but before the row is marked sent, the
retry will republish the same payload with the same `messageId`. The
receiving inbox ([EP-21 idempotent inbox][inbox]) is responsible for
deduplication.

[inbox]: ./inbox.md

## The canonical pipeline

```
  command  →  private domain event  →  IntegrationProducer  →  keiro_outbox row
                                                                       │
                                                                       ▼
                                                              publishClaimedOutbox
                                                                       │
                                                                       ▼
                                                                     Kafka
```

1. A command commits a private domain event to the local event store.
2. A checkpointed `IntegrationProducer` subscription reads each
   recorded private event, maps it to a public
   `IntegrationEventDraft`, derives deterministic outbox and message IDs
   from the producer/source-event coordinates, and writes one `keiro.keiro_outbox` row in the same transaction
   that advances its subscription cursor.
3. The publisher worker (`publishClaimedOutbox`) claims rows with
   `FOR UPDATE SKIP LOCKED` plus a configurable ordering policy,
   publishes each claimed batch via a caller-supplied function, and
   marks each row sent, rejected, or failed. A separate maintenance pass
   (`outboxMaintenancePass`) reclaims crashed-worker rows and samples
   the backlog gauge.

The producer subscription never publishes to Kafka directly; the
outbox row is the durable handoff. This places `attempt_count`, transient
`last_error`, terminal rejection audit fields, and per-row status into first-class SQL
and gives operators a single place to inspect what is pending.

## The escape hatch

Sagas and process managers that need to emit an integration event
without an intermediate domain event can call `enqueueIntegrationEventTx`
inside the transaction passed to `runCommandWithSqlEvents`:

```haskell
runCommandWithSqlEvents options validatedEventStream targetStream cmd $ \_events _appendResult -> do
  outboxId <- liftIO V7.genUUID
  enqueueIntegrationEventTx (OutboxId outboxId) integrationEvent
```

This is intentionally a single primitive, not a workflow — anything
beyond an inline emit should go through the canonical
`IntegrationProducer` path so the row carries `sourceEventId` and
`sourceGlobalPosition`.

For work this service owes *itself* rather than a public event another
context consumes, reach for a [work queue](work-queues.md) instead — but
note the tradeoff: a PGMQ enqueue is not atomic with the event append,
while an outbox row is.

## Ordering policy

The publisher claims rows in database-assigned `enqueue_seq` order. Within one
transaction, this follows insertion order. Across concurrent transactions, a
higher sequence can become visible first. Serialize enqueues to the same
ordered group when commit order matters.

The publisher worker enforces a configurable ordering policy at claim
time. The default is **per-key head-of-line blocking**: within a
`source`, a non-terminal row with key `k` blocks every later row with
the same key. Rows with `key = Nothing` bypass the block (Kafka does
not promise cross-key order for null-keyed records).

| Policy             | Behaviour                                                     | When to choose                                                            |
|--------------------|---------------------------------------------------------------|---------------------------------------------------------------------------|
| `PerKeyHeadOfLine` | Default. One stuck row blocks only its key.                   | The common case where `key = aggregate_id`.                               |
| `PerSourceStream`  | Any non-terminal row blocks every later row in the source.    | Ordering matters across keys (rare).                                      |
| `StopTheLine`      | First transient failure halts; rejection releases the suffix. | Correctness requires manual review on every retryable transport failure.  |
| `BestEffort`       | Failed rows do not block later rows.                          | Events have no per-key or causal relationship; explicit opt-in only.      |

Skipping a failed row and publishing a later row with the same Kafka
key silently violates per-partition order — consumers would see
`OrderShipped` arrive before `OrderPaid` for the same order, lifecycle
projections would apply updates to non-existent rows, and log-compacted
topics would record a permanently lossy view. Per-key head-of-line is
the default because it contains blast radius to one aggregate.

`publishClaimedOutbox` hands a claimed batch to the publish callback in
claim order. For ordered policies, the callback must not report a later
same-key record as delivered after reporting an earlier same-key record
failed. If a row fails, keiro marks the successful prefix sent, marks
the failed pivot retryable or dead, and returns the suffix to retryable
state without consuming an attempt.

A `PublishRejected` outcome is terminal rather than failed. It releases later rows in
the same ordered group, including under `StopTheLine`, because retry cannot repair a
publisher's intentional permanent refusal.

## Terminal rejection

Use `PublishRejected` when the transport has intentionally and permanently refused a
message: for example, an invalid destination, authorization denial, or a sink that
cannot represent the event. It is not a broker acknowledgement and it is not retry
exhaustion.

Construct rejection data through `mkPublishRejection`:

```haskell
case mkPublishRejection
  "unsupported.sink"
  (Just "the sink does not accept this event type") of
  Left validationError -> handleConfigurationError validationError
  Right rejection -> pure (row ^. #outboxId, PublishRejected rejection)
```

The stable code is 1–64 lowercase ASCII characters matching
`[a-z][a-z0-9._-]*`. Optional detail must be non-empty and at most 1024 UTF-8
bytes. Invalid values are rejected before a database statement; Keiro does not trim,
lowercase, or truncate them.

A committed rejection changes only a row still in `publishing` to `rejected`, stores
`rejected_at`, `rejection_code`, and optional `rejection_detail`, and retains the row
for audit. It schedules no retry, consumes no additional attempt, is excluded from
backlog and stale-publisher recovery, and is not removed by sent-row garbage
collection. `OutboxPublishSummary.rejected` and the unlabelled
`keiro.outbox.rejected` counter count only conditional updates that committed.

The callback still has at-least-once semantics. Sent, rejected, failed, and skipped
marks for one claimed batch commit in one PostgreSQL transaction, but the external
transport call happens first. If the process or finalization transaction fails after
that call, stale-claim recovery makes the row eligible and the callback may receive the
same `messageId` again. Transport adapters must make both delivery and rejection
decisions idempotent by message identity.

Every mark is fenced on the claim. The worker finalizes with the `OutboxClaim`
(`outboxClaim row`) of the row it was handed, which carries the `attempt_count` the
claim returned. A mark changes the row only while it is still `publishing` under that
attempt. Suppose a slow publisher outlives `publishingTimeout`, maintenance reclaims
its row, and another publisher claims it. The slow publisher's late mark then changes
nothing, and the current claim finalizes normally. Code that calls the finalize
functions directly must pass the claim it received; never lower `attempt_count` by
hand, or a stale publisher's mark could match again.

## Auto dead-letter

A row that fails `maxAttempts` consecutive times (default 10) is
transitioned to a terminal `dead` status. Dead rows are not claimed and
no longer block their key. They remain in the table for operator
inspection:

```sql
SELECT * FROM keiro.keiro_outbox WHERE status = 'dead';
```

Without a terminal state, an unclassified repeatedly failing row would freeze its key
indefinitely. A transport adapter should return `PublishRejected` when it knows the
refusal is permanent; `PublishFailed` remains retryable and eventually becomes `dead`
at the attempt ceiling.

## Backoff

`OutboxPublishOptions.backoff :: BackoffSchedule` controls how
`next_attempt_at` is set after a failure:

```haskell
ConstantBackoff 2   -- 2 second delay between every retry
ExponentialBackoff (ExponentialBackoffOptions 1 60 2.0)
  -- 1s, 2s, 4s, 8s, … capped at 60s
```

## Maintenance

Schedule `outboxMaintenancePass defaultMaintenanceOptions metrics` on a
separate, slower interval than publish passes. Maintenance owns two
tasks that are deliberately off the publish hot path:

- reclaim rows left in `publishing` after a crashed worker, using
  `publishingTimeout`
- record the `keiro.outbox.backlog` gauge

Use `sampleOutboxBacklog metrics` when you only want to record the
backlog gauge without running the crash-reclaim sweep.

### Listing a source

`keiro-ops outbox list --source SOURCE [--status S] [--destination D] [--limit N]
[--after SEQ]` sends one bounded query (`listOutboxPage`) and returns at most `N` rows
(default 100) in `enqueue_seq` order. To read the next page, pass the last row's
`seq` (JSON `enqueue_seq`) as `--after`; over HTTP the option is `?after=`. How much a
listing reads depends on the status:

- `pending`, `publishing` or `failed`: a partial index over non-terminal rows is
  already in sequence order, so the scan stops after `N` matches. A `--destination`
  filter is applied along that scan, bounded by the non-terminal backlog.
- `sent`, `dead`, `rejected`, or no status: no index has this order. PostgreSQL reads
  the source's retained rows and keeps the best `N` in a bounded top-N sort. Memory
  and returned rows are bounded by `N`; rows examined grow with what the source
  retains, which `outbox gc-sent` bounds. Over HTTP the statement timeout bounds the
  rest and surfaces as `500 store_error`.

`listOutbox` loads every row of a source and is for tests and benchmarks.

## The Kafka conversion

`Keiro.Outbox.Kafka.outboxRowToKafkaRecord` converts an `OutboxRow` to
a transport-neutral `KafkaProducerRecord`:

```haskell
data KafkaProducerRecord = KafkaProducerRecord
  { topic   :: !Text
  , key     :: !(Maybe ByteString)
  , payload :: !ByteString
  , headers :: ![(ByteString, ByteString)]
  }
```

`keiro` itself does not depend on `hw-kafka-client` or
`kafka-effectful` so the library stays free of librdkafka system-library
requirements. An integration-level adapter (see EP-22) bridges
`KafkaProducerRecord` to `Kafka.Producer.Types.ProducerRecord` inside
its own dependency scope.

The mapping is:

- `topic` ← `IntegrationEvent.destination`
- `key` ← UTF-8 of `IntegrationEvent.key` (`Nothing` is round-robin)
- `payload` ← `integrationPayload`
- `headers` ← UTF-8 of `integrationHeaders`

Integration payload compatibility is coordinated across producer and consumer
deployments. See
[Deploy Ordering](deploy-ordering.md#7-coordinate-integration-contracts-manually)
before changing a live integration contract.

## Schema and storage

The outbox table is created by `keiro-migrate` from the native Keiro component's
embedded `0002-keiro-outbox.sql` migration and extended by later migrations.
This is an excerpt of the current storage shape, not standalone migration SQL:

```sql
CREATE TABLE keiro.keiro_outbox (
  outbox_id UUID PRIMARY KEY,
  message_id TEXT NOT NULL,
  source TEXT NOT NULL,
  destination TEXT NOT NULL,
  message_key TEXT,
  -- … envelope columns …
  status TEXT NOT NULL DEFAULT 'pending',
  attempt_count BIGINT NOT NULL DEFAULT 0,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_error TEXT,
  published_at TIMESTAMPTZ,
  rejected_at TIMESTAMPTZ,
  rejection_code TEXT,
  rejection_detail TEXT,
  enqueue_seq BIGINT GENERATED ALWAYS AS IDENTITY,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (source, message_id)
);
```

The supporting indexes:

- `keiro_outbox_pending_idx` on `(status, next_attempt_at, created_at)`
  — backs the claim query's filter.
- `keiro_outbox_head_of_line_idx` on `(source, message_key, enqueue_seq)`
  partial `WHERE status NOT IN ('sent', 'dead', 'rejected') AND message_key IS NOT NULL`
  — backs the per-key head-of-line predicate.
- `keiro_outbox_claim_order_idx` on `(enqueue_seq)` partial
  `WHERE status IN ('pending', 'failed')` — backs the claim ordering.
- `keiro_outbox_source_order_idx` on `(source, enqueue_seq)` partial
  `WHERE status NOT IN ('sent', 'dead', 'rejected')` — backs the `PerSourceStream`
  head-of-line predicate.
- `keiro_outbox_sent_gc_idx` on `(published_at)` partial `WHERE status = 'sent'`
  — backs `garbageCollectSent`.

Both `outbox_id` and `(source, message_id)` are unique. The canonical
`enqueueProducerEventTx producer recorded 0 draft` helper returns
`ProducerInserted`, `ProducerDuplicateIdentical`, or `ProducerIdentityConflict`.
It derives a UUIDv8 outbox ID and an opaque `<namespace>_v1_<sha256>` message ID
from producer source/name, recorded event ID, and emission index. Use zero for
today's single-draft mapper. Validate the non-empty namespace with
`mkIntegrationProducer` before starting the subscription.

Missing draft source event ID/global position default from `recorded`; explicit
overrides participate in drift detection. Timestamps are truncated to whole
microseconds before storage. Payload comparison is byte-exact; attributes use
canonical JSON, so object key order does not matter. Destination, key, event
schema, MIME text, time, causal/trace data, attributes, and provenance are all
compared on replay. Conflicts report field classes without payload or metadata
values and never overwrite the retained row or its publication state.

Compose enqueue and checkpoint writes in one transaction. On conflict, call
`Tx.condemn` and return the outcome so the checkpoint rolls back; after the
transaction runner returns, call `recordProducerEnqueueOutcome metrics outcome`
once to emit `keiro.outbox.identity.conflict`. Keeping observation outside SQL
prevents serialization retries from multiplying counters. Run with Kiroku's
normal retrying transaction runner; callers selecting repeatable-read or
serializable isolation must retry serialization failures.

The fresh insert needs one SQL statement. A replay adds a locking read through
the two unique indexes and compares the retained envelope. It does not update
`created_at`, status, retry counters, or rejection audit fields. A duplicate keeps its original enqueue sequence.

Suppression lasts while the row is retained. After successful-row garbage
collection, replay can reinsert and republish with the same message ID;
downstream inbox retention must cover the desired replay horizon. Rejected
rows remain retained and cannot be revived by producer replay.

### Migrating existing producers

The helper signature is source-incompatible: replace caller-generated
`OutboxId` and the outer `Eff` preparation with the recorded event plus stable
emission index, and handle the typed result. `enqueueIntegrationEventTx`
continues to accept caller-owned envelopes. `freshIntegrationEvent` creates a
new TypeID. For source-event replay identity, use `enqueueProducerEventTx`.

There is no automatic bridge from historical random message IDs. Before
switching an existing subscription, drain in-flight old attempts and preserve
its committed checkpoint; do not replay pre-cutover history under the new policy
without an application-owned identity mapping or downstream reconciliation.
Keep source, producer name, namespace, and emission-index assignments stable.
Version a producer deliberately when changing its mapping, after assessing
consumer deduplication and re-publication impact. No database migration is needed.
See [ADR-42](../adr/0042-producer-outbox-identity-is-a-versioned-source-event-contract.md)
for the frozen encoding and vector.

## A worked example

```haskell
import Hasql.Transaction qualified as Tx
import Keiro.Outbox
import Keiro.Integration.Event
import Keiro.Telemetry (KeiroMetrics)
import Kiroku.Store.Transaction (runTransaction)

-- 1. Define the producer subscription.
ordersIntegrationProducer :: IntegrationProducer OrderEvent
ordersIntegrationProducer = IntegrationProducer
  { name = "ordering-integration-producer"
  , source = "ordering"
  , messageIdPrefix = "msg"
  , tracePolicy = PreserveDraftTrace
  , mapEvent = \recorded -> \case
      OrderSubmitted orderId quantity ->
        Just IntegrationEventDraft
          { destination = "billing.orders.v1"
          , key = Just orderId
          , eventType = "OrderSubmitted"
          , schemaVersion = 1
          , contentType = ApplicationJson
          , schemaReference = Just SchemaReference
              { registry = Nothing
              , subject = Just "billing.orders.v1.OrderSubmitted"
              , version = Nothing
              , schemaId = Nothing
              , fingerprint = Nothing
              }
          , sourceEventId = Just (recorded ^. #eventId)
          , sourceGlobalPosition = Just (recorded ^. #globalPosition)
          , payloadBytes = Lazy.toStrict (Aeson.encode (orderSubmittedJson orderId quantity))
          , occurredAt = recorded ^. #createdAt
          , causationId = Nothing
          , correlationId = Nothing
          , traceContext = Nothing
          , attributes = Nothing
          }
      _ -> Nothing
  }

-- 2. The producer subscription enqueues and checkpoints in one transaction.
--    Validate the producer once with mkIntegrationProducer at startup.
handleOrderEvent :: Maybe KeiroMetrics -> RecordedEvent -> OrderEvent -> Eff es ()
handleOrderEvent metrics recorded event =
  for_ ((ordersIntegrationProducer ^. #mapEvent) recorded event) $ \draft -> do
    outcome <- runTransaction $ do
      outcome <- enqueueProducerEventTx ordersIntegrationProducer recorded 0 draft
      saveCheckpoint (recorded ^. #globalPosition) -- application-owned
      case outcome of
        ProducerIdentityConflict {} -> Tx.condemn -- roll back the checkpoint too
        _ -> pure ()
      pure outcome
    recordProducerEnqueueOutcome metrics outcome
    -- On ProducerIdentityConflict, halt or dead-letter rather than advancing.

-- 3. The publisher worker drains rows into Kafka.
runPublisher :: Eff es ()
runPublisher = void $
  publishClaimedOutbox
    (\rows -> traverse publishOne rows)
    defaultPublishOptions
    Nothing
  where
    publishOne row = do
      outcome <- liftIO (kafkaProduce (outboxRowToKafkaRecord row))
      pure (row ^. #outboxId, outcome)

-- 4. A slower maintenance worker reclaims crashed publishers and samples backlog.
runOutboxMaintenance :: Eff es ()
runOutboxMaintenance = void $
  outboxMaintenancePass
    defaultMaintenanceOptions
    Nothing
```

A future schema-registry adapter populates `schemaReference` (and may
swap `contentType` to Avro or Protobuf). The envelope already carries
every field a registry needs, so no further migration is required.

## Trace policy adoption

Every `IntegrationProducer` now requires `tracePolicy`. Use `PreserveDraftTrace`
for existing deployments. To derive missing message context from a source event,
choose `DeriveTraceAfter cutoff`: only the recorded event's global position strictly
above the cutoff is eligible. Explicit draft context always wins, including malformed
values. Draft provenance overrides do not affect eligibility. The cutoff and producer
source/name must be durable application configuration tied to the store identity.

Pause every producer worker for that identity and drain in-flight transactions.
Pause source writers and drain pending appends before reading a committed global-position
high-water mark. Persist that mark, upgrade every producer worker to policy-aware code
using the same cutoff, then resume writers and workers. An empty store can adopt zero
before writers start. Never recompute the cutoff at startup or advance it later.

After activation, rollback requires a policy-aware binary with the same cutoff;
a pre-policy binary must remain stopped for that producer. Pausing workers is safe.
Disabling derivation after eligible enqueues changes frozen content and causes
`ProducerIdentityConflict [TraceField]`. Garbage collection does not reset the rule.
Trace headers remain part of strict producer content comparison.

A configured publisher tracer opens one root send span per publish call, linking
at most 128 valid row creation contexts. Uniform batches use `send <destination>`;
mixed batches use `send` with destinations on links. Larger batches omit per-message
span attributes. `messaging.batch.message_count` reports batch size and
`keiro.outbox.links.dropped` reports additional valid contexts. Kafka headers always
carry the stored creation context. The inline enqueue API has no source event;
capture context before its transaction and supply the same value on replay.
