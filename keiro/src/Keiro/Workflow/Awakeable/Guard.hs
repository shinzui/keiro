-- | Storage checks shared by review and locked submission. No observation
-- grants a right to write, even in a Read Committed transaction.
module Keiro.Workflow.Awakeable.Guard
  ( GuardRefusal (..),
    observeWaitTx,
    lockPromiseTx,
    completeOwnedPromiseTx,
  )
where

import Contravariant.Extras (contrazip5, contrazip6)
import Data.Int (Int32)
import Data.UUID (UUID)
import Data.UUID qualified as UUID
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (preparable)
import Keiro.Prelude
import Keiro.Workflow.Awakeable.Schema (lookupAwakeableStatusTx)
import Keiro.Workflow.Identity (readStoredWorkflowIdentity)
import Keiro.Workflow.Types
import "hasql-transaction" Hasql.Transaction qualified as Tx

data GuardRefusal
  = OwnerMissing
  | PromiseMissing
  | PromiseBusy
  | UnsafeOwner
  | OwnerCollecting
  | StaleIncarnation
  | StaleGeneration
  | WrongWait
  | TerminalOwner
  | PromiseCancelled
  | PromiseCompleted
  | InconsistentIndex
  deriving stock (Eq, Show)

-- A single statement snapshot, including both index keys. Use only the
-- current derived markers, since failure history survives resurrection.
observeWaitTx :: WorkflowName -> WorkflowId -> Int -> StepName -> UUID -> Maybe UUID -> Tx.Transaction (Either GuardRefusal UUID)
observeWaitTx name wid gen (StepName label) aid expected
  | gen < 0 || gen > fromIntegral (maxBound :: Int32) = pure (Left StaleGeneration)
  | Left _ <- readStoredWorkflowIdentity n w = pure (Left UnsafeOwner)
  | otherwise = do
      observation <-
        Tx.statement (w, n, aid, awakeableAllocStepPrefix <> label, awakeableStepPrefix <> UUID.toText aid, markers) $
          preparable
            """
            SELECT w.incarnation, w.generation, w.status, w.gc_started,
                   w.stream_share <> 0 OR COALESCE(w.last_error LIKE 'parked: %',false),
                   w.awaiting_awakeable_id, a.status, allocation.result,
                   result.step_name IS NOT NULL,
                   EXISTS (SELECT 1 FROM keiro.keiro_workflow_steps m
                           WHERE (m.workflow_id,m.workflow_name,m.generation) = ($1,$2,w.generation)
                             AND m.step_name = ANY($6))
            FROM keiro.keiro_workflows w
            LEFT JOIN keiro.keiro_awakeables a
              ON (a.awakeable_id,a.owner_workflow_id,a.owner_workflow_name) = ($3,$1,$2)
            LEFT JOIN keiro.keiro_workflow_steps allocation
              ON (allocation.workflow_id,allocation.workflow_name,allocation.generation,allocation.step_name)
               = ($1,$2,w.generation,$4)
            LEFT JOIN keiro.keiro_workflow_steps result
              ON (result.workflow_id,result.workflow_name,result.generation,result.step_name)
               = ($1,$2,w.generation,$5)
            WHERE w.workflow_id=$1 AND w.workflow_name=$2
            """
            (contrazip6 (param E.text) (param E.text) (param E.uuid) (param E.text) (param E.text) (param (E.foldableArray (E.nonNullable E.text))))
            ( D.rowMaybe $
                (,,,,,,,,,)
                  <$> col D.uuid
                  <*> col D.int4
                  <*> col D.text
                  <*> col D.bool
                  <*> col D.bool
                  <*> optionalCol D.uuid
                  <*> optionalCol D.text
                  <*> optionalCol D.jsonb
                  <*> col D.bool
                  <*> col D.bool
            )
      pure $ case observation of
        Nothing -> Left OwnerMissing
        Just (token, current, state, collecting, unsafe, awaited, promise, allocation, recorded, terminal)
          | unsafe -> Left UnsafeOwner
          | collecting -> Left OwnerCollecting
          | maybe False (/= token) expected -> Left StaleIncarnation
          | fromIntegral current /= gen -> Left StaleGeneration
          | terminal || state `notElem` ["running", "suspended"] -> Left TerminalOwner
          | promise == Nothing -> Left PromiseMissing
          | promise == Just "cancelled" -> Left PromiseCancelled
          | promise == Just "completed" -> Left PromiseCompleted
          | state /= "suspended" || awaited /= Just aid -> Left WrongWait
          | promise /= Just "pending" || allocation /= Just (toJSON aid) || recorded -> Left InconsistentIndex
          | otherwise -> Right token
  where
    n = unWorkflowName name
    w = unWorkflowId wid
    markers = [completedStepName, cancelledStepName, failedStepName, continuedAsNewStepName]
    param value = E.param (E.nonNullable value)
    col value = D.column (D.nonNullable value)
    optionalCol value = D.column (D.nullable value)

-- Ordinary signalling takes the promise before the step lock. Never wait
-- for that row while holding the step lock in the opposite order.
lockPromiseTx :: UUID -> Tx.Transaction (Either GuardRefusal ())
lockPromiseTx aid = do
  locked <-
    Tx.statement aid $
      preparable
        "SELECT true FROM keiro.keiro_awakeables WHERE awakeable_id=$1 FOR UPDATE SKIP LOCKED"
        (E.param (E.nonNullable E.uuid))
        (D.rowMaybe (D.column (D.nonNullable D.bool)))
  case locked of
    Just _ -> pure (Right ())
    Nothing -> do
      visible <- lookupAwakeableStatusTx aid
      pure (Left (if isJust visible then PromiseBusy else PromiseMissing))

completeOwnedPromiseTx :: UUID -> Text -> Text -> Value -> UTCTime -> Tx.Transaction Bool
completeOwnedPromiseTx aid name wid payload now =
  Tx.statement (aid, name, wid, payload, now) $
    preparable
      """
      UPDATE keiro.keiro_awakeables
      SET status='completed', payload=$4, completed_at=$5, updated_at=now()
      WHERE awakeable_id=$1 AND owner_workflow_name=$2 AND owner_workflow_id=$3 AND status='pending'
      """
      (contrazip5 (param E.uuid) (param E.text) (param E.text) (param E.jsonb) (param E.timestamptz))
      ((== 1) <$> D.rowsAffected)
  where
    param value = E.param (E.nonNullable value)
