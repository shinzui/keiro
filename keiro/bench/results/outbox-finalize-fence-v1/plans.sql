-- Plan shapes for plan 362 (Validation, "Performance"), run against the database
-- seeded by seed.sql. Every statement is PREPAREd, as hasql prepares it, and
-- plan_cache_mode forces the generic plan PostgreSQL may switch to after five
-- executions. EXPLAIN ANALYZE of an UPDATE runs inside a rolled-back transaction.
\set ON_ERROR_STOP 1
SET plan_cache_mode = force_generic_plan;

-- Claim 32 pending rows, as claimOutboxBatch does.
UPDATE keiro.keiro_outbox SET status = 'publishing', attempt_count = attempt_count + 1
WHERE outbox_id IN (SELECT outbox_id FROM keiro.keiro_outbox
                    WHERE status = 'pending' ORDER BY enqueue_seq LIMIT 32);
SELECT array_agg(outbox_id) AS ids, array_agg(attempt_count) AS attempts,
       (array_agg(outbox_id))[1] AS one_id, (array_agg(attempt_count))[1] AS one_attempt
FROM keiro.keiro_outbox WHERE status = 'publishing' \gset

\echo '=== finalize batch: old markSentBatchStmt'
PREPARE old_batch(uuid[], timestamptz) AS
  UPDATE keiro.keiro_outbox
  SET status = 'sent', published_at = $2, last_error = NULL, updated_at = $2
  WHERE outbox_id = ANY($1) AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_batch(:'ids', now()); ROLLBACK;

\echo '=== finalize batch: new markSentBatchStmt'
PREPARE new_batch(uuid[], bigint[], timestamptz) AS
  UPDATE keiro.keiro_outbox AS o
  SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
  FROM unnest($1::uuid[], $2::bigint[]) AS claim(outbox_id, attempt_count)
  WHERE o.outbox_id = claim.outbox_id
    AND o.attempt_count = claim.attempt_count
    AND o.status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE new_batch(:'ids', :'attempts', now()); ROLLBACK;

\echo '=== finalize single row: old markSentStmt'
PREPARE old_one(uuid, timestamptz) AS
  UPDATE keiro.keiro_outbox
  SET status = 'sent', published_at = $2, last_error = NULL, updated_at = $2
  WHERE outbox_id = $1 AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_one(:'one_id', now()); ROLLBACK;

\echo '=== finalize single row: new markSentStmt'
PREPARE new_one(uuid, bigint, timestamptz) AS
  UPDATE keiro.keiro_outbox
  SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
  WHERE outbox_id = $1 AND attempt_count = $2 AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE new_one(:'one_id', :'one_attempt', now()); ROLLBACK;

-- Return the claimed rows to pending so the listings see the seeded split.
UPDATE keiro.keiro_outbox SET status = 'pending', attempt_count = 0 WHERE status = 'publishing';
SELECT enqueue_seq AS outbox_middle FROM keiro.keiro_outbox ORDER BY enqueue_seq OFFSET 100000 LIMIT 1 \gset

\set outbox_columns 'outbox_id, message_id, source, destination, message_key, event_type, schema_version, content_type, schema_registry, schema_subject, schema_version_ref, schema_id, schema_fingerprint, source_event_id, source_global_position, causation_id, correlation_id, traceparent, tracestate, payload_bytes, attributes, occurred_at, status, attempt_count, next_attempt_at, last_error, published_at, rejected_at, rejection_code, rejection_detail, created_at, updated_at, enqueue_seq'

\echo '=== outbox list: old listOutboxStmt (every row of the source)'
PREPARE old_outbox(text) AS SELECT :outbox_columns FROM keiro.keiro_outbox WHERE source = $1 ORDER BY enqueue_seq;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_outbox('perf.source');

\echo '=== outbox list page: status pending'
PREPARE page_pending(text, bigint, text, bigint) AS SELECT :outbox_columns FROM keiro.keiro_outbox
  WHERE source = $1 AND enqueue_seq > $2 AND status = 'pending' AND ($3::text IS NULL OR destination = $3) ORDER BY enqueue_seq LIMIT $4;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE page_pending('perf.source', 0, NULL, 100);

\echo '=== outbox list page: status sent'
PREPARE page_sent(text, bigint, text, bigint) AS SELECT :outbox_columns FROM keiro.keiro_outbox
  WHERE source = $1 AND enqueue_seq > $2 AND status = 'sent' AND ($3::text IS NULL OR destination = $3) ORDER BY enqueue_seq LIMIT $4;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE page_sent('perf.source', 0, NULL, 100);

\echo '=== outbox list page: no status'
PREPARE page_any(text, bigint, text, bigint) AS SELECT :outbox_columns FROM keiro.keiro_outbox
  WHERE source = $1 AND enqueue_seq > $2 AND ($3::text IS NULL OR destination = $3) ORDER BY enqueue_seq LIMIT $4;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE page_any('perf.source', 0, NULL, 100);

\echo '=== outbox list page: no status, after the middle of the source'
EXPLAIN (ANALYZE, BUFFERS) EXECUTE page_any('perf.source', :outbox_middle, NULL, 100);

\set inbox_columns 'source, dedupe_key, message_id, source_event_id, source_global_position, destination, event_type, schema_version, content_type, schema_registry, schema_subject, schema_version_ref, schema_id, schema_fingerprint, causation_id, correlation_id, traceparent, tracestate, kafka_topic, kafka_partition, kafka_offset, payload_bytes, attributes, occurred_at, status, received_at, completed_at, failed_at, last_error, attempt_count'

\echo '=== inbox list: old listBySourceStmt (every row of the source)'
PREPARE old_inbox(text) AS SELECT :inbox_columns FROM keiro.keiro_inbox WHERE source = $1 ORDER BY received_at, dedupe_key;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_inbox('perf.source');

\echo '=== inbox list page: no status'
PREPARE inbox_any(text, text, bigint) AS SELECT :inbox_columns FROM keiro.keiro_inbox
  WHERE source = $1 AND dedupe_key > $2 ORDER BY dedupe_key LIMIT $3;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE inbox_any('perf.source', '', 100);

\echo '=== inbox list page: status completed'
PREPARE inbox_completed(text, text, bigint) AS SELECT :inbox_columns FROM keiro.keiro_inbox
  WHERE source = $1 AND dedupe_key > $2 AND status = 'completed' ORDER BY dedupe_key LIMIT $3;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE inbox_completed('perf.source', '', 100);

\echo '=== inbox list page: status failed'
PREPARE inbox_failed(text, text, bigint) AS SELECT :inbox_columns FROM keiro.keiro_inbox
  WHERE source = $1 AND dedupe_key > $2 AND status = 'failed' ORDER BY dedupe_key LIMIT $3;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE inbox_failed('perf.source', '', 100);

\echo '=== inbox list page: no status, after the middle of the source'
EXPLAIN (ANALYZE, BUFFERS) EXECUTE inbox_any('perf.source', 'key-0100000', 100);
