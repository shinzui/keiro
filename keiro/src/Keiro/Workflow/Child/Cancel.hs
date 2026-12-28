-- | Shared child-cancellation transaction used by parent-facing and
-- operator-facing APIs.
module Keiro.Workflow.Child.Cancel
  ( ensureChildCancelled,
    cancellationEnvelope,
  )
where

import Data.Aeson qualified as Aeson
import Effectful (Eff, IOE, (:>))
import Keiro.Prelude
import Keiro.Workflow.Child.Schema
  ( ChildRow,
    ChildStatus (..),
    lookupChildTx,
    markChildCancelledTx,
  )
import Keiro.Workflow.Identity (renderStoredIdentityProblem)
import Keiro.Workflow.Instance.Schema (parkInstanceTx)
import Keiro.Workflow.Journal
  ( JournalAppendOutcome (..),
    prepareJournalAppend,
    resolveStoredIdentity,
  )
import Keiro.Workflow.Schema (currentGeneration)
import Keiro.Workflow.Types
  ( WorkflowJournalEvent (..),
  )
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import "hasql-transaction" Hasql.Transaction qualified as Tx

cancellationEnvelope :: Value
cancellationEnvelope = Aeson.object ["cancelled" Aeson..= True]

-- | Ensure both durable consequences of cancelling a linked child: the child
-- journal's terminal marker and the parent's cancelled await sentinel.
--
-- The child-row transition and both appends share one transaction. Retrying a
-- historically row-only cancellation repairs the markers without reporting a
-- fresh lifecycle transition.
ensureChildCancelled ::
  (IOE :> es, Store :> es) =>
  ChildRow ->
  Eff es (Bool, JournalAppendOutcome, JournalAppendOutcome)
ensureChildCancelled row = do
  now <- liftIO getCurrentTime
  -- A side whose stored identity cannot be replayed safely gets no journal
  -- append; it is parked in the same transaction, and the child row is still
  -- marked cancelled.
  let parkedSide problem widText nameText =
        let reason = renderStoredIdentityProblem problem
         in pure (JournalRefusedParked reason <$ parkInstanceTx widText nameText reason)
  childAppendTx <- case resolveStoredIdentity (row ^. #childName) (row ^. #childId) of
    Left problem -> parkedSide problem (row ^. #childId) (row ^. #childName)
    Right (childNm, childWid) -> do
      childGen <- currentGeneration childNm childWid
      prepareJournalAppend
        childNm
        childWid
        childGen
        WorkflowCancelled {recordedAt = now}
  parentAppendTx <- case resolveStoredIdentity (row ^. #parentName) (row ^. #parentId) of
    Left problem -> parkedSide problem (row ^. #parentId) (row ^. #parentName)
    Right (parentNm, parentWid) -> do
      parentGen <- currentGeneration parentNm parentWid
      prepareJournalAppend
        parentNm
        parentWid
        parentGen
        StepRecorded
          { stepName = row ^. #awaitStep,
            result = cancellationEnvelope,
            recordedAt = now
          }
  runTransaction $ do
    childOutcome <- childAppendTx
    case childOutcome of
      -- Another lifecycle marker won. Do not flip the child row or wake the
      -- parent as cancelled when the child journal says completed/failed.
      JournalRefusedTerminal {} ->
        pure
          ( False,
            childOutcome,
            JournalAlreadyPresent Aeson.Null
          )
      JournalAppendConflict {} -> do
        Tx.condemn
        pure
          ( False,
            childOutcome,
            JournalAlreadyPresent Aeson.Null
          )
      _ -> do
        transitioned <-
          if row ^. #status == Running
            then markChildCancelledTx (row ^. #childId) (row ^. #childName)
            else pure False
        current <- lookupChildTx (row ^. #childId) (row ^. #childName)
        case current of
          Just actual
            | actual ^. #status == ChildCancelled,
              actual ^. #parentId == row ^. #parentId,
              actual ^. #parentName == row ^. #parentName,
              actual ^. #awaitStep == row ^. #awaitStep -> do
                parentOutcome <- parentAppendTx
                condemnOnAppendConflict parentOutcome
                pure (transitioned, childOutcome, parentOutcome)
          _ -> do
            Tx.condemn
            pure (False, childOutcome, JournalAlreadyPresent Aeson.Null)

condemnOnAppendConflict :: JournalAppendOutcome -> Tx.Transaction ()
condemnOnAppendConflict = \case
  JournalAppendConflict {} -> Tx.condemn
  JournalRefusedTerminal {} -> pure ()
  JournalRefusedParked {} -> pure ()
  _ -> pure ()
