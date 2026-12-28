-- | Storage checks shared by review and locked submission. No observation
-- grants a right to write, even in a Read Committed transaction.
module Keiro.Workflow.Awakeable.Guard
  ( GuardRefusal (..),
    observeWaitTx,
  )
where

import Contravariant.Extras (contrazip6)
import Data.Int (Int32)
import Data.UUID (UUID)
import Data.UUID qualified as UUID
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (preparable)
import Keiro.Prelude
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
