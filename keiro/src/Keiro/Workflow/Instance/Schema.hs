-- | Shared workflow-instance row state used by both the public instance API and
-- the journal append implementation.
--
-- Keeping this storage layer below both modules avoids a module cycle: journal
-- appends maintain instance summaries, while operator cancellation in
-- "Keiro.Workflow.Instance" must itself append a journal marker.
module Keiro.Workflow.Instance.Schema
  ( WorkflowStatus (..),
    statusToText,
    statusFromText,
    upsertInstanceTx,
    updateReviewedInstanceTx,
    upsertSuspendedInstanceTx,
    recordSuspensionTx,
    wakeReviewedInstanceTx,
    parkInstanceTx,
  )
where

import Contravariant.Extras (contrazip3, contrazip5, contrazip7)
import Data.Int (Int32)
import Data.UUID (UUID)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Prelude
import "hasql-transaction" Hasql.Transaction qualified as Tx

data WorkflowStatus
  = WfRunning
  | WfSuspended
  | WfCompleted
  | WfCancelled
  | WfFailed
  deriving stock (Generic, Eq, Show)

statusToText :: WorkflowStatus -> Text
statusToText = \case
  WfRunning -> "running"
  WfSuspended -> "suspended"
  WfCompleted -> "completed"
  WfCancelled -> "cancelled"
  WfFailed -> "failed"

statusFromText :: Text -> WorkflowStatus
statusFromText = \case
  "running" -> WfRunning
  "suspended" -> WfSuspended
  "completed" -> WfCompleted
  "cancelled" -> WfCancelled
  "failed" -> WfFailed
  _ -> WfFailed

upsertInstanceTx :: Text -> Text -> Int32 -> WorkflowStatus -> Maybe Text -> Tx.Transaction ()
upsertInstanceTx wid name gen status mLastError =
  Tx.statement (wid, name, gen, statusToText status, mLastError) upsertInstanceStmt

-- | The two reviewed writes mirror an ordinary same-generation upsert:
-- cancellation clears the trace hint, a wake retains it. Never insert a row.
-- Completed parents keep their summary and are checked separately.
updateReviewedInstanceTx :: Text -> Text -> Int32 -> UUID -> WorkflowStatus -> Tx.Transaction Bool
updateReviewedInstanceTx wid name gen token status =
  Tx.statement (wid, name, gen, token, statusToText status) $
    preparable
      """
      UPDATE keiro.keiro_workflows
      SET status=$5, awaiting_awakeable_id=NULL, last_error=NULL, updated_at=now(),
          completed_at=CASE WHEN $5='cancelled' THEN COALESCE(completed_at,now()) ELSE completed_at END,
          trace_awaited_step=CASE WHEN $5='cancelled' THEN NULL ELSE trace_awaited_step END
      WHERE workflow_id=$1 AND workflow_name=$2 AND generation=$3 AND incarnation=$4
        AND stream_share=0 AND NOT gc_started AND status IN ('running','suspended')
      """
      (contrazip5 textParam textParam intParam (E.param (E.nonNullable E.uuid)) textParam)
      ((== 1) <$> D.rowsAffected)

-- The instance is deliberately the last Keiro write, after the store lock.
-- Preserve lease, pacing, sleep and trace fields just like a running upsert.
wakeReviewedInstanceTx :: Text -> Text -> Int32 -> UUID -> UUID -> Tx.Transaction Bool
wakeReviewedInstanceTx wid name gen token aid =
  Tx.statement (wid, name, gen, token, aid) $
    preparable
      """
      UPDATE keiro.keiro_workflows
      SET status='running', awaiting_awakeable_id=NULL, last_error=NULL, updated_at=now()
      WHERE workflow_id=$1 AND workflow_name=$2 AND generation=$3 AND incarnation=$4
        AND awaiting_awakeable_id=$5 AND status='suspended'
        AND stream_share=0 AND NOT gc_started AND NOT COALESCE(last_error LIKE 'parked: %',false)
      RETURNING true
      """
      (contrazip5 textParam textParam intParam uuidParam uuidParam)
      (isJust <$> D.rowMaybe (D.column (D.nonNullable D.bool)))
  where
    uuidParam = E.param (E.nonNullable E.uuid)

-- | Suspension holds the awaited step lock before setting this advisory hint.
upsertSuspendedInstanceTx :: Text -> Text -> Int32 -> WorkflowStatus -> Maybe Text -> Tx.Transaction ()
upsertSuspendedInstanceTx wid name gen status hint =
  recordSuspensionTx wid name gen status hint Nothing

-- The trace hint can survive a wake. Only the locked suspension path can
-- provide evidence of an outstanding promise, independent of tracing.
recordSuspensionTx :: Text -> Text -> Int32 -> WorkflowStatus -> Maybe Text -> Maybe UUID -> Tx.Transaction ()
recordSuspensionTx wid name gen status hint awaiting =
  Tx.statement (wid, name, gen, statusToText status, Nothing, hint, awaiting) $
    upsertStatement True $
      contrazip7 textParam textParam intParam textParam optionalText optionalText (E.param (E.nullable E.uuid))

-- | Park a non-terminal instance whose stored identity cannot be replayed
-- safely: it becomes @suspended@ with no wake hint and no lease, so discovery
-- never returns it again, and @last_error@ carries the reason (beginning
-- @"parked: "@). A terminal row is left alone, so repeating this changes
-- nothing. Arguments: workflow id, workflow name, reason.
parkInstanceTx :: Text -> Text -> Text -> Tx.Transaction ()
parkInstanceTx wid name reason = Tx.statement (wid, name, reason) parkInstanceStmt

parkInstanceStmt :: Statement (Text, Text, Text) ()
parkInstanceStmt =
  preparable
    """
    UPDATE keiro.keiro_workflows
    SET status = 'suspended', awaiting_awakeable_id = NULL, wake_after = NULL, last_error = $3,
        leased_by = NULL, lease_expires_at = NULL, updated_at = now()
    WHERE workflow_id = $1 AND workflow_name = $2 AND status IN ('running', 'suspended')
    """
    (contrazip3 textParam textParam textParam)
    D.noResult

upsertInstanceStmt :: Statement (Text, Text, Int32, Text, Maybe Text) ()
upsertInstanceStmt = upsertStatement False (contrazip5 textParam textParam intParam textParam optionalText)

textParam :: E.Params Text
textParam = E.param (E.nonNullable E.text)

intParam :: E.Params Int32
intParam = E.param (E.nonNullable E.int4)

optionalText :: E.Params (Maybe Text)
optionalText = E.param (E.nullable E.text)

upsertStatement :: Bool -> E.Params a -> Statement a ()
upsertStatement suspension encoder =
  preparable
    ( """
      INSERT INTO keiro.keiro_workflows
        (workflow_id, workflow_name, generation, status, last_error, completed_at, trace_awaited_step, awaiting_awakeable_id)
      VALUES ($1, $2, $3, $4, $5,
              CASE WHEN $4 IN ('completed', 'cancelled', 'failed') THEN now() ELSE NULL END,
      """
        <> " "
        <> (if suspension then "$6, $7)" else "NULL, NULL)")
        <> " "
        <> """
           ON CONFLICT (workflow_id, workflow_name) DO UPDATE
           SET generation = GREATEST(keiro_workflows.generation, EXCLUDED.generation),
               status = EXCLUDED.status,
               awaiting_awakeable_id = EXCLUDED.awaiting_awakeable_id,
               last_error = EXCLUDED.last_error,
               trace_awaited_step = CASE
                 WHEN EXCLUDED.generation > keiro_workflows.generation
                   OR EXCLUDED.status IN ('completed', 'cancelled', 'failed') THEN NULL
           """
        <> " "
        <> (if suspension then "WHEN EXCLUDED.generation = keiro_workflows.generation THEN EXCLUDED.trace_awaited_step " else "")
        <> " "
        <> """
                 ELSE keiro_workflows.trace_awaited_step END,
               updated_at = now(),
               completed_at = CASE
                 WHEN EXCLUDED.status IN ('completed', 'cancelled', 'failed')
                   THEN COALESCE(keiro_workflows.completed_at, now())
                 ELSE keiro_workflows.completed_at
               END
           WHERE keiro_workflows.status NOT IN ('completed', 'cancelled', 'failed')
           """
        <> (if suspension then " AND keiro_workflows.generation <= EXCLUDED.generation" else "")
    )
    encoder
    D.noResult
