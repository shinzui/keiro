INSERT INTO keiro.keiro_outbox
  (outbox_id, message_id, source, destination, event_type, schema_version, content_type,
   payload_bytes, occurred_at, status, attempt_count, published_at)
SELECT gen_random_uuid(), 'perf-' || i, 'perf.source', 'perf.events.v1', 'PerfEvent', 1,
       'application/json', decode(repeat('41', 256), 'hex'), now(),
       CASE WHEN i <= 190000 THEN 'sent' ELSE 'pending' END,
       CASE WHEN i <= 190000 THEN 1 ELSE 0 END,
       CASE WHEN i <= 190000 THEN now() END
FROM generate_series(1, 200000) AS i;
INSERT INTO keiro.keiro_inbox (source, dedupe_key, content_type, payload_bytes, status, completed_at)
SELECT 'perf.source', 'key-' || lpad(i::text, 7, '0'), 'application/json',
       decode(repeat('41', 256), 'hex'),
       CASE WHEN i % 2000 = 0 THEN 'failed' ELSE 'completed' END,
       CASE WHEN i % 2000 = 0 THEN NULL ELSE now() END
FROM generate_series(1, 200000) AS i;
ANALYZE keiro.keiro_outbox;
ANALYZE keiro.keiro_inbox;
