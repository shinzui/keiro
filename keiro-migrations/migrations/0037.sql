-- record exact workflow awakeable suspension

SELECT set_config('lock_timeout', '5s', true);

-- Only a new suspension can establish this fact. Legacy trace hints can be stale.
ALTER TABLE keiro.keiro_workflows ADD COLUMN awaiting_awakeable_id uuid;
