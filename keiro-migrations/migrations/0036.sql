-- Reviews identify one lifetime of an instance, even across collection and reuse.
SELECT set_config('lock_timeout', '5s', true);

ALTER TABLE keiro.keiro_workflows
  ADD COLUMN incarnation uuid NOT NULL DEFAULT gen_random_uuid(),
  ADD COLUMN gc_started boolean NOT NULL DEFAULT false,
  ADD COLUMN gc_owner uuid,
  ADD CONSTRAINT keiro_workflows_gc_claim CHECK (gc_owner IS NULL OR gc_started);

-- Deliberately independent of collectible rows. The operation key outlives them.
CREATE TABLE keiro.keiro_workflow_cancellation_receipts (
  operation_id uuid PRIMARY KEY,
  attribution text NOT NULL CHECK (attribution <> ''),
  target_name text NOT NULL,
  target_id text NOT NULL,
  target_incarnation uuid NOT NULL,
  target_generation integer NOT NULL CHECK (target_generation >= 0),
  parent_name text,
  parent_id text,
  parent_incarnation uuid,
  parent_generation integer CHECK (parent_generation >= 0),
  await_step text,
  recorded_at timestamptz NOT NULL,
  marker_id uuid NOT NULL,
  delivery text NOT NULL,
  withheld_reason text,
  CONSTRAINT cancellation_one_winner UNIQUE
    (target_name, target_id, target_incarnation, target_generation),
  CONSTRAINT cancellation_delivery CHECK (
    (delivery = 'no_parent' AND
     num_nonnulls(parent_name, parent_id, parent_incarnation, parent_generation, await_step) = 0)
    OR
    (delivery IN ('delivered', 'already_present', 'withheld') AND
     num_nonnulls(parent_name, parent_id, parent_incarnation, parent_generation, await_step) = 5)
  ),
  CONSTRAINT cancellation_reason CHECK (
    (delivery <> 'withheld' AND withheld_reason IS NULL) OR
    (delivery = 'withheld' AND withheld_reason IS NOT NULL AND withheld_reason IN ('failed', 'cancelled'))
  )
);
