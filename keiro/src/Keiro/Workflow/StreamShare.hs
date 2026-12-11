-- | Recognize the store error raised when a second workflow identity claims a
-- journal stream another identity already holds (plan 365).
--
-- Two accepted identities can name one stream, because a definition name and an
-- id may both contain @-@: @(order-fulfillment, x)@ and @(order, fulfillment-x)@
-- both write @wf:order-fulfillment-x@. Migration @0035@ adds the unique index
-- @keiro_workflows_stream_key@ over @workflow_name || '-' || workflow_id@, so the
-- instance-row insert of the second identity fails with SQLSTATE @23505@ and
-- rolls back the whole transaction, journal append included.
module Keiro.Workflow.StreamShare
  ( workflowStreamSharedFromStoreError,
    convertStreamShared,
  )
where

import Data.Text qualified as Text
import Effectful (Eff, (:>))
import Effectful.Error.Static (Error, catchError, throwError)
import Effectful.Exception (throwIO)
import Keiro.Workflow.Types (WorkflowError (..), WorkflowId, WorkflowName, unWorkflowId, unWorkflowName, workflowStreamName)
import Kiroku.Store.Error (StoreError (..))
import Kiroku.Store.Types (StreamName (..))

-- | 'Just' 'WorkflowStreamShared' for a unique violation of
-- @keiro_workflows_stream_key@, recognized by SQLSTATE @23505@ and the exact
-- constraint name in double quotes, as kiroku recognizes its own constraints.
-- The words around the name are translated by @lc_messages@; the name is not.
-- Any other error, including a violation of a constraint whose name merely
-- contains this one, is 'Nothing'.
--
-- The store error carries no key, so the error names the run in which the
-- violation was raised: @name@ and @wid@ are that run's identity, and the
-- stream is that run's own stream. A caller of a function outside a run (for
-- example 'Keiro.Workflow.Instance.claimInstance') can apply this to the raw
-- store error.
workflowStreamSharedFromStoreError :: WorkflowName -> WorkflowId -> StoreError -> Maybe WorkflowError
workflowStreamSharedFromStoreError name wid = \case
  UnexpectedServerError code message
    | code == "23505",
      "\"keiro_workflows_stream_key\"" `Text.isInfixOf` message ->
        let StreamName stream = workflowStreamName name wid
         in Just (WorkflowStreamShared (unWorkflowName name) (unWorkflowId wid) stream)
  _ -> Nothing

-- | Run an action and turn a stream-key violation into a thrown
-- 'WorkflowStreamShared'; rethrow every other store error unchanged. It adds
-- no statement. Thrown as an exception rather than left as a 'StoreError', so
-- the resume worker counts it against the crash budget instead of retrying a
-- transient store error for ever.
convertStreamShared ::
  (Error StoreError :> es) =>
  WorkflowName ->
  WorkflowId ->
  Eff es a ->
  Eff es a
convertStreamShared name wid action =
  action `catchError` \_ storeError ->
    case workflowStreamSharedFromStoreError name wid storeError of
      Just refused -> throwIO refused
      Nothing -> throwError storeError
