-- at most one live workflow identity per journal stream wf:<name>-<id>
SELECT set_config('lock_timeout', '5s', true);

ALTER TABLE keiro.keiro_workflows
  ADD COLUMN stream_share smallint NOT NULL DEFAULT 0,
  ADD CONSTRAINT keiro_workflows_stream_share_chk CHECK (stream_share IN (0, 1, 2));

-- Mark every member of a group that already shares a stream. The member with the
-- smallest key is the representative (1); the rest are duplicates (2). Active members
-- are stopped with a reason; terminal members keep their status.
WITH ranked AS (
  SELECT workflow_id, workflow_name,
         workflow_name || '-' || workflow_id AS stream_key,
         count(*) OVER w AS members,
         row_number() OVER (w ORDER BY workflow_name, workflow_id) AS position
  FROM keiro.keiro_workflows
  WINDOW w AS (PARTITION BY workflow_name || '-' || workflow_id)
)
UPDATE keiro.keiro_workflows AS t
SET stream_share = CASE WHEN r.position = 1 THEN 1 ELSE 2 END,
    status = CASE WHEN t.status = 'running' THEN 'suspended' ELSE t.status END,
    wake_after = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.wake_after END,
    leased_by = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.leased_by END,
    lease_expires_at = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.lease_expires_at END,
    last_error = CASE WHEN t.status IN ('running', 'suspended')
                      THEN 'parked: shares journal stream wf:' || r.stream_key || ' with another workflow identity'
                      ELSE t.last_error END,
    updated_at = now()
FROM ranked r
WHERE r.members > 1
  AND t.workflow_id = r.workflow_id AND t.workflow_name = r.workflow_name;

CREATE UNIQUE INDEX keiro_workflows_stream_key
  ON keiro.keiro_workflows ((workflow_name || '-' || workflow_id))
  WHERE stream_share < 2;

CREATE INDEX keiro_workflows_stream_duplicate_idx
  ON keiro.keiro_workflows ((workflow_name || '-' || workflow_id))
  WHERE stream_share = 2;
