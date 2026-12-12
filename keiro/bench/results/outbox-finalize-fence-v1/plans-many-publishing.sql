-- Supplement to plans.sql: the same finalize statements when `publishing` is not
-- selective. All 10,000 pending rows are claimed and the table re-analyzed, so the
-- planner cannot start from the status index; 32 of the claims are finalized.
\set ON_ERROR_STOP 1
SET plan_cache_mode = force_generic_plan;
UPDATE keiro.keiro_outbox SET status = 'publishing', attempt_count = attempt_count + 1 WHERE status = 'pending';
ANALYZE keiro.keiro_outbox;
SELECT array_agg(outbox_id) AS ids, array_agg(attempt_count) AS attempts, (array_agg(outbox_id))[1] AS one_id, (array_agg(attempt_count))[1] AS one_attempt
FROM (SELECT outbox_id, attempt_count FROM keiro.keiro_outbox WHERE status = 'publishing' ORDER BY enqueue_seq LIMIT 32) AS claimed \gset

\echo '=== finalize batch (10,000 publishing): old markSentBatchStmt'
PREPARE old_batch(uuid[], timestamptz) AS
  UPDATE keiro.keiro_outbox SET status = 'sent', published_at = $2, last_error = NULL, updated_at = $2
  WHERE outbox_id = ANY($1) AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_batch(:'ids', now()); ROLLBACK;

\echo '=== finalize batch (10,000 publishing): new markSentBatchStmt'
PREPARE new_batch(uuid[], bigint[], timestamptz) AS
  UPDATE keiro.keiro_outbox AS o SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
  FROM unnest($1::uuid[], $2::bigint[]) AS claim(outbox_id, attempt_count)
  WHERE o.outbox_id = claim.outbox_id AND o.attempt_count = claim.attempt_count AND o.status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE new_batch(:'ids', :'attempts', now()); ROLLBACK;

\echo '=== finalize single row (10,000 publishing): old markSentStmt'
PREPARE old_one(uuid, timestamptz) AS
  UPDATE keiro.keiro_outbox SET status = 'sent', published_at = $2, last_error = NULL, updated_at = $2
  WHERE outbox_id = $1 AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_one(:'one_id', now()); ROLLBACK;

\echo '=== finalize single row (10,000 publishing): new markSentStmt'
PREPARE new_one(uuid, bigint, timestamptz) AS
  UPDATE keiro.keiro_outbox SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
  WHERE outbox_id = $1 AND attempt_count = $2 AND status = 'publishing';
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE new_one(:'one_id', :'one_attempt', now()); ROLLBACK;

UPDATE keiro.keiro_outbox SET status = 'pending', attempt_count = 0 WHERE status = 'publishing';
ANALYZE keiro.keiro_outbox;
