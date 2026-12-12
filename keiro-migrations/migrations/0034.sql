-- order outbox publication by an enqueue sequence instead of created_at

-- Wait at most five seconds for the exclusive lock the next statement takes,
-- then fail with 55P03 having changed nothing. The setting is transaction-local
-- and pg-migrate runs each transactional migration in its own transaction. It
-- bounds only the wait: the lock is still held for the whole rewrite.
SELECT set_config('lock_timeout', '5s', true);

ALTER TABLE keiro.keiro_outbox ADD COLUMN enqueue_seq bigint;

-- Preserve the previous publication order wherever created_at differs, and
-- repair same-transaction ties for producer rows by source position.
UPDATE keiro.keiro_outbox AS o
SET enqueue_seq = numbered.seq
FROM (
  SELECT outbox_id,
         row_number() OVER (
           ORDER BY created_at, source_global_position NULLS LAST, outbox_id
         ) AS seq
  FROM keiro.keiro_outbox
) AS numbered
WHERE o.outbox_id = numbered.outbox_id;

ALTER TABLE keiro.keiro_outbox
  ALTER COLUMN enqueue_seq SET NOT NULL,
  ALTER COLUMN enqueue_seq ADD GENERATED ALWAYS AS IDENTITY;

SELECT setval(
  pg_catalog.pg_get_serial_sequence('keiro.keiro_outbox', 'enqueue_seq'),
  COALESCE((SELECT max(enqueue_seq) FROM keiro.keiro_outbox), 0) + 1,
  false
);

DROP INDEX IF EXISTS keiro.keiro_outbox_claim_order_idx;
CREATE INDEX keiro_outbox_claim_order_idx
  ON keiro.keiro_outbox (enqueue_seq)
  WHERE status IN ('pending', 'failed');

DROP INDEX IF EXISTS keiro.keiro_outbox_head_of_line_idx;
CREATE INDEX keiro_outbox_head_of_line_idx
  ON keiro.keiro_outbox (source, message_key, enqueue_seq)
  WHERE status NOT IN ('sent', 'dead', 'rejected') AND message_key IS NOT NULL;

DROP INDEX IF EXISTS keiro.keiro_outbox_source_order_idx;
CREATE INDEX keiro_outbox_source_order_idx
  ON keiro.keiro_outbox (source, enqueue_seq)
  WHERE status NOT IN ('sent', 'dead', 'rejected');
